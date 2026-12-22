import Foundation

enum StudioError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return "Unknown error" }
}
func UID() -> String { UUID().uuidString.lowercased() }
func nowISO() -> String { ISO8601DateFormatter().string(from: Date()) }
enum NodeKind: String, Codable, CaseIterable {
    case text, script, image, video, director, editor, audio, stage3d
    var title: String { self == .stage3d ? "3D Stage" : rawValue.capitalized }
    var icon: String { switch self {
    case .text: return "text.alignleft"; case .script: return "doc.text"; case .image: return "photo"
    case .video: return "film"; case .director: return "sparkles"; case .editor: return "timeline.selection"
    case .audio: return "waveform"; case .stage3d: return "cube"
    }}
}
struct Point: Codable, Equatable { var x: Double; var y: Double }
struct NodeData: Codable, Equatable {
    var label: String
    var nodeType: NodeKind
    var status = "idle"
    var prompt: String? = nil
    var negativePrompt:String? = nil
    var mode:String? = nil
    var seed:Int? = nil
    var batchCount:Int? = nil
    var generateAudio:Bool? = nil
    var speakerVoice:String? = nil
    var audioTrackKind:String? = nil
    var outputText: String? = nil
    var model: String? = nil
    var providerId: String? = nil
    var aspectRatio: String? = nil
    var durationSec: Double? = nil
    var resolution: String? = nil
    var dialogueText: String? = nil
    var voiceId: String? = nil
    var outputAssets: [MediaAsset]? = nil
    var inputAssets: [MediaAsset]? = nil
    var scriptShots: [Shot]? = nil
    var editorTimeline: Timeline? = nil
    var mobileStage: MobileStage? = nil
    var takeHistory:[NodeTake]? = nil
    var activeTakeIndex:Int? = nil
}
struct NodeTake:Codable,Identifiable,Equatable {
    var id:String
    var createdAt:String
    var prompt:String
    var modelId:String?;var providerId:String?;var durationSec:Double?
    var costUsd:Double?;var textContent:String?;var outputAssets:[MediaAsset]?
}
struct Node: Codable, Identifiable, Equatable {
    var id = UID(); var type: NodeKind; var position: Point; var data: NodeData
    static func make(_ type: NodeKind, x: Double, y: Double) -> Node {
        Node(type: type, position: Point(x:x,y:y), data: NodeData(label:type.title,nodeType:type))
    }
}
struct Edge: Codable, Identifiable, Equatable {
    var id = UID(); var source: String; var target: String
    var sourceHandle: String? = nil; var targetHandle: String? = nil
}
struct Shot: Codable, Identifiable, Equatable {
    var id = UID(); var index: Int; var title: String; var scene: String = ""
    var camera: String? = nil; var lighting: String? = nil
    var characters: [String]? = nil; var visualPrompt: String = ""
    var motionPrompt: String? = nil; var dialogue: String? = nil
    var durationSec: Double = 5; var imageNodeId: String? = nil
}
struct Entity: Codable, Identifiable, Equatable {
    var id = UID(); var name: String; var kind: String; var description = ""; var visualPrompt = ""
    var voiceId: String? = nil; var refAssetPath: String? = nil
}
struct Consistency: Codable, Equatable {
    var locked = false; var characterIds: [String] = []; var stylePrompt: String? = nil
}
struct MediaAsset: Codable, Identifiable, Equatable {
    var id = UID(); var relativePath: String; var kind: String; var name: String
    var createdAt = nowISO(); var durationSec: Double? = nil; var sizeBytes: Int? = nil
    var category:String? = nil;var role:String? = nil;var mimeType:String? = nil;var width:Int? = nil;var height:Int? = nil;var sourceProjectId:String? = nil
}
enum Track: String, Codable, CaseIterable {
    case video, voice = "audio-vo", music = "audio-bgm", effects = "audio-sfx"
    var title: String { switch self { case .video:return "Video"; case .voice:return "Voice"; case .music:return "Music"; case .effects:return "SFX" } }
}
struct Clip: Codable, Identifiable, Equatable {
    var id = UID(); var label: String; var track: Track; var assetPath: String; var kind: String
    var startSec: Double; var durationSec: Double
    var sourceDurationSec: Double? = nil; var trimStartSec: Double? = 0
    var volume: Double? = 1; var muted: Bool? = false
    var trimEndSec:Double? = nil;var speed:Double? = nil
    var brightness:Double? = nil;var contrast:Double? = nil;var saturation:Double? = nil
    var filterPreset:String? = nil;var transitionIn:String? = nil;var transitionDurationSec:Double? = nil
    var sourceNodeId:String? = nil;var sourceProjectId:String? = nil;var thumbnailUrl:String? = nil
}
struct Timeline: Codable, Equatable {
    var aspectRatio = "9:16"; var fps = 24; var resolution = "1080p"
    var clips: [Clip] = []; var subtitles: [Subtitle] = []
    var burnSubtitles: Bool? = true; var keepClipAudio: Bool? = true;var defaultSubtitleStyle:String? = nil;var lastRenderedAssetPath:String? = nil
    var end: Double { clips.map { $0.startSec + $0.durationSec }.max() ?? 0 }
}
struct Subtitle: Codable, Identifiable, Equatable {
    var id = UID(); var text: String; var startSec: Double; var endSec: Double;var style:String? = nil
}
struct CanvasDoc: Codable, Identifiable, Equatable {
    var schemaVersion: Int? = 1; var id = UID(); var projectId: String; var name = "Canvas 1"
    var nodes: [Node] = []; var edges: [Edge] = []; var consistencyLock: Consistency? = nil
    var createdAt = nowISO(); var updatedAt = nowISO()
    func validate() throws {
        guard schemaVersion == nil || schemaVersion == 1 else { throw StudioError.message("Unsupported canvas version") }
        let ids = Set(nodes.map(\.id))
        guard ids.count == nodes.count, Set(edges.map(\.id)).count == edges.count,
              nodes.count <= 500, edges.count <= 2500,
              nodes.allSatisfy({ $0.position.x.isFinite && $0.position.y.isFinite && abs($0.position.x)<25000 && abs($0.position.y)<25000 }),
              edges.allSatisfy({ ids.contains($0.source) && ids.contains($0.target) && $0.source != $0.target }) else {
            throw StudioError.message("Invalid canvas graph")
        }
        for n in nodes {
            if let t=n.data.editorTimeline {
                guard t.clips.count<=1000,t.clips.allSatisfy({$0.startSec.isFinite && $0.startSec>=0 && $0.startSec<=3600 && $0.durationSec.isFinite && $0.durationSec>0 && $0.durationSec<=3600}) else{throw StudioError.message("Invalid timeline dimensions")}
            }
        }
        var degrees = Dictionary(uniqueKeysWithValues: ids.map { ($0,0) })
        for edge in edges { degrees[edge.target,default:0] += 1 }
        var queue = degrees.filter { $0.value == 0 }.map(\.key)
        var visited = 0
        while let id = queue.popLast() {
            visited += 1
            for e in edges where e.source == id {
                degrees[e.target,default:0] -= 1
                if degrees[e.target] == 0 { queue.append(e.target) }
            }
        }
        guard visited == nodes.count else { throw StudioError.message("Workflow cannot contain cycles") }
    }
}
struct CanvasRef: Codable, Identifiable, Equatable {
    var id: String; var name: String; var file: String; var order: Int; var updatedAt = nowISO()
}
struct ProjectMeta: Codable, Identifiable, Equatable {
    var schemaVersion: Int? = 1; var id = UID(); var name: String; var description: String? = nil
    var kind = "custom"; var rootDir: String? = nil; var aspectRatio = "9:16"
    var activeCanvasId: String; var canvases: [CanvasRef]
    var totalCostUsd: Double = 0; var entities: [Entity]? = []
    var createdAt = nowISO(); var updatedAt = nowISO()
}
struct StudioProject: Identifiable, Equatable {
    var meta: ProjectMeta; var canvases: [CanvasDoc]; var assets: [MediaAsset]
    var id: String { meta.id }
    static func new(_ name: String, ratio: String = "9:16") -> StudioProject {
        let id = UID(), c = CanvasDoc(projectId:id)
        let ref = CanvasRef(id:c.id,name:c.name,file:"canvases/\(c.id).canvas.json",order:0)
        return StudioProject(meta:ProjectMeta(id:id,name:name,aspectRatio:ratio,activeCanvasId:c.id,canvases:[ref]),canvases:[c],assets:[])
    }
    var active: CanvasDoc { canvases.first { $0.id == meta.activeCanvasId } ?? canvases[0] }
}
struct Template: Codable, Identifiable {
    var id: String; var name: String; var description: String; var aspectRatio: String
    var kind: String; var nodes: [Node]; var edges: [Edge]
    var i18n: [String: Translation]?
    struct Translation: Codable { var name: String; var description: String }
    var displayName: String { i18n?["en-US"]?.name ?? name }
    var displayDescription: String { i18n?["en-US"]?.description ?? description }
}

struct MobileStage:Codable,Equatable {
    var actorX:Double = -1;var actorZ:Double = 0;var objectX:Double = 1;var objectZ:Double = 0
    var cameraDistance:Double = 7;var cameraHeight:Double = 3;var cameraAngle:Double = 0
    // Older project archives omit this optional field and retain the legacy two-object layout.
    var scene:StageSceneSpec? = nil
}
