import SwiftUI
import UIKit

@MainActor struct MCPWorkbench:View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var mcp:MCPClient
    @State private var query=""
    @State private var notice=""
    @State private var busy=false
    @State private var selection:MCPToolDescriptor?
    @State private var resourceSelection:MCPResource?
    @State private var result=""
    @State private var showResource=false
    init(config:EngineConfig,bearer:String?=nil){_mcp=StateObject(wrappedValue:MCPClient(config,token:bearer ?? Secrets.get("mcp")))}
    var body:some View{NavigationStack{
        List{
            Section("Live upstream tool protocol"){
                Label(mcp.connected ? "Connected · \(mcp.tools.count) tools":"Disconnected",systemImage:mcp.connected ? "checkmark.circle.fill":"antenna.radiowaves.left.and.right").foregroundStyle(mcp.connected ? Theme.accent:.secondary)
                Button(mcp.connected ? "Refresh catalog":"Connect MCP"){load()}
                if busy{ProgressView()}
                if !notice.isEmpty{Text(notice).font(.caption).foregroundStyle(.secondary)}
                Text("Requests use the configured private HTTPS engine. Tools may modify remote projects or incur costs; every action requires your confirmation.").font(.caption)
            }
            Section("Tools"){
                ForEach(mcp.tools.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.title.localizedCaseInsensitiveContains(query)}){tool in
                    Button{selection=tool}label:{
                        VStack(alignment:.leading,spacing:4){HStack{Text(tool.title).font(.headline);Spacer();if !tool.readOnly{Image(systemName:tool.destructive ? "exclamationmark.triangle":"bolt.circle").foregroundStyle(.orange)}}
                            Text(tool.name).font(.caption2.monospaced()).foregroundStyle(Theme.accent)
                            Text(tool.description).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        }
                    }
                }
            }
            Section("Resources"){ForEach(mcp.resources.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)}){r in
                Button{resourceSelection=r;showResource=true}label:{VStack(alignment:.leading){Text(r.title);Text(r.uri).font(.caption2.monospaced()).foregroundStyle(.secondary)}}
            }}
        }.searchable(text:$query,prompt:"Search tools or resources").navigationTitle("MCP Workbench").toolbar{Button("Done"){dismiss()}}
        .sheet(item:$selection){tool in MCPToolForm(mcp:mcp,tool:tool)}
        .sheet(isPresented:$showResource){NavigationStack{ScrollView{Text(result.isEmpty ? "Loading resource…":result).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding()}.navigationTitle(resourceSelection?.title ?? "Resource").toolbar{Button("Done"){showResource=false}}.task{guard let r=resourceSelection else{return};result="";do{result=String(try await mcp.resource(r).prefix(500_000))}catch{result=error.localizedDescription}}}}
    }}
    func load(){busy=true;Task{@MainActor in defer{busy=false};do{if mcp.connected{try await mcp.refresh()}else{try await mcp.connect()};notice=""}catch{notice=error.localizedDescription}}}
}
@MainActor struct MCPToolForm:View {
    @Environment(\.dismiss) var dismiss
    @ObservedObject var mcp:MCPClient
    let tool:MCPToolDescriptor
    @State private var arguments:String
    @State private var result=""
    @State private var error=""
    @State private var confirm=false
    @State private var busy=false
    init(mcp:MCPClient,tool:MCPToolDescriptor){self.mcp=mcp;self.tool=tool;_arguments=State(initialValue:tool.example)}
    var body:some View {NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
        Text(tool.title).font(.title2.bold());Text(tool.name).font(.caption.monospaced()).foregroundStyle(Theme.accent);Text(tool.description).font(.subheadline)
        DisclosureGroup("Input schema"){Text(tool.schemaText).font(.caption.monospaced()).textSelection(.enabled)}
        Text("JSON arguments").font(.headline)
        TextEditor(text:$arguments).font(.system(.caption,design:.monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight:180).padding(8).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
        HStack{Button("Reset arguments"){arguments=tool.example};Spacer();Button(tool.readOnly ? "Read result":"Review & execute"){confirm=true}.buttonStyle(.borderedProminent).disabled(busy)}
        if busy{ProgressView("Waiting for engine")}
        if !error.isEmpty{Text(error).foregroundStyle(.orange).font(.caption)}
        if !result.isEmpty{Text("Engine response").font(.headline);Text(result).font(.caption.monospaced()).textSelection(.enabled).card()}
    }.padding(16)}.navigationTitle("Tool").navigationBarTitleDisplayMode(.inline).toolbar{Button("Done"){dismiss()}}
        .confirmationDialog(tool.readOnly ? "Read the declared data from your engine?" : "Execute this remote operation? It can change your server or incur provider charges.",isPresented:$confirm,titleVisibility:.visible){Button("Execute",role:tool.destructive ? .destructive:nil){execute()};Button("Cancel",role:.cancel){}}
    }}
    func execute(){busy=true;error="";result="";let input=arguments
        Task{@MainActor in defer{busy=false};do{let r=try await mcp.invoke(tool,arguments:input);result=r.count>500_000 ? String(r.prefix(500_000))+"\n… [display truncated]":r}catch{self.error=error.localizedDescription}}
    }
}
