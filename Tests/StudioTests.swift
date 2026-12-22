import XCTest
import UIKit
import AVFoundation
@testable import OpenTVStudio

@MainActor final class StudioTests:XCTestCase {
    func testGraphRejectsCycleAndDanglingEdges()throws{
        var p=StudioProject.new("Graph")
        let a=Node.make(.text,x:0,y:0),b=Node.make(.video,x:200,y:0)
        p.canvases[0].nodes=[a,b]
        p.canvases[0].edges=[Edge(source:a.id,target:b.id)]
        XCTAssertNoThrow(try p.canvases[0].validate())
        p.canvases[0].edges.append(Edge(source:b.id,target:a.id))
        XCTAssertThrowsError(try p.canvases[0].validate())
        p.canvases[0].edges=[Edge(source:a.id,target:"nonexistent")]
        XCTAssertThrowsError(try p.canvases[0].validate())
    }
    func testUnsafePaths(){
        for path in ["../asset","/etc/passwd","assets/../../secret","assets\\bad","assets//a","assets/.hidden","C:foo"]{XCTAssertFalse(Disk.safe(path),path)}
        XCTAssertTrue(Disk.safe("assets/video/a.mp4"))
    }
    func testTemplatesDecodeAndValidate()throws{
        let store=StudioStore()
        XCTAssertEqual(store.templates.count,4)
        XCTAssertGreaterThanOrEqual(store.skills.count,16)
        for t in store.templates {var p=StudioProject.new(t.name);p.canvases[0].nodes=t.nodes;p.canvases[0].edges=t.edges;try p.canvases[0].validate()}
    }
    func testProjectRoundTrip()throws{
        var p=StudioProject.new("Roundtrip")
        p.canvases[0].nodes=[.make(.director,x:20,y:20)]
        let asset=MediaAsset(relativePath:"assets/script/example.txt",kind:"script",name:"Example")
        p.assets=[asset]
        defer{try? Disk.fm.removeItem(at:Disk.dir(p.id))}
        try Disk.save(p)
        let u=try Disk.asset(asset.relativePath,projectId:p.id)
        try Disk.fm.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("test".utf8).write(to:u)
        let archive=try Disk.makeArchive(p)
        defer{try? Disk.fm.removeItem(at:archive.deletingLastPathComponent())}
        let copy=try Disk.unpack(archive)
        defer{try? Disk.fm.removeItem(at:Disk.dir(copy.id))}
        XCTAssertNotEqual(copy.id,p.id)
        XCTAssertEqual(copy.canvases[0].nodes,p.canvases[0].nodes)
        XCTAssertEqual(try Data(contentsOf:Disk.asset(asset.relativePath,projectId:copy.id)),Data("test".utf8))
    }
    func testRenderValidation()throws{
        var t=Timeline()
        XCTAssertThrowsError(try LocalRender.validate(t))
        t.clips=[Clip(label:"Photo",track:.video,assetPath:"assets/image/a.png",kind:"image",startSec:0,durationSec:1)]
        XCTAssertNoThrow(try LocalRender.validate(t))
        t.clips.append(Clip(label:"Audio",track:.voice,assetPath:"assets/audio/a.wav",kind:"audio",startSec:0,durationSec:2))
        XCTAssertThrowsError(try LocalRender.validate(t))
    }
    func testEngineAddress()throws{
        XCTAssertThrowsError(try EngineClient(config:EngineConfig(url:"http://example.org",token:"",proxyToken:"")).address("/api/projects"))
        let c=EngineClient(config:EngineConfig(url:"https://example.org/studio/",token:"",proxyToken:""))
        XCTAssertEqual(try c.address("/api/projects").absoluteString,"https://example.org/studio/api/projects")
    }
    func testOneSecondStillRender()async throws{
        let p=StudioProject.new("Still test")
        try Disk.save(p);defer{try? Disk.fm.removeItem(at:Disk.dir(p.id))}
        let relative="assets/image/still.png";let url=try Disk.asset(relative,projectId:p.id)
        try Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        let bitmap=UIGraphicsImageRenderer(size:CGSize(width:64,height:64)).image{c in UIColor.systemMint.setFill();c.fill(CGRect(x:0,y:0,width:64,height:64))}
        try XCTUnwrap(bitmap.pngData()).write(to:url)
        var timeline=Timeline(aspectRatio:"9:16",fps:24,resolution:"720p")
        timeline.clips=[Clip(label:"Still",track:.video,assetPath:relative,kind:"image",startSec:0,durationSec:1)]
        let output=try await LocalRender.render(timeline,projectID:p.id){_ in}
        defer{try? Disk.fm.removeItem(at:output.deletingLastPathComponent())}
        let a=AVURLAsset(url:output)
        let duration=try await a.load(.duration).seconds
        XCTAssertEqual(duration,1,accuracy:0.1)
        let tracks=try await a.loadTracks(withMediaType:.video)
        XCTAssertFalse(tracks.isEmpty)
    }
    func testMCPJSONAndSSE()throws{
        let json=Data("{\"jsonrpc\":\"2.0\",\"id\":7,\"result\":{\"tools\":[]}}".utf8)
        XCTAssertNotNil(try MCPClient.decodeResponse(json,contentType:"application/json",id:7)["result"])
        XCTAssertThrowsError(try MCPClient.decodeResponse(json,contentType:"application/json",id:8))
        let event=Data("event: message\ndata: ".utf8)+json+Data("\n\n".utf8)
        XCTAssertNotNil(try MCPClient.decodeResponse(event,contentType:"text/event-stream",id:7)["result"])
        XCTAssertThrowsError(try MCPJSON.arguments("[]"))
        XCTAssertEqual(try MCPJSON.arguments("{\"model\":\"test\"}")["model"] as? String,"test")
    }
    func testRemoteOperationPath()throws{
        let op=try XCTUnwrap(ProductionOperation.all.first{$0.path.contains(":storyId")})
        XCTAssertThrowsError(try op.resolved(["projectId":"../p","storyId":"s"]))
        XCTAssertTrue(try op.resolved(["projectId":"project-1","storyId":"story-1"]).contains("project-1"))
    }
    func testTimelineAdvancedSettingsNotSilentlyIgnored()throws{
        var t=Timeline()
        var clip=Clip(label:"clip",track:.video,assetPath:"assets/video/a.mp4",kind:"video",startSec:0,durationSec:1)
        clip.speed=1.5;t.clips=[clip];XCTAssertNoThrow(try LocalRender.validate(t))
        t.clips[0].filterPreset="noir";XCTAssertNoThrow(try LocalRender.validate(t));t.clips[0].transitionIn="unsupported";XCTAssertThrowsError(try LocalRender.validate(t));t.clips[0].transitionIn="none"
        t.clips[0].filterPreset="none";t.clips[0].speed=5;XCTAssertThrowsError(try LocalRender.validate(t))
    }
    func testDirectProviderURL()throws{
        XCTAssertEqual(try DirectGeneration.endpoint("https://example.org/v1/","/images/generations").absoluteString,"https://example.org/v1/images/generations")
        XCTAssertThrowsError(try DirectGeneration.endpoint("http://example.org","/images/generations"))
    }

