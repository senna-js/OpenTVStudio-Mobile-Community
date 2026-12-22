import Foundation

enum StagePrimitive: String, Codable, CaseIterable, Identifiable {
    case actor, box, sphere, cylinder, cone, torus, wall, model
    var id: String { rawValue }
    var title: String {
        switch self {
        case .actor: return "Subject"
        case .model: return "Imported GLB"
        default: return rawValue.capitalized
        }
    }
    var baseHeight: Double {
        switch self {
        case .actor: return 1.65
        case .sphere: return 1
        case .wall: return 2
        case .torus: return 0.22
        case .model: return 1.8
        default: return 1
        }
    }
}

enum StageMaterial: String, Codable, CaseIterable, Identifiable {
    case primary, secondary, trim, accent, emissive, glass
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum StageLighting: String, Codable, CaseIterable, Identifiable {
    case studio, cyber, golden
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum StageAngle: String, Codable, CaseIterable, Identifiable {
    case custom, front, back, left, right, top, iso
    var id: String { rawValue }
    var title: String { self == .iso ? "3/4" : rawValue.capitalized }
}

enum StageFrame: String, Codable, CaseIterable, Identifiable {
    case portrait, landscape, square
    var id: String { rawValue }
    var title: String {
        switch self { case .portrait: return "9:16"; case .landscape: return "16:9"; case .square: return "1:1" }
    }
    var dimensions: (width: Int,height: Int) {
        switch self {
        case .portrait: return (1080,1920)
        case .landscape: return (1920,1080)
        case .square: return (1080,1080)
        }
    }
}

struct StageObjectSpec: Identifiable, Codable, Equatable {
    var id: String = UID()
    var name: String
    var primitive: StagePrimitive
    var material: StageMaterial = .primary
    var modelPath: String? = nil
    // Y-up local blocking coordinates, measured in metres. Object origin is its base.
    var x: Double = 0
    var y: Double = 0
    var z: Double = 0
    var rx: Double = 0
    var ry: Double = 0
    var rz: Double = 0
    var sx: Double = 1
    var sy: Double = 1
    var sz: Double = 1
    var visible: Bool = true

    static func create(_ primitive: StagePrimitive, name: String? = nil) -> StageObjectSpec {
        StageObjectSpec(name:name ?? primitive.title,primitive:primitive,material:primitive == .actor ? .accent : .primary)
    }
}

struct StageCameraSpec: Codable, Equatable {
    var angle: StageAngle = .custom
    var azimuth: Double = 0
    var elevation: Double = 18
    var distance: Double = 7
    var targetX: Double = 0
    var targetY: Double = 0.8
    var targetZ: Double = 0
    var roll: Double = 0
    var fov: Double = 48
    var orthographic: Bool = false

    func framed(_ view: StageAngle) -> StageCameraSpec {
        var copy = self
        copy.angle = view
        switch view {
        case .custom: return copy
        case .front: copy.azimuth=0;copy.elevation=0
        case .back: copy.azimuth=180;copy.elevation=0
        case .left: copy.azimuth = -90;copy.elevation=0
        case .right: copy.azimuth=90;copy.elevation=0
        case .top: copy.azimuth=0;copy.elevation=89.5
        case .iso: copy.azimuth=45;copy.elevation=35
        }
        copy.roll=0
        return copy
    }
}

struct StageSceneSpec: Codable, Equatable {
    var objects: [StageObjectSpec] = []
    var camera = StageCameraSpec()
    var lighting: StageLighting = .studio
    var frame: StageFrame = .portrait
    var floor: Bool = true
    var grid: Bool = true

    init(legacy: MobileStage) {
        if let scene = legacy.scene { self = scene; return }
        var actor = StageObjectSpec.create(.actor)
        actor.x=legacy.actorX;actor.z=legacy.actorZ
        var prop = StageObjectSpec.create(.box,name:"Prop")
        prop.x=legacy.objectX;prop.z=legacy.objectZ;prop.material = .secondary
        objects=[actor,prop]
        let dx=max(0.1,legacy.cameraDistance), dy=legacy.cameraHeight-0.8
        camera.azimuth=legacy.cameraAngle
        camera.distance=(dx*dx+dy*dy).squareRoot()
        camera.elevation=atan2(dy,dx)*180/Double.pi
    }

    mutating func add(_ primitive: StagePrimitive) -> String? {
        guard objects.count < 64, primitive != .model else { return nil }
        var object=StageObjectSpec.create(primitive)
        object.name="\(primitive.title) \(objects.filter{$0.primitive==primitive}.count+1)"
        object.x=Double(objects.count % 4)-1.5
        object.z=Double(objects.count / 4 % 4)-1.5
        objects.append(object)
        return object.id
    }

    mutating func duplicate(_ id:String) -> String? {
        guard objects.count < 64, var object=objects.first(where:{$0.id==id}),
              object.primitive != .model || objects.filter({$0.primitive == .model}).count<8 else{return nil}
        object.id=UID();object.name += " copy";object.x=min(20,object.x+0.5)
        objects.append(object);return object.id
    }

    func stored(in legacy: MobileStage) -> MobileStage {
        var result=legacy
        result.scene=self
        // Keep the legacy plane transform fields usable by earlier readers.
        if let actor=objects.first(where:{$0.primitive == .actor}){result.actorX=actor.x;result.actorZ=actor.z}
        if let prop=objects.first(where:{$0.primitive == .box}){result.objectX=prop.x;result.objectZ=prop.z}
        let rad=camera.elevation*Double.pi/180
        result.cameraDistance=camera.distance*cos(rad);result.cameraHeight=camera.targetY+camera.distance*sin(rad)
        result.cameraAngle=camera.azimuth
        return result
    }
}
