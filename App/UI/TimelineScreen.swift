import SwiftUI
import UIKit
import AVKit

struct TimelineScreen:View {
    @EnvironmentObject var store:StudioStore
    @State private var clip:Clip?
    @State private var track:Track = .video
    @State private var choose=false
    @State private var showOptions=false
    @State private var showSub=false
    @State private var share=false
    @State private var progress=0.0
    @State private var renderJob:Task<Void,Never>?
    @State private var finished:URL?
    @State private var player:AVPlayer?
    var body:some View {
        let t=store.currentTimeline
        ScrollView {VStack(alignment:.leading,spacing:15){
            HStack{VStack(alignment:.leading){Text("Timeline").font(.title2.bold());Text(String(format:"%.1f seconds · %d fps · %@",t.end,t.fps,t.resolution)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)};Spacer();Button{showOptions=true}label:{Image(systemName:"slider.horizontal.3").font(.title2)}}
            ZStack {RoundedRectangle(cornerRadius:16).fill(.black)
                if let player=player {VideoPlayer(player:player).clipShape(RoundedRectangle(cornerRadius:16))}
                else {VStack(spacing:8){Image(systemName:"play.rectangle").font(.system(size:40)).foregroundStyle(.secondary);Text("Local master preview").font(.caption).foregroundStyle(.secondary)}}
            }.frame(height:235)
            if let finished {HStack{Label("MP4 ready",systemImage:"checkmark.circle.fill").foregroundStyle(Theme.accent);Spacer();ShareLink(item:finished){Label("Share",systemImage:"square.and.arrow.up")}}.font(.subheadline)}
            HStack{Text("TRACKS").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(.secondary);Spacer();Button("Reflow video"){store.timeline{t in var end=0.0;for i in t.clips.indices where t.clips[i].track == .video {t.clips[i].startSec=end;end+=t.clips[i].durationSec}}}.font(.caption)}
            HStack(alignment:.top,spacing:4){
                VStack(spacing:6){Text("TIME").font(.caption2.monospaced()).frame(height:23)
                    ForEach(Track.allCases,id:\.self){tr in VStack(spacing:5){Text(tr.title).font(.caption2.weight(.semibold));Button{track=tr;choose=true}label:{Image(systemName:"plus.circle").foregroundStyle(Theme.accent)}}.frame(width:64,height:51).background(Theme.panel,in:RoundedRectangle(cornerRadius:7))}
                }
                ScrollView(.horizontal,showsIndicators:true){VStack(alignment:.leading,spacing:6){
                    let width=max(260,t.end*48+80)
                    HStack(spacing:0){ForEach(0..<max(5,Int(ceil(t.end))+2),id:\.self){i in Text("\(i)s").font(.caption2.monospaced()).foregroundStyle(.secondary).frame(width:48,alignment:.leading)}}.frame(width:width,height:23,alignment:.leading).clipped()
                    ForEach(Track.allCases,id:\.self){tr in
                        ZStack(alignment:.leading){
                            RoundedRectangle(cornerRadius:7).fill(Theme.subtle).frame(width:width,height:51)
                            ForEach(t.clips.filter{$0.track==tr}){item in
                                Button{clip=item}label:{Text(item.label).lineLimit(1).font(.caption2.weight(.medium)).padding(.horizontal,5).frame(width:max(24,item.durationSec*48),height:43,alignment:.leading).background(tr == .video ? Color.purple.opacity(0.7):Theme.accent.opacity(0.45),in:RoundedRectangle(cornerRadius:6))}.buttonStyle(.plain).offset(x:item.startSec*48)
                            }
                        }
                    }
                }}
            }
            HStack {Text("Subtitles").font(.headline);Spacer();Button("Add",systemImage:"plus"){showSub=true}}
            ForEach(t.subtitles){s in HStack{Text(String(format:"%.1f–%.1f",s.startSec,s.endSec)).font(.caption.monospacedDigit()).foregroundStyle(.secondary);Text(s.text).font(.caption);Spacer();Button(role:.destructive){store.timeline{$0.subtitles.removeAll{$0.id==s.id}}}label:{Image(systemName:"trash")}}.card()}
            if renderJob != nil {ProgressView(value:progress).tint(Theme.accent);Button("Cancel render",role:.destructive){renderJob?.cancel()}}
            else{Button{render(t)}label:{Label("Render MP4 locally",systemImage:"film").frame(maxWidth:.infinity).padding(.vertical,5)}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black).disabled(t.clips.filter{$0.track == .video}.isEmpty)}
            Text("Local export mixes video, stills, voice, music and effects. The video track must be contiguous.").font(.caption).foregroundStyle(.secondary)
        }.padding(16)}
        .sheet(item:$clip){c in ClipEditor(clip:c){updated in store.timeline{t in if let i=t.clips.firstIndex(where:{$0.id==c.id}){t.clips[i]=updated}}}delete:{store.timeline{$0.clips.removeAll{$0.id==c.id}}}}
        .sheet(isPresented:$choose){NavigationStack{List(store.project?.assets.filter{track == .video ? ["video","image"].contains($0.kind):$0.kind=="audio"} ?? []){a in Button{store.addClip(a,track:track);choose=false}label:{Label(a.name,systemImage:a.kind=="audio" ? "waveform":"film")}}.navigationTitle("Add to "+track.title).toolbar{Button("Done"){choose=false}}}}
        .sheet(isPresented:$showOptions){NavigationStack{Form{Picker("Aspect ratio",selection:Binding(get:{store.currentTimeline.aspectRatio},set:{v in store.timeline{$0.aspectRatio=v}})){ForEach(["9:16","16:9","1:1","4:3"],id:\.self){Text($0)}};Picker("Resolution",selection:Binding(get:{store.currentTimeline.resolution},set:{v in store.timeline{$0.resolution=v}})){ForEach(["720p","1080p"],id:\.self){Text($0)}};Picker("FPS",selection:Binding(get:{store.currentTimeline.fps},set:{v in store.timeline{$0.fps=v}})){ForEach([24,25,30,60],id:\.self){Text("\($0)").tag($0)}};Toggle("Keep original clip sound",isOn:Binding(get:{store.currentTimeline.keepClipAudio ?? true},set:{v in store.timeline{$0.keepClipAudio=v}}));Toggle("Burn subtitles",isOn:Binding(get:{store.currentTimeline.burnSubtitles ?? true},set:{v in store.timeline{$0.burnSubtitles=v}}))}.navigationTitle("Export settings").toolbar{Button("Done"){showOptions=false}}}}
        .sheet(isPresented:$showSub){SubtitleForm(maxEnd:t.end){s in store.timeline{$0.subtitles.append(s)}}}
        .onDisappear{player?.pause()}
    }
    func render(_ t:Timeline){
        guard let id=store.selectedID else{return};progress=0;player?.pause();player=nil;finished=nil
        renderJob=Task{@MainActor in
            defer{renderJob=nil}
            do{let url=try await LocalRender.render(t,projectID:id){progress=$0}
                let relative="assets/video/\(UID()).mp4";let dst=try Disk.asset(relative,projectId:id)
                try Disk.fm.createDirectory(at:dst.deletingLastPathComponent(),withIntermediateDirectories:true);try Disk.fm.copyItem(at:url,to:dst)
                if store.selectedID==id{store.mutate{$0.assets.append(MediaAsset(relativePath:relative,kind:"video",name:"Final master.mp4",durationSec:t.end))}}
                finished=dst;player=AVPlayer(url:dst)
            }catch{if !Task.isCancelled{store.error=error.localizedDescription}}
        }
    }
}
struct ClipEditor:View {
    @Environment(\.dismiss) var dismiss
    @State var clip:Clip
    let save:(Clip)->Void
    let delete:()->Void
    var body:some View{NavigationStack{Form{
        TextField("Name",text:$clip.label)
        Section("Timing (seconds)"){
            TextField("Timeline start",value:$clip.startSec,format:.number).keyboardType(.decimalPad)
            TextField("Duration",value:$clip.durationSec,format:.number).keyboardType(.decimalPad)
            if clip.kind != "image" {TextField("Trim start",value:Binding(get:{clip.trimStartSec ?? 0},set:{clip.trimStartSec=$0}),format:.number).keyboardType(.decimalPad)}
            if let duration=clip.sourceDurationSec{LabeledContent("Source duration",value:String(format:"%.2f",duration))}
            if clip.kind=="video"{Slider(value:Binding(get:{clip.speed ?? 1},set:{clip.speed=$0;clip.trimEndSec=nil}),in:0.5...2,step:0.1);Text(String(format:"Speed %.1f×",clip.speed ?? 1))}
        }
        if clip.track == .video{
            Section("Local transitions & color grading"){
                Picker("Filter",selection:Binding(get:{clip.filterPreset ?? "none"},set:{clip.filterPreset=$0})){ForEach(["none","cinema","noir","warm","cool","vivid"],id:\.self){Text($0.capitalized)}}
                Picker("Transition",selection:Binding(get:{clip.transitionIn ?? "none"},set:{clip.transitionIn=$0})){ForEach(["none","fade","dissolve","wipeleft","wiperight","slideleft"],id:\.self){Text($0.capitalized)}}
                Slider(value:Binding(get:{clip.transitionDurationSec ?? 0.3},set:{clip.transitionDurationSec=$0}),in:0.1...2,step:0.1);Text("Transition duration")
                Slider(value:Binding(get:{clip.brightness ?? 0},set:{clip.brightness=$0}),in:-1...1);Text("Brightness")
                Slider(value:Binding(get:{clip.contrast ?? 1},set:{clip.contrast=$0}),in:0...2);Text("Contrast")
                Slider(value:Binding(get:{clip.saturation ?? 1},set:{clip.saturation=$0}),in:0...2);Text("Saturation")
                Button("Reset effects for local render"){clip.filterPreset="none";clip.transitionIn="none";clip.brightness=0;clip.contrast=1;clip.saturation=1}
            }}
        Section("Sound"){Toggle("Muted",isOn:Binding(get:{clip.muted ?? false},set:{clip.muted=$0}));Slider(value:Binding(get:{clip.volume ?? 1},set:{clip.volume=$0}),in:0...1);Text("Volume: \(Int((clip.volume ?? 1)*100))%")}
        Button("Remove from timeline",role:.destructive){delete();dismiss()}
    }.navigationTitle("Clip inspector").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){clip.trimEndSec=nil;save(clip);dismiss()}.disabled(!clip.startSec.isFinite || !clip.durationSec.isFinite || clip.startSec<0 || clip.durationSec<=0 || clip.startSec>600 || clip.durationSec>600)}}}}
}
struct SubtitleForm:View {
    @Environment(\.dismiss) var dismiss
    let maxEnd:Double
    let save:(Subtitle)->Void
    @State private var start=0.0
    @State private var end=1.0
    @State private var text=""
    var body:some View{NavigationStack{Form{TextField("Caption",text:$text,axis:.vertical);TextField("Start",value:$start,format:.number).keyboardType(.decimalPad);TextField("End",value:$end,format:.number).keyboardType(.decimalPad)}.navigationTitle("Subtitle").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Add"){save(Subtitle(text:text,startSec:start,endSec:end));dismiss()}.disabled(text.isEmpty || start<0 || end<=start || end>maxEnd)}}}}
}
