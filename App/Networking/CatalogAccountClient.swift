import Foundation

// Native presentation of the original engine's catalog/account contracts. This
// module never accesses Vela credentials, handles checkout, or contacts a billing
// service directly. Only the user-configured private engine is authenticated.
struct CatalogTemplate: Decodable, Identifiable {
    struct Beat: Decodable, Identifiable {
        var id: String { (time ?? "") + "|" + title + "|" + description }
        let time: String?
        let title: String
        let description: String
    }
    let id: String
    let name: String
    let description: String
    let aspectRatio: String
    let category: String
    let tags: [String]
    let source: String?
    let builtin: Bool?
    let author: String?
    let badge: String?
    let estCost: String?
    let nodeCount: Int?
    let canvasCount: Int?
    let coverImageUrl: String?
    let previewVideoUrl: String?
    let durationLabel: String?
    let episodesLabel: String?
    let models: [String]?
    let beats: [Beat]?
    let workflowMode: String?
    let featured: Bool?

    var isCustom: Bool { source == "custom" || (source == nil && builtin == false) }
    func matches(_ query: String, category: String) -> Bool {
        guard category == "all" || self.category == category else { return false }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty || ([name, description, id, self.category] + tags + (models ?? [])).contains { $0.localizedCaseInsensitiveContains(q) }
    }
}
struct NativeCatalogEnvelope: Decodable {
    let templates: [CatalogTemplate]
    let syncError: String?
}
struct NativeCatalogStatus: Decodable {
    let mode: String
    let version: String?
    let prismCount: Int
    let repositoryCount: Int
    let lastSyncedAt: String?
    let lastError: String?
    let usingSnapshot: Bool
}
struct CatalogJobReceipt: Decodable {
    struct Result: Decodable { let project: ProjectMeta? }
    let job: RemoteJob
    let result: Result?
}
struct CatalogSaveEnvelope: Decodable { let template: CatalogTemplate }
struct CatalogOK: Decodable { let ok: Bool }

struct NativeAccount: Decodable {
    struct Workspace: Decodable, Identifiable {
        var id: String { workspaceId }
        let workspaceId: String
        let workspaceName: String
        let workspaceType: String
        let role: String?
        let canManageBilling: Bool?
        let memberCount: Int?
    }
    struct Billing: Decodable {
        let balanceUsd: Double
        let subscriptionCreditsUsd: Double?
        let rechargeCreditsUsd: Double?
        let planTier: String?
        let planStatus: String?
        let planPeriodEnd: String?
        let billingInterval: String?
        let expiresAt: String?
        let totalConsumedUsd: Double?
        let todayConsumedUsd: Double?
        let source: String
        let updatedAt: String?
    }
    let mode: String
    let signedIn: Bool
    let email: String?
    let displayName: String?
    let plan: String?
    let workspaceId: String?
    let workspaceName: String?
    let workspaceType: String?
    let workspaceRole: String?
    let workspaces: [Workspace]?
    let workspaceConfirmationRequired: Bool?
    let billingWorkspaceUnresolved: Bool?
    let accountScope: String?
    let billing: Billing?
    let billingSyncWarning: String?
    let connectorInstalled: Bool
    let connectorVersion: String?
    let checkedAt: String
    let error: String?
    let credentialError: String?
    let loginPending: Bool?
    let loginCreateFailed: Bool?
    let loginId: String?
    let loginError: String?
    let browserOpenFailed: Bool?
    let reauthRequired: Bool?
    let authUrl: String?