    func testTypedPorts()throws {
        let a=Node.make(.image,x:0,y:0)
        var b=Node.make(.video,x:300,y:0);b.data.mode="first-last-frame"
        let ports=PortRules.targets(source:a,target:b,edges:[])
        XCTAssertEqual(ports.map(\.id),["first_frame","last_frame"])
        let edge=Edge(source:a.id,target:b.id,sourceHandle:"out_image",targetHandle:"first_frame")
        XCTAssertEqual(PortRules.targets(source:a,target:b,edges:[edge]).map(\.id),["last_frame"])
        XCTAssertTrue(PortRules.targets(source:Node.make(.audio,x:0,y:0),target:b,edges:[]).isEmpty)
    }
    func testComfyWorkflowParser()throws{
        let w=try ComfyClient.workflow("{\"3\":{\"class_type\":\"KSampler\",\"inputs\":{\"seed\":1}}}")
        XCTAssertNotNil(w["3"])
        XCTAssertThrowsError(try ComfyClient.workflow("{\"nodes\":[],\"links\":[]}"))
        let entry:JSONMap=["outputs":["1":["images":[["filename":"test.png","subfolder":"test","type":"output"],["filename":"../secret","type":"output"]]]]]
        XCTAssertEqual(ComfyClient.outputs(entry).map(\.filename),["test.png"])
    }
    func testInteractiveGraph()throws{
        let n=StoryEditing.newNode(index:0)
        let id=n.string("id")
        var doc:JSONMap=["nodes":[n],"startNodeId":id]
        XCTAssertNoThrow(try StoryEditing.graphCheck(doc))
        var broken=n;broken["choices"]=[StoryEditing.choice("missing")];doc["nodes"]=[broken]
        XCTAssertThrowsError(try StoryEditing.graphCheck(doc))
    }
    func testMaskOutputHasAlpha()throws{
        let mask=MaskRender.mask(size:CGSize(width:32,height:32),strokes:[MaskStroke(points:[CGPoint(x:0.5,y:0.5)],radius:0.15)])
        XCTAssertNotNil(mask.pngData());XCTAssertEqual(mask.size,CGSize(width:32,height:32))
        XCTAssertNotEqual(mask.cgImage?.alphaInfo,.none)
    }

