import XCTest
@testable import OpenTVStudio

final class RemakeBridgeTests: XCTestCase {
    func testMultipartUsesUpstreamFieldNamesAndPreservesBytes() throws {
        let source = try Disk.temporary("private original.mov")
        defer { try? FileManager.default.removeItem(at:source.deletingLastPathComponent()) }
        let payload = Data([0,1,2,0xff,0xfe,0,0x0d,0x0a])
        try payload.write(to:source)
        let body = try RemakeMultipart.stage(source,kind:.video,fields:["aspectRatio":"9:16","force":"false","startSec":"1.5"])
        defer { try? FileManager.default.removeItem(at:body.file.deletingLastPathComponent()) }
        let bytes = try Data(contentsOf:body.file)
        XCTAssertTrue(body.contentType.hasPrefix("multipart/form-data; boundary=OpenTV-"))
        XCTAssertNotNil(bytes.range(of:Data("name=\"video\"; filename=\"reference.mov\"".utf8)))
        XCTAssertNotNil(bytes.range(of:Data("name=\"startSec\"\r\n\r\n1.5\r\n".utf8)))
        XCTAssertNotNil(bytes.range(of:payload))
        XCTAssertNil(bytes.range(of:Data("private original".utf8)))
    }
    func testPortraitMultipartRejectsUnexpectedKindAndEmptyFile() throws {
        let source = try Disk.temporary("portrait.jpg")
        defer { try? FileManager.default.removeItem(at:source.deletingLastPathComponent()) }
        try Data([1,2,3]).write(to:source)
        XCTAssertThrowsError(try RemakeMultipart.stage(source,kind:.video,fields:[:]))
        XCTAssertThrowsError(try RemakeMultipart.stage(source,kind:.portrait,fields:["unexpected":"x"]))
        let body = try RemakeMultipart.stage(source,kind:.portrait,fields:[:])
        defer { try? FileManager.default.removeItem(at:body.file.deletingLastPathComponent()) }
        XCTAssertNotNil(try Data(contentsOf:body.file).range(of:Data("name=\"actorPhoto\"; filename=\"reference.jpg\"".utf8)))
        try Data().write(to:source)
        XCTAssertThrowsError(try RemakeMultipart.stage(source,kind:.portrait,fields:[:]))
    }
    func testLocalRemakeQCFlagsBrokenReferencesAndTimelineButNotValidDraft() {
        let shot:JSONMap=["index":1,"title":"Wide opening","sceneId":"scene-1","characterIds":["actor-1"],"durationSec":5,"camera":"wide","visualPrompt":"A village","motionPrompt":"The traveler arrives","lines":[["speakerName":"Traveler","text":"Hello","startSec":0,"endSec":1]]]
        var draft:JSONMap=["adaptedTitle":"Opening","aspectRatio":"9:16","characters":[["id":"actor-1"]],"scenes":[["id":"scene-1"]],"shots":[shot]]
        XCTAssertTrue(RemakeDraftQC.inspect(draft).isEmpty)
        var invalid=shot;invalid["sceneId"]="missing";invalid["characterIds"]=["other"];invalid["durationSec"]=62;invalid["lines"]=[["speakerName":"Traveler","text":"Hello","startSec":0,"endSec":70]]
        draft["shots"]=[invalid]
        let IDs=Set(RemakeDraftQC.inspect(draft).filter{$0.blocking}.map{$0.id})
        XCTAssertEqual(IDs,Set(["shot-1-location","shot-1-cast","shot-1-duration","shot-1-line-0","total"]))
    }
}
