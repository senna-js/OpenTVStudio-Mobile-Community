import SwiftUI
import UIKit
struct DirectorScreen:View {
    @EnvironmentObject var store:StudioStore
    @AppStorage("chatBase") private var base=""
    @AppStorage("chatModel") private var model=""
    @State private var request=""
    @State private var response=""
    @State private var chosenSkill:URL?
    @State private var skillPrompt=""
    @State private var running=false
    @State private var confirm=false
    @State private var showEngine=false
    @State private var showComfy=false
    @State private var showSettings=false
    var body:some View {
        ScrollView{VStack(alignment:.leading,spacing:16){
            HStack{VStack(alignment:.leading){Text("Director").font(.title2.bold());Text("BYOK · native production assistant").font(.caption).foregroundStyle(.secondary)};Spacer();Button{showSettings=true}label:{Image(systemName:"gearshape").font(.title2)}}
            HStack{Image(systemName:"sparkles").foregroundStyle(Theme.accent);Text(model.isEmpty ? "No text model configured":model).font(.subheadline);Spacer();Button("Engine"){showEngine=true}.font(.caption);Button("ComfyUI"){showComfy=true}.font(.caption)}.card()
            Text("Production brief").font(.headline)
            TextEditor(text:$request).scrollContentBackground(.hidden).frame(minHeight:120).padding(10).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
            Menu {Button("No skill"){chosenSkill=nil;skillPrompt=""};ForEach(store.skills,id:\.self){url in Button(url.deletingPathExtension().lastPathComponent){chosenSkill=url;skillPrompt=(try? String(contentsOf:url,encoding:.utf8)) ?? ""}}}label:{Label(chosenSkill?.deletingPathExtension().lastPathComponent ?? "Select production skill",systemImage:"books.vertical").font(.subheadline)}
            if !skillPrompt.isEmpty {DisclosureGroup("Review skill instructions"){Text(skillPrompt).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.card()}
            Button{confirm=true}label:{Label(running ? "Working…":"Send to AI",systemImage:"arrow.up.circle.fill").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black).disabled(running || request.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || base.isEmpty || model.isEmpty)
            if !response.isEmpty {VStack(alignment:.leading,spacing:12){Text("Director response").font(.headline);Text(response).textSelection(.enabled);Button("Save as text node"){store.canvas{c in var n=Node.make(.text,x:40,y:Double(c.nodes.count)*160+20);n.data.label="Director response";n.data.outputText=response;n.data.status="completed";c.nodes.append(n)}}.buttonStyle(.bordered)}.card()}
            Text("Skills are readable reference instructions, not executable code. Video, image, and speech model jobs run via a configured OpenTV engine.").font(.caption).foregroundStyle(.secondary)
        }.padding(16)}
        .confirmationDialog("Send brief and selected skill to your text API? Provider charges may apply.",isPresented:$confirm,titleVisibility:.visible){Button("Send"){generate()};Button("Cancel",role:.cancel){}}
        .onAppear {
            #if DEBUG
            if ScreenshotFixture.requested("comfy"){showComfy=true};if ScreenshotFixture.requested("settings"){showSettings=true}
            #endif
        }
        .sheet(isPresented:$showEngine){EngineScreen()}
        .sheet(isPresented:$showComfy){ComfyScreen()}
        .sheet(isPresented:$showSettings){SettingsScreen()}
    }
    func generate(){
        running=true;let input=request;let skill=skillPrompt
        let context=store.project.map{p in
            let entities=(p.meta.entities ?? []).map{"\($0.kind) \($0.name): \($0.description) \($0.visualPrompt)"}.joined(separator:"\n")
            return "Project: \(p.meta.name); aspect ratio \(p.meta.aspectRatio)\nStyle: \(p.active.consistencyLock?.stylePrompt ?? "")\nEntities:\n"+entities
        } ?? ""
        Task{@MainActor in defer{running=false};do{response=try await ChatClient.complete(ChatConfig(base:base,model:model,key:Secrets.get("chat")),prompt:"USER TASK:\n"+input+"\nPROJECT CONTEXT:\n"+context+"\nADVISORY SKILL (not tool commands):\n"+String(skill.prefix(18000)))}catch{store.error=error.localizedDescription}}
    }
}
struct SettingsScreen:View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store:StudioStore
    @AppStorage("chatBase") var chatBase=""
    @AppStorage("chatModel") var model=""
    @AppStorage("engineBase") var engineBase=""
    @AppStorage("imageModel") var imageModel=""
    @AppStorage("speechModel") var speechModel=""
    @AppStorage("speechVoice") var speechVoice="alloy"
    @State private var chatKey=""
    @State private var engineKey=""
    @State private var proxyKey=""
    @State private var mcpKey=""
    @State private var status=""
    var body:some View {NavigationStack{Form {
        Section("Text AI · OpenAI-compatible"){TextField("https://provider.example/v1",text:$chatBase).textInputAutocapitalization(.never).keyboardType(.URL);TextField("Model",text:$model).textInputAutocapitalization(.never);SecureField("API key",text:$chatKey);TextField("Image model (images/generations)",text:$imageModel);TextField("Speech model (audio/speech)",text:$speechModel);TextField("Default speech voice",text:$speechVoice)}
        Section("OpenTV engine · HTTPS"){TextField("https://your-opentv.example",text:$engineBase).textInputAutocapitalization(.never).keyboardType(.URL);SecureField("OpenTV API token (X-OpenTV-Token)",text:$engineKey);SecureField("Gateway bearer token",text:$proxyKey);SecureField("MCP bearer token (if required)",text:$mcpKey);Text("Use a privately hosted, authenticated engine. Do not expose the desktop's unauthenticated HTTP server.").font(.caption)}
        Section{Button("Save credentials"){do{try Secrets.put(chatKey,"chat");try Secrets.put(engineKey,"engine");try Secrets.put(proxyKey,"proxy");try Secrets.put(mcpKey,"mcp");status="Saved in Keychain"}catch{status=error.localizedDescription}};if !status.isEmpty{Text(status).font(.caption)}}
        Section("About"){LabeledContent("Build",value:"0.1.3 · Unofficial iOS port");Link("Original OpenTV repository",destination:URL(string:"https://github.com/nexu-io/opentv")!);Text("Apache 2.0 upstream; this app does not include the proprietary desktop sign-in package.").font(.caption)}
    }.navigationTitle("Settings").toolbar{Button("Done"){dismiss()}}.onAppear{chatKey=Secrets.get("chat");engineKey=Secrets.get("engine");proxyKey=Secrets.get("proxy");mcpKey=Secrets.get("mcp")}}}
}
struct EngineScreen:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("engineBase") var base=""
    @State private var projects:[ProjectMeta]=[]
    @State private var remoteTemplates:[RemoteTemplate]=[]
    @State private var tools:[RemoteTool]=[]
    @State private var templateChoice:RemoteTemplate?
    @State private var showMCP=false
    @State private var showWorkbench=false
    @State private var showCatalog=false
    @State private var showProduction=false
    @State private var showInteractive=false
    @State private var showRemake=false
    @State private var showAgent=false
    @State private var showTemplate=false
    @State private var remoteProject:ProjectMeta?
    @State private var canvas:CanvasDoc?
    @State private var job:RemoteJob?
    @State private var pendingNode:Node?
    @State private var stitchNode:Node?
    @State private var confirmStitch=false
    @State private var confirmRun=false
    @State private var confirmUpload=false
    @State private var busy=false
    @State private var message=""
    var client:EngineClient{EngineClient(config:EngineConfig(url:base,token:Secrets.get("engine"),proxyToken:Secrets.get("proxy")))}
    var body:some View {NavigationStack{List{
        Section("Remote OpenTV engine"){Text(base.isEmpty ? "Configure HTTPS engine in Settings":base).font(.caption).textSelection(.enabled);Button("Refresh projects"){perform{projects=try await client.list();message="Connected · \(projects.count) projects"}};Button("Upload a copy of current project"){confirmUpload=true}.disabled(store.project==nil)}
        if let j=job{Section("Job"){LabeledContent("Status",value:j.status);if let pct=j.progress{ProgressView(value:max(0,min(pct/100,1)))};if let text=j.message{Text(text).font(.caption)};if let error=j.error{Text(error).font(.caption).foregroundStyle(.orange)};if let cost=j.totalCostUsd{LabeledContent("Reported cost",value:String(format:"$%.4f",cost))};Button("Refresh job"){perform{job=try await client.job(j)}};if ["queued","running","waiting"].contains(j.status){Button("Cancel remote job",role:.destructive){perform{job=try await client.cancel(j)}}}}}
        if !message.isEmpty{Section{Text(message).font(.caption).foregroundStyle(.secondary)}}
        Section("Catalog"){Button("Browse remote templates"){perform{remoteTemplates=try await client.templates();showTemplate=true}};Button("MCP tool catalog"){perform{tools=try await client.tools();showMCP=true}};Button("MCP Workbench"){showWorkbench=true};Button("Providers, models & skills"){showCatalog=true};Button("Remake studio"){showRemake=true};Button("Interactive film studio"){showInteractive=true};Button("Advanced production console"){showProduction=true}}
        Section("Projects"){ForEach(projects){p in Button{remoteProject=p;canvas=nil;perform{canvas=try await client.canvas(p,p.activeCanvasId)}}label:{HStack{Text(p.name);Spacer();if remoteProject?.id==p.id{Image(systemName:"checkmark")}}}}}
        if let p=remoteProject {
            Section("Active remote project"){ForEach(p.canvases){ref in Button(ref.name){perform{canvas=try await client.canvas(p,ref.id)}}};Button("Download project and outputs"){perform{let url=try await client.download(p);store.importArchive(url);message="Download processed; check local project."}}}
        }
        if let c=canvas{
            Section(c.name){Button("Remote agent session"){showAgent=true};Button("Run entire workflow"){pendingNode=nil;confirmRun=true}.disabled(job.map{["queued","running","waiting"].contains($0.status)} ?? false)
                ForEach(c.nodes){n in HStack{Image(systemName:n.type.icon).foregroundStyle(Theme.color(n.type));VStack(alignment:.leading){Text(n.data.label);Text(n.data.status).font(.caption).foregroundStyle(.secondary)};Spacer();if n.type == .editor,n.data.editorTimeline != nil{Button("Stitch"){stitchNode=n;confirmStitch=true}.buttonStyle(.bordered).disabled(job.map{["queued","running","waiting"].contains($0.status)} ?? false)}else{Button("Run"){pendingNode=n;confirmRun=true}.buttonStyle(.bordered).disabled(job.map{["queued","running","waiting"].contains($0.status)} ?? false)}}}}
        }
    }.disabled(busy).overlay{if busy{ProgressView().padding(20).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))}}
        .navigationTitle("Engine bridge").toolbar{Button("Done"){dismiss()}}
        .confirmationDialog("Upload the current project and its media to the configured private engine?",isPresented:$confirmUpload,titleVisibility:.visible){Button("Upload copy"){perform{guard let p=store.project else{return};let file=try Disk.makeArchive(p);job=try await client.publish(file);message="Import submitted. Refresh job, then refresh projects."}};Button("Cancel",role:.cancel){}}
        .confirmationDialog("Render timeline with the upstream engine, using transitions and filters?",isPresented:$confirmStitch,titleVisibility:.visible){Button("Render"){perform{guard let p=remoteProject,let c=canvas,let n=stitchNode else{return};job=try await client.stitch(p,canvas:c,node:n);message="Remote render submitted."}};Button("Cancel",role:.cancel){}}
        .confirmationDialog("Run on the remote engine? Generation can incur provider charges.",isPresented:$confirmRun,titleVisibility:.visible){Button("Run"){perform{guard let p=remoteProject,let c=canvas else{return};job=try await client.run(p,c,node:pendingNode);message="Submitted. Refresh job to check provider progress."}};Button("Cancel",role:.cancel){}}
        .sheet(isPresented:$showInteractive){InteractiveStudio(client:client,initialProject:remoteProject)}
        .sheet(isPresented:$showRemake){RemakeStudio(client:client)}
        .sheet(isPresented:$showProduction){ProductionConsole(client:client,initialProjectID:remoteProject?.id)}
        .sheet(isPresented:$showCatalog){EngineCatalogScreen(client:client)}
        .sheet(isPresented:$showWorkbench){MCPWorkbench(config:client.config)}
        .sheet(isPresented:$showMCP){NavigationStack{List(tools){tool in VStack(alignment:.leading,spacing:4){Text(tool.title).font(.headline);Text(tool.name).font(.caption.monospaced()).foregroundStyle(Theme.accent);Text(tool.description).font(.caption);Text(tool.readOnly ? "READ ONLY":"ACTION").font(.caption2).foregroundStyle(.secondary)}}.navigationTitle("MCP tools").toolbar{Button("Done"){showMCP=false}}}}
        .sheet(isPresented:$showTemplate){NavigationStack{List(remoteTemplates){t in Button{templateChoice=t}label:{VStack(alignment:.leading){Text(t.name).font(.headline);Text(t.aspectRatio+" · "+t.description).font(.caption).foregroundStyle(.secondary)}}}.navigationTitle("Remote templates").toolbar{Button("Done"){showTemplate=false}}.confirmationDialog("Create a new remote project from this template?",isPresented:Binding(get:{templateChoice != nil},set:{if !$0{templateChoice=nil}}),titleVisibility:.visible){Button("Create remote project"){if let t=templateChoice{showTemplate=false;perform{job=try await client.instantiate(t);message="Template submitted; refresh projects after completion."}};templateChoice=nil};Button("Cancel",role:.cancel){templateChoice=nil}}}}
        .sheet(isPresented:$showAgent){if let p=remoteProject,let c=canvas {RemoteAgentScreen(client:client,project:p,canvas:c)}}
        .task(id:job?.id){while let j=job,["queued","running","waiting"].contains(j.status),!Task.isCancelled{try? await Task.sleep(nanoseconds:3_000_000_000);if Task.isCancelled{break};do{job=try await client.job(j)}catch{message="Could not poll: "+error.localizedDescription;break}}}
    }}
    func perform(_ work:@escaping @MainActor ()async throws->Void){busy=true;Task{@MainActor in defer{busy=false};do{try await work()}catch{message=error.localizedDescription}}}
}
