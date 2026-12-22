import Foundation
import Security
import SwiftUI

enum Secrets {
    static let service="OpenTVStudio.mobile"
    static func get(_ key:String)->String {
        let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:key,kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        var value:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value)==errSecSuccess,let data=value as? Data else{return ""}
        return String(decoding:data,as:UTF8.self)
    }
    static func put(_ value:String,_ key:String)throws {
        let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:key]
        if value.isEmpty {let result=SecItemDelete(query as CFDictionary);guard result==errSecSuccess || result==errSecItemNotFound else{throw StudioError.message("Keychain delete failed")};return}
        let data=Data(value.utf8)
        let status=SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status==errSecItemNotFound {
            var full=query;full[kSecValueData as String]=data;full[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(full as CFDictionary,nil)==errSecSuccess else{throw StudioError.message("Keychain save failed")}
        } else if status != errSecSuccess {throw StudioError.message("Keychain update failed")}
    }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
struct EngineConfig {
    var url:String;var token:String;var proxyToken:String
}
struct RemoteJob:Decodable,Identifiable {
    var id:String;var projectId:String;var status:String
    var progress:Double?;var message:String?;var error:String?;var totalCostUsd:Double?
}
struct JobEnvelope:Decodable {var job:RemoteJob}
struct RemoteList:Decodable {var projects:[ProjectMeta]}
struct RemoteCanvas:Decodable {var canvas:CanvasDoc}
struct EngineClient {
    let config:EngineConfig
    static let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
    func address(_ path:String,query:[URLQueryItem]=[])throws->URL {
        guard var c=URLComponents(string:config.url.trimmingCharacters(in:.whitespacesAndNewlines)),c.scheme=="https",c.host != nil,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil else {throw StudioError.message("Use a trusted HTTPS OpenTV server URL")}
        let existing=c.path.hasSuffix("/") ? String(c.path.dropLast()):c.path
        c.path=existing+path;c.queryItems=query.isEmpty ? nil:query
        guard let u=c.url else{throw StudioError.message("Invalid engine URL")};return u
    }
    func request(_ path:String,method:String="GET",body:Data?=nil,contentType:String="application/json",query:[URLQueryItem]=[])throws->URLRequest {
        var r=URLRequest(url:try address(path,query:query));r.httpMethod=method;r.httpBody=body;r.timeoutInterval=90
        if !config.token.isEmpty{r.setValue(config.token,forHTTPHeaderField:"X-OpenTV-Token")}
        if !config.proxyToken.isEmpty{r.setValue("Bearer "+config.proxyToken,forHTTPHeaderField:"Authorization")}
        if body != nil{r.setValue(contentType,forHTTPHeaderField:"Content-Type")};return r
    }
    func check(_ response:URLResponse)throws {
        guard let h=response as? HTTPURLResponse,(200..<300).contains(h.statusCode) else{throw StudioError.message("Engine HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0). Check server authentication.")}
    }
    func decode<T:Decodable>(_ type:T.Type,_ request:URLRequest) async throws -> T {
        let(d,r)=try await Self.session.data(for:request);try check(r)
        return try JSONDecoder().decode(type,from:d)
    }
    func list() async throws -> [ProjectMeta] {try await decode(RemoteList.self,request("/api/projects")).projects}
    func publish(_ url:URL) async throws -> RemoteJob {
        let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size<=512*1024*1024 else{throw StudioError.message("Archive exceeds 512 MB")}
        var r=try request("/api/projects/import",method:"POST");r.setValue("application/zip",forHTTPHeaderField:"Content-Type")
        let(d,response)=try await Self.session.upload(for:r,fromFile:url);try check(response)
        return try JSONDecoder().decode(JobEnvelope.self,from:d).job
    }
    func run(_ p:ProjectMeta,_ canvas:CanvasDoc,node:Node?) async throws -> RemoteJob {
        guard Disk.safe(p.id),Disk.safe(canvas.id),node == nil || Disk.safe(node!.id),
              !p.id.contains("/"),!canvas.id.contains("/"),node?.id.contains("/") != true else{throw StudioError.message("Invalid engine identifiers")}
        let tail=node.map{"/nodes/\($0.id)/run"} ?? "/run"
        let body: [String:Any] = node == nil ? ["all":true,"stopOnError":true,"concurrency":1,"idempotencyKey":UID()] : ["idempotencyKey":UID()]
        return try await decode(JobEnvelope.self,request("/api/projects/\(p.id)/canvases/\(canvas.id)"+tail,method:"POST",body:try JSONSerialization.data(withJSONObject:body))).job
    }
    func canvas(_ p:ProjectMeta,_ id:String)async throws->CanvasDoc {
        guard !p.id.contains("/"),!id.contains("/"),Disk.safe(p.id),Disk.safe(id) else{throw StudioError.message("Invalid identifiers")}
        return try await decode(RemoteCanvas.self,request("/api/projects/\(p.id)/canvases/\(id)")).canvas
    }
    func job(_ j:RemoteJob)async throws->RemoteJob {
        guard Disk.safe(j.id),!j.id.contains("/") else{throw StudioError.message("Invalid job")}
        return try await decode(JobEnvelope.self,request("/api/jobs/\(j.id)",query:[.init(name:"projectId",value:j.projectId)])).job
    }
    func cancel(_ j:RemoteJob)async throws->RemoteJob {
        guard Disk.safe(j.id),!j.id.contains("/") else{throw StudioError.message("Invalid job")}
        let r=try request("/api/jobs/\(j.id)/cancel",method:"POST",body:Data("{}".utf8),query:[.init(name:"projectId",value:j.projectId)])
        return try await decode(JobEnvelope.self,r).job
    }
    func download(_ p:ProjectMeta)async throws->URL {
        guard Disk.safe(p.id),!p.id.contains("/") else{throw StudioError.message("Invalid project identifier")}
        let r=try request("/api/projects/\(p.id)/export",query:[.init(name:"wait",value:"1"),.init(name:"mode",value:"full")])
        let(temp,response)=try await Self.session.download(for:r);try check(response)
        let permanent=try Disk.temporary("engine.opentv.zip");try Disk.fm.moveItem(at:temp,to:permanent);return permanent
    }
}
struct ChatConfig {var base:String;var model:String;var key:String}
struct ChatClient {
    static func complete(_ config:ChatConfig,prompt:String) async throws -> String {
        guard var c=URLComponents(string:config.base),c.scheme=="https",c.host != nil,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil,!config.model.isEmpty else {throw StudioError.message("Configure a trusted HTTPS API base and model")}
        c.path=(c.path.hasSuffix("/") ? String(c.path.dropLast()):c.path)+"/chat/completions"
        guard let u=c.url else{throw StudioError.message("Invalid endpoint")}
        var r=URLRequest(url:u);r.httpMethod="POST";r.timeoutInterval=90;r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !config.key.isEmpty{r.setValue("Bearer "+config.key,forHTTPHeaderField:"Authorization")}
        r.httpBody=try JSONSerialization.data(withJSONObject:["model":config.model,"messages":[["role":"system","content":"You are a film production assistant. Give concrete scene, continuity and camera recommendations. State uncertainty. You cannot execute tools or install software."],["role":"user","content":prompt]]])
        let(d,res)=try await EngineClient.session.data(for:r)
        guard let http=res as? HTTPURLResponse,(200..<300).contains(http.statusCode) else{throw StudioError.message("AI provider HTTP \((res as? HTTPURLResponse)?.statusCode ?? 0)")}
        struct Response:Decodable {struct Choice:Decodable {struct Message:Decodable{var content:String};var message:Message};var choices:[Choice]}
        guard let text=try JSONDecoder().decode(Response.self,from:d).choices.first?.message.content,!text.isEmpty else{throw StudioError.message("Provider returned no text")}
        return text
    }
}

