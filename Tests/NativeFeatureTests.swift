import XCTest
import UIKit
@testable import OpenTVStudio

@MainActor final class NativeFeatureTests:XCTestCase {
    func testPortSelectionAndLegacyFirstSlot(){
        let image=Node.make(.image,x:0,y:0)
        var video=Node.make(.video,x:0,y:0)
        video.data.mode=" first_last_frame "
        XCTAssertEqual(PortRules.targets(source:image,target:video,edges:[]).map(\.id),["first_frame","last_frame"])
        let legacy=Edge(source:image.id,target:video.id,sourceHandle:"out",targetHandle:"in")
        XCTAssertEqual(PortRules.targets(source:image,target:video,edges:[legacy]).map(\.id),["last_frame"])
    }
    func testRectangleMaskAndRestoreBrush()throws {
        let rectangle=MaskStroke(points:[CGPoint(x:0.2,y:0.2),CGPoint(x:0.8,y:0.8)],radius:0.1,tool:.rectangle)
        let restore=MaskStroke(points:[CGPoint(x:0.5,y:0.5)],radius:0.08,tool:.restore)
        let first=try XCTUnwrap(MaskRender.mask(size:CGSize(width:64,height:64),strokes:[rectangle]).cgImage)
        let second=try XCTUnwrap(MaskRender.mask(size:CGSize(width:64,height:64),strokes:[rectangle,restore]).cgImage)
        func alpha(_ image:CGImage,_ x:Int,_ y:Int)throws->UInt8{
            let crop=try XCTUnwrap(image.cropping(to:CGRect(x:x,y:y,width:1,height:1)))
            var bytes=[UInt8](repeating:0,count:4)
            try bytes.withUnsafeMutableBytes { memory in
                let ctx=try XCTUnwrap(CGContext(data:memory.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
                ctx.draw(crop,in:CGRect(x:0,y:0,width:1,height:1))
            }
            return bytes[3]
        }
        XCTAssertEqual(try alpha(first,32,32),0)
        XCTAssertEqual(try alpha(second,32,32),255)
        XCTAssertEqual(try alpha(second,16,16),0)
        XCTAssertEqual(try alpha(second,2,2),255)
    }
    func testNativeStoryQTEBranches(){
        let qte:JSONMap=["id":"qte1","kind":"qte","triggerAtMs":100,"qte":["prompt":"Tap","requiredTaps":2,"windowMs":800,"successTargetNodeId":"win","failTargetNodeId":"lose"]]
        let story:JSONMap=["startNodeId":"start","nodes":[["id":"start","title":"Start","media":["durationMs":3000],"events":[qte]],["id":"win","title":"Won","role":"ending","media":["durationMs":100]],["id":"lose","title":"Lost","role":"ending","media":["durationMs":100]]]]
        let runtime=StoryRuntime(story:story)
        runtime.tick(0.15)
        XCTAssertEqual(runtime.activeEvent?.string("id"),"qte1")
        runtime.tapQTE();runtime.tapQTE()
        XCTAssertEqual(runtime.currentID,"win")
        runtime.restart();runtime.tick(0.15);runtime.tick(1)
        XCTAssertEqual(runtime.currentID,"lose")
    }
}
