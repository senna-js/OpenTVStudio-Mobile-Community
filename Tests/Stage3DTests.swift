import XCTest
import SceneKit
@testable import OpenTVStudio

final class Stage3DTests:XCTestCase {
    func testLegacyStageMigrationAndRoundTrip()throws{
        let old=Data("{\"actorX\":-2,\"actorZ\":3,\"objectX\":2,\"objectZ\":1,\"cameraDistance\":7,\"cameraHeight\":3,\"cameraAngle\":20}".utf8)
        let legacy=try JSONDecoder().decode(MobileStage.self,from:old)
        XCTAssertNil(legacy.scene)
        var stage=StageSceneSpec(legacy:legacy)
        XCTAssertEqual(stage.objects.count,2)
        XCTAssertEqual(stage.objects.first?.x,-2)
        let id=try XCTUnwrap(stage.add(.sphere))
        let copy=try XCTUnwrap(stage.duplicate(id))
        XCTAssertNotEqual(id,copy)
        stage.camera=stage.camera.framed(.left)
        XCTAssertEqual(stage.camera.azimuth,-90)
        XCTAssertEqual(stage.camera.angle,.left)
        let stored=stage.stored(in:legacy)
        let decoded=try JSONDecoder().decode(MobileStage.self,from:JSONEncoder().encode(stored))
        XCTAssertEqual(decoded.scene,stage)
    }
    func testBuildPrimitiveScene()throws{
        var stage=StageSceneSpec(legacy:MobileStage())
        stage.camera=stage.camera.framed(.top)
        _=stage.add(.cylinder)
        let built=StageRenderer.build(stage,models:[:],showGrid:false)
        XCTAssertNotNil(built.camera.camera)
        XCTAssertTrue(built.camera.position.y>4)
        XCTAssertTrue(built.scene.rootNode.childNodes.contains{$0.name==stage.objects.first?.name})
    }
    func testStaticMeshAndEmbeddedColorImports()throws{
        let glb=try fixture()
        let model=try StaticGLB.read(glb)
        var geometries:[SCNGeometry]=[]
        model.enumerateChildNodes{node,_ in if let geometry=node.geometry{geometries.append(geometry)}}
        XCTAssertEqual(geometries.count,1)
        XCTAssertEqual(geometries.first?.elements.first?.primitiveCount,1)
        XCTAssertEqual(geometries.first?.sources(for:.vertex).first?.vectorCount,3)
        let bounds=model.boundingBox
        XCTAssertEqual(max(bounds.max.x-bounds.min.x,bounds.max.y-bounds.min.y),1.8,accuracy:0.1)
    }
    func testMalformedMeshRejected()throws{
        XCTAssertThrowsError(try StaticGLB.read(Data([1,2,3])))
        XCTAssertThrowsError(try StaticGLB.read(fixture(indexOverride:9)))
        XCTAssertThrowsError(try StaticGLB.read(fixture(externalBuffer:true)))
        XCTAssertThrowsError(try StaticGLB.read(fixture(animated:true)))
        XCTAssertThrowsError(try StaticGLB.read(fixture(invalidView:true)))
    }
    private func fixture(indexOverride:UInt16?=nil,externalBuffer:Bool=false,animated:Bool=false,invalidView:Bool=false)throws->Data{
        func little(_ n:UInt32)->Data{
            var bytes=n.littleEndian
            return withUnsafeBytes(of:&bytes){Data($0)}
        }
        var bin=Data()
        for value:Float in [0,0,0,1,0,0,0,1,0]{bin.append(little(value.bitPattern))}
        for i:UInt16 in [0,1,indexOverride ?? 2]{
            var n=i.littleEndian
            bin.append(withUnsafeBytes(of:&n){Data($0)})
        }
        bin.append(contentsOf:[0,0])
        var buffer:[String:Any]=["byteLength":42]
        if externalBuffer{buffer["uri"]="https://example.invalid/buffer.bin"}
        var doc:[String:Any]=[
            "asset":["version":"2.0"],"buffers":[buffer],
            "bufferViews":[["buffer":0,"byteOffset":0,"byteLength":invalidView ? 12:36],
                           ["buffer":0,"byteOffset":36,"byteLength":6]],
            "accessors":[["bufferView":0,"componentType":5126,"count":3,"type":"VEC3"],
                         ["bufferView":1,"componentType":5123,"count":3,"type":"SCALAR"]],
            "materials":[["pbrMetallicRoughness":["baseColorFactor":[0.9,0.4,0.15,1.0],"metallicFactor":0.2]]],
            "meshes":[["primitives":[["attributes":["POSITION":0],"indices":1,"material":0]]]],
            "nodes":[["mesh":0]],"scenes":[["nodes":[0]]],"scene":0
        ]
        if animated{doc["animations"]=[["channels":[]]]}
        var json=try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys])
        while json.count % 4 != 0{json.append(32)}
        let length=UInt32(12+8+json.count+8+bin.count)
        var file=Data()
        for n:UInt32 in [0x46546c67,2,length,UInt32(json.count),0x4e4f534a]{file.append(little(n))}
        file.append(json);file.append(little(UInt32(bin.count)));file.append(little(0x004e4942));file.append(bin)
        return file
    }
}
