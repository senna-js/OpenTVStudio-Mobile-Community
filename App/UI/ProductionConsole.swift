import SwiftUI
import UIKit

struct ProductionOperation:Identifiable {
    var id:String{method+" "+path}
    let title:String;let method:String;let path:String;let starter:String
    var isRead:Bool{method=="GET"}
    var keys:[String]{path.split(separator:"/").filter{$0.hasPrefix(":")}.map{String($0.dropFirst())}}
    static let all:[Self]=[
        .init(title:"Remake capabilities",method:"GET",path:"/api/remake/capabilities",starter:"{}"),
        .init(title:"Reference samples",method:"GET",path:"/api/remake/samples",starter:"{}"),
        .init(title:"Casting library",method:"GET",path:"/api/remake/library",starter:"{}"),
        .init(title:"Adaptation sessions",method:"GET",path:"/api/remake/adapt/sessions",starter:"{}"),
        .init(title:"Analyze a story or authorized video",method:"POST",path:"/api/remake/adapt/analyze",starter:"{\"storyText\": \"\", \"aspectRatio\": \"9:16\"}"),
        .init(title:"Open analysis",method:"GET",path:"/api/remake/adapt/:analysisId",starter:"{}"),
        .init(title:"Generate casting",method:"POST",path:"/api/remake/cast/generate",starter:"{\"description\": \"\", \"aspectRatio\": \"9:16\"}"),
        .init(title:"Reuse lookup",method:"POST",path:"/api/remake/adapt/lookup",starter:"{\"storyText\": \"\"}"),
        .init(title:"Regenerate suggestions",method:"POST",path:"/api/remake/adapt/:analysisId/regenerate-suggestions",starter:"{\"preferenceHint\": \"\"}"),
        .init(title:"Duplicate adaptation run",method:"POST",path:"/api/remake/adapt/:analysisId/runs/:runId/duplicate",starter:"{}"),
        .init(title:"Draft adaptation script",method:"POST",path:"/api/remake/adapt/draft-script",starter:"{\"analysisId\": \"\", \"customDirection\": \"\", \"shotCount\": \"auto\"}"),
        .init(title:"Revise shot",method:"POST",path:"/api/remake/adapt/revise-shot",starter:"{\"analysisId\":\"\",\"runId\":\"\",\"index\":1,\"note\":\"\"}"),
        .init(title:"Replan adaptation",method:"POST",path:"/api/remake/adapt/replan",starter:"{}"),
        .init(title:"Save adaptation draft",method:"PATCH",path:"/api/remake/adapt/:analysisId/draft",starter:"{}"),
        .init(title:"Build adaptation workflow",method:"POST",path:"/api/remake/adapt/build-workflow",starter:"{}"),
        .init(title:"Interactive story templates",method:"GET",path:"/api/interactive/templates",starter:"{}"),
        .init(title:"All interactive stories",method:"GET",path:"/api/interactive/stories",starter:"{}"),
        .init(title:"Project interactive stories",method:"GET",path:"/api/projects/:projectId/interactive",starter:"{}"),
        .init(title:"Create interactive story",method:"POST",path:"/api/projects/:projectId/interactive",starter:"{}"),
        .init(title:"Import canvas to interactive story",method:"POST",path:"/api/projects/:projectId/interactive/import-canvas",starter:"{\"canvasId\":\"\"}"),
        .init(title:"Import interactive manifest",method:"POST",path:"/api/projects/:projectId/interactive/import-manifest",starter:"{}"),
        .init(title:"Read interactive story",method:"GET",path:"/api/projects/:projectId/interactive/:storyId",starter:"{}"),
        .init(title:"Update interactive story",method:"PUT",path:"/api/projects/:projectId/interactive/:storyId",starter:"{}"),
        .init(title:"Validate interactive story",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/validate",starter:"{}"),
        .init(title:"Simulate story",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/simulate",starter:"{}"),
        .init(title:"Generate interactive node",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/generate-node",starter:"{\"nodeId\":\"\"}"),
        .init(title:"Batch generate media",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/generate-batch",starter:"{}"),
        .init(title:"Render interactive videos",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/render-videos",starter:"{}"),
        .init(title:"Swap interactive media",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/swap-media",starter:"{\"nodeId\":\"\",\"media\":{}}"),
        .init(title:"Revert interactive media",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/revert-media",starter:"{\"nodeId\":\"\"}"),
        .init(title:"Fix node timing",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/fix-timing",starter:"{\"nodeId\":\"\"}"),
        .init(title:"Link interactive node to canvas",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/canvas-link",starter:"{}"),
        .init(title:"Sync interactive media from canvas",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/canvas-sync",starter:"{}"),
        .init(title:"Export interactive story",method:"POST",path:"/api/projects/:projectId/interactive/:storyId/export",starter:"{}"),
        .init(title:"Material presets",method:"GET",path:"/api/materials",starter:"{}"),
        .init(title:"Create material preset",method:"POST",path:"/api/materials",starter:"{}"),
        .init(title:"Usage analytics",method:"GET",path:"/api/analytics/usage",starter:"{}"),
        .init(title:"Agent roster",method:"GET",path:"/api/agents",starter:"{}"),
        .init(title:"Agent task list",method:"GET",path:"/api/agent/tasks",starter:"{}"),
        .init(title:"Local H3 server logs",method:"GET",path:"/api/local-h3/logs",starter:"{}"),
        .init(title:"Server account status",method:"GET",path:"/api/account/status",starter:"{}"),
        .init(title:"Estimate model cost",method:"POST",path:"/api/models/estimate",starter:"{}")
    ]
    func resolved(_ bindings:[String:String])throws->String{
        var result=path
        for key in keys {
            guard let value=bindings[key],!value.isEmpty,Disk.safe(value),!value.contains("/"),value.range(of:"^[A-Za-z0-9_.-]+$",options:.regularExpression) != nil else{throw StudioError.message("Enter valid "+key)}
            result=result.replacingOccurrences(of:":"+key,with:value)
        }
        return result
    }
}
struct ProductionConsole:View {
    @Environment(\.dismiss) var dismiss
    let client:EngineClient
    let initialProjectID:String?
    @State private var search=""
    @State private var selected:ProductionOperation?
    var body:some View{NavigationStack{List{
        Section{Text("Advanced upstream API controls for production modes not available offline. Some endpoints require complete JSON arguments from upstream's schema. No operation runs automatically.").font(.caption).foregroundStyle(.secondary);Link("OpenTV source and API documentation",destination:URL(string:"https://github.com/nexu-io/opentv")!)}
        Section("Production operations"){ForEach(ProductionOperation.all.filter{search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.path.localizedCaseInsensitiveContains(search)}){op in Button{selected=op}label:{VStack(alignment:.leading,spacing:4){Text(op.title).font(.headline);Text(op.method+" "+op.path).font(.caption2.monospaced()).foregroundStyle(Theme.accent)}}}}
    }.searchable(text:$search).navigationTitle("Production console").toolbar{Button("Done"){dismiss()}}.sheet(item:$selected){op in ProductionOperationForm(client:client,op:op,initialProjectID:initialProjectID)}}}
}
struct ProductionOperationForm:View {
    @Environment(\.dismiss) var dismiss
    let client:EngineClient;let op:ProductionOperation
    @State private var bindings:[String:String]
    @State private var payload:String
    @State private var result=""
    @State private var export:URL?
    @State private var busy=false
    @State private var confirmed=false
    init(client:EngineClient,op:ProductionOperation,initialProjectID:String?){
        self.client=client;self.op=op;_payload=State(initialValue:op.starter);_bindings=State(initialValue:initialProjectID.map{["projectId":$0]} ?? [:])
    }
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:12){
        Text(op.title).font(.title2.bold());Text(op.method+" "+op.path).font(.caption.monospaced()).foregroundStyle(Theme.accent)
        ForEach(op.keys,id:\.self){k in TextField(k,text:Binding(get:{bindings[k] ?? ""},set:{bindings[k]=$0})).autocorrectionDisabled().textInputAutocapitalization(.never).padding(10).background(Theme.panel,in:RoundedRectangle(cornerRadius:10))}
        if !op.isRead{Text("Request JSON").font(.headline);TextEditor(text:$payload).font(.system(.caption,design:.monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight:180).padding(8).background(Theme.panel,in:RoundedRectangle(cornerRadius:12));if op.path.contains("remake"){Text("Use only media that you own or have permission to analyze.").font(.caption).foregroundStyle(.secondary)}}
        Button(op.isRead ? "Read":"Review & submit"){confirmed=true}.buttonStyle(.borderedProminent).disabled(busy)
        if busy{ProgressView()}
        if let export{ShareLink(item:export){Label("Save exported file",systemImage:"square.and.arrow.up")}}
        if !result.isEmpty{Text(result).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).card()}
    }.padding(16)}.navigationTitle("Engine operation").navigationBarTitleDisplayMode(.inline).toolbar{Button("Done"){dismiss()}}
        .confirmationDialog(op.isRead ? "Read from your configured engine?":"Submit this operation? It can modify the remote project or use paid AI.",isPresented:$confirmed,titleVisibility:.visible){Button("Submit"){execute()};Button("Cancel",role:.cancel){}}
    }}
    func execute(){busy=true;result="";export=nil
        Task{@MainActor in defer{busy=false};do{
            let path=try op.resolved(bindings)
            let data=op.isRead ? nil:try JSONSerialization.data(withJSONObject:MCPJSON.arguments(payload))
            var r=try client.request(path,method:op.method,body:data);r.timeoutInterval=600
            if op.path.hasSuffix("/export"){
                let(file,response)=try await EngineClient.session.download(for:r);try client.check(response)
                let content=(response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Type") ?? ""
                let ext=content.contains("zip") ? "zip":content.contains("json") ? "json":content.contains("html") ? "html":"bin"
                let out=try Disk.temporary("OpenTV-interactive."+ext);try Disk.fm.moveItem(at:file,to:out);export=out;result="Export downloaded."
            }else{
                let(bytes,response)=try await EngineClient.session.data(for:r);try client.check(response)
                guard bytes.count<=16*1024*1024 else{throw StudioError.message("Response exceeded 16 MB")}
                let json=try JSONSerialization.jsonObject(with:bytes);result=String(MCPJSON.pretty(json).prefix(500_000))
            }
        }catch{result=error.localizedDescription}}
    }
}
