import SwiftUI
import SceneKit
import UIKit
import UniformTypeIdentifiers

struct StageScreen:View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store:StudioStore
    private let legacy:MobileStage
    @State private var scene:StageSceneSpec
    @State private var selection:String?
    @State private var imported:[String:SCNNode]=[:]
    @State private var importErrors:[String:String]=[:]
    @State private var importing=false
    @State private var chooseAsset=false
    @State private var orbit=false
    @State private var busy=false
    @State private var status=""
    @State private var rendered:[MediaAsset]=[]
    private let save:(MobileStage)->Void
    private let references:([MediaAsset])->Void

    init(stage:MobileStage,save:@escaping (MobileStage)->Void,references:@escaping ([MediaAsset])->Void={_ in}) {
        legacy=stage
        let initial=StageSceneSpec(legacy:stage)
        _scene=State(initialValue:initial)
        _selection=State(initialValue:initial.objects.first?.id)
        self.save=save;self.references=references
    }

    var body:some View{
        NavigationStack{
            ScrollView{
                VStack(alignment:.leading,spacing:18){
                    preview
                    HStack {
                        Text(orbit ? "Orbit preview only" : "Saved shot camera").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Toggle("Orbit",isOn:$orbit).font(.caption).fixedSize()
                    }
                    objectList
                    if let selection,let i=scene.objects.firstIndex(where:{$0.id==selection}){
                        objectInspector($scene.objects[i])
                    }
                    cameraControls
                    outputControls
                }.padding(16)
            }
            .navigationTitle("3D Stage").navigationBarTitleDisplayMode(.inline)
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}.disabled(busy)}
                ToolbarItem(placement:.confirmationAction){Button("Save"){
                    references(rendered);save(scene.stored(in:legacy));dismiss()
                }.disabled(busy)}
            }
            .onAppear{loadExisting()}
            .fileImporter(isPresented:$importing,allowedContentTypes:[UTType(filenameExtension:"glb") ?? .data],allowsMultipleSelection:false){ result in
                do{if let url=try result.get().first{try importModel(url)}}catch{report(error)}
            }
            .sheet(isPresented:$chooseAsset){existingAssets}
        }
    }

    private var preview:some View {
        let built=StageRenderer.build(scene,models:imported,selected:selection)
        let dims=scene.frame.dimensions
        let ratio=CGFloat(dims.width)/CGFloat(dims.height)
        return GeometryReader{geo in
            let width=min(geo.size.width,geo.size.height*ratio)
            SceneView(scene:built.scene,pointOfView:built.camera,options:orbit ? [.allowsCameraControl]:[])
                .frame(width:width,height:width/ratio)
                .clipShape(RoundedRectangle(cornerRadius:14))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:300).accessibilityLabel("3D stage camera preview")
    }

    private var objectList:some View{
        VStack(alignment:.leading,spacing:10){
            HStack {
                Text("Objects").font(.headline)
                Spacer()
                Text("\(scene.objects.count)/64").font(.caption).foregroundStyle(.secondary)
                Menu{
                    ForEach(StagePrimitive.allCases.filter{$0 != .model}){primitive in
                        Button(primitive.title){selection=scene.add(primitive)}
                    }
                    Divider()
                    Button("Import static GLB",systemImage:"square.and.arrow.down"){importing=true}
                    Button("Use project GLB",systemImage:"folder"){chooseAsset=true}
                }label:{Label("Add",systemImage:"plus.circle.fill")}
                .disabled(scene.objects.count>=64 || busy)
            }
            ForEach(scene.objects){object in
                HStack {
                    Button { selection=object.id } label:{
                        HStack(spacing:8){
                            Image(systemName:object.primitive == .model ? "cube.transparent":"cube")
                            Text(object.name).lineLimit(1)
                            Spacer()
                            if object.id==selection{Image(systemName:"checkmark.circle.fill")}
                        }.foregroundStyle(object.id==selection ? Theme.accent : Color.primary)
                    }.buttonStyle(.plain)
                    Button {
                        if let i=scene.objects.firstIndex(where:{$0.id==object.id}){scene.objects[i].visible.toggle()}
                    }label:{Image(systemName:object.visible ? "eye":"eye.slash").foregroundStyle(.secondary)}
                    .accessibilityLabel(object.visible ? "Hide \(object.name)":"Show \(object.name)")
                    .buttonStyle(.plain)
                    Menu{
                        Button("Duplicate",systemImage:"plus.square.on.square"){
                            if let id=scene.duplicate(object.id){selection=id}
                        }.disabled(scene.objects.count>=64 || (object.primitive == .model && scene.objects.filter{$0.primitive == .model}.count>=8))
                        Button("Remove",systemImage:"trash",role:.destructive){
                            scene.objects.removeAll{$0.id==object.id}
                            if selection==object.id{selection=scene.objects.first?.id}
                        }
                    }label:{Image(systemName:"ellipsis").padding(.horizontal,5)}
                    .accessibilityLabel("Actions for \(object.name)")
                }.padding(10).background(.thinMaterial,in:RoundedRectangle(cornerRadius:9)).disabled(busy)
                if let path=object.modelPath,let error=importErrors[path]{
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
            if scene.objects.isEmpty{Text("Add objects to begin planning a shot.").font(.caption).foregroundStyle(.secondary)}
        }
    }

    private func objectInspector(_ object:Binding<StageObjectSpec>)->some View{
        VStack(alignment:.leading,spacing:8){
            Text("Transform").font(.headline)
            TextField("Object name",text:object.name).textFieldStyle(.roundedBorder)
            if object.wrappedValue.primitive != .model {
                Picker("Material",selection:object.material){ForEach(StageMaterial.allCases){Text($0.title).tag($0)}}
            }else{
                Text("Imported model retains embedded material and vertex colors. Its longest side is normalized to 1.8 m.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Position · m").font(.caption).foregroundStyle(.secondary)
            slider("X",value:object.x,range:-10...10)
            slider("Y",value:object.y,range:-3...8)
            slider("Z",value:object.z,range:-10...10)
            DisclosureGroup("Rotation · degrees"){
                slider("Pitch X",value:object.rx,range:-180...180)
                slider("Yaw Y",value:object.ry,range:-180...180)
                slider("Roll Z",value:object.rz,range:-180...180)
            }
            DisclosureGroup("Scale"){
                slider("Width",value:object.sx,range:0.1...5)
                slider("Height",value:object.sy,range:0.1...5)
                slider("Depth",value:object.sz,range:0.1...5)
            }
            Button("Reset transform",systemImage:"arrow.counterclockwise"){
                var value=object.wrappedValue
                value.x=0;value.y=0;value.z=0;value.rx=0;value.ry=0;value.rz=0;value.sx=1;value.sy=1;value.sz=1
                object.wrappedValue=value
            }.buttonStyle(.bordered)
        }.padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:12)).disabled(busy)
    }

    private var cameraControls:some View{
        VStack(alignment:.leading,spacing:8){
            Text("Camera & lighting").font(.headline)
            Picker("Angle",selection:Binding(get:{scene.camera.angle},set:{scene.camera=scene.camera.framed($0);orbit=false})){
                ForEach(StageAngle.allCases){Text($0.title).tag($0)}
            }
            slider("Azimuth",value:cameraBinding(\.azimuth),range:-180...180)
            slider("Elevation",value:cameraBinding(\.elevation),range:-80...89.5)
            slider("Distance",value:cameraBinding(\.distance),range:1...30)
            slider("Field of view",value:cameraBinding(\.fov),range:15...100)
            slider("Dutch roll",value:cameraBinding(\.roll),range:-45...45)
            DisclosureGroup("Target position"){
                slider("Target X",value:cameraBinding(\.targetX),range:-10...10)
                slider("Target Y",value:cameraBinding(\.targetY),range:-3...8)
                slider("Target Z",value:cameraBinding(\.targetZ),range:-10...10)
            }
            Toggle("Orthographic lens",isOn:$scene.camera.orthographic)
            Picker("Lighting",selection:$scene.lighting){ForEach(StageLighting.allCases){Text($0.title).tag($0)}}.pickerStyle(.segmented)
            Toggle("Floor",isOn:$scene.floor)
            Toggle("Grid in preview",isOn:$scene.grid)
        }.padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:12)).disabled(busy)
    }

    private func cameraBinding(_ path:WritableKeyPath<StageCameraSpec,Double>)->Binding<Double>{
        Binding(get:{scene.camera[keyPath:path]},set:{scene.camera[keyPath:path]=$0;scene.camera.angle = .custom;orbit=false})
    }

    private var outputControls:some View{
        VStack(alignment:.leading,spacing:10){
            Text("Reference stills").font(.headline)
            Picker("Frame",selection:$scene.frame){ForEach(StageFrame.allCases){Text($0.title).tag($0)}}.pickerStyle(.segmented)
            Button("Save camera still",systemImage:"camera.aperture"){render([scene.camera])}
                .buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)
            Button("Save 6 matching angles",systemImage:"square.grid.2x2"){
                render([.front,.back,.left,.right,.top,.iso].map{scene.camera.framed($0)})
            }.buttonStyle(.bordered)
            Text("PNG references are rendered locally at \(scene.frame.dimensions.width) × \(scene.frame.dimensions.height). Grid and selection guides are not included. Save the stage to attach references to its canvas node.")
                .font(.caption).foregroundStyle(.secondary)
            if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
            if busy{ProgressView()}
        }.disabled(busy)
    }

    private func slider(_ label:String,value:Binding<Double>,range:ClosedRange<Double>)->some View{
        VStack(alignment:.leading,spacing:3){
            HStack{Text(label).font(.subheadline);Spacer();Text(String(format:"%.2f",value.wrappedValue)).font(.caption.monospacedDigit())}
            Slider(value:value,in:range)
        }
    }

    private var existingAssets:some View{
        NavigationStack{
            List {
                let glbs=(store.project?.assets ?? []).filter{$0.relativePath.lowercased().hasSuffix(".glb")}
                if glbs.isEmpty{Text("No local GLB assets. Import a static Sculta GLB from Files first.").foregroundStyle(.secondary)}
                ForEach(glbs){asset in
                    Button(asset.name){
                        do{try addExisting(asset);chooseAsset=false}catch{report(error)}
                    }
                }
            }.navigationTitle("Project GLB models").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){chooseAsset=false}}}
        }
    }

    private func report(_ error:Error){status=error.localizedDescription;store.error=error.localizedDescription}

    private func loadExisting(){
        guard let id=store.selectedID else{return}
        for path in Set(scene.objects.compactMap(\.modelPath)) where imported[path]==nil{
            do{
                guard path.lowercased().hasSuffix(".glb") else{throw StudioError.message("Unsupported model extension.")}
                imported[path]=try StaticGLB.read(Disk.asset(path,projectId:id))
            }catch{importErrors[path]=error.localizedDescription}
        }
    }

    private func attachModel(path:String,name:String,node:SCNNode)throws{
        guard scene.objects.count<64 else{throw StudioError.message("Stage supports up to 64 objects.")}
        // Keep imported geometry bounded for interactive preview; primitive objects remain cheap.
        guard scene.objects.filter({$0.primitive == .model}).count<8 else{throw StudioError.message("Stage supports up to 8 imported models.")}
        imported[path]=node
        var item=StageObjectSpec.create(.model,name:name)
        item.modelPath=path
        scene.objects.append(item);selection=item.id;status="Added \(name)"
    }

    private func addExisting(_ asset:MediaAsset)throws{
        guard let id=store.selectedID,asset.relativePath.lowercased().hasSuffix(".glb"),asset.sourceProjectId==nil || asset.sourceProjectId==id else{throw StudioError.message("Select a GLB stored in this project.")}
        let node:SCNNode
        if let cached=imported[asset.relativePath]{node=cached}
        else{node=try StaticGLB.read(Disk.asset(asset.relativePath,projectId:id))}
        try attachModel(path:asset.relativePath,name:asset.name,node:node)
    }

    private func importModel(_ url:URL)throws{
        guard let id=store.selectedID,url.pathExtension.lowercased()=="glb",scene.objects.count<64,scene.objects.filter({$0.primitive == .model}).count<8 else{throw StudioError.message("Select a static .glb file within stage limits.")}
        let access=url.startAccessingSecurityScopedResource()
        defer{if access{url.stopAccessingSecurityScopedResource()}}
        let props=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard props.isRegularFile==true,let bytes=props.fileSize,bytes<=StaticGLB.maximumBytes else{throw StudioError.message("GLB must be smaller than 48 MB.")}
        let node=try StaticGLB.read(url)
        let relative="assets/3d/\(UID()).glb",destination=try Disk.asset(relative,projectId:id)
        try Disk.fm.createDirectory(at:destination.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Disk.fm.copyItem(at:url,to:destination)
        let asset=MediaAsset(relativePath:relative,kind:"model3d",name:url.lastPathComponent,sizeBytes:bytes,mimeType:"model/gltf-binary")
        store.mutate{$0.assets.append(asset)}
        guard store.project?.assets.contains(where:{$0.id==asset.id})==true else{
            try? Disk.fm.removeItem(at:destination)
            throw StudioError.message("Could not register imported model in project assets.")
        }
        try attachModel(path:relative,name:url.deletingPathExtension().lastPathComponent,node:node)
    }

    private func render(_ cameras:[StageCameraSpec]){
        guard !busy,let id=store.selectedID else{return}
        // Missing or unsupported imported models must not silently disappear in a reference still.
        let missing=scene.objects.contains{$0.visible && $0.primitive == .model && ($0.modelPath.flatMap{imported[$0]}) == nil}
        guard !missing else{report(StudioError.message("A visible model could not be loaded. Remove it or import it again before rendering."));return}
        busy=true;status="Preparing reference render…";let frozen=scene
        Task{@MainActor in
            defer{busy=false}
            do{
                for camera in cameras{
                    guard store.selectedID==id else{throw StudioError.message("Project selection changed during render.")}
                    await Task.yield()
                    var shot=frozen;shot.camera=camera
                    let asset=try autoreleasepool{try saveStill(shot,project:id)}
                    store.mutate{$0.assets.append(asset)}
                    guard store.project?.assets.contains(where:{$0.id==asset.id})==true else{
                        if let url=try? Disk.asset(asset.relativePath,projectId:id){try? Disk.fm.removeItem(at:url)}
                        throw StudioError.message("Could not register rendered still in project assets.")
                    }
                    rendered.append(asset)
                    status="Saved \(rendered.count) reference still(s)."
                }
            }catch{report(error)}
        }
    }

    private func saveStill(_ shot:StageSceneSpec,project id:String)throws->MediaAsset {
        let built=StageRenderer.build(shot,models:imported,showGrid:false)
        let renderer=SCNRenderer(device:nil,options:nil);renderer.scene=built.scene;renderer.pointOfView=built.camera
        let dims=shot.frame.dimensions
        let pic=renderer.snapshot(atTime:0,with:CGSize(width:CGFloat(dims.width),height:CGFloat(dims.height)),antialiasingMode:.multisampling4X)
        guard let png=pic.pngData(),!png.isEmpty else{throw StudioError.message("Snapshot failed.")}
        let relative="assets/image/\(UID()).png",url=try Disk.asset(relative,projectId:id)
        try Disk.fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try png.write(to:url,options:.atomic)
        return MediaAsset(relativePath:relative,kind:"image",name:"3D \(shot.camera.angle.title) reference.png",sizeBytes:png.count,category:"scene",mimeType:"image/png",width:dims.width,height:dims.height)
    }
}
