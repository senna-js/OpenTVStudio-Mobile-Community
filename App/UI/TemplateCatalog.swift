import SwiftUI
import UIKit

struct NativeTemplateCatalog: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: StudioStore
    let client: EngineClient
    @State private var remote: [CatalogTemplate] = []
    @State private var catalogStatus: NativeCatalogStatus?
    @State private var loaded = false
    @State private var search = ""
    @State private var category = "all"
    @State private var notice = ""
    @State private var busy = false
    @State private var details: CatalogTemplate?
    @State private var job: RemoteJob?
    @State private var createdProject: ProjectMeta?
    @State private var confirmDownload = false
    @State private var confirmCancel = false
    @State private var customForm = false
    @State private var deleteCandidate: CatalogTemplate?

    private var engineAvailable: Bool { (try? client.address("/api/templates")) != nil }
    private var activeJob: Bool { job.map { ["queued", "running", "waiting"].contains($0.status) } ?? false }
    private var categories: [String] {
        ["all"] + Set(remote.map(\.category)).sorted()
    }
    private var filtered: [CatalogTemplate] {
        remote.filter { $0.matches(search, category: category) }
    }
    private var localMatches: [Template] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.templates.filter {
            query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query) || $0.displayDescription.localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                statusSection
                jobSection
                offlineSection
                if loaded { remoteSection }
            }
            .navigationTitle("Workflow gallery")
            .searchable(text: $search, prompt: "Search template, tag, model")
            .toolbar { Button("Done") { dismiss() } }
            .refreshable { if engineAvailable, !busy { await loadCatalog(refresh: true) } }
            .sheet(item: $details) { template in
                CatalogTemplateDetail(template: template, canCreate: !activeJob && !busy) { name in
                    details = nil
                    create(template, name: name)
                }
            }
            .sheet(isPresented: $customForm) {
                if let project = store.project {
                    CustomTemplateForm(client: client, project: project) {
                        customForm = false
                        perform {
                            await loadCatalog(refresh: false)
                            notice = "Custom template saved to the engine."
                        }
                    }
                }
            }
            .confirmationDialog("Download the completed remote project and its assets to a new local project?", isPresented: $confirmDownload, titleVisibility: .visible) {
                Button("Download and import") { importCreatedProject() }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Cancel this specific remote template job?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel remote job", role: .destructive) {
                    guard let job else { return }
                    perform { self.job = try await client.cancel(job) }
                }
                Button("Keep job", role: .cancel) {}
            }
            .confirmationDialog("Delete this custom template from the configured engine?", isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }), titleVisibility: .visible) {
                Button("Delete template", role: .destructive) {
                    guard let selected = deleteCandidate else { return }
                    deleteCandidate = nil
                    perform {
                        try await client.deleteNativeTemplate(selected)
                        remote.removeAll { $0.id == selected.id }
                        notice = "Custom template deleted."
                    }
                }
                Button("Cancel", role: .cancel) { deleteCandidate = nil }
            }
            .task(id: job?.id) {
                // Active only while this catalog is on-screen. A failed poll
                // does not resubmit or silently create a duplicate project.
                while let job, ["queued", "running", "waiting"].contains(job.status), !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 2_500_000_000)
                        guard !Task.isCancelled else { break }
                        if !busy { try await check(job) }
                    } catch {
                        if !Task.isCancelled { notice = "Job polling stopped: " + error.localizedDescription }
                        break
                    }
                }
            }
        }
    }
    @ViewBuilder private var statusSection: some View {
        Section("Engine publication") {
            if engineAvailable {
                Button(loaded ? "Refresh catalog from server" : "Load full engine catalog", systemImage: "arrow.clockwise") {
                    perform { await loadCatalog(refresh: loaded) }
                }.disabled(busy)
                if store.project != nil { Button("Save current canvas as custom template", systemImage: "square.and.arrow.up") { customForm = true }.disabled(busy || activeJob) }
            } else {
                Text("Configure a private HTTPS OpenTV engine in Settings to browse its published and custom templates.").font(.caption).foregroundStyle(.secondary)
            }
            if loaded {
                LabeledContent("Templates received", value: "\(remote.count)")
                if let status = catalogStatus {
                    LabeledContent("Published / repository", value: "\(status.prismCount) / \(status.repositoryCount)")
                    LabeledContent("Catalog mode", value: status.mode)
                    if let version = status.version { LabeledContent("Version", value: version) }
                    if let synced = status.lastSyncedAt { LabeledContent("Last sync", value: synced) }
                    if status.usingSnapshot { Label("Using the engine's cached snapshot", systemImage: "clock.arrow.circlepath").font(.caption).foregroundStyle(.orange) }
                    if let message = status.lastError, !message.isEmpty { Text("Catalog sync: " + message).font(.caption).foregroundStyle(.orange) }
                }
                Text("The engine controls the published catalog and template media. Only the bundled starter set is guaranteed offline.").font(.caption).foregroundStyle(.secondary)
            }
            if busy { ProgressView() }
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
    }
    @ViewBuilder private var jobSection: some View {
        if let job {
            Section("Template project job") {
                LabeledContent("State", value: job.status)
                if let progress = job.progress { ProgressView(value: min(1, max(0, progress / 100))) }
                if let message = job.message { Text(message).font(.caption) }
                if let error = job.error { Text(error).font(.caption).foregroundStyle(.orange) }
                Button("Check job now") { perform { try await check(job) } }.disabled(busy)
                if activeJob {
                    Button("Cancel this job", role: .destructive) { confirmCancel = true }.disabled(busy)
                }
                if let project = createdProject {
                    LabeledContent("Created on engine", value: project.name)
                    Button("Download as local project", systemImage: "square.and.arrow.down") { confirmDownload = true }.disabled(busy)
                } else if job.status == "completed" {
                    Text("Completed, but no project metadata was returned. Refresh the engine project list to find it.").font(.caption)
                }
            }
        }
    }
    @ViewBuilder private var offlineSection: some View {
        Section("Included offline templates") {
            if localMatches.isEmpty { Text("No matching offline templates.").foregroundStyle(.secondary).font(.caption) }
            ForEach(localMatches) { item in
                Button {
                    let previous = store.selectedID
                    store.create(name: item.displayName, template: item)
                    if store.selectedID != previous, store.error == nil { dismiss() }
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text(item.displayName).font(.headline); Spacer(); Text(item.aspectRatio).font(.caption.monospaced()).foregroundStyle(Theme.accent) }
                        Text(item.displayDescription).font(.caption).foregroundStyle(.secondary)
                        Text("\(item.nodes.count) nodes · \(item.edges.count) connections · local starter").font(.caption2).foregroundStyle(.secondary)
                    }
                }.disabled(activeJob || busy)
            }
        }
    }
    @ViewBuilder private var remoteSection: some View {
        Section("Published and custom workflows (\(filtered.count))") {
            Picker("Category", selection: $category) {
                ForEach(categories, id: \.self) { key in Text(key.replacingOccurrences(of: "-", with: " ").capitalized).tag(key) }
            }
            if filtered.isEmpty { Text("No matching engine templates.").font(.caption).foregroundStyle(.secondary) }
            ForEach(filtered) { template in
                Button {
                    details = template
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Label(template.featured == true ? "Featured" : template.category, systemImage: template.featured == true ? "star.fill" : "square.stack")
                                .font(.caption2.bold()).foregroundStyle(Theme.accent)
                            Spacer()
                            Text(template.aspectRatio).font(.caption.monospacedDigit())
                        }
                        Text(template.name).font(.headline)
                        Text(template.description).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        Text([template.source ?? "engine", template.nodeCount.map { "\($0) nodes" }, template.durationLabel].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary)
                    }.padding(.vertical, 3)
                }
                if template.isCustom {
                    Button("Delete custom template", role: .destructive) { deleteCandidate = template }.font(.caption).disabled(busy || activeJob)
                }
            }
        }
    }
    @MainActor private func loadCatalog(refresh: Bool) async {
        do {
            let result = try await client.nativeCatalog(refresh: refresh)
            // Identity duplicates must not crash SwiftUI's ForEach; keep first.
            var ids = Set<String>()
            remote = result.templates.filter { ids.insert($0.id).inserted }
            loaded = true
            if !categories.contains(category) { category = "all" }
            do { catalogStatus = try await client.nativeCatalogStatus() }
            catch { catalogStatus = nil }
            notice = result.syncError.map { "Refresh incomplete; using available templates. " + $0 } ?? "Catalog received from the configured engine."
        } catch { notice = error.localizedDescription }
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
    private func create(_ item: CatalogTemplate, name: String) {
        guard !activeJob else { return }
        perform {
            createdProject = nil
            job = nil
            let receipt = try await client.createCatalogProject(item, name: name)
            job = receipt.job
            createdProject = receipt.result?.project
            notice = "Project creation submitted to your engine."
        }
    }
    @MainActor private func check(_ selected: RemoteJob) async throws {
        let receipt = try await client.checkCatalogJob(selected)
        guard !Task.isCancelled, job?.id == selected.id else { return }
        job = receipt.job
        createdProject = receipt.result?.project
    }
    private func importCreatedProject() {
        guard let project = createdProject else { return }
        perform {
            let url = try await client.download(project)
            defer { try? Disk.fm.removeItem(at: url) }
            let previous = store.selectedID
            store.importArchive(url)
            if store.error == nil, store.selectedID != previous { dismiss() }
            else { notice = store.error ?? "Local import not confirmed." }
        }
    }
}

