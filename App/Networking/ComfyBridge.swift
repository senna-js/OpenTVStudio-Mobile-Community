import Foundation

struct ComfyOutput:Identifiable,Equatable {
    let filename:String;let subfolder:String;let type:String
    var id:String{type+"/"+subfolder+"/"+filename}
    init?(_ raw:JSONMap){
        let filename=raw.string("filename"),subfolder=raw.string("subfolder"),type=raw.string("type","output")
        guard Disk.safe(filename),!filename.contains("/"),(subfolder.isEmpty || Disk.safe(subfolder)),["output","temp"].contains(type)else{return nil}
        self.filename=filename;self.subfolder=subfolder;self.type=type
    }
}
struct ComfyClient{
    let engine:EngineClient
    init(base:String,token:String){engine=EngineClient(config:EngineConfig(url:base,token:"",proxyToken:token))}
    static func workflow(_ text:String)throws->JSONMap {
        let raw=try MCPJSON.arguments(text)
        let nodes=raw["prompt"] as? JSONMap ?? raw
        guard !nodes.isEmpty,nodes.count<=2000,nodes.values.allSatisfy({value in
            guard let node=value as? JSONMap,let type=node["class_type"] as? String,!type.isEmpty,node["inputs"] is JSONMap else{return false};return true
        })else{throw StudioError.message("Export the ComfyUI workflow in API format (node IDs, class_type and inputs), not the editor canvas JSON.")}
        return nodes
    }
    func stats()async throws->JSONMap{try await engine.json("/system_stats")}
    func submit(_ workflow:JSONMap,clientID:String)async throws->String{
        let result=try await engine.json("/prompt",method:"POST",body:["prompt":workflow,"client_id":clientID])
        let id=result.string("prompt_id")
        guard !id.isEmpty else{throw StudioError.message("Server rejected workflow or returned no prompt ID")}
        return try engine.identifier(id)
    }
    func history(_ id:String)async throws->JSONMap{
        let root=try await engine.json("/history/"+engine.identifier(id));return root.object(id)
    }
    static func outputs(_ entry:JSONMap)->[ComfyOutput]{
        var seen=Set<String>(),out:[ComfyOutput]=[]
        for value in entry.object("outputs").values{
            guard let node=value as? JSONMap else{continue}
            for key in ["images","gifs","videos","audio","files"]{
                for raw in node.objects(key){if let f=ComfyOutput(raw),seen.insert(f.id).inserted {out.append(f)}}
            }
        }
        return out
    }
    func cancelQueued(_ id:String)async throws {
        _ = try await engine.json("/queue",method:"POST",body:["delete":[try engine.identifier(id)]])
    }
    func file(_ output:ComfyOutput)async throws->URL{
        let r=try engine.request("/view",query:[.init(name:"filename",value:output.filename),.init(name:"subfolder",value:output.subfolder),.init(name:"type",value:output.type)])
        let(file,response)=try await EngineClient.session.download(for:r);try engine.check(response)
        guard (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=512*1024*1024 else{throw StudioError.message("Comfy output exceeds 512 MB")}
        let path=try Disk.temporary(output.filename);try Disk.fm.moveItem(at:file,to:path);return path
    }
}
