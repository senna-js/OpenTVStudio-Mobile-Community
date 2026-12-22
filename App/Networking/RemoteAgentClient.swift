// Upstream: server/index.ts GET /agents and session /events, /queue routes.
// These calls use the configured private engine only; no direct CLI execution.
import Foundation

struct RemoteAgentModel:Decodable,Identifiable {
    let id:String;let label:String;let reasoning:[String]?
}
struct RemoteAgentOption:Decodable,Identifiable {
    let id:String;let label:String;let installed:Bool;let auth:String?
    let probeState:String?;let models:[String];let modelItems:[RemoteAgentModel]?
    var choices:[RemoteAgentModel] {
        if let items=modelItems,!items.isEmpty{return items}
        return models.map{RemoteAgentModel(id:$0,label:$0,reasoning:nil)}
    }
}
private struct RemoteAgentOptions:Decodable{let agents:[RemoteAgentOption]}

struct RemoteQueuedMessage:Decodable,Identifiable {
    let id:String;let content:String;let agentId:String?;let modelId:String?;let permissionMode:String?
}
struct RemoteAgentToolEvent:Decodable {
    let label:String;let status:String;let summary:String?
}
struct RemoteAgentPlan:Decodable,Identifiable {
    var id:String{content};let content:String;let status:String
}
struct RemoteTurnActivity:Decodable {
    let phase:String;let label:String?;let activeToolName:String?;let plan:[RemoteAgentPlan]?
}
struct RemoteTurnError:Decodable{let code:String?;let message:String?}
struct RemoteChoiceOption:Decodable,Identifiable{let id:String;let label:String;let description:String?}
struct RemoteChoiceGroup:Decodable,Identifiable {
    let id:String;let label:String;let selectionMode:String;let options:[RemoteChoiceOption];let defaultOptionIds:[String]
}
struct RemoteChoiceSubmission:Decodable{let selections:[String:[String]]}
struct RemoteChoiceCard:Decodable,Identifiable {
    let id:String;let title:String;let subtitle:String?;let groups:[RemoteChoiceGroup]
    let defaultActionLabel:String;let confirmActionLabel:String?;let submitted:RemoteChoiceSubmission?
}
struct RemoteChoiceResponse:Encodable {
    let cardId:String;let selections:[String:[String]];let usedDefaults:Bool
    var json:[String:Any]{["cardId":cardId,"selections":selections,"usedDefaults":usedDefaults]}
}
struct RemoteQueueDispatch:Decodable{let session:AgentConversation;let queued:Bool}

// SSE is a stream of FULL session snapshots, not token-delta events.
// Decode only event names emitted by the pinned upstream. Ignore heartbeat comments.
// A bounded frame prevents unexpected response growth; reconnect/fallback on failure.
struct AgentSSEParser {
    private var event=""
    private var dataLines:[String]=[]
    private var frameBytes=0
    static let maxFrameBytes=16*1024*1024
    mutating func feed(_ line:String)throws->AgentConversation? {
        if line.isEmpty || line=="\r" {
            defer {event="";dataLines=[];frameBytes=0}
            guard ["snapshot","session"].contains(event),!dataLines.isEmpty else{return nil}
            return try JSONDecoder().decode(AgentReceipt.self,from:Data(dataLines.joined(separator:"\n").utf8)).session
        }
        if line.hasPrefix(":"){return nil}
        let pieces=line.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
        guard pieces.count==2 else{return nil}
        let raw=String(pieces[1])
        let value=raw.hasPrefix(" ") ? String(raw.dropFirst()) : raw
        frameBytes+=value.utf8.count
        guard frameBytes<=Self.maxFrameBytes else{throw StudioError.message("Agent event exceeded safety limit")}
        switch pieces[0]{case "event":event=value;case "data":dataLines.append(value);default:break}
        return nil
    }
}

extension EngineClient {
    func discoveredAgents()async throws->[RemoteAgentOption]{
        try await decode(RemoteAgentOptions.self,request("/api/agents")).agents
    }
    func agentMessageBody(canvas:CanvasDoc,prompt:String,mode:String,choice:RemoteChoiceResponse?=nil)->[String:Any]{
        var body:[String:Any]=["content":prompt,"canvasId":canvas.id,"mode":mode,"permissionMode":"on-request","requestId":UID()]
        if let choice=choice{body["choiceCardResponse"]=choice.json}
        return body
    }
    func enqueueAgent(_ p:ProjectMeta,session:AgentConversation,canvas:CanvasDoc,prompt:String,mode:String)async throws->AgentConversation{
        var body=agentMessageBody(canvas:canvas,prompt:prompt,mode:mode)
        body["followUpMode"]="queue"
        return try await decode(AgentReceipt.self,request(agentPath(p,session.id)+"/queue",method:"POST",body:JSONSerialization.data(withJSONObject:body))).session
    }
    private func queuePath(_ p:ProjectMeta,_ session:AgentConversation,_ q:RemoteQueuedMessage)throws->String{
        guard Disk.safe(q.id),!q.id.contains("/") else{throw StudioError.message("Invalid queue item")}
        return try agentPath(p,session.id)+"/queue/"+q.id
    }
    func changeQueued(_ p:ProjectMeta,session:AgentConversation,item:RemoteQueuedMessage,text:String)async throws->AgentConversation{
        try await decode(AgentReceipt.self,request(queuePath(p,session,item),method:"PATCH",body:JSONSerialization.data(withJSONObject:["content":text]))).session
    }
    func removeQueued(_ p:ProjectMeta,session:AgentConversation,item:RemoteQueuedMessage)async throws->AgentConversation{
        try await decode(AgentReceipt.self,request(queuePath(p,session,item),method:"DELETE")).session
    }
    func dispatchQueued(_ p:ProjectMeta,session:AgentConversation,item:RemoteQueuedMessage)async throws->RemoteQueueDispatch{
        try await decode(RemoteQueueDispatch.self,request(queuePath(p,session,item)+"/send",method:"POST",body:Data("{}".utf8)))
    }

    /// An async byte stream so each snapshot can update the UI immediately.
    /// Cancelling this task only closes the read stream, never stops a remote job.
    @MainActor func watchAgent(_ p:ProjectMeta,session:AgentConversation,
                               connected:()->Void,onSnapshot:(AgentConversation)->Void)async throws{
        var r=try request(agentPath(p,session.id)+"/events")
        r.setValue("text/event-stream",forHTTPHeaderField:"Accept")
        r.setValue("no-cache",forHTTPHeaderField:"Cache-Control")
        r.timeoutInterval=90
        let (bytes,response)=try await Self.session.bytes(for:r)
        try check(response)
        guard let mime=(response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Content-Type"),mime.lowercased().hasPrefix("text/event-stream") else{throw StudioError.message("Engine did not return an event stream")}
        connected()
        var parser=AgentSSEParser()
        // Explicit newline framing preserves empty separator lines and normalizes CRLF.
        var line=Data()
        for try await byte in bytes{
            if Task.isCancelled{return}
            if byte==10 {
                if line.last==13{line.removeLast()}
                guard let text=String(data:line,encoding:.utf8) else{throw StudioError.message("Invalid agent event UTF-8")}
                if let update=try parser.feed(text),update.id==session.id{onSnapshot(update)}
                line.removeAll(keepingCapacity:true)
            }else{
                line.append(byte)
                guard line.count<=AgentSSEParser.maxFrameBytes else{throw StudioError.message("Agent event line exceeded safety limit")}
            }
        }
        try Task.checkCancellation()
        throw StudioError.message("Agent stream disconnected")
    }
}
