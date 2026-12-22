import SwiftUI
import UIKit
enum MaskTool:String,CaseIterable,Identifiable {
    case brush, restore, rectangle
    var id:String {rawValue}
    var title:String {switch self{case .brush:return "Paint";case .restore:return "Erase";case .rectangle:return "Rectangle"}}
}
struct MaskStroke {var points:[CGPoint];var radius:CGFloat;var tool:MaskTool = .brush}
enum MaskRender {
    static func normalized(_ image:UIImage)->UIImage{
        let px=CGSize(width:image.size.width*image.scale,height:image.size.height*image.scale)
        let ratio=min(1,2048/max(px.width,px.height))
        let size=CGSize(width:max(1,(px.width*ratio).rounded()),height:max(1,(px.height*ratio).rounded()))
        let options=UIGraphicsImageRendererFormat();options.scale=1;options.opaque=true
        return UIGraphicsImageRenderer(size:size,format:options).image{_ in image.draw(in:CGRect(origin:.zero,size:size))}
    }
    static func mask(size:CGSize,strokes:[MaskStroke])->UIImage{
        let options=UIGraphicsImageRendererFormat();options.scale=1;options.opaque=false
        return UIGraphicsImageRenderer(size:size,format:options).image{r in
            let ctx=r.cgContext
            ctx.setFillColor(UIColor.white.cgColor);ctx.fill(CGRect(origin:.zero,size:size))
            for stroke in strokes{guard let first=stroke.points.first else{continue}
                let radius=stroke.radius*size.width
                let p=CGPoint(x:first.x*size.width,y:first.y*size.height)
                ctx.setBlendMode(stroke.tool == .restore ? .copy:.clear)
                ctx.setFillColor(UIColor.white.cgColor);ctx.setStrokeColor(UIColor.white.cgColor)
                if stroke.tool == .rectangle,let last=stroke.points.last{
                    let q=CGPoint(x:last.x*size.width,y:last.y*size.height)
                    ctx.fill(CGRect(x:min(p.x,q.x),y:min(p.y,q.y),width:abs(p.x-q.x),height:abs(p.y-q.y)));continue
                }
                ctx.fillEllipse(in:CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2))
                ctx.setLineWidth(radius*2);ctx.setLineCap(.round);ctx.setLineJoin(.round);ctx.beginPath();ctx.move(to:p)
                for point in stroke.points.dropFirst(){ctx.addLine(to:CGPoint(x:point.x*size.width,y:point.y*size.height))}
                ctx.strokePath()
            }
        }
    }
}
struct MaskEditor:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    let asset:MediaAsset
    @AppStorage("chatBase") private var base=""
    @AppStorage("imageModel") private var model=""
    @State private var source:UIImage?
    @State private var strokes:[MaskStroke]=[]
    @State private var current:[CGPoint]=[]
    @State private var redoStrokes:[MaskStroke]=[]
    @State private var tool:MaskTool = .brush
    @State private var showOverlay=true
    @State private var opacity=0.55
    @State private var radius=0.055
    @State private var prompt=""
    @State private var status=""
    @State private var busy=false
    @State private var confirm=false
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:12){
        Text("Paint the area to replace").font(.headline)
        if let source{
            GeometryReader{geo in
                let fit=min(geo.size.width/source.size.width,geo.size.height/source.size.height)
                let size=CGSize(width:source.size.width*fit,height:source.size.height*fit)
                ZStack{
                    Image(uiImage:source).resizable().frame(width:size.width,height:size.height)
                    Canvas{context,canvasSize in
                        guard showOverlay else{return}
                        context.drawLayer { layer in
                        for stroke in strokes+[MaskStroke(points:current,radius:radius,tool:tool)]{
                            layer.blendMode=stroke.tool == .restore ? .destinationOut:.normal
                            guard let first=stroke.points.first else{continue}
                            let start=CGPoint(x:first.x*canvasSize.width,y:first.y*canvasSize.height)
                            if stroke.tool == .rectangle,let last=stroke.points.last{
                                let end=CGPoint(x:last.x*canvasSize.width,y:last.y*canvasSize.height)
                                let r=CGRect(x:min(start.x,end.x),y:min(start.y,end.y),width:abs(start.x-end.x),height:abs(start.y-end.y))
                                layer.fill(Path(r),with:.color(.red));continue
                            }
                            var line=Path();line.move(to:start)
                            for p in stroke.points.dropFirst(){line.addLine(to:CGPoint(x:p.x*canvasSize.width,y:p.y*canvasSize.height))}
                            if stroke.points.count==1{layer.fill(Path(ellipseIn:CGRect(x:start.x-stroke.radius*canvasSize.width,y:start.y-stroke.radius*canvasSize.width,width:2*stroke.radius*canvasSize.width,height:2*stroke.radius*canvasSize.width)),with:.color(.red))}
                            else{layer.stroke(line,with:.color(.red),style:StrokeStyle(lineWidth:stroke.radius*canvasSize.width*2,lineCap:.round,lineJoin:.round))}
                        }}
                    }.opacity(opacity).frame(width:size.width,height:size.height).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged{v in let p=CGPoint(x:max(0,min(1,v.location.x/size.width)),y:max(0,min(1,v.location.y/size.height)));if tool == .rectangle{if let first=current.first{current=[first,p]}else{current=[p]}}else if current.count<12000{current.append(p)}}.onEnded{_ in if !current.isEmpty{strokes.append(MaskStroke(points:current,radius:radius,tool:tool));current=[];redoStrokes=[]}})
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(height:350).background(.black,in:RoundedRectangle(cornerRadius:12))
            Picker("Tool",selection:$tool){ForEach(MaskTool.allCases){item in Text(item.title).tag(item)}}.pickerStyle(.segmented)
            HStack{
                Button("Undo",systemImage:"arrow.uturn.backward"){if let last=strokes.popLast(){redoStrokes.append(last)}}.disabled(strokes.isEmpty)
                Button("Redo",systemImage:"arrow.uturn.forward"){if let last=redoStrokes.popLast(){strokes.append(last)}}.disabled(redoStrokes.isEmpty)
                Spacer();Button("Clear",role:.destructive){strokes=[];current=[];redoStrokes=[]}
            }.font(.caption)
            if tool != .rectangle {HStack{Text("Brush");Slider(value:$radius,in:0.012...0.18)}}
            HStack{Toggle("Overlay",isOn:$showOverlay);Slider(value:$opacity,in:0.15...0.85).accessibilityLabel("Overlay opacity").disabled(!showOverlay)}
            Text("Mask resolution: \(Int(source.size.width)) × \(Int(source.size.height))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            TextField("Describe what should change",text:$prompt,axis:.vertical).padding(10).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
            Button("Save mask to assets"){saveMask()}.buttonStyle(.bordered).disabled(strokes.isEmpty)
            Button("Generate masked edit"){confirm=true}.buttonStyle(.borderedProminent).disabled(strokes.isEmpty || prompt.isEmpty || model.isEmpty || base.isEmpty || busy)
        }
        if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
        Text("Red areas become transparent in the PNG mask. Image editing requires a provider with a compatible images/edits endpoint.").font(.caption).foregroundStyle(.secondary)
    }.padding(16)}.navigationTitle("Mask editor").toolbar{Button("Done"){dismiss()}}
        .task{if let pid=store.selectedID,let url=try? Disk.asset(asset.relativePath,projectId:pid),let image=UIImage(contentsOfFile:url.path){source=MaskRender.normalized(image)}}
        .confirmationDialog("Send this image, mask and prompt to your configured provider? This may incur charges.",isPresented:$confirm,titleVisibility:.visible){Button("Generate"){generate()};Button("Cancel",role:.cancel){}}
    }}
    func saveMask(){
        guard let source,let pid=store.selectedID else{return}
        do{guard let data=MaskRender.mask(size:source.size,strokes:strokes).pngData()else{throw StudioError.message("Mask render failed")};let rel="assets/image/"+UID()+".png";let url=try Disk.asset(rel,projectId:pid);try Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true);try data.write(to:url,options:.atomic);store.mutate{$0.assets.append(MediaAsset(relativePath:rel,kind:"image",name:"Edit mask.png",sizeBytes:data.count))};status="Mask stored in project"}catch{status=error.localizedDescription}
    }
    func generate(){
        guard let source,let pid=store.selectedID,let image=source.pngData(),let mask=MaskRender.mask(size:source.size,strokes:strokes).pngData()else{return}
        busy=true;Task{@MainActor in defer{busy=false};do{
            let result=try await DirectGeneration.edit(ChatConfig(base:base,model:model,key:Secrets.get("chat")),prompt:prompt,image:image,mask:mask)
            let rel="assets/image/"+UID()+"."+result.ext;let url=try Disk.asset(rel,projectId:pid);try Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true);try result.data.write(to:url,options:.atomic)
            guard store.selectedID==pid else{throw StudioError.message("Project changed; reopen to find output")}
            store.mutate{$0.assets.append(MediaAsset(relativePath:rel,kind:"image",name:"Edited "+asset.name,sizeBytes:result.data.count))};status="Edited image added to Assets"
        }catch{status=error.localizedDescription}}
    }
}
