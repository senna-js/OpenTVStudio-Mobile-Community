import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct ComfyScreen:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("comfyBase") private var base=""
    @AppStorage("comfyMCPBase") private var mcpBase=""
    @State private var mcpToken=""
    @State private var openMCP=false
    @State private var token=""
    @State private var workflow=""
    @State private var promptID=""
    @State private var clientID=UID()
    @State private var status=""
    @State private var outputs:[ComfyOutput]=[]
    @State private var busy=false
    @State private var showImport=false
    @State private var confirm=false
    @State private var confirmCancel=false
    @State private var selectedOutput:ComfyOutput?
    @State private var downloaded:URL?
    @State private var completed=false
    var client:ComfyClient{ComfyClient(base:base,token:Secrets.get("comfy"))}
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
        Text("ComfyUI").font(.largeTitle.bold());Text("Bring your own GPU · native remote workspace").font(.caption).foregroundStyle(Theme.accent)
        VStack(alignment:.leading,spacing:10){TextField("Private HTTPS server URL",text:$base).keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never).padding(8).background(Theme.bg,in:RoundedRectangle(cornerRadius:8))
            SecureField("Gateway bearer token",text:$token).padding(8).background(Theme.bg,in:RoundedRectangle(cornerRadius:8))
            HStack{Button("Save credential"){do{try Secrets.put(token,"comfy");status="Credential saved"}catch{status=error.localizedDescription}};Spacer();Button("Test connection"){run{let stats=try await client.stats();let devices=stats.objects("devices");status=devices.isEmpty ? "Connected":devices.map{$0.string("name","Device")}.joined(separator:" · ")}}}
            Text("Use a private, authenticated HTTPS gateway. Python, custom nodes, models and GPU stay on your server.").font(.caption).foregroundStyle(.secondary)
        }.card()
        VStack(alignment:.leading,spacing:8){Text("Optional Comfy MCP").font(.headline)
            TextField("HTTPS MCP base (without /mcp)",text:$mcpBase).keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
            SecureField("MCP bearer token",text:$mcpToken)
            HStack{Button("Save MCP credential"){do{try Secrets.put(mcpToken,"comfyMcp");status="MCP credential saved"}catch{status=error.localizedDescription}};Spacer();Button("Open workbench"){openMCP=true}.disabled(mcpBase.isEmpty)}
            Text("Use a separate Streamable HTTP MCP endpoint for Comfy tools. A documentation-only MCP does not render images or video.").font(.caption).foregroundStyle(.secondary)
        }.card()
        HStack{Text("Workflow API JSON").font(.headline);Spacer();Button("Import",systemImage:"folder"){showImport=true}}
        TextEditor(text:$workflow).font(.system(.caption,design:.monospaced)).frame(minHeight:190).scrollContentBackground(.hidden).padding(8).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
        Text("Export the API version from ComfyUI. The graphical editor JSON is not executable.").font(.caption).foregroundStyle(.secondary)
        Button("Queue workflow",systemImage:"play.fill"){confirm=true}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black).disabled(busy || workflow.isEmpty || (!promptID.isEmpty && !completed))
        if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
        if !promptID.isEmpty{
            Text("Job ID: "+promptID).font(.caption.monospaced()).textSelection(.enabled)
            HStack{Button("Refresh job"){run{try await inspect()}};Button("Remove queued job",role:.destructive){confirmCancel=true}.disabled(completed)}
        }
        Text("Outputs").font(.headline)
        ForEach(outputs){o in HStack{VStack(alignment:.leading){Text(o.filename).lineLimit(1);Text(o.type).font(.caption2).foregroundStyle(.secondary)};Spacer();Button("Download"){run{let p=try await client.file(o);downloaded=p;selectedOutput=o;status="Downloaded locally"}}.buttonStyle(.bordered)}.card()}
        if let downloaded{
            if ["png","jpg","jpeg","webp"].contains(downloaded.pathExtension.lowercased()),let pic=UIImage(contentsOfFile:downloaded.path){Image(uiImage:pic).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:12))}
            else if ["mov","mp4","m4v","mp3","wav"].contains(downloaded.pathExtension.lowercased()){VideoPlayer(player:AVPlayer(url:downloaded)).frame(height:220)}
            HStack{ShareLink(item:downloaded){Label("Share",systemImage:"square.and.arrow.up")};if store.project != nil && ["image","video","audio"].contains(Disk.kind(downloaded)){Button("Add to project"){Task{await store.importMedia([downloaded]);status="Import requested; check Assets."}}}}
        }
    }.padding(16)}.navigationTitle("Comfy workspace").navigationBarTitleDisplayMode(.inline).toolbar{Button("Done"){dismiss()}}
        .onAppear{token=Secrets.get("comfy");mcpToken=Secrets.get("comfyMcp")}
        .sheet(isPresented:$openMCP){MCPWorkbench(config:EngineConfig(url:mcpBase,token:"",proxyToken:""),bearer:Secrets.get("comfyMcp"))}
        .fileImporter(isPresented:$showImport,allowedContentTypes:[.json],allowsMultipleSelection:false){r in if case .success(let urls)=r,let u=urls.first{let access=u.startAccessingSecurityScopedResource();defer{if access{u.stopAccessingSecurityScopedResource()}};do{guard (try u.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=1_500_000 else{throw StudioError.message("Workflow exceeds 1.5 MB")};workflow=try String(contentsOf:u,encoding:.utf8);_ = try ComfyClient.workflow(workflow);status="API workflow loaded"}catch{status=error.localizedDescription}}}
        .confirmationDialog("Run this workflow on your ComfyUI server? Trusted installed custom nodes may consume GPU resources or paid API credits.",isPresented:$confirm,titleVisibility:.visible){Button("Queue"){run{let graph=try ComfyClient.workflow(workflow);outputs=[];downloaded=nil;completed=false;promptID=try await client.submit(graph,clientID:clientID);status="Queued"}};Button("Cancel",role:.cancel){}}
        .confirmationDialog("Remove only this job if it is still queued?",isPresented:$confirmCancel,titleVisibility:.visible){Button("Remove queued job",role:.destructive){run{try await client.cancelQueued(promptID);status="Queue deletion requested. Running jobs are not interrupted. Check the server before resubmitting."}};Button("Cancel",role:.cancel){}}
        .task(id:promptID){guard !promptID.isEmpty else{return};while !Task.isCancelled && !completed{try? await Task.sleep(nanoseconds:4_000_000_000);if Task.isCancelled{break};do{try await inspect()}catch{status=error.localizedDescription;break}}}
    }}
    func inspect()async throws{let row=try await client.history(promptID);if row.isEmpty{status="Waiting in queue or processing";return};outputs=ComfyClient.outputs(row);let info=row.object("status");let state=info.string("status_str","result available");status=state+" · \(outputs.count) outputs";completed=(info["completed"] as? Bool == true) || state=="error" || !outputs.isEmpty}
    func run(_ closure:@escaping @MainActor ()async throws->Void){busy=true;Task{@MainActor in defer{busy=false};do{try await closure()}catch{status=error.localizedDescription}}}
}