struct RemoteTemplate:Decodable,Identifiable {
    let id:String;let name:String;let description:String;let aspectRatio:String
}
struct RemoteTemplates:Decodable {let templates:[RemoteTemplate]}
struct RemoteTool:Decodable,Identifiable {
    var id:String{name};let name:String;let title:String;let description:String;let readOnly:Bool
}
struct RemoteTools:Decodable {let tools:[RemoteTool]}
struct AgentEntry:Decodable,Identifiable {
    let id:String;let role:String;let content:String
    let streaming:Bool?;let status:String?;let toolEvent:RemoteAgentToolEvent?;let choiceCard:RemoteChoiceCard?
}
struct AgentConversation:Decodable,Identifiable {
    let id:String;let title:String;let state:String?;let messages:[AgentEntry];let error:String?;let approvals:[ApprovalEntry]?;let mode:String?;let agentId:String?;let modelId:String?
    let updatedAt:String?;let queuedMessages:[RemoteQueuedMessage]?;let turnActivity:RemoteTurnActivity?;let errorCode:String?;let turnError:RemoteTurnError?;let textOnly:Bool?
}
struct AgentReceipt:Decodable {let session:AgentConversation}
extension EngineClient {
    func templates()async throws->[RemoteTemplate] {try await decode(RemoteTemplates.self,request("/api/templates",query:[.init(name:"locale",value:"en-US")])).templates}
    func instantiate(_ t:RemoteTemplate)async throws->RemoteJob {
        try await decode(JobEnvelope.self,request("/api/projects/from-template",method:"POST",body:JSONSerialization.data(withJSONObject:["templateId":t.id,"locale":"en-US"]))).job
    }
    func tools()async throws->[RemoteTool] {try await decode(RemoteTools.self,request("/api/mcp/config")).tools}
    func agentPath(_ p:ProjectMeta,_ session:String?=nil)throws->String{
        guard Disk.safe(p.id),!p.id.contains("/"),session==nil || (Disk.safe(session!) && !session!.contains("/"))else{throw StudioError.message("Invalid agent identifier")}
        return "/api/projects/\(p.id)/agent/sessions"+(session.map{"/"+$0} ?? "")
    }
    func startPlan(_ p:ProjectMeta,canvas:CanvasDoc,mode:String="plan",agentID:String?=nil,modelID:String?=nil,reasoning:String?=nil)async throws->AgentConversation {
        var body:[String:Any]=["title":"Mobile production plan","canvasId":canvas.id,"mode":mode,"permissionMode":"on-request"]
        if let agentID=agentID,!agentID.isEmpty{body["agentId"]=agentID}
        if let modelID=modelID,!modelID.isEmpty{body["modelId"]=modelID}
        if let reasoning=reasoning,!reasoning.isEmpty{body["reasoning"]=reasoning}
        return try await decode(AgentReceipt.self,request(agentPath(p),method:"POST",body:JSONSerialization.data(withJSONObject:body))).session
    }
    func sendPlan(_ p:ProjectMeta,session:AgentConversation,canvas:CanvasDoc,prompt:String,mode:String="plan",choice:RemoteChoiceResponse?=nil)async throws->RemoteJob {
        let body=agentMessageBody(canvas:canvas,prompt:prompt,mode:mode,choice:choice)
        return try await decode(JobEnvelope.self,request(agentPath(p,session.id)+"/messages",method:"POST",body:JSONSerialization.data(withJSONObject:body),query:[.init(name:"wait",value:"0")])).job
    }
    func agent(_ p:ProjectMeta,session:AgentConversation)async throws->AgentConversation {
        try await decode(AgentReceipt.self,request(agentPath(p,session.id))).session
    }
}