    func testNativeTransitionSchedule()throws{
        var a=Clip(label:"A",track:.video,assetPath:"assets/image/a.png",kind:"image",startSec:0,durationSec:2)
        var b=Clip(label:"B",track:.video,assetPath:"assets/image/b.png",kind:"image",startSec:2,durationSec:2)
        b.transitionIn="fade";b.transitionDurationSec=0.5
        let plan=try VisualSchedule([a,b])
        XCTAssertEqual(plan.end,3.5,accuracy:0.001)
        XCTAssertEqual(plan.segments[1].start,1.5,accuracy:0.001)
        XCTAssertEqual(plan.remap(4),3.5,accuracy:0.001)
        a.filterPreset="noir";XCTAssertTrue(GradeEffects.has(a))
    }

    func testGradedTransitionRender()async throws{
        let p=StudioProject.new("Transition test");try Disk.save(p);defer{try? Disk.fm.removeItem(at:Disk.dir(p.id))}
        let a="assets/image/a.png",b="assets/image/b.png"
        for (rel,color) in [(a,UIColor.red),(b,UIColor.blue)]{let url=try Disk.asset(rel,projectId:p.id);try Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true);let img=UIGraphicsImageRenderer(size:CGSize(width:32,height:32)).image{ctx in color.setFill();ctx.fill(CGRect(x:0,y:0,width:32,height:32))};try XCTUnwrap(img.pngData()).write(to:url)}
        var timeline=Timeline(aspectRatio:"9:16",fps:24,resolution:"720p")
        let ca=Clip(label:"A",track:.video,assetPath:a,kind:"image",startSec:0,durationSec:1)
        var cb=Clip(label:"B",track:.video,assetPath:b,kind:"image",startSec:1,durationSec:1);cb.filterPreset="noir";cb.transitionIn="fade";cb.transitionDurationSec=0.25
        timeline.clips=[ca,cb]
        let output=try await LocalRender.render(timeline,projectID:p.id){_ in};defer{try? Disk.fm.removeItem(at:output.deletingLastPathComponent())};let result=AVURLAsset(url:output);let duration=try await result.load(.duration).seconds;XCTAssertEqual(duration,1.75,accuracy:0.15)
    }

}