private struct CatalogTemplateDetail: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let template: CatalogTemplate
    let canCreate: Bool
    let create: (String) -> Void
    @State private var projectName = ""
    @State private var cover: UIImage?
    @State private var imageNotice = ""
    @State private var loadingCover = false
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(template.name).font(.title.bold())
                    Text(template.description).foregroundStyle(.secondary)
                    HStack { Text(template.aspectRatio); Spacer(); Text(template.category) }.font(.caption.monospaced()).foregroundStyle(Theme.accent)
                    if let coverURL = CatalogTrust.publicMediaURL(template.coverImageUrl) {
                        if let cover {
                            Image(uiImage: cover).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityLabel("Official template cover")
                        } else {
                            Button(loadingCover ? "Loading cover…" : "Load official cover", systemImage: "photo") { loadCover(coverURL) }.disabled(loadingCover)
                        }
                        if !imageNotice.isEmpty { Text(imageNotice).font(.caption) }
                    }
                    if let videoURL = CatalogTrust.publicMediaURL(template.previewVideoUrl) {
                        Button("Open official preview video", systemImage: "play.rectangle") { openURL(videoURL) }
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        if let author = template.author { LabeledContent("Author", value: author) }
                        if let count = template.nodeCount { LabeledContent("Nodes", value: "\(count)") }
                        if let count = template.canvasCount { LabeledContent("Canvases", value: "\(count)") }
                        if let duration = template.durationLabel { LabeledContent("Duration", value: duration) }
                        if let episodes = template.episodesLabel { LabeledContent("Episodes", value: episodes) }
                        if let mode = template.workflowMode { LabeledContent("Workflow", value: mode) }
                        if let cost = template.estCost { LabeledContent("Catalog estimate", value: cost) }
                        if !template.tags.isEmpty { Text("Tags: " + template.tags.joined(separator: ", ")).font(.caption) }
                        if let models = template.models, !models.isEmpty { Text("Models: " + models.joined(separator: ", ")).font(.caption) }
                    }.card()
                    if let beats = template.beats, !beats.isEmpty {
                        Text("Production beats").font(.headline)
                        ForEach(Array(beats.enumerated()), id: \.offset) { _, beat in
                            VStack(alignment: .leading, spacing: 5) {
                                Text([beat.time, beat.title].compactMap { $0 }.joined(separator: " · ")).font(.headline)
                                Text(beat.description).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).card()
                        }
                    }
                    TextField("Optional project name", text: $projectName).textFieldStyle(.roundedBorder)
                    Button("Create remote project", systemImage: "plus.circle.fill") { confirm = true }
                        .buttonStyle(.borderedProminent).disabled(!canCreate)
                    Text("Creates a template project on the configured engine; it does not automatically run a generation job. You can download the project after creation.").font(.caption).foregroundStyle(.secondary)
                }.padding(16)
            }
            .navigationTitle("Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Create a new project from this template on the configured private engine?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Create project") { create(projectName) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
    private func loadCover(_ url: URL) {
        loadingCover = true
        imageNotice = ""
        Task { @MainActor in
            defer { loadingCover = false }
            do {
                let (temp, response) = try await EngineClient.session.download(from: url)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      http.mimeType?.hasPrefix("image/") == true else { throw StudioError.message("Official cover unavailable") }
                let size = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...12_000_000).contains(size), let image = UIImage(contentsOfFile: temp.path),
                      image.size.width * image.size.height < 40_000_000 else { throw StudioError.message("Cover too large or invalid") }
                cover = image
            } catch { imageNotice = error.localizedDescription }
        }
    }
}

