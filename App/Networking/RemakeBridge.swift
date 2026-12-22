import Foundation

/// Pinned upstream server/remake/routes.ts accepts a multipart `video` part for
/// /adapt/analyze and `actorPhoto` for /adapt/:analysisId/upload-cast. The entire
/// request is limited to 500 MiB. Stage a single bounded request on disk rather
/// than holding a device's video in memory.
enum RemakeMultipart {
    static let requestLimit: Int64 = 500 * 1024 * 1024
    enum Kind: Equatable {
        case video, portrait
        var part: String { self == .video ? "video" : "actorPhoto" }
        var mimeTypes: [String:String] {
            switch self {
            case .video: return ["mp4":"video/mp4","mov":"video/quicktime","m4v":"video/mp4","webm":"video/webm","mkv":"video/x-matroska"]
            case .portrait: return ["png":"image/png","jpg":"image/jpeg","jpeg":"image/jpeg","webp":"image/webp"]
            }
        }
    }
    struct Body {
        let file: URL
        let contentType: String
    }
    static func stage(_ source: URL, kind: Kind, fields: [String:String]) throws -> Body {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard source.isFileURL, let mime = kind.mimeTypes[ext] else {
            throw StudioError.message(kind == .video ? "Choose MP4, MOV, M4V, WebM or MKV video" : "Choose a PNG, JPEG or WebP portrait")
        }
        let metadata = try source.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        let size = Int64(metadata.fileSize ?? 0)
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true, size > 0 else { throw StudioError.message("Select a nonempty regular file") }
        let boundary = "OpenTV-" + UUID().uuidString
        var prefix = Data()
        for (key,value) in fields.sorted(by: { $0.key < $1.key }) {
            guard ["title","aspectRatio","force","startSec","endSec"].contains(key), value.utf8.count <= 8192, !value.contains(boundary) else { throw StudioError.message("Invalid upload field") }
            prefix.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8))
        }
        // Do not forward arbitrary original filenames, which can contain private
        // or malformed text. Upstream needs only the media file's suffix.
        prefix.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(kind.part)\"; filename=\"reference.\(ext)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        let suffix = Data("\r\n--\(boundary)--\r\n".utf8)
        guard size <= requestLimit - Int64(prefix.count + suffix.count) else { throw StudioError.message("Upload including metadata exceeds 500 MB") }
        let destination = try Disk.temporary("remake-upload.body")
        do {
            guard FileManager.default.createFile(atPath:destination.path,contents:nil) else { throw StudioError.message("Could not prepare upload") }
            let input = try FileHandle(forReadingFrom:source)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo:destination)
            defer { try? output.close() }
            try output.write(contentsOf:prefix)
            var copied: Int64 = 0
            while let chunk = try input.read(upToCount:1024*1024), !chunk.isEmpty {
                try Task.checkCancellation()
                copied += Int64(chunk.count)
                guard copied <= size else { throw StudioError.message("Selected file changed during upload preparation") }
                try output.write(contentsOf:chunk)
            }
            guard copied == size else { throw StudioError.message("Selected file changed during upload preparation") }
            try output.write(contentsOf:suffix)
            return Body(file:destination,contentType:"multipart/form-data; boundary=\(boundary)")
        } catch {
            try? FileManager.default.removeItem(at:destination.deletingLastPathComponent())
            throw error
        }
    }
}

extension EngineClient {
    func remakeUpload(_ path:String, source:URL, kind:RemakeMultipart.Kind, fields:[String:String]=[:]) async throws -> JSONMap {
        // Endpoint destinations must be selected by the application, not by content.
        if kind == .video {
            guard path == "/api/remake/adapt/analyze" else { throw StudioError.message("Invalid reference upload destination") }
        } else {
            guard path.hasPrefix("/api/remake/adapt/"),path.hasSuffix("/upload-cast") else { throw StudioError.message("Invalid portrait upload destination") }
        }
        let staged = try RemakeMultipart.stage(source,kind:kind,fields:fields)
        defer { try? FileManager.default.removeItem(at:staged.file.deletingLastPathComponent()) }
        var request = try request(path,method:"POST")
        request.timeoutInterval = 600
        request.setValue(staged.contentType,forHTTPHeaderField:"Content-Type")
        let (data,response) = try await Self.session.upload(for:request,fromFile:staged.file)
        // Do not present arbitrary remote response bodies containing data or credentials.
        try check(response)
        guard data.count <= 24*1024*1024, let result = try JSONSerialization.jsonObject(with:data) as? JSONMap else { throw StudioError.message("Unexpected upload response") }
        return result
    }
}

