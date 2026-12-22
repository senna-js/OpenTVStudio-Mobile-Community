import SwiftUI
import UIKit
import AVFoundation

struct CanvasScreen:View {
    @EnvironmentObject var store:StudioStore
    @State private var zoom:Double=0.62
    @State private var selected:String?
    @State private var connectFrom:String?
    @State private var editID:String?
    @State private var edit=false
    @State private var renameCanvas=false
    @State private var canvasName=""
    @State private var connectTarget:String?
    @State private var portPicker=false
    @State private var connectionInfo=""
    @State private var showConnections=false
    var body:some View {
        if let p=store.project {
            let c=p.active
            VStack(spacing:0) {
                HStack {
                    Menu {ForEach(p.canvases){item in Button(item.name){store.mutate{$0.meta.activeCanvasId=item.id};selected=nil;connectFrom=nil}};Button("New canvas",systemImage:"plus"){store.addCanvas()};Button("Duplicate current canvas",systemImage:"plus.square.on.square"){store.duplicateCanvas()};Button("Rename current canvas",systemImage:"pencil"){canvasName=c.name;renameCanvas=true}}label:{Label(c.name,systemImage:"square.stack").font(.subheadline.weight(.semibold))}
                    Spacer()
                    Button{showConnections=true}label:{Image(systemName:"point.3.connected.trianglepath.dotted").accessibilityLabel("Connections")}
                    Text("\(c.nodes.count) NODES").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    Menu {ForEach(NodeKind.allCases,id:\.self){kind in Button(kind.title,systemImage:kind.icon){store.addNode(kind)}}}label:{Image(systemName:"plus.circle.fill").font(.title2).foregroundStyle(Theme.accent)}
                }.padding(12)
                if let source=connectFrom {HStack{Text("Select target for \(c.nodes.first{$0.id==source}?.data.label ?? "node")").font(.caption);Spacer();Button("Cancel"){connectFrom=nil}}.padding(10).background(Theme.accent.opacity(0.12))}
                GeometryReader{geo in
                    let minX=min(0,c.nodes.map{$0.position.x}.min() ?? 0)-24
                    let minY=min(0,c.nodes.map{$0.position.y}.min() ?? 0)-24
                    let extentW=max(Double(geo.size.width)/zoom,(c.nodes.map{$0.position.x}.max() ?? 0)-minX+280)
                    let extentH=max(Double(geo.size.height)/zoom,(c.nodes.map{$0.position.y}.max() ?? 0)-minY+220)
                    ScrollView([.horizontal,.vertical]) {
                        ZStack(alignment:.topLeading) {
                            Canvas {ctx,size in
                                var grid=Path()
                                let spacing=max(24*zoom,sqrt(Double(size.width*size.height)/15000))
                                for x in stride(from:0.0,through:Double(size.width),by:spacing) {for y in stride(from:0.0,through:Double(size.height),by:spacing) {grid.addEllipse(in:CGRect(x:x,y:y,width:1.5,height:1.5))}}
                                ctx.fill(grid,with:.color(.white.opacity(0.13)))
                                for e in c.edges {
                                    guard let a=c.nodes.first(where:{$0.id==e.source}),let b=c.nodes.first(where:{$0.id==e.target})else{continue}
                                    let start=CGPoint(x:(a.position.x-minX+200)*zoom,y:(a.position.y-minY+55)*zoom)
                                    let end=CGPoint(x:(b.position.x-minX)*zoom,y:(b.position.y-minY+55)*zoom)
                                    let delta=max(24,abs(end.x-start.x)*0.45)
                                    var line=Path();line.move(to:start);line.addCurve(to:end,control1:CGPoint(x:start.x+delta,y:start.y),control2:CGPoint(x:end.x-delta,y:end.y))
                                    ctx.stroke(line,with:.color(Theme.color(a.type).opacity(0.65)),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
                                }
                            }.frame(width:extentW*zoom,height:extentH*zoom)
                            ForEach(c.nodes){n in
                                GraphCard(node:n,zoom:zoom,selected:selected==n.id,onTap:{
                                    if let from=connectFrom {
                                        guard let source=c.nodes.first(where:{$0.id==from})else{connectFrom=nil;return}
                                        let ports=PortRules.targets(source:source,target:n,edges:c.edges)
                                        if ports.count==1{store.connect(from,n.id,targetHandle:ports[0].id);connectFrom=nil}
                                        else if ports.isEmpty{connectionInfo="No compatible free input port on "+n.data.label}
                                        else{connectTarget=n.id;portPicker=true}
                                    }
                                    else {selected=n.id;editID=n.id;edit=true}
                                },onMove:{v in store.node(n.id){$0.position.x += Double(v.width)/zoom;$0.position.y += Double(v.height)/zoom}})
                                .position(x:(n.position.x-minX+100)*zoom,y:(n.position.y-minY+55)*zoom)
                                .contextMenu {
                                    Button("Connect to node",systemImage:"point.topleft.down.to.point.bottomright.curvepath"){connectFrom=n.id}
                                    Button("Edit",systemImage:"slider.horizontal.3"){editID=n.id;edit=true}
                                    Button("Duplicate",systemImage:"plus.square.on.square"){store.duplicateNode(n.id)}
                                    Menu("Remove outgoing connection"){ForEach(c.edges.filter{$0.source==n.id}){e in Button(c.nodes.first{$0.id==e.target}?.data.label ?? e.target){store.canvas{$0.edges.removeAll{$0.id==e.id}}}}}
                                    Button("Delete node",systemImage:"trash",role:.destructive){store.removeNode(n.id)}
                                }
                            }
                            if c.nodes.isEmpty {VStack(spacing:12){Image(systemName:"point.3.connected.trianglepath.dotted").font(.system(size:44)).foregroundStyle(Theme.accent);Text("Your story starts here").font(.headline);Text("Add a node to build a workflow.").font(.caption).foregroundStyle(.secondary);Button("Add director"){store.addNode(.director)}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)}.padding(24).position(x:geo.size.width/2,y:geo.size.height/2)}
                        }.frame(width:extentW*zoom,height:extentH*zoom)
                    }.scrollIndicators(.hidden)
                }
                HStack(spacing:15){Button{store.undo()}label:{Image(systemName:"arrow.uturn.backward")}.disabled(!store.canUndo);Button{store.redo()}label:{Image(systemName:"arrow.uturn.forward")}.disabled(!store.canRedo);Button{zoom=max(0.25,zoom-0.12)}label:{Image(systemName:"minus.magnifyingglass")};Text("\(Int(zoom*100))%").font(.caption.monospacedDigit());Button{zoom=min(1.4,zoom+0.12)}label:{Image(systemName:"plus.magnifyingglass")};Spacer();Button("Reset zoom"){zoom=0.62}.font(.caption)}
                    .padding(12).background(Theme.panel)
            }.confirmationDialog("Choose connection input",isPresented:$portPicker,titleVisibility:.visible){
                if let from=connectFrom,let to=connectTarget,let a=c.nodes.first(where:{$0.id==from}),let b=c.nodes.first(where:{$0.id==to}){
                    ForEach(PortRules.targets(source:a,target:b,edges:c.edges)){port in Button(port.label){store.connect(from,to,targetHandle:port.id);connectFrom=nil;connectTarget=nil}}
                }
                Button("Cancel",role:.cancel){connectTarget=nil}
            }.alert("Connection",isPresented:Binding(get:{!connectionInfo.isEmpty},set:{if !$0{connectionInfo=""}})){Button("OK"){connectionInfo=""}}message:{Text(connectionInfo)}
                .sheet(isPresented:$showConnections){CanvasConnections()}
                .alert("Rename canvas",isPresented:$renameCanvas){TextField("Canvas name",text:$canvasName);Button("Save"){store.renameCanvas(canvasName)};Button("Cancel",role:.cancel){}}.sheet(isPresented:$edit){if let id=editID,let node=store.project?.active.nodes.first(where:{$0.id==id}) {NodeInspector(node:node)}}
        }
    }
}
struct CanvasConnections:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    var body:some View{
        NavigationStack{
            List{
                if let canvas=store.project?.active{
                    Section("Connections (\(canvas.edges.count))"){
                        if canvas.edges.isEmpty{Text("No connections").foregroundStyle(.secondary)}
                        ForEach(canvas.edges){edge in
                            let source=canvas.nodes.first{$0.id==edge.source}
                            let target=canvas.nodes.first{$0.id==edge.target}
                            let valid=target.map{t in PortRules.inputs(t).contains{p in p.id==edge.targetHandle && source.map{PortRules.output($0.type).channel==p.channel}==true}} ?? false
                            VStack(alignment:.leading,spacing:6){
                                Text((source?.data.label ?? edge.source)+" → "+(target?.data.label ?? edge.target)).font(.subheadline.weight(.medium))
                                HStack{Text((edge.sourceHandle ?? "out")+" → "+(edge.targetHandle ?? "in")).font(.caption.monospaced());Spacer();Image(systemName:valid ? "checkmark.circle":"exclamationmark.triangle").foregroundStyle(valid ? Color.green:Color.orange)}
                                if !valid{Text("Legacy or incompatible port; inspect before generating.").font(.caption2).foregroundStyle(.secondary)}
                            }.swipeActions{Button("Remove",role:.destructive){store.canvas{$0.edges.removeAll{$0.id==edge.id}}}}
                        }
                    }
                }
            }.navigationTitle("Connections").toolbar{Button("Done"){dismiss()}}
        }
    }
}
struct GraphCard:View {
    let node:Node;let zoom:Double;let selected:Bool;let onTap:()->Void;let onMove:(CGSize)->Void
    @GestureState private var offset:CGSize = .zero
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            HStack{Image(systemName:node.type.icon).foregroundStyle(Theme.color(node.type));Text(node.data.label).font(.system(size:13,weight:.semibold)).lineLimit(1);Spacer();Circle().fill(node.data.status=="completed" ? Theme.accent:.gray).frame(width:6,height:6)}
            Divider().overlay(.white.opacity(0.06))
            Text(node.data.prompt ?? node.data.outputText ?? "Configure node").font(.system(size:11)).foregroundStyle(.secondary).lineLimit(3)
            Spacer(minLength:0);HStack{Text(node.type.title.uppercased()).font(.system(size:8,weight:.bold)).tracking(1);Spacer();Text(PortRules.output(node.type).label).font(.system(size:8,weight:.medium))}.foregroundStyle(Theme.color(node.type))
        }.padding(10).frame(width:200,height:110,alignment:.topLeading)
            .background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(selected ? Theme.accent:Theme.color(node.type).opacity(0.35),lineWidth:selected ? 2:1))
            .overlay(alignment:.leading){Circle().fill(Theme.accent).frame(width:7,height:7).offset(x:-3)}
            .overlay(alignment:.trailing){Circle().fill(Theme.accent).frame(width:7,height:7).offset(x:3)}
            .scaleEffect(zoom).frame(width:200*zoom,height:110*zoom)
            .offset(offset)
            .onTapGesture(perform:onTap)
            .gesture(DragGesture(minimumDistance:14).updating($offset){v,state,_ in state=v.translation}.onEnded{onMove($0.translation)})
            .accessibilityLabel(node.data.label)
    }
}
struct NodeInspector:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    @State var node:Node
    @State private var stage=false
    @State private var compareTakes=false
    @State private var directConfirm=false
    @State private var generating=false
    @State private var generationMessage=""
    @AppStorage("chatBase") private var chatBase=""
    @AppStorage("chatModel") private var chatModel=""
    @AppStorage("imageModel") private var imageModel=""
    @AppStorage("speechModel") private var speechModel=""
    @AppStorage("speechVoice") private var speechVoice="alloy"
    var body:some View{
        NavigationStack {Form {
            Section("Node"){TextField("Name",text:$node.data.label);LabeledContent("Type",value:node.type.title);LabeledContent("Status",value:node.data.status)}
            if node.type == .stage3d { Section("3D blockout"){Button("Open native 3D stage"){stage=true}} }
            Section("Prompt"){TextEditor(text:Binding(get:{node.data.prompt ?? ""},set:{node.data.prompt=$0})).frame(minHeight:150)}
            Section("Generation options"){
                TextField("Mode (provider dependent)",text:Binding(get:{node.data.mode ?? ""},set:{node.data.mode=$0}))
                TextField("Negative prompt",text:Binding(get:{node.data.negativePrompt ?? ""},set:{node.data.negativePrompt=$0}),axis:.vertical)
                if node.type == .image || node.type == .video {Stepper("Batch: \(node.data.batchCount ?? 1)",value:Binding(get:{node.data.batchCount ?? 1},set:{node.data.batchCount=$0}),in:1...8);TextField("Seed",value:Binding(get:{node.data.seed ?? 0},set:{node.data.seed=$0}),format:.number).keyboardType(.numberPad)}
                if node.type == .video{Toggle("Generate native audio",isOn:Binding(get:{node.data.generateAudio ?? false},set:{node.data.generateAudio=$0}))}
                if node.type == .audio{TextField("Voice ID",text:Binding(get:{node.data.voiceId ?? ""},set:{node.data.voiceId=$0}));TextField("Dialogue",text:Binding(get:{node.data.dialogueText ?? ""},set:{node.data.dialogueText=$0}),axis:.vertical)}
                }
            Section("Parameters"){TextField("Model (optional)",text:Binding(get:{node.data.model ?? ""},set:{node.data.model=$0}));TextField("Provider ID (optional)",text:Binding(get:{node.data.providerId ?? ""},set:{node.data.providerId=$0}));Picker("Ratio",selection:Binding(get:{node.data.aspectRatio ?? "9:16"},set:{node.data.aspectRatio=$0})){ForEach(["9:16","16:9","1:1","4:3"],id:\.self){Text($0)}};Stepper("Duration \(Int(node.data.durationSec ?? 5)) sec",value:Binding(get:{node.data.durationSec ?? 5},set:{node.data.durationSec=$0}),in:1...60,step:1)}
            if let takes=node.data.takeHistory,!takes.isEmpty{
                Section("Take history"){if takes.count>1{Button("Compare A/B",systemImage:"rectangle.split.2x1"){compareTakes=true}};ForEach(takes.indices,id:\.self){index in let take=takes[index]
                    Button{node.data.activeTakeIndex=index;node.data.outputAssets=take.outputAssets;node.data.outputText=take.textContent;node.data.status="completed"}label:{VStack(alignment:.leading){HStack{Text("Take \(index+1) · "+(take.modelId ?? "model"));Spacer();if node.data.activeTakeIndex==index{Image(systemName:"checkmark")}};Text(take.createdAt).font(.caption).foregroundStyle(.secondary)}}
                }}
            }
            if let text=node.data.outputText {Section("Output"){Text(text).textSelection(.enabled)}}
            if let assets=store.project?.assets {Section("Input media"){ForEach(assets.filter{["video","image","audio"].contains($0.kind)}){a in Button {var refs=node.data.inputAssets ?? [];if refs.contains(where:{$0.id==a.id}){refs.removeAll{$0.id==a.id}}else{refs.append(a)};node.data.inputAssets=refs}label:{HStack{Text(a.name);Spacer();if node.data.inputAssets?.contains(where:{$0.id==a.id})==true{Image(systemName:"checkmark.circle.fill")}}}}}}
            if [.text,.script,.director,.image,.audio].contains(node.type){
                Section("Direct provider"){
                    Button(generating ? "Generating…":"Run node with configured API"){directConfirm=true}.disabled(generating || chatBase.isEmpty)
                    if generating{ProgressView()}
                    if !generationMessage.isEmpty{Text(generationMessage).font(.caption).foregroundStyle(.secondary)}
                    Text("Uses the configured text, image or speech model. Video and provider-specific modes use the OpenTV engine.").font(.caption)
                }
            }
            Section("Connections"){ForEach(store.project?.active.nodes.filter{$0.id != node.id} ?? []){target in
                let ports=PortRules.targets(source:node,target:target,edges:store.project?.active.edges ?? [])
                if !ports.isEmpty{Menu("Connect to "+target.data.label){ForEach(ports){port in Button(port.label){store.connect(node.id,target.id,targetHandle:port.id)}}}}
            }}
        }.confirmationDialog("Send this node prompt and linked text context to your configured provider? Charges may apply.",isPresented:$directConfirm,titleVisibility:.visible){Button("Generate"){generateDirect()};Button("Cancel",role:.cancel){}}
        .sheet(isPresented:$compareTakes){if let takes=node.data.takeHistory,let pid=store.selectedID{TakeComparison(takes:takes,projectID:pid){index in let take=takes[index];node.data.activeTakeIndex=index;node.data.outputAssets=take.outputAssets;node.data.outputText=take.textContent;node.data.status="completed"}}}
        .sheet(isPresented:$stage){StageScreen(stage:node.data.mobileStage ?? MobileStage(),save:{spec in node.data.mobileStage=spec},references:{assets in
            guard !assets.isEmpty else{return}
            var previous=node.data.outputAssets ?? []
            for asset in assets where !previous.contains(where:{$0.id==asset.id}){previous.append(asset)}
            node.data.outputAssets=previous;node.data.status="completed"
        })}.navigationTitle("Node inspector").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){store.node(node.id){$0.data=node.data};dismiss()}}}}
    }
    func generateDirect(){
        guard let p=store.project else{return}
        let pid=p.id,canvasID=p.active.id,nid=node.id
        let incoming=Set(p.active.edges.filter{$0.target==node.id}.map(\.source))
        let linked=p.active.nodes.filter{incoming.contains($0.id)}.map{"\($0.data.label): "+($0.data.outputText ?? $0.data.prompt ?? "")}.joined(separator:"\n")
        let style=p.active.consistencyLock?.stylePrompt ?? ""
        let brief=(node.data.prompt ?? node.data.dialogueText ?? "")+"\n"+linked+"\n"+style
        let fallback=node.type == .image ? imageModel:node.type == .audio ? speechModel:chatModel
        let model=(node.data.model?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty == false ? node.data.model : nil) ?? fallback
        guard !model.isEmpty,!brief.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{generationMessage="Configure a model and prompt first.";return}
        if node.type == .image,!(node.data.inputAssets ?? []).isEmpty{generationMessage="Image-to-image references require the upstream engine.";return}
        let config=ChatConfig(base:chatBase,model:model,key:Secrets.get("chat"))
        let snapshot=node;generating=true;generationMessage="Sending request…"
        Task{@MainActor in
            defer{generating=false}
            do{
                var updated=snapshot
                let takeID=UID()
                var take=NodeTake(id:takeID,createdAt:nowISO(),prompt:brief,modelId:model)
                if snapshot.type == .image || snapshot.type == .audio{
                    let media:GeneratedMedia
                    if snapshot.type == .image {media=try await DirectGeneration.image(config,prompt:brief,ratio:snapshot.data.aspectRatio ?? p.meta.aspectRatio)}
                    else{media=try await DirectGeneration.speech(config,prompt:snapshot.data.dialogueText ?? brief,voice:snapshot.data.voiceId ?? speechVoice)}
                    let rel="assets/\(media.kind)/\(takeID).\(media.ext)"
                    let dest=try Disk.asset(rel,projectId:pid)
                    guard store.selectedID==pid,store.project?.active.id==canvasID,store.project?.active.nodes.contains(where:{$0.id==nid})==true else{throw StudioError.message("Project changed; result was not saved.")}
                    try Disk.fm.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true);try media.data.write(to:dest,options:.atomic)
                    var a=MediaAsset(relativePath:rel,kind:media.kind,name:snapshot.data.label+"."+media.ext,sizeBytes:media.data.count)
                    if media.kind=="audio"{let length=try await AVURLAsset(url:dest).load(.duration).seconds;if length.isFinite,length>0{a.durationSec=length}}
                    store.mutate{$0.assets.append(a)};updated.data.outputAssets=[a];take.outputAssets=[a]
                }else{
                    let text=try await ChatClient.complete(config,prompt:brief);updated.data.outputText=text;take.textContent=text
                }
                guard store.selectedID==pid,store.project?.active.id==canvasID else{throw StudioError.message("Project changed; result was not saved.")}
                updated.data.takeHistory=(updated.data.takeHistory ?? [])+[take];updated.data.activeTakeIndex=(updated.data.takeHistory?.count ?? 1)-1;updated.data.status="completed"
                node=updated;store.node(nid){$0.data=updated.data};generationMessage="Output saved in project."
            }catch{generationMessage=error.localizedDescription}
        }
    }

}
