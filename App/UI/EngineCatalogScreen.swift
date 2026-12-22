import SwiftUI
import UIKit

struct EngineCatalogScreen: View {
    @Environment(\.dismiss) private var dismiss
    let client: EngineClient
    @State private var providers: [NativeProviderDescriptor] = []
    @State private var models: [NativeModelDescriptor] = []
    @State private var warnings: [NativeModelList.Warning] = []
    @State private var skills: [EngineSkill] = []
    @State private var notice = ""
    @State private var search = ""
    @State private var filter = "all"
    @State private var providerFilter = "all"
    @State private var availableOnly = false
    @State private var form = false
    @State private var editing: NativeProviderDescriptor?
    @State private var chosenModel: NativeModelDescriptor?
    @State private var chosenSkill: EngineSkill?
    @State private var gallery = false
    @State private var account = false
    @State private var busy = false
    private var filteredModels: [NativeModelDescriptor] {
        models.filter { model in
            (filter == "all" || model.modality == filter) &&
            (providerFilter == "all" || model.providerId == providerFilter) &&
            (!availableOnly || model.available != false) &&
            (search.isEmpty || ([model.displayName, model.modelID] + (model.categories ?? [])).contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section("Connection") {
                    Button("Load providers, models and skills") { refresh() }
                    Button("Refresh model catalog only", systemImage: "arrow.clockwise") {
                        perform {
                            let data = try await client.nativeModels(refresh: true)
                            models = data.models
                            warnings = data.warnings ?? []
                            notice = "Received \(models.count) model records."
                        }
                    }
                    Button("Workflow gallery", systemImage: "square.grid.2x2") { gallery = true }
                    Button("OpenDesign account & billing", systemImage: "person.crop.circle") { account = true }
                    if busy { ProgressView() }
                    if !notice.isEmpty { Text(notice).font(.caption) }
                }
                Section("Providers") {
                    ForEach(providers) { provider in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(provider.name).font(.headline)
                                Text(provider.kind + " · " + (provider.enabled ? "enabled" : "disabled")).font(.caption).foregroundStyle(.secondary)
                                if let error = provider.credentialError { Text(error).font(.caption2).foregroundStyle(.orange) }
                            }
                            Spacer()
                            Button("Test") {
                                perform {
                                    let result = try await client.testNativeProvider(provider)
                                    notice = (result.ok ? "OK: " : "Error: ") + result.message
                                }
                            }.buttonStyle(.bordered)
                            Button {
                                editing = provider
                                form = true
                            } label: { Image(systemName: "pencil") }.buttonStyle(.bordered)
                        }
                    }
                    Button("Add provider", systemImage: "plus") { editing = nil; form = true }
                }
                Section("Models (\(filteredModels.count))") {
                    Picker("Provider", selection: $providerFilter) {
                        Text("All").tag("all")
                        ForEach(Array(Set(models.map(\.providerId))).sorted(), id: \.self) { id in Text(id).tag(id) }
                    }
                    Picker("Modality", selection: $filter) {
                        ForEach(["all", "text", "image", "video", "audio"], id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    Toggle("Hide explicitly unavailable", isOn: $availableOnly)
                    ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                        if providerFilter == "all" || warning.providerId == providerFilter {
                            Label(warning.providerId + ": " + warning.message, systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    ForEach(filteredModels) { model in
                        Button { chosenModel = model } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.displayName).font(.headline)
                                Text(model.modelID).font(.caption.monospaced())
                                Text(model.modality + " · " + model.providerId + (model.available == false ? " · unavailable" : "")).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Skill marketplace") {
                    ForEach(skills.filter { search.isEmpty || $0.titleEn.localizedCaseInsensitiveContains(search) || $0.id.localizedCaseInsensitiveContains(search) }) { skill in
                        Button { chosenSkill = skill } label: {
                            VStack(alignment:.leading) {
                                Text(skill.titleEn).font(.headline)
                                Text(skill.category + " · " + (skill.enabled ? "enabled" : "disabled")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }.disabled(busy)
            .navigationTitle("Engine catalog")
            .searchable(text: $search, prompt: "Find model or skill")
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $form) { ProviderForm(provider: editing, client: client) { refresh() } }
            .sheet(item: $chosenModel) { NativeModelDetail(model: $0) }
            .sheet(item: $chosenSkill) { skill in EngineSkillForm(client: client, skill: skill) { refresh() } }
            .sheet(isPresented: $gallery) { NativeTemplateCatalog(client: client) }
            .sheet(isPresented: $account) { OpenDesignAccountScreen(client: client) }
        }
    }
    private func refresh() {
        perform {
            providers = try await client.nativeProviders()
            let result = try await client.nativeModels(refresh: false)
            models = result.models
            warnings = result.warnings ?? []
            if providerFilter != "all", !models.contains(where: { $0.providerId == providerFilter }) { providerFilter = "all" }
            skills = try await client.skillList()
            notice = "\(providers.count) providers · \(models.count) models · \(skills.count) skills"
        }
    }
    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do { try await action() } catch { notice = error.localizedDescription }
        }
    }
}

private struct NativeModelDetail: View {
    @Environment(\.dismiss) private var dismiss
    let model: NativeModelDescriptor
    var body: some View {
        NavigationStack {
            List {
                Section("Model") {
                    Text(model.displayName).font(.title2.bold())
                    Text(model.modelID).font(.caption.monospaced()).textSelection(.enabled)
                    LabeledContent("Provider", value: model.providerId)
                    LabeledContent("Provider type", value: model.providerKind)
                    LabeledContent("Modality", value: model.modality)
                    LabeledContent("Availability", value: model.available.map { $0 ? "Available" : "Unavailable" } ?? "Unspecified")
                    if let tier = model.costTier { LabeledContent("Cost tier", value: tier) }
                    if let description = model.description { Text(description).font(.subheadline) }
                    if let reason = model.unavailableReason ?? model.disabledReason { Text(reason).foregroundStyle(.orange).font(.caption) }
                    if let modes = model.supportedModes, !modes.isEmpty { Text("Modes: " + modes.joined(separator: ", ")).font(.caption) }
                    if let seconds = model.estimatedSeconds { LabeledContent("Estimated seconds", value: String(format: "%.0f", seconds)) }
                }
                Section("Engine parameter specifications") {
                    if (model.paramSpecs ?? []).isEmpty {
                        Text("No model-specific parameter schema was returned.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(model.paramSpecs ?? []) { parameter in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(parameter.label).font(.headline)
                            Text(parameter.key + " · " + parameter.type).font(.caption.monospaced())
                            if let description = parameter.description { Text(description).font(.caption) }
                            if let value = parameter.defaultValue { Text("Default: " + value.display).font(.caption) }
                            if let options = parameter.options, !options.isEmpty { Text("Options: " + options.map(\.display).joined(separator: ", ")).font(.caption) }
                            if let min = parameter.min { Text("Minimum: \(min)").font(.caption) }
                            if let max = parameter.max { Text("Maximum: \(max)").font(.caption) }
                            if let step = parameter.step { Text("Step: \(step)").font(.caption) }
                        }
                    }
                }
                if let defaults = model.defaultParams, !defaults.isEmpty {
                    Section("Default parameters") {
                        ForEach(defaults.keys.sorted(), id: \.self) { key in
                            LabeledContent(key, value: defaults[key]?.display ?? "")
                        }
                    }
                }
                Section { Text("Read-only schema from the configured engine. It does not submit generation or claim that every parameter is editable in the mobile canvas.").font(.caption).foregroundStyle(.secondary) }
            }.navigationTitle("Model details").toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct ProviderForm: View {
    @Environment(\.dismiss) private var dismiss
    let client: EngineClient
    let saved: () -> Void
    let provider: NativeProviderDescriptor?
    @State private var id: String
    @State private var kind: String
    @State private var name: String
    @State private var url: String
    @State private var key = ""
    @State private var enabled: Bool
    @State private var textModel: String
    @State private var imageModel: String
    @State private var videoModel: String
    @State private var audioModel: String
    @State private var notes: String
    @State private var busy = false
    @State private var confirm = false
    @State private var message = ""

    init(provider: NativeProviderDescriptor?, client: EngineClient, saved: @escaping () -> Void) {
        self.provider = provider; self.client = client; self.saved = saved
        _id = State(initialValue: provider?.id ?? "provider-" + String(UID().prefix(8)))
        _kind = State(initialValue: provider?.kind ?? "openai-compatible")
        _name = State(initialValue: provider?.name ?? "")
        _url = State(initialValue: provider?.baseUrl ?? "")
        _enabled = State(initialValue: provider?.enabled ?? true)
        _textModel = State(initialValue: provider?.defaultTextModel ?? "")
        _imageModel = State(initialValue: provider?.defaultImageModel ?? "")
        _videoModel = State(initialValue: provider?.defaultVideoModel ?? "")
        _audioModel = State(initialValue: provider?.defaultAudioModel ?? "")
        _notes = State(initialValue: provider?.notes ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Provider") {
                    TextField("Provider ID", text: $id).disabled(provider != nil).autocorrectionDisabled().textInputAutocapitalization(.never)
                    TextField("Name", text: $name)
                    Picker("Provider type", selection: $kind) {
                        ForEach(["openai-compatible", "atlascloud", "runway", "fal", "wavespeed", "local-video", "local-agent", "opendesign-account"], id: \.self) { Text($0) }
                    }.disabled(provider != nil)
                    TextField("Engine-side base URL", text: $url).textInputAutocapitalization(.never).keyboardType(.URL)
                    SecureField(provider?.hasApiKey == true ? "API key (blank keeps existing)" : "API key", text: $key)
                    Toggle("Enabled", isOn: $enabled)
                    if kind == "runway" { Text("The upstream engine restricts Runway to its official configured endpoint and ID.").font(.caption) }
                    if kind == "opendesign-account" { Text("Use the dedicated OpenDesign account screen for official authorization.").font(.caption) }
                    if provider?.hasApiKey == true, url.trimmingCharacters(in: .whitespacesAndNewlines) != (provider?.baseUrl ?? "") {
                        Text("Re-enter the API key for a changed endpoint.").font(.caption).foregroundStyle(.orange)
                    }
                }
                Section("Default model IDs") {
                    TextField("Text", text: $textModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Image", text: $imageModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Video", text: $videoModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Audio", text: $audioModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Model identifiers are defined by each provider; incompatible choices can fail on the engine.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Notes") { TextField("Optional notes", text: $notes, axis: .vertical) }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.orange) }
                if busy { ProgressView() }
                Text("Credentials are sent only to your configured private OpenTV engine. They are not part of local project archives. A provider base URL is used by the server, not forwarded from this phone.").font(.caption).foregroundStyle(.secondary)
            }.navigationTitle(provider == nil ? "Add provider" : "Edit provider")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { confirm = true }.disabled(busy || name.isEmpty || id.isEmpty) }
                }
                .confirmationDialog("Save this provider configuration and credential on your remote engine?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Save") { persist() }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }
    private func persist() {
        busy = true
        let submittedKey = key
        key = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                _ = try await client.saveNativeProvider(id: id, kind: kind, name: name, url: url, apiKey: submittedKey, enabled: enabled,
                                                        textModel: textModel, imageModel: imageModel, videoModel: videoModel, audioModel: audioModel, notes: notes, original: provider)
                saved()
                dismiss()
            } catch { message = error.localizedDescription }
        }
    }
}

struct EngineSkillForm:View {
    @Environment(\.dismiss) var dismiss
    let client:EngineClient;let changed:()->Void
    @State var skill:EngineSkill
    @State private var text=""
    @State private var status=""
    @State private var confirm=false
    init(client:EngineClient,skill:EngineSkill,changed:@escaping ()->Void){self.client=client;self.changed=changed;_skill=State(initialValue:skill)}
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:12){Text(skill.titleEn).font(.title2.bold());Text(skill.category+" · "+(skill.executionBoundary ?? "unspecified")).font(.caption);Text(skill.summaryEn ?? "");Button(skill.enabled ? "Disable skill":"Enable skill"){confirm=true}.buttonStyle(.bordered);if !status.isEmpty{Text(status).font(.caption)};Text(text.isEmpty ? "Loading SKILL.md…":text).font(.caption.monospaced()).textSelection(.enabled)}.padding()}.navigationTitle("Skill detail").toolbar{Button("Done"){dismiss()}}.task{do{text=try await client.skillText(skill)}catch{status=error.localizedDescription}}.confirmationDialog("Change skill enabled state on your engine?",isPresented:$confirm,titleVisibility:.visible){Button("Confirm"){Task{@MainActor in do{skill=try await client.enableSkill(skill,!skill.enabled);changed()}catch{status=error.localizedDescription}}};Button("Cancel",role:.cancel){}}}}
}
