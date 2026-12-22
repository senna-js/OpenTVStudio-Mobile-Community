import SwiftUI

/// Native touch interaction for upstream branch modes. The original exported
/// engine player remains available for advanced animation and authored effects.
struct BranchInteractionPanel:View {
    let spec:JSONMap
    let choices:[DocumentRow]
    let available:(DocumentRow)->Bool
    let choose:(DocumentRow)->Void
    @State private var actor=CGPoint(x:50,y:60)
    @State private var draggingChoice:String?
    @State private var location:CGPoint?
    @State private var nearChoice:String?
    @State private var hover=false
    var mode:String{spec.string("mode","drama_buttons")}
    private var zones:[JSONMap]{spec.objects("zones")}
    var body:some View{
        if ["scene_hotspots","character_walk","prop_drag"].contains(mode){
            VStack(alignment:.leading,spacing:8){
                Text(spec.string("promptText",mode=="prop_drag" ? "Drag a choice to the target" : mode=="character_walk" ? "Move the character into a choice zone" : "Tap a zone to choose")).font(.caption)
                GeometryReader{g in
                    ZStack{
                        RoundedRectangle(cornerRadius:12).fill(Theme.panel)
                        if mode=="prop_drag"{propTarget(g.size)}
                        else{
                            ForEach(choices){row in
                                let zone=zoneFor(row.id)
                                if let zone{
                                    let allowed=available(row)
                                    let radius=max(6,min(35,zone.number("radiusPct",11)))
                                    let diameter=max(44,min(g.size.width,g.size.height)*radius*2/100)
                                    Button{if mode=="scene_hotspots",allowed{choose(row)}else if mode=="character_walk",allowed{actor=CGPoint(x:zone.number("xPct",50),y:zone.number("yPct",50));nearChoice=row.id}}label:{
                                        Text(zone.string("hint",row.title)).font(.caption2.bold()).multilineTextAlignment(.center).padding(5).frame(width:diameter,height:diameter).background(Theme.accent.opacity(allowed ? 0.15:0.04),in:Circle()).overlay(Circle().stroke(allowed ? Theme.accent:.gray,lineWidth:1))
                                    }.buttonStyle(.plain).disabled(!allowed).position(point(zone,g.size))
                                }
                            }
                            if mode=="character_walk"{
                                Image(systemName:"figure.walk.circle.fill").font(.system(size:34)).foregroundStyle(Theme.accent).background(.black,in:Circle()).position(x:g.size.width*actor.x/100,y:g.size.height*actor.y/100)
                                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("stageChoice")).onChanged{v in
                                        actor=percent(v.location,g.size);nearChoice=nearest(actor)?.id
                                    }.onEnded{_ in nearChoice=nearest(actor)?.id})
                            }
                        }
                        if mode=="prop_drag",let id=draggingChoice,let item=choices.first(where:{$0.id==id}),let location{
                            Text(item.title).font(.caption.bold()).padding(8).background(Theme.accent,in:RoundedRectangle(cornerRadius:8)).foregroundStyle(.black).position(location).allowsHitTesting(false)
                        }
                    }.coordinateSpace(name:"stageChoice")
                }.frame(height:210)
                if mode=="character_walk",let id=nearChoice,let item=choices.first(where:{$0.id==id}),available(item){Button("Confirm "+item.title){choose(item)}.buttonStyle(.borderedProminent).task(id:id){let delay=max(100,min(5000,spec.number("confirmDwellMs",650)));try? await Task.sleep(nanoseconds:UInt64(delay*1_000_000));if !Task.isCancelled,nearChoice==id{choose(item)}}}
            }.onAppear{let a=spec.object("actor");actor=CGPoint(x:max(0,min(100,a.number("startX",50))),y:max(0,min(100,a.number("startY",60))))}
        }
    }
    private func zoneFor(_ id:String)->JSONMap?{zones.first{$0.string("choiceId")==id}}
    private func point(_ zone:JSONMap,_ size:CGSize)->CGPoint{CGPoint(x:size.width*max(0,min(100,zone.number("xPct",50)))/100,y:size.height*max(0,min(100,zone.number("yPct",50)))/100)}
    private func percent(_ point:CGPoint,_ size:CGSize)->CGPoint{CGPoint(x:max(0,min(100,point.x/max(1,size.width)*100)),y:max(0,min(100,point.y/max(1,size.height)*100)))}
    private func nearest(_ p:CGPoint)->DocumentRow?{
        choices.first{row in
            guard available(row),let z=zoneFor(row.id)else{return false}
            let dx=Double(p.x)-z.number("xPct",50),dy=Double(p.y)-z.number("yPct",50)
            return hypot(dx,dy)<=z.number("radiusPct",11)
        }
    }
    private func propTarget(_ size:CGSize)->some View{
        let target=spec.object("dropTarget")
        let destination=CGPoint(x:size.width*max(0,min(100,target.number("xPct",50)))/100,y:size.height*max(0,min(100,target.number("yPct",44)))/100)
        return ZStack{
            VStack{Image(systemName:"tray.and.arrow.down").font(.title);Text(target.string("label","Drop here")).font(.caption)}.frame(width:112,height:76).overlay(RoundedRectangle(cornerRadius:10).stroke(hover ? Theme.accent:Color.secondary,style:StrokeStyle(lineWidth:2,dash:[6]))).position(destination)
            ForEach(Array(choices.prefix(6).enumerated()),id:\.offset){index,row in
                if available(row){
                    let start=CGPoint(x:size.width*CGFloat(index%3+1)/4,y:size.height-28-CGFloat(index/3)*45)
                    Text(row.title).lineLimit(1).font(.caption2.bold()).padding(6).frame(width:max(60,size.width/3-12)).background(Theme.subtle,in:RoundedRectangle(cornerRadius:8)).position(start).opacity(draggingChoice==row.id ? 0.2:1)
                        .gesture(DragGesture(minimumDistance:3,coordinateSpace:.named("stageChoice")).onChanged{v in draggingChoice=row.id;location=v.location;hover=hypot(v.location.x-destination.x,v.location.y-destination.y)<55}.onEnded{v in draggingChoice=nil;location=nil;hover=false;if hypot(v.location.x-destination.x,v.location.y-destination.y)<55{choose(row)}})
                }
            }
        }
    }
}

