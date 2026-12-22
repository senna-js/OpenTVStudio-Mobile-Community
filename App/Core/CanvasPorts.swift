import Foundation

enum PortChannel:String,CaseIterable{case text,image,video,audio}
struct NodePort:Identifiable,Equatable {
    let id:String;let channel:PortChannel;let label:String;let multiple:Bool
    init(_ id:String,_ channel:PortChannel,_ label:String,_ multiple:Bool=true){self.id=id;self.channel=channel;self.label=label;self.multiple=multiple}
}
enum PortRules {
    static func output(_ kind:NodeKind)->NodePort{
        switch kind{case .text,.script,.director:return NodePort("out_text",.text,"Text")
        case .image,.stage3d:return NodePort("out_image",.image,"Image")
        case .video,.editor:return NodePort("out_video",.video,"Video")
        case .audio:return NodePort("out_audio",.audio,"Audio")}
    }
    static func inputs(_ node:Node)->[NodePort]{
        let prompt=NodePort("prompt",.text,"Prompt"),image=NodePort("ref_image",.image,"Reference image"),video=NodePort("video",.video,"Video"),audio=NodePort("audio",.audio,"Audio")
        switch node.type{
        case .text,.script:return [prompt,image,video]
        case .director,.stage3d,.image:return [prompt,image]
        case .audio:return [prompt,audio,video]
        case .editor:return [video,audio,image]
        case .video:
            let mode=(node.data.mode ?? "").trimmingCharacters(in:.whitespacesAndNewlines).lowercased().replacingOccurrences(of:"_",with:"-")
            if mode=="first-last-frame"{return [NodePort("first_frame",.image,"First frame",false),NodePort("last_frame",.image,"Last frame",false),prompt]}
            if ["lipsync","lip-sync"].contains(mode) || node.data.model?.lowercased()=="sync-3"{return [NodePort("video",.video,"Video",false),NodePort("audio",.audio,"Audio",false),prompt]}
            if ["video-to-video","v2v"].contains(mode){return [NodePort("video",.video,"Reference video",false),image,prompt]}
            if ["upscale","video-extend","extend"].contains(mode){return [NodePort("video",.video,"Source video",false),prompt]}
            if ["reference-to-video","ref2v"].contains(mode){return [image,NodePort("ref_video",.video,"Reference video"),NodePort("ref_audio",.audio,"Reference audio"),prompt]}
            return [NodePort("first_frame",.image,"First frame",false),image,prompt]
        }
    }
    static func allowed(_ source:NodeKind,_ target:NodeKind)->Bool{
        switch source{
        case .text,.script:return [.text,.image,.video,.stage3d,.audio,.script,.director].contains(target)
        case .director:return [.text,.image,.video,.stage3d,.audio,.script].contains(target)
        case .image,.stage3d:return [.text,.image,.video,.editor,.stage3d,.script,.director].contains(target)
        case .video,.editor:return [.text,.video,.editor,.audio,.script].contains(target)
        case .audio:return [.video,.editor,.audio].contains(target)
        }
    }
    private static func defaultInput(sourceID:String,target:Node,edges:[Edge],knownSource:Node)->String?{
        let handle=edges.first{$0.source==sourceID && $0.target==target.id}?.sourceHandle
        let channel:PortChannel?
        switch handle {
        case "out_text":channel = .text
        case "out_image":channel = .image
        case "out_video":channel = .video
        case "out_audio":channel = .audio
        default:channel=sourceID==knownSource.id ? output(knownSource.type).channel:nil
        }
        return inputs(target).first{$0.channel==channel}?.id
    }
    static func targets(source:Node,target:Node,edges:[Edge])->[NodePort]{
        guard source.id != target.id,allowed(source.type,target.type) else{return []}
        let channel=output(source.type).channel
        let valid=inputs(target).filter{$0.channel==channel}
        return valid.filter{port in
            !edges.contains(where:{e in e.target==target.id && (e.targetHandle==port.id || ((e.targetHandle==nil || e.targetHandle=="in") && defaultInput(sourceID:e.source,target:target,edges:edges,knownSource:source)==port.id)) && (!port.multiple || e.source==source.id)})
        }
    }
}