struct EngineProvider:Decodable,Identifiable {
    let id:String;let kind:String;let name:String;let enabled:Bool
    let baseUrl:String?;let hasApiKey:Bool?
}
struct ProviderList:Decodable{let providers:[EngineProvider]}
struct ProviderEnvelope:Decodable{let provider:EngineProvider}
struct ProviderTest:Decodable{let ok:Bool;let message:String;let modelCount:Int?}
struct EngineModel:Decodable,Identifiable{
    var id:String{providerId+" / "+modelID}
    let modelID:String;let displayName:String;let providerId:String;let modality:String;let description:String?;let available:Bool?
    enum CodingKeys:String,CodingKey{case modelID="id",displayName,providerId,modality,description,available}
}
struct ModelList:Decodable{let models:[EngineModel]}
struct EngineSkill:Decodable,Identifiable{
    let id:String;let titleEn:String;let summaryEn:String?;let category:String;let enabled:Bool;let executionBoundary:String?
}
struct SkillList:Decodable{let skills:[EngineSkill]}
struct SkillFile:Decodable{let content:String;let isBinary:Bool}
struct SkillEnvelope:Decodable{let skill:EngineSkill}
struct ApprovalEntry:Decodable,Identifiable{let id:String;let title:String;let detail:String;let kind:String;let target:String?;let summary:String?}
extension EngineClient {
    func providerList()async throws->[EngineProvider]{try await decode(ProviderList.self,request("/api/providers")).providers}
    func modelList()async throws->[EngineModel]{try await decode(ModelList.self,request("/api/models")).models}
    func saveProvider(id:String,kind:String,name:String,url:String,key:String,enabled:Bool,createOnly:Bool=false)async throws ->EngineProvider{
        var body:[String:Any]=["id":id,"kind":kind,"name":name,"enabled":enabled,"createOnly":createOnly]
        if !url.isEmpty{body["baseUrl"]=url}
        if !key.isEmpty{body["apiKey"]=key}
        return try await decode(ProviderEnvelope.self,request("/api/providers",method:"POST",body:JSONSerialization.data(withJSONObject:body))).provider
    }
    func testProvider(_ p:EngineProvider)async throws->ProviderTest{
        guard Disk.safe(p.id),!p.id.contains("/")else{throw StudioError.message("Invalid provider")}
        return try await decode(ProviderTest.self,request("/api/providers/\(p.id)/test",method:"POST",body:Data("{\"catalogOnly\":true}".utf8)))
    }
    func skillList()async throws->[EngineSkill]{try await decode(SkillList.self,request("/api/skills")).skills}
    func skillText(_ s:EngineSkill)async throws->String{
        guard Disk.safe(s.id),!s.id.contains("/")else{throw StudioError.message("Invalid skill")}
        let result=try await decode(SkillFile.self,request("/api/skills/\(s.id)/files",query:[.init(name:"path",value:"SKILL.md")]))
        guard !result.isBinary else{throw StudioError.message("Skill is not text")};return result.content
    }
    func enableSkill(_ s:EngineSkill,_ enabled:Bool)async throws->EngineSkill{
        guard Disk.safe(s.id),!s.id.contains("/")else{throw StudioError.message("Invalid skill")}
        return try await decode(SkillEnvelope.self,request("/api/skills/\(s.id)",method:"PATCH",body:JSONSerialization.data(withJSONObject:["enabled":enabled]))).skill
    }
    func decide(_ p:ProjectMeta,session:AgentConversation,approval:ApprovalEntry,approved:Bool)async throws->AgentConversation{
        let body:[String:Any]=["approvalId":approval.id,"decision":approved ? "approve":"deny","alwaysAllow":false]
        return try await decode(AgentReceipt.self,request(agentPath(p,session.id)+"/approve",method:"POST",body:JSONSerialization.data(withJSONObject:body))).session
    }
}
extension EngineClient {
    func stitch(_ p:ProjectMeta,canvas:CanvasDoc,node:Node)async throws->RemoteJob{
        guard let timeline=node.data.editorTimeline,Disk.safe(p.id),Disk.safe(canvas.id),!p.id.contains("/"),!canvas.id.contains("/") else{throw StudioError.message("Editor timeline unavailable")}
        let body:[String:Any]=["nodeId":node.id,"timeline":try JSONSerialization.jsonObject(with:JSONEncoder().encode(timeline)),"aspectRatio":timeline.aspectRatio,"resolution":timeline.resolution,"fps":timeline.fps,"keepClipAudio":timeline.keepClipAudio ?? true,"burnSubtitles":timeline.burnSubtitles ?? true]
        return try await decode(JobEnvelope.self,request("/api/projects/\(p.id)/canvases/\(canvas.id)/stitch",method:"POST",body:JSONSerialization.data(withJSONObject:body))).job
    }
}

struct AgentSessionList:Decodable{let sessions:[AgentConversation]}

extension EngineClient {
    func agentSessions(_ p:ProjectMeta,canvas:CanvasDoc)async throws->[AgentConversation]{
        try await decode(AgentSessionList.self,request(agentPath(p),query:[.init(name:"canvasId",value:canvas.id)])).sessions
    }
    func stopAgent(_ p:ProjectMeta,session:AgentConversation)async throws->AgentConversation{
        let result=try await json(agentPath(p,session.id)+"/stop",method:"POST",body:[:])
        if let raw=result["session"],let data=try? JSONSerialization.data(withJSONObject:raw),let decoded=try? JSONDecoder().decode(AgentConversation.self,from:data){return decoded}
        return try await agent(p,session:session)
    }
}
