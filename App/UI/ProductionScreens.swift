import SwiftUI
import UIKit
import AVKit
import UniformTypeIdentifiers

struct StoryboardScreen:View {
    @EnvironmentObject var store:StudioStore
    @State private var editing:Shot?
    @State private var showEntities=false
    @State private var buildConfirm=false
    var shots:[Shot] {store.project?.active.nodes.first{$0.type == .script}?.data.scriptShots ?? []}
    var body:some View {
        ScrollView {VStack(alignment:.leading,spacing:14){
            HStack{VStack(alignment:.leading){Text("Storyboard").font(.title2.bold());Text("\(shots.count) shots · \(Int(shots.reduce(0){$0+$1.durationSec})) seconds").font(.caption).foregroundStyle(.secondary)};Spacer();Button{showEntities=true}label:{Image(systemName:"person.2.crop.square.stack").font(.title2)};Button{editing=Shot(index:shots.count+1,title:"Shot \(shots.count+1)") }label:{Image(systemName:"plus.circle.fill").font(.title2).foregroundStyle(Theme.accent)}}
            if !shots.isEmpty{Button("Build shot workflow",systemImage:"point.3.connected.trianglepath.dotted"){buildConfirm=true}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)}
            if shots.isEmpty{ContentUnavailableView("No shots",systemImage:"rectangle.grid.2x2",description:Text("Create your shot list and lock cast and style before generating.")).frame(minHeight:220)}
            ForEach(shots){shot in Button{editing=shot}label:{
                VStack(alignment:.leading,spacing:10){HStack{Text(String(format:"%02d",shot.index)).font(.caption.bold().monospaced()).foregroundStyle(Theme.accent);Spacer();Text("\(Int(shot.durationSec))s").font(.caption.monospaced()).foregroundStyle(.secondary)}
                    if let p=store.project,let n=p.active.nodes.first(where:{$0.id==shot.imageNodeId}),let ref=n.data.outputAssets?.first(where:{$0.kind=="image"}),let url=try? Disk.asset(ref.relativePath,projectId:p.id),let img=UIImage(contentsOfFile:url.path){Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:220).clipShape(RoundedRectangle(cornerRadius:10))}
                    else {RoundedRectangle(cornerRadius:10).fill(Theme.subtle).frame(height:105).overlay(Image(systemName:"rectangle.inset.filled.and.person.filled").font(.largeTitle).foregroundStyle(.secondary))}
                    Text(shot.title).font(.headline);Text(shot.visualPrompt.isEmpty ? "Add visual direction":shot.visualPrompt).lineLimit(4).font(.subheadline).foregroundStyle(.secondary)
                    if let dialogue=shot.dialogue,!dialogue.isEmpty{Label(dialogue,systemImage:"quote.bubble").font(.caption).foregroundStyle(.secondary)}
                }.card()
            }.buttonStyle(.plain).contextMenu{
                Button("Move earlier"){move(shot.id,-1)}
                Button("Move later"){move(shot.id,1)}
                Button("Delete shot",role:.destructive){replace(shots.filter{$0.id != shot.id})}}}
        }.padding(16)}.sheet(item:$editing){shot in ShotForm(shot:shot){updated in var list=shots;if let i=list.firstIndex(where:{$0.id==updated.id}){list[i]=updated}else{list.append(updated)};replace(list)}}
        .sheet(isPresented:$showEntities){EntityScreen()}
        .confirmationDialog("Create connected image, video and dialogue nodes for shots without a workflow?",isPresented:$buildConfirm,titleVisibility:.visible){Button("Create workflow"){buildWorkflow()};Button("Cancel",role:.cancel){}}
    }
    func move(_ id:String,_ delta:Int){
        var list=shots;guard let i=list.firstIndex(where:{$0.id==id}),list.indices.contains(i+delta)else{return};list.swapAt(i,i+delta);replace(list)
    }
    func buildWorkflow(){
        let ratio=store.project?.meta.aspectRatio ?? "9:16"
        store.canvas{c in
            guard let scriptIndex=c.nodes.firstIndex(where:{$0.type == .script}),var list=c.nodes[scriptIndex].data.scriptShots else{return}
            let scriptID=c.nodes[scriptIndex].id
            let editorID:String
            if let editor=c.nodes.first(where:{$0.type == .editor}){editorID=editor.id}
            else{var editor=Node.make(.editor,x:920,y:240);editor.data.aspectRatio=ratio;editorID=editor.id;c.nodes.append(editor)}
            func addEdge(_ from:String,_ to:String){if !c.edges.contains(where:{$0.source==from && $0.target==to}){c.edges.append(Edge(source:from,target:to))}}
            for i in list.indices{
                if let id=list[i].imageNodeId,c.nodes.contains(where:{$0.id==id}){continue}
                let shot=list[i],y=Double(i)*200+35
                var image=Node.make(.image,x:320,y:y);image.data.label=shot.title+" · Keyframe";image.data.prompt=shot.visualPrompt;image.data.aspectRatio=ratio
                var video=Node.make(.video,x:590,y:y);video.data.label=shot.title+" · Motion";video.data.prompt=shot.motionPrompt ?? shot.visualPrompt;video.data.aspectRatio=ratio;video.data.durationSec=shot.durationSec
                c.nodes += [image,video];addEdge(scriptID,image.id);addEdge(image.id,video.id);addEdge(video.id,editorID);list[i].imageNodeId=image.id
                if let dialogue=shot.dialogue,!dialogue.isEmpty{var audio=Node.make(.audio,x:590,y:y+120);audio.data.label=shot.title+" · Dialogue";audio.data.prompt=dialogue;audio.data.dialogueText=dialogue;audio.data.audioTrackKind="voiceover";c.nodes.append(audio);addEdge(scriptID,audio.id);addEdge(audio.id,editorID)}
            }
            c.nodes[scriptIndex].data.scriptShots=list
        }
    }
    func replace(_ shots:[Shot]){store.canvas{c in
        var list=shots;for i in list.indices{list[i].index=i+1}
        if let i=c.nodes.firstIndex(where:{$0.type == .script}){c.nodes[i].data.scriptShots=list}
        else{var n=Node.make(.script,x:60,y:260);n.data.scriptShots=list;c.nodes.append(n)}
    }}
}
struct ShotForm:View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store:StudioStore
    @State var shot:Shot
    let save:(Shot)->Void
    var body:some View{NavigationStack{Form{
        TextField("Shot title",text:$shot.title);TextField("Scene / location",text:$shot.scene)
        Stepper("Duration: \(Int(shot.durationSec))s",value:$shot.durationSec,in:1...60,step:1)
        Section("Visual prompt"){TextEditor(text:$shot.visualPrompt).frame(minHeight:130)}
        Section("Motion / camera"){TextEditor(text:Binding(get:{shot.motionPrompt ?? ""},set:{shot.motionPrompt=$0})).frame(minHeight:80);TextField("Camera",text:Binding(get:{shot.camera ?? ""},set:{shot.camera=$0}));TextField("Lighting",text:Binding(get:{shot.lighting ?? ""},set:{shot.lighting=$0}))}
        Section("Dialogue"){TextEditor(text:Binding(get:{shot.dialogue ?? ""},set:{shot.dialogue=$0})).frame(minHeight:80)}
        Picker("Keyframe node",selection:$shot.imageNodeId){Text("None").tag(String?.none);ForEach(store.project?.active.nodes.filter{$0.type == .image} ?? []){n in Text(n.data.label).tag(Optional(n.id))}}
    }.navigationTitle("Shot").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){save(shot);dismiss()}}}}}
}
struct EntityScreen:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    @State private var name=""
    @State private var kind="character"
    @State private var desc=""
    @State private var visual=""
    @State private var showForm=false
    var body:some View {NavigationStack{
        List {
            Section("Continuity"){Toggle("Lock cast and style",isOn:Binding(get:{store.project?.active.consistencyLock?.locked ?? false},set:{v in store.canvas{c in var lock=c.consistencyLock ?? Consistency();lock.locked=v;c.consistencyLock=lock}}))
                TextField("Style bible",text:Binding(get:{store.project?.active.consistencyLock?.stylePrompt ?? ""},set:{v in store.canvas{c in var lock=c.consistencyLock ?? Consistency();lock.stylePrompt=v;c.consistencyLock=lock}}),axis:.vertical)}
            Section("Cast, locations, props"){ForEach(store.project?.meta.entities ?? []){e in VStack(alignment:.leading){Text(e.name).font(.headline);Text(e.kind.uppercased()).font(.caption2).foregroundStyle(Theme.accent);Text(e.description).font(.subheadline);Text(e.visualPrompt).font(.caption).foregroundStyle(.secondary)}
                .swipeActions{Button("Delete",role:.destructive){store.mutate{p in p.meta.entities?.removeAll{$0.id==e.id}; for i in p.canvases.indices {p.canvases[i].consistencyLock?.characterIds.removeAll{$0==e.id}}}}}}
                Button("Add entity",systemImage:"plus"){showForm=true}}
        }.navigationTitle("World bible").toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}
        .sheet(isPresented:$showForm){NavigationStack{Form{TextField("Name",text:$name);Picker("Kind",selection:$kind){Text("Character").tag("character");Text("Location").tag("scene");Text("Prop").tag("prop")};TextField("Description",text:$desc,axis:.vertical);TextField("Visual DNA",text:$visual,axis:.vertical)}.navigationTitle("New entity").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){showForm=false}};ToolbarItem(placement:.confirmationAction){Button("Add"){let e=Entity(name:name,kind:kind,description:desc,visualPrompt:visual);store.mutate{p in p.meta.entities=(p.meta.entities ?? [])+[e];if kind=="character",let i=p.canvases.firstIndex(where:{$0.id==p.meta.activeCanvasId}){var lock=p.canvases[i].consistencyLock ?? Consistency();lock.characterIds.append(e.id);p.canvases[i].consistencyLock=lock}};name="";desc="";visual="";showForm=false}.disabled(name.isEmpty)}}}}
    }}
}
struct AssetsScreen:View {
    @EnvironmentObject var store:StudioStore
    @State private var importer=false
    @State private var preview:MediaAsset?
    @State private var query=""
    var body:some View {
        ScrollView {VStack(alignment:.leading,spacing:14){
            HStack{VStack(alignment:.leading){Text("Media library").font(.title2.bold());Text("Local files · imported and generated media").font(.caption).foregroundStyle(.secondary)};Spacer();Button{importer=true}label:{Image(systemName:"plus.circle.fill").font(.title2).foregroundStyle(Theme.accent)}}
            TextField("Search assets",text:$query).padding(10).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
            let assets=store.project?.assets.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)} ?? []
            if assets.isEmpty{ContentUnavailableView("No media",systemImage:"photo.on.rectangle.angled",description:Text("Import video, photos, audio or text from Files."))}
            LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:10)],spacing:10){ForEach(assets){a in Button{preview=a}label:{VStack(alignment:.leading,spacing:8){AssetThumbnail(asset:a).frame(height:112);Text(a.name).font(.caption.weight(.semibold)).lineLimit(1);Text(a.kind.uppercased()).font(.caption2.monospaced()).foregroundStyle(Theme.accent)}.padding(9).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain).contextMenu {
                if ["image","video"].contains(a.kind){Button("Add to video track"){store.addClip(a,track:.video)}}
                if a.kind=="audio"{ForEach([Track.voice,.music,.effects],id:\.self){t in Button("Add to "+t.title){store.addClip(a,track:t)}}}
            }}}
        }.padding(16)}.fileImporter(isPresented:$importer,allowedContentTypes:[.image,.movie,.audio,.plainText],allowsMultipleSelection:true){r in switch r{case .success(let urls):Task{await store.importMedia(urls)};case .failure(let e):store.error=e.localizedDescription}}
            .sheet(item:$preview){a in AssetPreview(asset:a)}
    }
}
struct AssetThumbnail:View {
    @EnvironmentObject var store:StudioStore
    let asset:MediaAsset
    var body:some View {
        ZStack {RoundedRectangle(cornerRadius:10).fill(Theme.subtle)
            if asset.kind=="image",let pid=store.selectedID,let url=try? Disk.asset(asset.relativePath,projectId:pid),let img=UIImage(contentsOfFile:url.path){Image(uiImage:img).resizable().scaledToFill().clipped()}
            else{Image(systemName:asset.kind=="video" ? "play.rectangle.fill":asset.kind=="audio" ? "waveform":asset.kind=="model3d" ? "cube.transparent":"doc.text").font(.system(size:30)).foregroundStyle(.secondary)}
        }.clipShape(RoundedRectangle(cornerRadius:10))
    }
}
struct AssetPreview:View {
    @EnvironmentObject var store:StudioStore
    @Environment(\.dismiss) var dismiss
    let asset:MediaAsset
    @State private var player:AVPlayer?
    @State private var showMask=false
    var body:some View {NavigationStack{ScrollView{VStack(spacing:16){
        if let pid=store.selectedID,let url=try? Disk.asset(asset.relativePath,projectId:pid){
            if asset.kind=="image",let img=UIImage(contentsOfFile:url.path){Image(uiImage:img).resizable().scaledToFit()}
            else if ["audio","video"].contains(asset.kind){VideoPlayer(player:player).frame(minHeight:220).onAppear{player=AVPlayer(url:url)}.onDisappear{player?.pause();player=nil}}
            else if asset.kind=="model3d"{VStack(spacing:12){Image(systemName:"cube.transparent").font(.system(size:54)).foregroundStyle(Theme.accent);Text("3D model").font(.headline);Text("Open a 3D Stage node and choose this asset to preview and edit it.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)}.padding(20)}
            else if let text=try? String(contentsOf:url,encoding:.utf8){Text(text).textSelection(.enabled)}
            ShareLink(item:url){Label("Share file",systemImage:"square.and.arrow.up")}
            if asset.kind=="image"{Button("Mask & edit",systemImage:"paintbrush.pointed"){showMask=true}.buttonStyle(.bordered)}
            if ["video","image"].contains(asset.kind){Button("Add to timeline"){store.addClip(asset,track:.video);dismiss()}.buttonStyle(.borderedProminent)}
            if asset.kind=="audio"{ForEach([Track.voice,.music,.effects],id:\.self){t in Button("Add to "+t.title){store.addClip(asset,track:t);dismiss()}.buttonStyle(.bordered)}}
        }
    }.padding(16)}.navigationTitle(asset.name).navigationBarTitleDisplayMode(.inline).toolbar{Button("Done"){dismiss()}}.sheet(isPresented:$showMask){MaskEditor(asset:asset)}}}
}