    var verifiedScope: String? {
        guard signedIn, workspaceConfirmationRequired != true, billingWorkspaceUnresolved != true,
              let scope = accountScope, !scope.isEmpty, !scope.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return scope
    }
    var verifiedWorkspace: String? {
        guard verifiedScope != nil, let workspaceId, !workspaceId.isEmpty else { return nil }
        return workspaceId
    }
}
struct NativeAccountEnvelope: Decodable { let account: NativeAccount }
struct NativeBalance: Decodable { let availableUsd: Double? }
struct NativeMembership: Decodable {
    struct Configuration: Decodable {
        struct Plan: Decodable { let tier: String; let name: String; let queue: String }
        struct Model: Decodable, Identifiable { let id: String; let name: String; let isNew: Bool? }
        let plans: [Plan]
        let models: [Model]
    }
    struct Current: Decodable {
        let tier: String
        let interval: String?
        let status: String?
        let availableUsd: Double?
        let periodEnd: String?
    }
    struct Offer: Decodable, Identifiable {
        var id: String { tier + "/" + interval }
        let tier: String
        let interval: String
        let action: String
        let dueUsd: Double
        let renewalUsd: Double
        let mediaUsd: Double?
        let expiresAt: String?
    }
    struct Discount: Decodable, Identifiable {
        var id: String { model }
        let model: String
        let discountPercent: Double
    }
    let config: Configuration?
    let workspaceId: String?
    let current: Current?
    // Upstream returns only {config:null} when pricing is disabled.
    let offers: [Offer]?
    let discounts: [Discount]?
}

// Keep authorization navigation no broader than upstream's production allowlist
// (shared/account-login.ts). Test/sandbox origins are intentionally unsupported.
enum CatalogTrust {
    static func authorizationURL(_ raw: String?) -> URL? {
        guard let raw, let c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              let rawHost = c.host, c.port == nil, c.user == nil, c.password == nil, c.fragment == nil else { return nil }
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard host == "open-design.ai" || host.hasSuffix(".open-design.ai") else { return nil }
        let forbidden = "token|cookie|secret|password|authorization|(?:control|runtime|api)[_-]?key"
        guard !(c.queryItems ?? []).contains(where: { $0.name.range(of: forbidden, options: [.regularExpression, .caseInsensitive]) != nil }) else { return nil }
        return c.url
    }

    // Default Prism media origins from shared/prism-templates.ts. No bearer
    // or X-OpenTV-Token is ever attached to those external URLs.
    static func publicMediaURL(_ raw: String?) -> URL? {
        guard let raw, let c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              let host = c.host?.lowercased(), ["r.open-design.ai", "releases.open-design.ai"].contains(host),
              c.port == nil, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { return nil }
        return c.url
    }
}

extension EngineClient {
    func nativeCatalog(refresh: Bool = false) async throws -> NativeCatalogEnvelope {
        try await decode(NativeCatalogEnvelope.self, request("/api/templates", query: [
            URLQueryItem(name: "locale", value: "en-US"),
            URLQueryItem(name: "refresh", value: refresh ? "true" : "false")
        ]))
    }
    func nativeCatalogStatus() async throws -> NativeCatalogStatus {
        try await decode(NativeCatalogStatus.self, request("/api/templates/status"))
    }
    func createCatalogProject(_ template: CatalogTemplate, name: String) async throws -> CatalogJobReceipt {
        var body = ["templateId": template.id, "locale": "en-US"]
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { body["name"] = clean }
        return try await decode(CatalogJobReceipt.self, request("/api/projects/from-template", method: "POST", body: JSONSerialization.data(withJSONObject: body)))
    }
    func checkCatalogJob(_ current: RemoteJob) async throws -> CatalogJobReceipt {
        guard Disk.safe(current.id), !current.id.contains("/"), Disk.safe(current.projectId), !current.projectId.contains("/") else { throw StudioError.message("Invalid job identifier") }
        return try await decode(CatalogJobReceipt.self, request("/api/jobs/" + current.id, query: [URLQueryItem(name: "projectId", value: current.projectId)]))
    }
    func saveNativeTemplate(name: String, description: String, canvas: CanvasDoc, aspectRatio: String, tags: [String]) async throws -> CatalogTemplate {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !canvas.nodes.isEmpty else { throw StudioError.message("Enter a name and add at least one node") }
        // Export only reusable instructions/graph, not private generated assets,
        // personal stage media, take history or timeline source file references.
        let nodes = canvas.nodes.map { source -> Node in
            var node = source
            node.data.status = "idle"
            node.data.outputAssets = nil
            node.data.inputAssets = nil
            node.data.outputText = nil
            node.data.takeHistory = nil
            node.data.activeTakeIndex = nil
            node.data.editorTimeline = nil
            node.data.mobileStage = nil
            return node
        }
        let body: [String: Any] = [
            "name": String(title.prefix(120)), "description": String(description.prefix(2000)),
            "category": "custom", "aspectRatio": aspectRatio, "tags": Array(tags.prefix(20)),
            "nodes": try JSONSerialization.jsonObject(with: JSONEncoder().encode(nodes)),
            "edges": try JSONSerialization.jsonObject(with: JSONEncoder().encode(canvas.edges))
        ]
        return try await decode(CatalogSaveEnvelope.self, request("/api/templates", method: "POST", body: JSONSerialization.data(withJSONObject: body))).template
    }
    func deleteNativeTemplate(_ template: CatalogTemplate) async throws {
        guard template.isCustom, Disk.safe(template.id), !template.id.contains("/") else { throw StudioError.message("Only custom templates may be deleted") }
        let response = try await decode(CatalogOK.self, request("/api/templates/" + template.id, method: "DELETE"))
        guard response.ok else { throw StudioError.message("Template was not deleted; refresh catalog") }
    }