struct StoryBranchControls:View{
    @Binding var spec:JSONMap
    let choices:[JSONMap]
    private var mode:String{spec.string("mode","drama_buttons")}
    var body:some View{
        Picker("Branch style",selection:Binding(get:{mode},set:{spec["mode"]=$0;if $0 != "drama_buttons"{syncZones()};if $0=="character_walk",spec.object("actor").isEmpty{spec["actor"]=["name":"Character","startX":50,"startY":60]};if $0=="prop_drag",spec.object("dropTarget").isEmpty{spec["dropTarget"]=["xPct":50,"yPct":44,"label":"Drop here"]}})){
            Text("Buttons").tag("drama_buttons");Text("Scene hotspots").tag("scene_hotspots");Text("Character walk").tag("character_walk");Text("Drag prop").tag("prop_drag")
        }
        if mode != "drama_buttons" {
            TextField("Interaction prompt",text:Binding(get:{spec.string("promptText")},set:{spec["promptText"]=$0}))
            if mode != "prop_drag"{
                Button("Match zones to choices"){syncZones()}
                ForEach(Array(spec.objects("zones").enumerated()),id:\.offset){entry in
                    let i=entry.offset
                    if let choice=choices.first(where:{$0.string("id")==entry.element.string("choiceId")}){
                        Text(choice.string("label")).font(.caption.bold())
                        Slider(value:zoneValue(i,"xPct",50),in:8...92).accessibilityLabel("Horizontal position")
                        Slider(value:zoneValue(i,"yPct",50),in:8...92).accessibilityLabel("Vertical position")
                        Slider(value:zoneValue(i,"radiusPct",11),in:6...25).accessibilityLabel("Interaction radius")
                    }
                }
            }
            if mode=="character_walk"{
                TextField("Character name",text:Binding(get:{spec.object("actor").string("name","Character")},set:{var a=spec.object("actor");a["name"]=$0;a["startX"]=a.number("startX",50);a["startY"]=a.number("startY",60);spec["actor"]=a}))
                if spec.object("actor").isEmpty{Button("Set starting character"){spec["actor"]=["name":"Character","startX":50,"startY":60]}}
            }
        }
    }
    private func syncZones(){
        let previous=spec.objects("zones")
        spec["zones"]=choices.enumerated().map{index,c -> JSONMap in
            previous.first{$0.string("choiceId")==c.string("id")} ?? ["choiceId":c.string("id"),"xPct":Double(index%3+1)*25,"yPct":Double(index/3%3+1)*25,"radiusPct":11]
        }
    }
    private func zoneValue(_ i:Int,_ key:String,_ fallback:Double)->Binding<Double>{
        Binding(get:{let z=spec.objects("zones");return z.indices.contains(i) ? z[i].number(key,fallback):fallback},set:{value in var z=spec.objects("zones");if z.indices.contains(i){z[i][key]=value;spec["zones"]=z}})
    }
}
