import SwiftUI
import AVKit
import UIKit
struct TakeComparison:View {
    @Environment(\.dismiss) var dismiss
    let takes:[NodeTake]
    let projectID:String
    let choose:(Int)->Void
    @State private var left=0
    @State private var right=0
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
        Text("A/B comparison").font(.title2.bold());Text("Compare actual saved outputs before choosing the active take.").font(.caption).foregroundStyle(.secondary)
        if !takes.isEmpty{
            HStack{Picker("A",selection:$left){ForEach(takes.indices,id:\.self){Text("Take \($0+1)").tag($0)}};Spacer();Picker("B",selection:$right){ForEach(takes.indices,id:\.self){Text("Take \($0+1)").tag($0)}}}
            HStack(alignment:.top,spacing:10){panel(left,"A");panel(right,"B")}
            HStack{Button("Use A"){choose(left);dismiss()}.buttonStyle(.borderedProminent);Spacer();Button("Use B"){choose(right);dismiss()}.buttonStyle(.borderedProminent)}
        }
    }.padding(16)}.navigationTitle("Compare takes").toolbar{Button("Done"){dismiss()}}.onAppear{right=max(0,takes.count-1)}}}
    func panel(_ index:Int,_ label:String)->some View{
        VStack(alignment:.leading,spacing:7){
            if takes.indices.contains(index){let t=takes[index];Text(label+" · "+(t.modelId ?? "Take "+String(index+1))).font(.headline).lineLimit(2)
                if let asset=t.outputAssets?.first,let path=try? Disk.asset(asset.relativePath,projectId:projectID){
                    if asset.kind=="image",let img=UIImage(contentsOfFile:path.path){Image(uiImage:img).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:8))}
                    else if ["video","audio"].contains(asset.kind){TakePlayer(url:path).id(path).frame(height:180)}
                    else {Text(asset.name).font(.caption)}
                }
                if let text=t.textContent{Text(text).font(.caption).textSelection(.enabled)}
                Text(t.prompt).font(.caption2).foregroundStyle(.secondary).lineLimit(8)
                if let cost=t.costUsd{Text(String(format:"$%.4f",cost)).font(.caption.monospacedDigit())}
            }
        }.frame(maxWidth:.infinity,alignment:.leading).card()
    }
}
struct TakePlayer:View{
    let url:URL
    @State private var player:AVPlayer?
    var body:some View{VideoPlayer(player:player).onAppear{player=AVPlayer(url:url)}.onDisappear{player?.pause();player=nil}}
}
