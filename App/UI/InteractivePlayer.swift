import SwiftUI
import AVKit
import Combine
import UIKit

@MainActor struct InteractivePlayer:View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var runtime:StoryRuntime
    let client:EngineClient;let projectID:String
    @State private var mediaURL:URL?
    @State private var player:AVPlayer?
    @State private var loading=false
    @State private var notice=""
    let timer=Timer.publish(every:0.1,on:.main,in:.common).autoconnect()
    init(client:EngineClient,projectID:String,story:JSONMap){self.client=client;self.projectID=projectID;_runtime=StateObject(wrappedValue:StoryRuntime(story:story))}
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
        HStack{Text(runtime.node.string("title","Story preview")).font(.title2.bold());Spacer();Button("Restart"){runtime.restart()}}
        ZStack{
            RoundedRectangle(cornerRadius:14).fill(.black)
            if let mediaURL{
                if ["png","jpg","jpeg","webp"].contains(mediaURL.pathExtension.lowercased()),let image=UIImage(contentsOfFile:mediaURL.path){Image(uiImage:image).resizable().scaledToFit()}
                else if let player{VideoPlayer(player:player).allowsHitTesting(false)}
            }else{VStack{Image(systemName:"film").font(.largeTitle).foregroundStyle(Theme.accent);Text(runtime.node.string("summary","Placeholder preview")).font(.caption).multilineTextAlignment(.center).padding()}}
            if loading{ProgressView()}
            if let event=runtime.activeEvent,event.string("kind")=="hotspot"{GeometryReader{g in
                let h=event.object("hotspot");let x=max(0,min(100,h.number("xPct",50))),y=max(0,min(100,h.number("yPct",50)))
                let w=max(36,g.size.width*min(100,max(1,h.number("widthPct",20)))/100),height=max(36,g.size.height*min(100,max(1,h.number("heightPct",20)))/100)
                Button{runtime.hitHotspot()}label:{Text(h.string("label","Tap")).font(.caption.bold()).padding(4).frame(width:w,height:height).background(Theme.accent.opacity(0.35),in:RoundedRectangle(cornerRadius:6)).overlay(RoundedRectangle(cornerRadius:6).stroke(Theme.accent,lineWidth:2))}.position(x:g.size.width*x/100,y:g.size.height*y/100)
            }}
        }.frame(height:300).clipShape(RoundedRectangle(cornerRadius:14))
        ProgressView(value:min(1,runtime.elapsed/runtime.duration)).tint(Theme.accent)
        if !notice.isEmpty{Text(notice).font(.caption).foregroundStyle(.secondary)}
        Text(runtime.node.string("dialogue")).font(.headline)
        if !runtime.definitions.isEmpty{HStack{ForEach(runtime.definitions.compactMap{DocumentRow($0,titleKey:"name")}){d in Text(d.title+": "+String(describing:runtime.variables[d.id] ?? 0)).font(.caption2).padding(5).background(Theme.panel,in:RoundedRectangle(cornerRadius:5))}}}
        if runtime.finished{Text("ENDING · "+runtime.node.object("ending").string("title",runtime.node.string("title","Story complete"))).font(.title2.bold()).foregroundStyle(Theme.accent);Button("Play again"){runtime.restart()}.buttonStyle(.borderedProminent)}
        if runtime.waitingChoices{
            Text("Choose your path").font(.headline);if runtime.countdown>0{Text(String(format:"%.1f seconds",runtime.countdown)).font(.caption.monospacedDigit())}
            let branch=runtime.node.object("branchInteraction")
            BranchInteractionPanel(spec:branch,choices:runtime.choices,available:{runtime.available($0)},choose:{runtime.choose($0)}).id(runtime.entry)
            ForEach(runtime.choices){choice in Button{runtime.choose(choice)}label:{VStack(alignment:.leading){Text(choice.title).font(.headline);if !runtime.available(choice){Text(choice.raw.string("lockedHint","Locked")).font(.caption)}}.frame(maxWidth:.infinity,alignment:.leading).card()}.buttonStyle(.plain).disabled(!runtime.available(choice))}
        }
        if let event=runtime.activeEvent,event.string("kind")=="qte"{Text(event.object("qte").string("prompt","Tap quickly!")).font(.title3.bold());ProgressView(value:min(1,runtime.countdown/max(0.1,event.object("qte").number("windowMs",3000)/1000)));Button("Tap · \(runtime.taps)"){runtime.tapQTE()}.buttonStyle(.borderedProminent)}
        if !runtime.feedback.isEmpty{Text(runtime.feedback).font(.caption).foregroundStyle(Theme.accent)}
    }.padding(16)}.navigationTitle("Native player preview").toolbar{Button("Done"){dismiss()}}
        .task(id:runtime.entry){await loadMedia()}
        .onReceive(timer){_ in
            guard !loading else{return}
            let time=player?.currentTime().seconds
            runtime.tick(0.1,mediaTime:time?.isFinite==true ? time:nil)
            if runtime.shouldPause{player?.pause()}else if let player,player.rate==0{player.play()}
        }.onDisappear{player?.pause()}
    }}
    func loadMedia()async{
        player?.pause();player=nil;mediaURL=nil;notice="";loading=false;let entry=runtime.entry
        guard let path=runtime.node.object("media")["assetPath"] as? String,!path.isEmpty else{return}
        loading=true;defer{if runtime.entry==entry{loading=false}}
        do{let file=try await client.storyMedia(projectID,path);guard entry==runtime.entry,!Task.isCancelled else{return};mediaURL=file
            if ["mp4","mov","m4v","mkv","webm"].contains(file.pathExtension.lowercased()){player=AVPlayer(url:file);player?.play()}
        }catch{if runtime.entry==entry && !Task.isCancelled{notice="Media unavailable; using placeholder preview."}}
    }
}
