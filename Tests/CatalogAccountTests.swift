import XCTest
@testable import OpenTVStudio

final class CatalogAccountTests: XCTestCase {
    func testProductionAuthURLValidation() {
        XCTAssertNotNil(CatalogTrust.authorizationURL("https://open-design.ai/devices?user_code=ABCD"))
        XCTAssertNotNil(CatalogTrust.authorizationURL("https://go.open-design.ai/device"))
        for value in ["http://open-design.ai/device", "https://open-design.ai.attacker.example/device",
                      "https://open-design.ai:444/device", "https://user:password@open-design.ai/device",
                      "https://open-design.ai/device#fragment", "https://open-design.ai/device?access_token=xyz",
                      "https://open-design.ai/device?api%5Fkey=secret", "https://open-design.ai/device?runtimeKey=xyz"] {
            XCTAssertNil(CatalogTrust.authorizationURL(value), value)
        }
    }

    func testPublicTemplateMediaValidation() {
        XCTAssertNotNil(CatalogTrust.publicMediaURL("https://releases.open-design.ai/open-tv/templates/media/example.png"))
        XCTAssertNotNil(CatalogTrust.publicMediaURL("https://r.open-design.ai/example.mp4"))
        XCTAssertNil(CatalogTrust.publicMediaURL("https://r.open-design.ai.evil.example/asset.png"))
        XCTAssertNil(CatalogTrust.publicMediaURL("https://r.open-design.ai/example.png?token=secret"))
        XCTAssertNil(CatalogTrust.publicMediaURL("https://unrelated.open-design.ai/example.png"))
    }

    func testWorkflowCatalogMetadataAndSearch() throws {
        let fixture = """
        {"templates":[{"id":"tpl-example","name":"Night Market","description":"Street cinematic","category":"short-drama","aspectRatio":"9:16","tags":["urban","rain"],"source":"prism","nodeCount":12,"models":["example-model"],"featured":true,"beats":[{"time":"00:00","title":"Hook","description":"Start"}],"nodes":[],"edges":[]}],"syncError":"refresh unavailable"}
        """
        let data = try JSONDecoder().decode(NativeCatalogEnvelope.self, from: Data(fixture.utf8))
        let model = try XCTUnwrap(data.templates.first)
        XCTAssertEqual(model.nodeCount, 12)
        XCTAssertEqual(model.featured, true)
        XCTAssertEqual(model.beats?.first?.title, "Hook")
        XCTAssertEqual(data.syncError, "refresh unavailable")
        XCTAssertTrue(model.matches("example-model", category: "all"))
        XCTAssertTrue(model.matches("RAIN", category: "short-drama"))
        XCTAssertFalse(model.matches("rain", category: "commercial"))
        XCTAssertFalse(model.isCustom)
    }

    func testAccountScopeRequiresCurrentVerifiedIdentity() throws {
        let raw = """
        {"account":{"mode":"hybrid","signedIn":true,"connectorInstalled":true,"checkedAt":"2026-12-22T00:00:00Z","workspaceId":"abc","accountScope":"scope","workspaceConfirmationRequired":false,"billingWorkspaceUnresolved":false}}
        """
        let account = try JSONDecoder().decode(NativeAccountEnvelope.self, from: Data(raw.utf8)).account
        XCTAssertEqual(account.verifiedScope, "scope")
        XCTAssertEqual(account.verifiedWorkspace, "abc")
        let unresolved = raw.replacingOccurrences(of: "\"billingWorkspaceUnresolved\":false", with: "\"billingWorkspaceUnresolved\":true")
        let blocked = try JSONDecoder().decode(NativeAccountEnvelope.self, from: Data(unresolved.utf8)).account
        XCTAssertNil(blocked.verifiedScope)
        XCTAssertNil(blocked.verifiedWorkspace)
        let unsigned = raw.replacingOccurrences(of: "\"signedIn\":true", with: "\"signedIn\":false")
        let signedOut = try JSONDecoder().decode(NativeAccountEnvelope.self, from: Data(unsigned.utf8)).account
        XCTAssertNil(signedOut.verifiedScope)
    }

    func testPricingUnavailableResponseDoesNotInventOffers() throws {
        let payload = Data(#"{"config":null}"#.utf8)
        let result = try JSONDecoder().decode(NativeMembership.self, from: payload)
        XCTAssertNil(result.config)
        XCTAssertNil(result.offers)
        XCTAssertNil(result.workspaceId)
    }

    func testHeterogeneousModelParametersDecode() throws {
        let fixture = """
        {"models":[{"id":"m","displayName":"Demo","providerId":"demo","providerKind":"openai-compatible","modality":"video","paramSpecs":[{"key":"fps","label":"FPS","type":"number","options":[24,30],"defaultValue":24}],"defaultParams":{"audio":true,"resolution":"1080p","duration":4.5}}]}
        """
        let list = try JSONDecoder().decode(NativeModelList.self, from: Data(fixture.utf8))
        let model = try XCTUnwrap(list.models.first)
        XCTAssertEqual(model.defaultParams?["audio"]?.display, "true")
        XCTAssertEqual(model.defaultParams?["resolution"]?.display, "1080p")
        XCTAssertEqual(model.defaultParams?["duration"]?.display, "4.5")
        XCTAssertEqual(model.paramSpecs?.first?.options?.count, 2)
    }
}