    func nativeAccount(refresh: Bool = false) async throws -> NativeAccount {
        try await decode(NativeAccountEnvelope.self, request("/api/account/status", query: [URLQueryItem(name: "refresh", value: refresh ? "true" : "false")])).account
    }
    func beginNativeLogin() async throws -> NativeAccount {
        var r = try request("/api/account/login", method: "POST", body: Data("{}".utf8))
        r.timeoutInterval = 90
        return try await decode(NativeAccountEnvelope.self, r).account
    }
    func cancelNativeLogin(_ account: NativeAccount) async throws {
        guard account.loginPending == true, let id = account.loginId, !id.isEmpty else { throw StudioError.message("No current login attempt") }
        let result = try await decode(CatalogOK.self, request("/api/account/login/cancel", method: "POST", body: JSONSerialization.data(withJSONObject: ["loginId": id])))
        guard result.ok else { throw StudioError.message("Cancellation not confirmed") }
    }
    func nativeLogout() async throws -> NativeAccount {
        try await decode(NativeAccountEnvelope.self, request("/api/account/logout", method: "POST", body: Data("{}".utf8))).account
    }
    func switchNativeWorkspace(_ workspace: NativeAccount.Workspace, account: NativeAccount) async throws -> NativeAccount {
        guard account.signedIn, account.workspaces?.contains(where: { $0.workspaceId == workspace.workspaceId }) == true else { throw StudioError.message("Workspace is not associated with this account") }
        return try await decode(NativeAccountEnvelope.self, request("/api/account/workspace", method: "POST", body: JSONSerialization.data(withJSONObject: ["workspaceId": workspace.workspaceId]))).account
    }
    func nativeAccountBalance(_ account: NativeAccount) async throws -> NativeBalance {
        guard let scope = account.verifiedScope else { throw StudioError.message("Refresh and verify your account first") }
        var r = try request("/api/account/balance")
        r.setValue(scope, forHTTPHeaderField: "X-OpenTV-Account-Scope")
        return try await decode(NativeBalance.self, r)
    }
    func nativeMembership(_ account: NativeAccount?) async throws -> NativeMembership {
        var r = try request("/api/billing/membership", query: [URLQueryItem(name: "locale", value: "en-US")])
        // Public catalog when signed out; authenticated offers only for verified
        // workspace scope. Never mistake public pricing for a personal quote.
        if let account, account.signedIn {
            guard let scope = account.verifiedScope, let workspace = account.verifiedWorkspace else { throw StudioError.message("Select and verify an active workspace first") }
            r.setValue(scope, forHTTPHeaderField: "X-OpenTV-Account-Scope")
            let response = try await decode(NativeMembership.self, r)
            if response.config != nil && response.workspaceId != workspace { throw StudioError.message("Membership belongs to a different workspace; refresh account") }
            return response
        }
        return try await decode(NativeMembership.self, r)
    }
}

