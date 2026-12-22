import Foundation

typealias JSONMap = [String:Any]
extension Dictionary where Key == String, Value == Any {
    func string(_ key:String,_ fallback:String="")->String{self[key] as? String ?? fallback}
    func objects(_ key:String)->[JSONMap]{self[key] as? [JSONMap] ?? []}
    func object(_ key:String)->JSONMap{self[key] as? JSONMap ?? [:]}
    func number(_ key:String,_ fallback:Double=0)->Double{(self[key] as? NSNumber)?.doubleValue ?? fallback}
}
struct DocumentRow:Identifiable {
    let raw:JSONMap
    let id:String
    let title:String
    init?(_ raw:JSONMap,idKey:String="id",titleKey:String="title"){
        let id=raw.string(idKey)
        guard !id.isEmpty else{return nil}
        self.raw=raw;self.id=id;title=raw.string(titleKey,id)
    }
}
extension EngineClient {
    func identifier(_ value:String)throws->String {
        guard value.range(of:"^[a-zA-Z0-9_.-]{1,256}$",options:.regularExpression) != nil,Disk.safe(value),value != ".",value != ".." else{throw StudioError.message("Invalid project or document identifier")};return value
    }
    func json(_ path:String,method:String="GET",body:JSONMap?=nil,query:[URLQueryItem]=[],timeout:Double=180)async throws->JSONMap {
        var request=try request(path,method:method,body:body.map{try JSONSerialization.data(withJSONObject:$0)},query:query);request.timeoutInterval=timeout
        let (bytes,response)=try await Self.session.data(for:request);try check(response)
        if bytes.isEmpty{return [:]}
        guard bytes.count<=24*1024*1024,let result=try JSONSerialization.jsonObject(with:bytes) as? JSONMap else{throw StudioError.message("Unexpected or oversized JSON response")}
        return result
    }
    func storyPath(_ project:String,_ story:String?=nil)throws->String{
        let path="/api/projects/"+(try identifier(project))+"/interactive"
        if let story{return path+"/"+(try identifier(story))}
        return path
    }
    func storyMedia(_ project:String,_ path:String)async throws->URL{
        guard Disk.safe(path),path.hasPrefix("assets/")else{throw StudioError.message("Untrusted media path")}
        let r=try request("/api/projects/"+identifier(project)+"/assets/file",query:[.init(name:"path",value:path)])
        let (file,response)=try await Self.session.download(for:r);try check(response)
        guard (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)<=200*1024*1024 else{throw StudioError.message("Media exceeds preview limit")}
        let ext=URL(fileURLWithPath:path).pathExtension;let output=try Disk.temporary("story-media."+ext);try Disk.fm.moveItem(at:file,to:output);return output
    }
    func storyExport(_ project:String,_ story:String,format:String)async throws->URL{
        guard ["html","zip"].contains(format)else{throw StudioError.message("Invalid export format")}
        let r=try request(storyPath(project,story)+"/export",method:"POST",body:JSONSerialization.data(withJSONObject:["format":format,"allowPlaceholders":false]))
        let (file,response)=try await Self.session.download(for:r);try check(response)
        let out=try Disk.temporary("interactive-story."+format);try Disk.fm.moveItem(at:file,to:out);return out
    }
}
enum StoryEditing {
    static func newNode(index:Int)->JSONMap {
        ["id":"node-"+UID(),"code":"S\(index+1)","title":"Scene \(index+1)","role":"main",
         "position":["x":Double(index%3)*220,"y":Double(index/3)*170],
         "media":["kind":"placeholder","durationMs":5000],"choices":[JSONMap](),"events":[JSONMap]()]
    }
    static func choice(_ target:String)->JSONMap{["id":"choice-"+UID(),"label":"New choice","targetNodeId":target.isEmpty ? NSNull() as Any:target as Any]}
    static func linkedTargets(_ node:JSONMap)->[String]{
        var targets=[node.string("nextNodeId"),node.object("choiceTrigger").string("timeoutTargetNodeId")]
        targets += node.objects("choices").map{$0.string("targetNodeId")}
        for event in node.objects("events"){
            switch event.string("kind"){
            case "hotspot":targets.append(event.object("hotspot").string("targetNodeId"))
            case "qte":let q=event.object("qte");targets += [q.string("successTargetNodeId"),q.string("failTargetNodeId")]
            case "condition_route":targets += event.objects("branches").map{$0.string("targetNodeId")}
            default:break
            }
        }
        return targets.filter{!$0.isEmpty}
    }
    static func graphCheck(_ story:JSONMap)throws {
        let nodes=story.objects("nodes");let ids=Set(nodes.map{$0.string("id")})
        guard !nodes.isEmpty,nodes.count<=500,ids.count==nodes.count,!ids.contains(""),ids.contains(story.string("startNodeId"))else{throw StudioError.message("Story must have unique nodes and a valid entry")}
        for n in nodes{
            guard linkedTargets(n).allSatisfy({ids.contains($0)}) else{throw StudioError.message("Invalid linked scene: "+n.string("title"))}
            if let next=n["nextNodeId"] as? String,!ids.contains(next){throw StudioError.message("Invalid next scene: "+n.string("title"))}
            for choice in n.objects("choices"){if let target=choice["targetNodeId"] as? String,!ids.contains(target){throw StudioError.message("Invalid choice target: "+choice.string("label"))}}
        }
    }
}
