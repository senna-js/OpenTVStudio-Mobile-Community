import Foundation
import SceneKit
import UIKit

/// Local native blocking renderer. No AI/model-provider call is made.
enum StageRenderer {
    struct Built {
        var scene:SCNScene
        var camera:SCNNode
    }

    static func build(_ spec:StageSceneSpec,models:[String:SCNNode],selected:String?=nil,showGrid:Bool=true)->Built{
        let scene=SCNScene()
        let backdrop:UIColor
        switch spec.lighting{
        case .studio: backdrop=UIColor(red:0.10,green:0.13,blue:0.18,alpha:1)
        case .cyber: backdrop=UIColor(red:0.045,green:0.035,blue:0.12,alpha:1)
        case .golden: backdrop=UIColor(red:0.17,green:0.10,blue:0.065,alpha:1)
        }
        scene.background.contents=backdrop
        if spec.floor {
            let floor=SCNFloor();floor.reflectivity=0;floor.firstMaterial?.diffuse.contents=UIColor(white:0.20,alpha:1)
            scene.rootNode.addChildNode(SCNNode(geometry:floor))
        }
        if spec.grid && showGrid {
            var vertices=[SCNVector3]()
            for i in -10...10 {
                let value=Float(i)
                vertices.append(contentsOf:[SCNVector3(-10,0.006,value),SCNVector3(10,0.006,value),SCNVector3(value,0.006,-10),SCNVector3(value,0.006,10)])
            }
            let indices=(0..<vertices.count).map{UInt32($0)}
            let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[SCNGeometryElement(data:indices.withUnsafeBufferPointer{Data(buffer:$0)},primitiveType:.line,primitiveCount:indices.count/2,bytesPerIndex:4)])
            let material=SCNMaterial();material.lightingModel = .constant;material.diffuse.contents=UIColor(white:0.36,alpha:0.7)
            geometry.materials=[material]
            scene.rootNode.addChildNode(SCNNode(geometry:geometry))
        }
        for object in spec.objects.prefix(64) where object.visible {
            let instance:SCNNode
            if object.primitive == .model {
                guard let path=object.modelPath,let model=models[path] else{continue}
                instance=SCNNode();instance.addChildNode(model.clone())
            } else {
                instance=primitive(object.primitive,material:object.material)
            }
            instance.name=object.name;instance.position=SCNVector3(f(object.x,-20...20),f(object.y,-10...15),f(object.z,-20...20))
            instance.eulerAngles=SCNVector3(rad(object.rx),rad(object.ry),rad(object.rz))
            instance.scale=SCNVector3(f(object.sx,0.05...10),f(object.sy,0.05...10),f(object.sz,0.05...10))
            scene.rootNode.addChildNode(instance)
            if object.id==selected {
                let ring=SCNTorus(ringRadius:0.64*CGFloat(max(f(object.sx,0.05...10),f(object.sz,0.05...10))),pipeRadius:0.016)
                let marker=SCNMaterial();marker.diffuse.contents=UIColor.systemMint;marker.lightingModel = .constant
                ring.materials=[marker]
                let node=SCNNode(geometry:ring)
                node.position=SCNVector3(instance.position.x,max(0.02,instance.position.y),instance.position.z)
                scene.rootNode.addChildNode(node)
            }
        }
        let camera=SCNNode();let lens=SCNCamera();camera.camera=lens
        lens.fieldOfView=CGFloat(f(spec.camera.fov,15...100));lens.zNear=0.03;lens.zFar=150
        lens.usesOrthographicProjection=spec.camera.orthographic
        let distance=f(spec.camera.distance,1...40),elevation=rad(finite(spec.camera.elevation,-80...89.5)),azimuth=rad(spec.camera.azimuth)
        let target=SCNVector3(f(spec.camera.targetX,-20...20),f(spec.camera.targetY,-10...15),f(spec.camera.targetZ,-20...20))
        lens.orthographicScale=Double(distance)*0.55
        camera.position=SCNVector3(target.x+distance*cos(elevation)*sin(azimuth),target.y+distance*sin(elevation),target.z+distance*cos(elevation)*cos(azimuth))
        camera.look(at:target)
        let tilt=rad(spec.camera.roll)/2
        camera.localRotate(by:SCNQuaternion(0,0,sin(tilt),cos(tilt)))
        scene.rootNode.addChildNode(camera)
        func light(_ type:SCNLight.LightType,_ color:UIColor,_ intensity:CGFloat,_ position:SCNVector3,shadow:Bool=false) {
            let n=SCNNode();let l=SCNLight();l.type=type;l.color=color;l.intensity=intensity;l.castsShadow=shadow
            n.light=l;n.position=position
            if type == .directional || type == .spot {n.look(at:SCNVector3(0,1,0))}
            scene.rootNode.addChildNode(n)
        }
        let key:UIColor,fill:UIColor
        switch spec.lighting{
        case .studio: key=UIColor(white:0.95,alpha:1);fill=UIColor(white:0.85,alpha:1)
        case .cyber: key=UIColor(red:0.4,green:0.92,blue:1,alpha:1);fill=UIColor(red:1,green:0.22,blue:0.65,alpha:1)
        case .golden: key=UIColor(red:1,green:0.75,blue:0.42,alpha:1);fill=UIColor(red:0.62,green:0.77,blue:1,alpha:1)
        }
        light(.ambient,UIColor(white:0.83,alpha:1),380,SCNVector3Zero)
        light(.directional,key,1200,SCNVector3(-4,7,5),shadow:true)
        light(.directional,fill,680,SCNVector3(6,4,-6))
        return Built(scene:scene,camera:camera)
    }
    static func finite(_ n:Double,_ bounds:ClosedRange<Double>)->Double{n.isFinite ? min(bounds.upperBound,max(bounds.lowerBound,n)):bounds.lowerBound}
    static func f(_ n:Double,_ bounds:ClosedRange<Double>)->Float{Float(finite(n,bounds))}
    static func rad(_ degree:Double)->Float{f(degree,-360...360)*Float.pi/180}

    private static func primitive(_ type:StagePrimitive,material slot:StageMaterial)->SCNNode{
        let group=SCNNode(),material=makeMaterial(slot)
        func add(_ geometry:SCNGeometry,_ x:Float,_ y:Float,_ z:Float,_ override:SCNMaterial?=nil){
            geometry.materials=[override ?? material]
            let n=SCNNode(geometry:geometry);n.position=SCNVector3(x,y,z);group.addChildNode(n)
        }
        switch type{
        case .actor:
            add(SCNCapsule(capRadius:0.20,height:0.68),0,0.98,0)
            add(SCNSphere(radius:0.16),0,1.49,0)
            add(SCNCapsule(capRadius:0.065,height:0.69),-0.27,0.94,0)
            add(SCNCapsule(capRadius:0.065,height:0.69),0.27,0.94,0)
            add(SCNCapsule(capRadius:0.10,height:0.72),-0.12,0.36,0)
            add(SCNCapsule(capRadius:0.10,height:0.72),0.12,0.36,0)
        case .box:add(SCNBox(width:1,height:1,length:1,chamferRadius:0.025),0,0.5,0)
        case .sphere:add(SCNSphere(radius:0.5),0,0.5,0)
        case .cylinder:add(SCNCylinder(radius:0.5,height:1),0,0.5,0)
        case .cone:add(SCNCone(topRadius:0,bottomRadius:0.55,height:1),0,0.5,0)
        case .torus:add(SCNTorus(ringRadius:0.40,pipeRadius:0.11),0,0.11,0)
        case .wall:add(SCNBox(width:3,height:2,length:0.14,chamferRadius:0),0,1,0)
        case .model:break
        }
        return group
    }
    private static func makeMaterial(_ slot:StageMaterial)->SCNMaterial{
        let m=SCNMaterial();m.lightingModel = .physicallyBased
        func rgb(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->UIColor{UIColor(red:r,green:g,blue:b,alpha:1)}
        switch slot{
        case .primary:m.diffuse.contents=rgb(0.38,0.45,0.56);m.roughness.contents=0.52;m.metalness.contents=0.25
        case .secondary:m.diffuse.contents=rgb(0.72,0.69,0.64);m.roughness.contents=0.78
        case .trim:m.diffuse.contents=rgb(0.24,0.26,0.30);m.metalness.contents=0.8;m.roughness.contents=0.35
        case .accent:m.diffuse.contents=rgb(0.94,0.62,0.12);m.roughness.contents=0.35
        case .emissive:m.diffuse.contents=rgb(0.15,0.92,1);m.emission.contents=rgb(0.15,0.6,0.8);m.roughness.contents=0.1
        case .glass:m.diffuse.contents=rgb(0.72,0.88,0.98);m.transparency=0.35;m.roughness.contents=0.08;m.isDoubleSided=true
        }
        return m
    }
}
