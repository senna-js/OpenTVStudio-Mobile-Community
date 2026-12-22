import XCTest
@testable import OpenTVStudio

final class RemoteAgentTests:XCTestCase {
    private let fixture=#"{"session":{"id":"test","title":"Remote","state":"running","messages":[{"id":"msg","role":"assistant","content":"A","streaming":true}],"updatedAt":"2026-01-01T00:00:00.000Z","queuedMessages":[{"id":"q-1","content":"Next","agentId":"agent1"}],"turnActivity":{"phase":"streaming","plan":[{"content":"Render","status":"in_progress"}]}}}"#

    func testSSESnapshotAndSessionEvents()throws{
        var parser=AgentSSEParser()
        XCTAssertNil(try parser.feed(": ping"))
        XCTAssertNil(try parser.feed(""))
        XCTAssertNil(try parser.feed("event: snapshot"))
        XCTAssertNil(try parser.feed("data: "+fixture))
        let first=try XCTUnwrap(parser.feed(""))
        XCTAssertEqual(first.id,"test")
        XCTAssertEqual(first.messages.first?.streaming,true)
        XCTAssertEqual(first.queuedMessages?.first?.id,"q-1")
        XCTAssertEqual(first.turnActivity?.plan?.first?.status,"in_progress")
        XCTAssertNil(try parser.feed("event: session"))
        XCTAssertNil(try parser.feed("data: "+fixture.replacingOccurrences(of:"\"content\":\"A\"",with:"\"content\":\"B\"")))
        XCTAssertEqual(try parser.feed("")?.messages.first?.content,"B")
    }
    func testSSEIgnoresUnrecognizedAndHeartbeat()throws{
        var parser=AgentSSEParser()
        XCTAssertNil(try parser.feed("event: unrelated"))
        XCTAssertNil(try parser.feed("data: not-json"))
        XCTAssertNil(try parser.feed(""))
        XCTAssertNil(try parser.feed(": ping"))
        XCTAssertNil(try parser.feed(""))
    }
    func testSSEMultilineAndInvalidData()throws{
        var parser=AgentSSEParser()
        XCTAssertNil(try parser.feed("event: snapshot"))
        XCTAssertNil(try parser.feed("data: {"))
        XCTAssertNil(try parser.feed("data: "+String(fixture.dropFirst())))
        XCTAssertEqual(try parser.feed("")?.id,"test")
        XCTAssertNil(try parser.feed("event: session"))
        XCTAssertNil(try parser.feed("data: {invalid}"))
        XCTAssertThrowsError(try parser.feed(""))
    }
    func testAgentDiscoveryModelFallback()throws{
        let json=Data(#"{"id":"codex","label":"Codex","installed":true,"models":["model-1"]}"#.utf8)
        let agent=try JSONDecoder().decode(RemoteAgentOption.self,from:json)
        XCTAssertEqual(agent.choices.map{$0.id},["model-1"])
    }
    func testChoiceResponseUsesUpstreamContract(){
        let response=RemoteChoiceResponse(cardId:"card-1",selections:["lighting":["dark"]],usedDefaults:false)
        XCTAssertEqual(response.json["cardId"] as? String,"card-1")
        XCTAssertEqual(response.json["selections"] as? [String:[String]],["lighting":["dark"]])
        XCTAssertEqual(response.json["usedDefaults"] as? Bool,false)
    }
}