struct NativeProviderDescriptor: Decodable, Identifiable {
    let id: String
    let kind: String
    let name: String
    let enabled: Bool
    let baseUrl: String?
    let hasApiKey: Bool?
    let credentialError: String?
    let defaultTextModel: String?
    let defaultImageModel: String?
    let defaultVideoModel: String?
    let defaultAudioModel: String?
    let notes: String?
}
struct NativeProviderList: Decodable { let providers: [NativeProviderDescriptor] }
struct NativeProviderEnvelope: Decodable { let provider: NativeProviderDescriptor }
enum NativeParameterValue: Decodable {
    case text(String), number(Double), flag(Bool)
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let bool = try? value.decode(Bool.self) { self = .flag(bool) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else { self = try .text(value.decode(String.self)) }
    }
    var display: String {
        switch self {
        case .text(let value): return value
        case .number(let value): return String(value)
        case .flag(let value): return value ? "true" : "false"
        }
    }
}
struct NativeModelDescriptor: Decodable, Identifiable {
    struct Parameter: Decodable, Identifiable {
        var id: String { key }
        let key: String
        let label: String
        let type: String
        let options: [NativeParameterValue]?
        let defaultValue: NativeParameterValue?
        let min: Double?
        let max: Double?
        let step: Double?
        let description: String?
    }
    var id: String { providerId + "/" + modelID }
    let modelID: String
    let displayName: String
    let providerId: String
    let providerKind: String
    let modality: String
    let description: String?
    let categories: [String]?
    let costTier: String?
    let available: Bool?
    let disabledReason: String?
    let unavailableReason: String?
    let supportedModes: [String]?
    let paramSpecs: [Parameter]?
    let defaultParams: [String: NativeParameterValue]?
    let estimatedSeconds: Double?
    enum CodingKeys: String, CodingKey {
        case modelID = "id", displayName, providerId, providerKind, modality, description, categories, costTier,
            available, disabledReason, unavailableReason, supportedModes, paramSpecs, defaultParams, estimatedSeconds
    }
}
struct NativeModelList: Decodable {
    struct Warning: Decodable { let providerId: String; let modality: String?; let code: String; let message: String }
    let models: [NativeModelDescriptor]
    let warnings: [Warning]?
}
extension EngineClient {
    func nativeProviders() async throws -> [NativeProviderDescriptor] {
        try await decode(NativeProviderList.self, request("/api/providers")).providers
    }
    func nativeModels(refresh: Bool) async throws -> NativeModelList {
        try await decode(NativeModelList.self, request("/api/models", query: [URLQueryItem(name: "refresh", value: refresh ? "true" : "false")]))
    }
    func saveNativeProvider(id: String, kind: String, name: String, url: String, apiKey: String, enabled: Bool,
                            textModel: String, imageModel: String, videoModel: String, audioModel: String, notes: String,
                            original: NativeProviderDescriptor?) async throws -> NativeProviderDescriptor {
        guard Disk.safe(id), !id.contains("/"), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StudioError.message("Provider ID or name invalid") }
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURL.isEmpty {
            guard let c = URLComponents(string: cleanURL), let scheme = c.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  c.host != nil, c.user == nil, c.password == nil, c.fragment == nil else { throw StudioError.message("Enter a valid engine-side HTTP(S) base URL without embedded credentials") }
        }
        var payload: [String: Any] = [
            "id": id, "kind": kind, "name": name, "baseUrl": cleanURL, "enabled": enabled,
            "createOnly": original == nil, "defaultTextModel": textModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "defaultImageModel": imageModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "defaultVideoModel": videoModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "defaultAudioModel": audioModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "notes": String(notes.prefix(2000))
        ]
        if let original {
            payload["expectedKind"] = original.kind
            if let base = original.baseUrl { payload["expectedBaseUrl"] = base }
            if original.hasApiKey == true, cleanURL != (original.baseUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""), apiKey.isEmpty {
                throw StudioError.message("Re-enter the API key when changing its endpoint")
            }
        }
        if !apiKey.isEmpty { payload["apiKey"] = apiKey }
        return try await decode(NativeProviderEnvelope.self, request("/api/providers", method: "POST", body: JSONSerialization.data(withJSONObject: payload))).provider
    }
    func testNativeProvider(_ provider: NativeProviderDescriptor) async throws -> ProviderTest {
        guard Disk.safe(provider.id), !provider.id.contains("/") else { throw StudioError.message("Invalid provider identifier") }
        var payload: [String: Any] = ["catalogOnly": true, "expectedKind": provider.kind]
        if let base = provider.baseUrl { payload["expectedBaseUrl"] = base }
        return try await decode(ProviderTest.self, request("/api/providers/" + provider.id + "/test", method: "POST", body: JSONSerialization.data(withJSONObject: payload)))
    }
}
