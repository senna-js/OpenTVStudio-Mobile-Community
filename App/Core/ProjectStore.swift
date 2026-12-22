import Foundation
import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation
import AVFoundation

enum Disk {
    static let fm = FileManager.default
    static let base = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenTVProjects",isDirectory:true)
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted,.sortedKeys]; return e }()
    static func safe(_ relative: String) -> Bool {
        !relative.isEmpty && !relative.hasPrefix("/") && !relative.contains("\\") && !relative.contains(":") && !relative.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) &&
        relative.split(separator:"/",omittingEmptySubsequences:false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") }
    }
    static func dir(_ id: String) -> URL { base.appendingPathComponent(id,isDirectory:true) }
    static func asset(_ relative: String, projectId: String) throws -> URL {
        guard safe(relative),relative.hasPrefix("assets/"),safe(projectId),!projectId.contains("/") else { throw StudioError.message("Unsafe asset path") }
        return dir(projectId).appendingPathComponent(relative)
    }
    static func write<T: Encodable>(_ value:T, to url:URL) throws {
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try encoder.encode(value).write(to:url,options:.atomic)
    }
    static func read<T:Decodable>(_ type:T.Type, _ url:URL) throws -> T { try JSONDecoder().decode(type,from:Data(contentsOf:url)) }
    static func writeCanvas(_ canvas:CanvasDoc,to url:URL)throws{
        // Keep unmodeled upstream node settings/takes when editing supported fields.
        let fresh=try encoder.encode(canvas)
        guard let oldData=try? Data(contentsOf:url),
              let old=(try? JSONSerialization.jsonObject(with:oldData)) as? [String:Any],
              var current=try JSONSerialization.jsonObject(with:fresh) as? [String:Any],
              let oldNodes=old["nodes"] as? [[String:Any]],let newNodes=current["nodes"] as? [[String:Any]] else {
            try write(canvas,to:url);return
        }
        var byID:[String:[String:Any]]=[:]
        for n in oldNodes {if let id=n["id"] as? String{byID[id]=n}}
        let modeled:Set<String>=["label","nodeType","status","prompt","outputText","model","providerId","aspectRatio","durationSec","resolution","dialogueText","voiceId","outputAssets","inputAssets","scriptShots","editorTimeline","mobileStage","negativePrompt","mode","seed","batchCount","generateAudio","speakerVoice","audioTrackKind","takeHistory","activeTakeIndex"]
        current["nodes"]=newNodes.map{n -> [String:Any] in
            guard let id=n["id"] as? String,var previous=byID[id],var oldValue=previous["data"] as? [String:Any],let value=n["data"] as? [String:Any] else{return n}
            for k in modeled{oldValue.removeValue(forKey:k)}
            if let oldTakes=previous["data"] as? [String:Any],let originals=oldTakes["takeHistory"] as? [[String:Any]],let updated=value["takeHistory"] as? [[String:Any]] {
                var lookup:[String:[String:Any]]=[:];for take in originals{if let id=take["id"] as? String{lookup[id]=take}}
                oldValue.merge(value){_,new in new}
                oldValue["takeHistory"]=updated.map{take in var prior=lookup[take["id"] as? String ?? ""] ?? [:];prior.merge(take){_,new in new};return prior}
            } else {oldValue.merge(value){_,new in new}}
            previous.merge(n){_,new in new};previous["data"]=oldValue
            return previous
        }
        if let viewport=old["viewport"]{current["viewport"]=viewport}
        try JSONSerialization.data(withJSONObject:current,options:[.prettyPrinted,.sortedKeys]).write(to:url,options:.atomic)
    }
    static func save(_ project:StudioProject) throws {
        let root = dir(project.id)
        guard safe(project.id), !project.id.contains("/") else { throw StudioError.message("Invalid project ID") }
        try fm.createDirectory(at:root.appendingPathComponent("assets"),withIntermediateDirectories:true)
        for canvas in project.canvases {
            try canvas.validate()
            guard let ref = project.meta.canvases.first(where:{$0.id == canvas.id}), safe(ref.file) else { throw StudioError.message("Invalid canvas reference") }
            try fm.createDirectory(at:root.appendingPathComponent(ref.file).deletingLastPathComponent(),withIntermediateDirectories:true)
            try writeCanvas(canvas,to:root.appendingPathComponent(ref.file))
        }
        var index:[String:Any]=["schemaVersion":1]
        for asset in project.assets {
            if var row=try JSONSerialization.jsonObject(with:encoder.encode(asset)) as? [String:Any] {
                row["projectId"]=project.id;row["projectName"]=project.meta.name;row["source"]="local";index[asset.relativePath]=row
            }
        }
        try JSONSerialization.data(withJSONObject:index,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("assets-index.json"),options:.atomic)
        try write(project.meta,to:root.appendingPathComponent("project.json"))
    }
    static func load(_ root:URL) throws -> StudioProject {
        let meta = try read(ProjectMeta.self,root.appendingPathComponent("project.json"))
        guard meta.schemaVersion == nil || meta.schemaVersion == 1, safe(meta.id), !meta.id.contains("/"),
              !meta.canvases.isEmpty, meta.canvases.contains(where:{$0.id==meta.activeCanvasId}),meta.canvases.count <= 100, Set(meta.canvases.map(\.id)).count == meta.canvases.count else { throw StudioError.message("Unsupported project format") }
        var canvases:[CanvasDoc] = []
        for ref in meta.canvases.sorted(by:{$0.order < $1.order}) {
            guard safe(ref.file),ref.file.hasPrefix("canvases/") else { throw StudioError.message("Unsafe canvas path") }
            let c = try read(CanvasDoc.self,root.appendingPathComponent(ref.file))
            guard c.id == ref.id else { throw StudioError.message("Canvas ID mismatch") }; try c.validate(); canvases.append(c)
        }
        let rawIndex = root.appendingPathComponent("assets-index.json")
        var assets:[MediaAsset] = []
        if fm.fileExists(atPath:rawIndex.path), let object = try JSONSerialization.jsonObject(with:Data(contentsOf:rawIndex)) as? [String:Any] {
            for (key,value) in object where key != "schemaVersion" && safe(key) && key.hasPrefix("assets/") {
                if let a = try? JSONDecoder().decode(MediaAsset.self,from:JSONSerialization.data(withJSONObject:value)),a.relativePath == key {
                    assets.append(a)
                }
            }
        }
        // Discover ordinary local file assets even when an older archive lacks an index.
        let assetsRoot = root.appendingPathComponent("assets")
        if let files = fm.enumerator(at:assetsRoot,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles]) {
            for case let url as URL in files {
                let v = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
                guard v.isRegularFile == true,v.isSymbolicLink != true else { continue }
                let rel = String(url.path.dropFirst(root.path.count+1))
                if safe(rel), !assets.contains(where:{$0.relativePath==rel}) {
                    assets.append(MediaAsset(relativePath:rel,kind:kind(url),name:url.lastPathComponent))
                }
            }
        }
        return StudioProject(meta:meta,canvases:canvases,assets:assets.sorted{$0.name<$1.name})
    }
    static func kind(_ url:URL) -> String {
        guard let t = UTType(filenameExtension:url.pathExtension) else { return "other" }
        if t.conforms(to:.image) { return "image" }; if t.conforms(to:.movie) { return "video" }; if t.conforms(to:.audio) { return "audio" }; if t.conforms(to:.text) { return "script" }; return "other"
    }
    static func temporary(_ name:String) throws -> URL {
        let root = fm.temporaryDirectory.appendingPathComponent("OpenTV-\(UID())",isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true); return root.appendingPathComponent(name)
    }
    static func makeArchive(_ p:StudioProject) throws -> URL {
        try save(p)
        let output = try temporary("OpenTV-\(p.id.prefix(8)).opentv.zip")
        try fm.zipItem(at:dir(p.id),to:output,shouldKeepParent:true,compressionMethod:.deflate)
        return output
    }
    static func unpack(_ file:URL) throws -> StudioProject {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped {file.stopAccessingSecurityScopedResource()} }
        let fileSize = try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard fileSize <= 512*1024*1024 else { throw StudioError.message("Archive exceeds 512 MB") }
        let archive = try Archive(url:file,accessMode:.read)
        let temp = try temporary("unpacked")
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp.deletingLastPathComponent()) }
        var bytes:UInt64 = 0; var count=0; var seen=Set<String>()
        for entry in archive {
            count += 1
            let path = entry.path.hasSuffix("/") ? String(entry.path.dropLast()) : entry.path
            guard count <= 20000, safe(path),entry.type != .symlink,seen.insert(path.precomposedStringWithCanonicalMapping.lowercased()).inserted else { throw StudioError.message("Unsafe archive entry") }
            guard UInt64(entry.uncompressedSize) <= 1024*1024*1024 - bytes else{throw StudioError.message("Archive exceeds unpack limit")}
            bytes += UInt64(entry.uncompressedSize)
            guard bytes <= 1024*1024*1024 else { throw StudioError.message("Unpacked archive exceeds 1 GB") }
            let url = temp.appendingPathComponent(path)
            if entry.type == .directory { try fm.createDirectory(at:url,withIntermediateDirectories:true) }
            else { _ = try archive.extract(entry,to:url) }
        }
        let children = try fm.contentsOfDirectory(at:temp,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)
        let roots = [temp] + children.filter{(try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true}
        guard let source = roots.first(where:{fm.fileExists(atPath:$0.appendingPathComponent("project.json").path)}) else {throw StudioError.message("Missing project.json")}
        var p = try load(source)
        // Always import a distinct project; never overwrite a project on-device.
        let oldID=p.id;let id = UID(); p.meta.id=id; p.meta.rootDir=nil; p.meta.name += " · Import"
        p.assets=p.assets.map{var a=$0;if a.sourceProjectId==oldID{a.sourceProjectId=id};return a}
        func remap(_ refs:[MediaAsset]?)->[MediaAsset]?{refs?.map{var a=$0;if a.sourceProjectId==oldID{a.sourceProjectId=id};return a}}
        p.canvases = p.canvases.map { var c=$0;c.projectId=id
            for i in c.nodes.indices {
                var n=c.nodes[i]
                n.data.inputAssets=remap(n.data.inputAssets);n.data.outputAssets=remap(n.data.outputAssets)
                if var takes=n.data.takeHistory{for j in takes.indices{takes[j].outputAssets=remap(takes[j].outputAssets)};n.data.takeHistory=takes}
                if var t=n.data.editorTimeline {for j in t.clips.indices where t.clips[j].sourceProjectId==oldID{t.clips[j].sourceProjectId=id};n.data.editorTimeline=t}
                c.nodes[i]=n
            }
            return c
        }
        let dest = dir(id)
        do {
            try fm.createDirectory(at:dest,withIntermediateDirectories:true)
            let assets = source.appendingPathComponent("assets")
            if fm.fileExists(atPath:assets.path) {try fm.copyItem(at:assets,to:dest.appendingPathComponent("assets")) }
            for ref in p.meta.canvases {let target=dest.appendingPathComponent(ref.file);try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true);try fm.copyItem(at:source.appendingPathComponent(ref.file),to:target)}
            try save(p)
        } catch {try? fm.removeItem(at:dest);throw error}
        return p
    }
}