private struct CustomTemplateForm: View {
    @Environment(\.dismiss) private var dismiss
    let client: EngineClient
    let project: StudioProject
    let saved: () -> Void
    @State private var name = ""
    @State private var description = ""
    @State private var tags = ""
    @State private var busy = false
    @State private var notice = ""
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Custom template") {
                    TextField("Template name", text: $name)
                    TextField("Description", text: $description, axis: .vertical)
                    TextField("Tags, comma-separated", text: $tags)
                }
                Section {
                    Text("Exports the current canvas's reusable node instructions and connections (\(project.active.nodes.count) nodes). Generated assets, take history, output text, timelines and stage data are excluded. Review node prompts before sending them to your private engine.").font(.caption).foregroundStyle(.secondary)
                    if !notice.isEmpty { Text(notice).font(.caption) }
                    if busy { ProgressView() }
                }
            }.navigationTitle("Custom workflow")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { confirm = true }.disabled(busy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || project.active.nodes.isEmpty) }
                }
                .confirmationDialog("Store the current canvas's reusable instructions on your private engine?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Save template") { save() }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }
    private func save() {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let labels = tags.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                _ = try await client.saveNativeTemplate(name: name, description: description, canvas: project.active, aspectRatio: project.meta.aspectRatio, tags: labels)
                saved()
            } catch { notice = error.localizedDescription }
        }
    }
}