/// Local structural QC. This does not assess rendered film quality, model
/// suitability, identity consistency, or the creative merits of any script.
enum RemakeDraftQC {
    struct Finding: Identifiable {
        let id: String
        let text: String
        let blocking: Bool
    }
    static func inspect(_ draft:JSONMap) -> [Finding] {
        guard !draft.isEmpty else { return [] }
        var findings:[Finding] = []
        func add(_ id:String,_ text:String,_ blocking:Bool=true){findings.append(Finding(id:id,text:text,blocking:blocking))}
        let shots = draft.objects("shots"), characters = draft.objects("characters"), scenes = draft.objects("scenes")
        let castIDs = Set(characters.map{$0.string("id")}), sceneIDs = Set(scenes.map{$0.string("id")})
        if draft.string("adaptedTitle").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { add("title","A film title is required.") }
        if !["9:16","16:9","1:1"].contains(draft.string("aspectRatio")) { add("ratio","Unsupported aspect ratio.") }
        if !(1...8).contains(characters.count) || castIDs.count != characters.count || castIDs.contains("") { add("cast","Check the cast: 1–8 members with unique IDs.") }
        if !(1...6).contains(scenes.count) || sceneIDs.count != scenes.count || sceneIDs.contains("") { add("scenes","Check locations: 1–6 with unique IDs.") }
        if !(1...60).contains(shots.count) { add("shots","Plan 1–60 shots.") }
        var total = 0.0
        for (ix,shot) in shots.enumerated() {
            let key = "shot-\(ix+1)"
            let seconds = shot.number("durationSec")
            if seconds.isFinite { total += seconds }
            if shot.number("index") != Double(ix+1) { add(key+"-index","Shot \(ix+1) has an incorrect sequence index.") }
            if !seconds.isFinite || !(1...60).contains(seconds) { add(key+"-duration","Shot \(ix+1) must last 1–60 seconds.") }
            if !sceneIDs.contains(shot.string("sceneId")) { add(key+"-location","Shot \(ix+1) refers to an unknown location.") }
            let ids = shot["characterIds"] as? [String] ?? []
            if !Set(ids).isSubset(of:castIDs) { add(key+"-cast","Shot \(ix+1) refers to an unknown character.") }
            if shot.string("title").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { add(key+"-title","Shot \(ix+1) needs a title.") }
            let trims = ["camera","visualPrompt","motionPrompt"].filter { shot.string($0).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
            if !trims.isEmpty { add(key+"-creative","Shot \(ix+1) lacks \(trims.joined(separator:", ")).",false) }
            for (i,line) in shot.objects("lines").enumerated() {
                let start = line.number("startSec"), end = line.number("endSec")
                if !start.isFinite || !end.isFinite || start < 0 || end <= start || end > seconds || line.string("text").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || line.string("speakerName").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { add(key+"-line-\(i)","Shot \(ix+1), line \(i+1) exceeds its time range or has no text.") }
            }
            let cut = shot.object("cutToNext")
            if !cut.isEmpty {
                if !["action","reaction"].contains(cut.string("kind")) || ["leadOut","nextFrame","match"].contains(where:{cut.string($0).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}) {
                    add(key+"-cut","Shot \(ix+1) has an incomplete cut cue.")
                } else if ix+1>=shots.count || shot.string("sceneId") != shots[ix+1].string("sceneId") {
                    add(key+"-cut-location","Shot \(ix+1) cut cue requires a following shot in the same location.")
                } else if cut.string("kind")=="action",Set(ids).isDisjoint(with:Set(shots[ix+1]["characterIds"] as? [String] ?? [])) {
                    add(key+"-cut-cast","Shot \(ix+1) action cut has no shared character.")
                }
            }
        }
        if total > 60.0001 { add("total","Episode duration is \(String(format:"%.1f",total)) seconds; upstream limits it to 60.") }
        return findings
    }
}