@MainActor final class StudioStore:ObservableObject {
    @Published var projects:[StudioProject] = []
    @Published var selectedID:String?
    @Published var error:String?
    @Published var busy=false
    @Published var exported:URL?
    private var undoHistory:[String:[CanvasDoc]]=[:]
    private var redoHistory:[String:[CanvasDoc]]=[:]
    let templates:[Template]
    let skills:[URL]
    init() {
        templates = (Bundle.main.urls(forResourcesWithExtension:"json",subdirectory:"Templates") ?? []).compactMap{try? Disk.read(Template.self,$0)}.sorted{$0.displayName<$1.displayName}
        skills = (Bundle.main.urls(forResourcesWithExtension:"md",subdirectory:"Skills") ?? []).sorted{$0.lastPathComponent<$1.lastPathComponent}
        reload()
    }
    var project:StudioProject? { projects.first{$0.id==selectedID} }
    func reload() {
        do {
            try Disk.fm.createDirectory(at:Disk.base,withIntermediateDirectories:true)
            let roots = try Disk.fm.contentsOfDirectory(at:Disk.base,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)
            var valid:[StudioProject] = []; var failures=0
            for root in roots where (try? root.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true {
                do { valid.append(try Disk.load(root)) } catch {failures+=1}
            }
            projects=valid.sorted{$0.meta.updatedAt>$1.meta.updatedAt}
            if failures>0 {error="\(failures) projects could not be read. Files were left untouched."}
        } catch { self.error=error.localizedDescription }
    }
    func rename(_ id:String,to name:String){
        guard let i=projects.firstIndex(where:{$0.id==id}),!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        var p=projects[i];p.meta.name=name.trimmingCharacters(in:.whitespacesAndNewlines);p.meta.updatedAt=nowISO()
        do{try Disk.save(p);projects[i]=p}catch{self.error=error.localizedDescription}
    }
    func delete(_ id:String){
        guard projects.contains(where:{$0.id==id}),Disk.safe(id),!id.contains("/") else{return}
        do{try Disk.fm.removeItem(at:Disk.dir(id));projects.removeAll{$0.id==id};if selectedID==id{selectedID=nil}}catch{self.error=error.localizedDescription}
    }
    func create(name:String,ratio:String="9:16",template:Template?=nil) {
        var p=StudioProject.new(name,ratio:template?.aspectRatio ?? ratio)
        if let template {p.meta.kind=template.kind;p.canvases[0].nodes=template.nodes;p.canvases[0].edges=template.edges}
        do {try Disk.save(p);projects.insert(p,at:0);selectedID=p.id} catch {self.error=error.localizedDescription}
    }
    func mutate(_ change:(inout StudioProject)throws->Void) {
        guard let i=projects.firstIndex(where:{$0.id==selectedID}) else {return}
        var p=projects[i]
        do {try change(&p);p.meta.updatedAt=nowISO();try Disk.save(p);projects[i]=p} catch {self.error=error.localizedDescription}
    }
    func canvas(_ change:(inout CanvasDoc)throws->Void) {
        guard let prior=project?.active,let pid=selectedID else{return}
        mutate { p in
            guard let i=p.canvases.firstIndex(where:{$0.id==p.meta.activeCanvasId}) else {return}
            try change(&p.canvases[i]);p.canvases[i].updatedAt=nowISO()
        }
        if let current=project?.active,current != prior{
            let key=pid+"/"+prior.id
            var history=undoHistory[key] ?? [];history.append(prior);undoHistory[key]=Array(history.suffix(30));redoHistory[key]=[]
        }
    }
    var historyKey:String?{guard let p=project else{return nil};return p.id+"/"+p.active.id}
    var canUndo:Bool {historyKey.flatMap{undoHistory[$0]?.last} != nil}
    var canRedo:Bool {historyKey.flatMap{redoHistory[$0]?.last} != nil}
    func undo(){restoreHistory(false)}
    func redo(){restoreHistory(true)}
    func restoreHistory(_ redo:Bool){
        guard let key=historyKey,let current=project?.active else{return}
        let snapshot=redo ? redoHistory[key]?.last:undoHistory[key]?.last
        guard let snapshot else{return}
        mutate{p in if let i=p.canvases.firstIndex(where:{$0.id==snapshot.id}){p.canvases[i]=snapshot}}
        guard project?.active==snapshot else{return}
        if redo{redoHistory[key]?.removeLast();undoHistory[key,default:[]].append(current)}
        else{undoHistory[key]?.removeLast();redoHistory[key,default:[]].append(current)}
    }
    func duplicateNode(_ id:String){canvas{c in
        guard var node=c.nodes.first(where:{$0.id==id})else{return}
        node.id=UID();node.position.x+=35;node.position.y+=35;node.data.label += " copy";c.nodes.append(node)
    }}
    func duplicateCanvas(){mutate{p in
        var c=p.active;c.id=UID();c.name += " copy";c.updatedAt=nowISO()
        p.canvases.append(c);p.meta.canvases.append(CanvasRef(id:c.id,name:c.name,file:"canvases/\(c.id).canvas.json",order:p.canvases.count-1));p.meta.activeCanvasId=c.id
    }}
    func renameCanvas(_ name:String){let value=name.trimmingCharacters(in:.whitespacesAndNewlines);guard !value.isEmpty else{return};mutate{p in
        if let i=p.canvases.firstIndex(where:{$0.id==p.meta.activeCanvasId}){p.canvases[i].name=value;p.canvases[i].updatedAt=nowISO()}
        if let i=p.meta.canvases.firstIndex(where:{$0.id==p.meta.activeCanvasId}){p.meta.canvases[i].name=value}
    }}
    func addCanvas() {mutate {p in
        let c=CanvasDoc(projectId:p.id,name:"Canvas \(p.canvases.count+1)");p.canvases.append(c)
        p.meta.canvases.append(CanvasRef(id:c.id,name:c.name,file:"canvases/\(c.id).canvas.json",order:p.canvases.count-1));p.meta.activeCanvasId=c.id
    }}
    func node(_ id:String,_ change:(inout Node)->Void) {canvas {c in
        if let i=c.nodes.firstIndex(where:{$0.id==id}) {change(&c.nodes[i])}
    }}
    func addNode(_ kind:NodeKind) { canvas {c in
        let i=c.nodes.count;c.nodes.append(.make(kind,x:Double(i%3)*230+30,y:Double(i/3)*160+30))
    }}
    func connect(_ a:String,_ b:String,targetHandle:String?=nil) { canvas {c in
        guard let source=c.nodes.first(where:{$0.id==a}),let target=c.nodes.first(where:{$0.id==b})else{throw StudioError.message("Missing connection node")}
        let candidates=PortRules.targets(source:source,target:target,edges:c.edges)
        guard let port=targetHandle.flatMap({id in candidates.first{$0.id==id}}) ?? (targetHandle==nil ? candidates.first:nil)else{throw StudioError.message("Incompatible or occupied input port")}
        c.edges.append(Edge(source:a,target:b,sourceHandle:PortRules.output(source.type).id,targetHandle:port.id)); try c.validate()
    }}
    func removeNode(_ id:String) {canvas {$0.nodes.removeAll{$0.id==id};$0.edges.removeAll{$0.source==id || $0.target==id}}}
    func timeline(_ change:(inout Timeline)->Void) {let ratio=project?.meta.aspectRatio ?? "9:16";canvas {c in
        if let i=c.nodes.firstIndex(where:{$0.type == .editor}) {
            var t=c.nodes[i].data.editorTimeline ?? Timeline(aspectRatio:ratio);change(&t);c.nodes[i].data.editorTimeline=t
        } else {
            var n=Node.make(.editor,x:60,y:480);var t=Timeline(aspectRatio:ratio);change(&t);n.data.editorTimeline=t;c.nodes.append(n)
        }
    }}
    var currentTimeline:Timeline { project?.active.nodes.first{$0.type == .editor}?.data.editorTimeline ?? Timeline(aspectRatio:project?.meta.aspectRatio ?? "9:16") }
    func importMedia(_ urls:[URL]) async {
        guard let pid=selectedID else{return}
        for url in urls {
            let scoped=url.startAccessingSecurityScopedResource()
            defer { if scoped {url.stopAccessingSecurityScopedResource()} }
            do {
                let type=Disk.kind(url)
                guard ["video","image","audio","script"].contains(type) else {throw StudioError.message("Unsupported media type")}
                let rel="assets/\(type)/\(UID()).\(url.pathExtension.lowercased())"
                let dest=try Disk.asset(rel,projectId:pid)
                try Disk.fm.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true)
                try Disk.fm.copyItem(at:url,to:dest)
                var a=MediaAsset(relativePath:rel,kind:type,name:url.lastPathComponent)
                a.sizeBytes=try dest.resourceValues(forKeys:[.fileSizeKey]).fileSize
                if type=="video" || type=="audio" {
                    let duration=try await AVURLAsset(url:dest).load(.duration).seconds
                    guard duration.isFinite,duration>0 else{throw StudioError.message("Invalid media duration")}
                    a.durationSec=duration
                }
                guard selectedID == pid else {throw StudioError.message("Project changed during import")}
                mutate {$0.assets.append(a)}
            } catch {self.error=error.localizedDescription}
        }
    }
    func addClip(_ asset:MediaAsset, track:Track) {
        guard track == .video ? ["image","video"].contains(asset.kind) : asset.kind=="audio" else {error="Asset does not match track";return}
        timeline {t in
            let start=t.clips.filter{$0.track==track}.map{$0.startSec+$0.durationSec}.max() ?? 0
            t.clips.append(Clip(label:asset.name,track:track,assetPath:asset.relativePath,kind:asset.kind,startSec:start,durationSec:asset.durationSec ?? 5,sourceDurationSec:asset.durationSec))
        }
    }
    func importArchive(_ url:URL) {
        do{let p=try Disk.unpack(url);projects.insert(p,at:0);selectedID=p.id}catch{self.error=error.localizedDescription}
    }
    func shareArchive(){ exported=nil;guard let p=project else{return};do{exported=try Disk.makeArchive(p)}catch{self.error=error.localizedDescription} }
}
