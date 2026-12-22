import Foundation
import SwiftUI

struct MCPToolDescriptor:Identifiable {
    var id:String{name}
    let name:String
    let title:String
    let description:String
    let schema:[String:Any]
    let readOnly:Bool
    let destructive:Bool
    init?(_ json:[String:Any]){
        guard let name=json["name"] as? String,!name.isEmpty,let schema=json["inputSchema"] as? [String:Any] else{return nil}
        self.name=name;self.title=json["title"] as? String ?? name;self.description=json["description"] as? String ?? ""
        self.schema=schema
        let annotations=json["annotations"] as? [String:Any]
        readOnly=annotations?["readOnlyHint"] as? Bool ?? false
        destructive=annotations?["destructiveHint"] as? Bool ?? !readOnly
    }
    var schemaText:String{MCPJSON.pretty(schema)}
    var properties:[String:Any]{schema["properties"] as? [String:Any] ?? [:]}
    var required:[String]{schema["required"] as? [String] ?? []}
    var example:String {
        var value:[String:Any]=[:]
        for k in required {
            let spec=properties[k] as? [String:Any] ?? [:]
            if let e=spec["default"]{value[k]=e}
            else if let e=(spec["enum"] as? [Any])?.first{value[k]=e}
            else {
                switch spec["type"] as? String {
                case "integer","number":value[k]=0
                case "boolean":value[k]=false
                case "array":value[k]=[Any]()
                case "object":value[k]=[String:Any]()
                default:value[k]=""
                }
            }
        }
        return MCPJSON.pretty(value)
    }
}
enum MCPJSON {
    static func pretty(_ object:Any)->String{
        guard JSONSerialization.isValidJSONObject(object),
              let d=try? JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys]),
              let s=String(data:d,encoding:.utf8)else{return "Invalid JSON"}
        return s
    }
    static func arguments(_ value:String)throws->[String:Any]{
        let data=Data(value.utf8)
        guard data.count <= 1_500_000,let dict=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw StudioError.message("Arguments must be a JSON object under 1.5 MB")}
        return dict
    }
}
struct MCPResource:Identifiable {
    var id:String{uri}
    let uri:String;let title:String;let description:String
    init?(_ json:[String:Any]){
        guard let uri=json["uri"] as? String else{return nil}
        self.uri=uri;title=json["title"] as? String ?? json["name"] as? String ?? uri;description=json["description"] as? String ?? ""
    }
}
@MainActor final class MCPClient:ObservableObject {
    let base:EngineClient
    let token:String
    private var sessionID:String?
    private var protocolVersion="2025-11-25"
    private var sequence=0
    @Published private(set) var tools:[MCPToolDescriptor]=[]
    @Published private(set) var resources:[MCPResource]=[]
    @Published private(set) var connected=false
    init(_ config:EngineConfig,token:String){base=EngineClient(config:config);self.token=token}
    func connect() async throws{
        sessionID=nil;connected=false
        let result=try await rpc("initialize",params:["protocolVersion":protocolVersion,"capabilities":[String:Any](),"clientInfo":["name":"OpenTVStudioMobile","version":"0.1.1"]])
        if let version=result["protocolVersion"] as? String{
            guard ["2025-11-25","2025-06-18","2025-03-26","2024-11-05"].contains(version)else{throw StudioError.message("Unsupported MCP version")}
            protocolVersion=version
        }
        _ = try await rpc("notifications/initialized",params:[:],notification:true)
        try await refresh()
        connected=true
    }
    func refresh()async throws {
        var cursor:String?;var all:[MCPToolDescriptor]=[];var seen=Set<String>();var pages=0;var cursors=Set<String>()
        repeat{
            pages+=1;guard pages<=20 else{throw StudioError.message("Too many MCP catalog pages")}
            if let cursor, !cursors.insert(cursor).inserted{throw StudioError.message("Repeated MCP catalog cursor")}
            let response=try await rpc("tools/list",params:cursor.map{["cursor":$0]} ?? [:])
            let page=(response["tools"] as? [[String:Any]] ?? []).compactMap(MCPToolDescriptor.init)
            for t in page where seen.insert(t.name).inserted{all.append(t)}
            cursor=response["nextCursor"] as? String
            guard all.count<=500 else{throw StudioError.message("MCP catalog too large")}
        }while cursor != nil && all.count<500
        tools=all.sorted{$0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending}
        let r=try await rpc("resources/list",params:[:])
        resources=(r["resources"] as? [[String:Any]] ?? []).compactMap(MCPResource.init)
    }
    func invoke(_ tool:MCPToolDescriptor,arguments:String)async throws->String{
        guard connected,tools.contains(where:{$0.name==tool.name})else{throw StudioError.message("Reconnect to engine")}
        let args=try MCPJSON.arguments(arguments)
        for field in tool.required{
            guard let value=args[field],!(value is NSNull),(value as? String)?.isEmpty != true else{throw StudioError.message("Required argument: "+field)}
        }
        let result=try await rpc("tools/call",params:["name":tool.name,"arguments":args],timeout:600)
        return MCPJSON.pretty(result)
    }
    func resource(_ r:MCPResource)async throws->String{
        guard connected,resources.contains(where:{$0.uri==r.uri})else{throw StudioError.message("Resource not listed")}
        return MCPJSON.pretty(try await rpc("resources/read",params:["uri":r.uri]))
    }
    private func rpc(_ method:String,params:[String:Any],notification:Bool=false,timeout:Double=90)async throws->[String:Any]{
        var data:[String:Any]=["jsonrpc":"2.0","method":method,"params":params]
        sequence+=1
        let id=sequence
        if !notification{data["id"]=id}
        var request=try base.request("/mcp",method:"POST",body:JSONSerialization.data(withJSONObject:data))
        request.timeoutInterval=timeout
        request.setValue("application/json, text/event-stream",forHTTPHeaderField:"Accept")
        if method != "initialize"{request.setValue(protocolVersion,forHTTPHeaderField:"MCP-Protocol-Version")}
        if let sessionID{request.setValue(sessionID,forHTTPHeaderField:"Mcp-Session-Id")}
        if !token.isEmpty {
            request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
            if !base.config.proxyToken.isEmpty{request.setValue(base.config.proxyToken,forHTTPHeaderField:"X-OpenTV-Gateway-Token")}
        }
        let (bytes,response)=try await EngineClient.session.data(for:request)
        try base.check(response)
        guard let http=response as? HTTPURLResponse else{throw StudioError.message("Invalid MCP response")}
        if let sid=http.value(forHTTPHeaderField:"Mcp-Session-Id"),!sid.isEmpty{sessionID=sid}
        if notification{return [:]}
        guard bytes.count<=16*1024*1024 else{throw StudioError.message("MCP response too large")}
        let raw=try Self.decodeResponse(bytes,contentType:http.value(forHTTPHeaderField:"Content-Type") ?? "",id:id)
        if let error=raw["error"] as? [String:Any]{throw StudioError.message((error["message"] as? String ?? "RPC error").prefix(400).description)}
        guard let result=raw["result"] as? [String:Any] else{throw StudioError.message("Missing MCP result")}
        return result
    }
    static func decodeResponse(_ bytes:Data,contentType:String,id:Int)throws->[String:Any]{
        if contentType.contains("text/event-stream"){
            for line in String(decoding:bytes,as:UTF8.self).split(separator:"\n") where line.hasPrefix("data:"){
                let payload=Data(String(line.dropFirst(5)).trimmingCharacters(in:.whitespaces).utf8)
                if let json=(try? JSONSerialization.jsonObject(with:payload)) as? [String:Any],json["id"] as? Int==id{return json}
            }
        }else if let json=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],json["id"] as? Int==id{return json}
        throw StudioError.message("Invalid or mismatched MCP reply")
    }
}
