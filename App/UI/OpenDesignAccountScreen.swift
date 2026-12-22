import SwiftUI

/// A native control surface for the paired OpenTV engine's existing account.
/// Authentication happens in its official device authorization browser page;
/// this app never implements the proprietary Vela connector or stores its keys.
struct OpenDesignAccountScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    let client: EngineClient
    @State private var account: NativeAccount?
    @State private var balance: NativeBalance?
    @State private var membership: NativeMembership?
    @State private var membershipLoaded = false
    @State private var busy = false
    @State private var notice = ""
    @State private var confirmation: AccountAction?
    @State private var workspaceChoice: NativeAccount.Workspace?
    @State private var loginPollAttempt = 0

    private enum AccountAction: String, Identifiable {
        case login, cancelLogin, logout, workspace
        var id: String { rawValue }
        var message: String {
            switch self {
            case .login: return "Start official OpenDesign authorization on the paired engine? Its sign-in identity is shared with other clients of that engine."
            case .cancelLogin: return "Cancel the current authorization attempt on this engine?"
            case .logout: return "Sign out the paired engine's OpenDesign account? This can affect other engine clients and active account-based jobs."
            case .workspace: return "Change the engine's active workspace? This can affect its other clients, active jobs, media balance and model catalog."
            }
        }
        var button: String {
            switch self {
            case .login: return "Start authorization"
            case .cancelLogin: return "Cancel authorization"
            case .logout: return "Sign out engine"
            case .workspace: return "Switch workspace"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Paired engine") {
                    Text(client.config.url.isEmpty ? "Configure a private HTTPS engine in Settings." : "OpenDesign account and BYOK provider status on this engine. Authentication does not happen inside the app.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Refresh account and balance", systemImage: "arrow.clockwise") {
                        perform { try await refreshAccount(force: true, includeBalance: true) }
                    }.disabled(busy || client.config.url.isEmpty)
                    if busy { ProgressView() }
                    if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
                }
                if let account {
                    identitySection(account)
                    loginSection(account)
                    workspaceSection(account)
                    billingSection(account)
                }
                pricingSection
            }
            .navigationTitle("OpenDesign account")
            .toolbar { Button("Done") { dismiss() } }
            .disabled(busy)
            .confirmationDialog(confirmation?.message ?? "Confirm account operation", isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }), titleVisibility: .visible) {
                if let action = confirmation {
                    Button(action.button, role: action == .logout ? .destructive : nil) {
                        confirmation = nil
                        execute(action)
                    }
                }
                Button("Keep current state", role: .cancel) { confirmation = nil; workspaceChoice = nil }
            }
            .task(id: account?.loginId) {
                // Vela's original login has a five-minute deadline. Poll the
                // status while this sheet remains active, never re-create an
                // authorization attempt on timeout or view appearance.
                loginPollAttempt = 0
                while account?.loginPending == true, !Task.isCancelled, loginPollAttempt < 60 {
                    do {
                        try await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled else { break }
                        if scenePhase != .active || busy { continue }
                        loginPollAttempt += 1
                        try await refreshAccount(force: false, includeBalance: false)
                    } catch {
                        if !Task.isCancelled { notice = "Authorization check paused: " + error.localizedDescription }
                        break
                    }
                }
            }
            .task {
                if !client.config.url.isEmpty && account == nil {
                    perform { try await refreshAccount(force: false, includeBalance: false) }
                }
            }
        }
    }
    @ViewBuilder private func identitySection(_ account: NativeAccount) -> some View {
        Section("Connection & identity") {
            Label(account.signedIn ? "Signed in on engine" : "Not signed in", systemImage: account.signedIn ? "checkmark.circle.fill" : "person.crop.circle.badge.exclamationmark")
                .foregroundStyle(account.signedIn ? Theme.accent : .orange)
            LabeledContent("Provider mode", value: account.mode)
            LabeledContent("Vela connector", value: account.connectorInstalled ? "Installed on engine" : "Not installed on engine")
            if let version = account.connectorVersion { LabeledContent("Version", value: version) }
            if let name = account.displayName { LabeledContent("Name", value: name) }
            if let email = account.email { LabeledContent("Account", value: email) }
            if let plan = account.plan { LabeledContent("Plan", value: plan) }
            LabeledContent("Status checked", value: account.checkedAt)
            if let error = account.credentialError { warning(error) }
            if let error = account.error, !error.isEmpty { warning(error) }
            if account.reauthRequired == true { warning("The connector requests authorization again.") }
        }
    }
    @ViewBuilder private func loginSection(_ account: NativeAccount) -> some View {
        Section("Official authorization") {
            if account.loginPending == true {
                Text("Authorization has started on the engine. Complete the official sign-in page, then return here to verify the status.").font(.caption)
                if let url = CatalogTrust.authorizationURL(account.authUrl) {
                    Button("Open official sign-in page", systemImage: "safari") {
                        // This navigation is initiated only by the user's tap.
                        // Do not present or copy the authorization URL itself.
                        openURL(url)
                    }
                } else if account.authUrl != nil {
                    warning("The engine did not supply a supported official HTTPS sign-in URL. Use its desktop connector to finish authorization.")
                } else {
                    Text("The connector has not supplied a browser URL yet.").font(.caption).foregroundStyle(.secondary)
                }
                if account.browserOpenFailed == true { warning("The engine could not open its browser; use the official page above if available.") }
                Button("Check authorization status") { perform { try await refreshAccount(force: true, includeBalance: false) } }
                if account.loginId?.isEmpty == false { Button("Cancel authorization", role: .destructive) { confirmation = .cancelLogin } }
            } else if account.signedIn {
                Button("Sign out engine", role: .destructive) { confirmation = .logout }
            } else {
                Button("Start official authorization", systemImage: "person.badge.key") { confirmation = .login }
                    .disabled(!account.connectorInstalled)
                if !account.connectorInstalled {
                    Text("Install the supported desktop connector on the paired engine first. No iPhone-only OpenDesign credential generation is implemented. BYOK is still available.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = account.loginError { warning("Authorization: " + error.replacingOccurrences(of: "_", with: " ")) }
            if account.loginCreateFailed == true { warning("The connector could not create an authorization attempt.") }
        }
    }
    @ViewBuilder private func workspaceSection(_ account: NativeAccount) -> some View {
        if account.signedIn {
            Section("Engine workspace") {
                if let name = account.workspaceName { LabeledContent("Current", value: name) }
                if let type = account.workspaceType { LabeledContent("Type", value: type) }
                if let role = account.workspaceRole { LabeledContent("Role", value: role) }
                if account.workspaceConfirmationRequired == true || account.billingWorkspaceUnresolved == true {
                    warning("Workspace confirmation is required. Billing information is unavailable until the active scope is verified.")
                }
                ForEach(account.workspaces ?? []) { space in
                    Button {
                        workspaceChoice = space
                        confirmation = .workspace
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(space.workspaceName)
                                Text([space.workspaceType, space.role].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if space.id == account.workspaceId && account.workspaceConfirmationRequired != true {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                            }
                        }
                    }.disabled(space.id == account.workspaceId && account.workspaceConfirmationRequired != true)
                }
            }
        }
    }
    @ViewBuilder private func billingSection(_ account: NativeAccount) -> some View {
        if account.signedIn {
            Section("Balance & subscription") {
                if let billing = account.billing, account.verifiedScope != nil {
                    money("Reported balance", billing.balanceUsd)
                    money("Subscription credits", billing.subscriptionCreditsUsd)
                    money("Recharge credits", billing.rechargeCreditsUsd)
                    money("Consumed total", billing.totalConsumedUsd)
                    money("Consumed today", billing.todayConsumedUsd)
                    if let name = billing.planTier { LabeledContent("Tier", value: name) }
                    if let status = billing.planStatus { LabeledContent("Status", value: status) }
                    if let interval = billing.billingInterval { LabeledContent("Billing interval", value: interval) }
                    if let end = billing.planPeriodEnd { LabeledContent("Period end", value: end) }
                    if let expiry = billing.expiresAt { LabeledContent("Credits expire", value: expiry) }
                    LabeledContent("Balance source", value: billing.source.replacingOccurrences(of: "_", with: " "))
                    if let updated = billing.updatedAt { LabeledContent("Updated", value: updated) }
                }
                if let balance {
                    if let available = balance.availableUsd { money("Available (scope verified)", available) }
                    else { Text("The engine returned no available USD balance.").font(.caption).foregroundStyle(.secondary) }
                }
                if let warningText = account.billingSyncWarning { warning(warningText) }
                if account.verifiedScope != nil {
                    Button("Refresh available balance") { perform { try await refreshAccount(force: true, includeBalance: true) } }
                } else {
                    Text("Refresh or confirm the active account workspace before requesting a balance.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    @ViewBuilder private var pricingSection: some View {
        Section("Membership offers · read only") {
            Button("Load membership pricing", systemImage: "creditcard") {
                perform {
                    membership = nil
                    membershipLoaded = false
                    if account == nil { account = try await client.nativeAccount() }
                    let original = account
                    let received = try await client.nativeMembership(original)
                    let verified = try await client.nativeAccount()
                    if original?.signedIn == true,
                       verified.verifiedScope != original?.verifiedScope || verified.workspaceId != original?.workspaceId || !verified.signedIn {
                        replaceAccount(verified)
                        throw StudioError.message("Account changed while reading pricing; refresh and try again")
                    }
                    if original?.signedIn != true, verified.signedIn {
                        replaceAccount(verified)
                        throw StudioError.message("Account changed while reading public pricing; refresh and try again")
                    }
                    replaceAccount(verified)
                    membership = received
                    membershipLoaded = true
                }
            }.disabled(client.config.url.isEmpty)
            if membershipLoaded {
                if let membership, let config = membership.config {
                    Text(membership.workspaceId == nil ? "Public catalog; not a personalized checkout quote." : "Offers returned for the verified engine workspace.").font(.caption).foregroundStyle(.secondary)
                    if let current = membership.current {
                        LabeledContent("Current tier", value: current.tier)
                        if let interval = current.interval { LabeledContent("Current interval", value: interval) }
                        if let status = current.status { LabeledContent("Current state", value: status) }
                        money("Plan credits available", current.availableUsd)
                        if let end = current.periodEnd { LabeledContent("Current period ends", value: end) }
                    }
                    let offers = membership.offers ?? []
                    if offers.isEmpty { Text("No verified price offers were returned.").font(.caption).foregroundStyle(.secondary) }
                    ForEach(offers) { offer in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(config.plans.first(where: { $0.tier == offer.tier })?.name ?? offer.tier).font(.headline)
                            Text(offer.interval + " · " + offer.action).font(.caption).foregroundStyle(.secondary)
                            money("Due", offer.dueUsd)
                            money("Renewal", offer.renewalUsd)
                            money("Monthly media allowance", offer.mediaUsd)
                            if let expiry = offer.expiresAt { Text("Offer expiry: " + expiry).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    if let discounts = membership.discounts, !discounts.isEmpty {
                        DisclosureGroup("Reported model discounts") {
                            ForEach(discounts) { item in
                                LabeledContent(item.model, value: String(format: "%.0f%%", item.discountPercent))
                            }
                        }
                    }
                } else {
                    Text("Membership catalog is unavailable or disabled on this engine.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("No purchases, recharges or payment submission are implemented. Manage payments directly in the official OpenDesign account or desktop engine.").font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func money(_ label: String, _ value: Double?) -> some View {
        if let value, value.isFinite { LabeledContent(label, value: String(format: "USD %.2f", value)) }
    }
    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
    }

    @MainActor private func replaceAccount(_ updated: NativeAccount) {
        if updated.verifiedScope != account?.verifiedScope || updated.workspaceId != account?.workspaceId || updated.signedIn != account?.signedIn {
            balance = nil
            membership = nil
            membershipLoaded = false
        }
        account = updated
    }
    @MainActor private func refreshAccount(force: Bool, includeBalance: Bool) async throws {
        let updated = try await client.nativeAccount(refresh: force)
        guard !Task.isCancelled else { return }
        replaceAccount(updated)
        if includeBalance {
            balance = nil
            if updated.verifiedScope != nil {
                let received = try await client.nativeAccountBalance(updated)
                let verified = try await client.nativeAccount()
                replaceAccount(verified)
                guard updated.verifiedScope == verified.verifiedScope, updated.workspaceId == verified.workspaceId, verified.signedIn else {
                    throw StudioError.message("Workspace changed while reading balance; refresh and try again")
                }
                balance = received
            }
        }
        notice = updated.loginPending == true ? "Waiting for official authorization" : (updated.signedIn ? "Engine account verified" : "Engine is signed out of OpenDesign")
    }
    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { try await work() }
            catch { notice = error.localizedDescription }
        }
    }
    private func execute(_ action: AccountAction) {
        let chosen = workspaceChoice
        workspaceChoice = nil
        perform {
            guard let old = account else { throw StudioError.message("Refresh account first") }
            // Account/workspace changes have engine-wide effects. Refresh the
            // original selection before applying the user-confirmed action.
            let fresh = try await client.nativeAccount()
            replaceAccount(fresh)
            guard old.signedIn == fresh.signedIn, old.accountScope == fresh.accountScope,
                  old.workspaceId == fresh.workspaceId, old.loginId == fresh.loginId else {
                throw StudioError.message("Account or login state changed; review it again")
            }
            switch action {
            case .login:
                guard !fresh.signedIn, fresh.loginPending != true, fresh.connectorInstalled else { throw StudioError.message("Connector is unavailable or authorization already started") }
                replaceAccount(try await client.beginNativeLogin())
                notice = "Authorization requested. Open the official page when available."
            case .cancelLogin:
                try await client.cancelNativeLogin(fresh)
                try await refreshAccount(force: false, includeBalance: false)
            case .logout:
                guard fresh.signedIn else { throw StudioError.message("Engine is already signed out") }
                balance = nil; membership = nil; membershipLoaded = false
                replaceAccount(try await client.nativeLogout())
                notice = "Engine sign-out returned. Refresh to verify."
            case .workspace:
                guard let chosen else { return }
                balance = nil; membership = nil; membershipLoaded = false
                replaceAccount(try await client.switchNativeWorkspace(chosen, account: fresh))
                notice = "Workspace selection updated. Verify the new balance before billing."
            }
        }
    }
}
