import SwiftUI
import AVKit
import UIKit

struct InteractiveStudio:View {
    @Environment(\.dismiss) var dismiss
    let client:EngineClient
    let initialProject:ProjectMeta?
    @State private var projects:[ProjectMeta]=[]
    @State private var projectID=""
    @State private var stories:[DocumentRow]=[]
    @State private var templates:[DocumentRow]=[]
    @State private var current:DocumentRow?
    @State private var title=""
    @State private var mode="blank"
    @State private var ratio="9:16"
    @State private var script=""
    @State private var templateID=""
    @State private var status=""
    @State private var busy=false
    @State private var confirm=false
    var body:some View{NavigationStack{List{
        Section("Project"){
            Picker("Remote project",selection:$projectID){Text("Choose project").tag("");ForEach(projects){p in Text(p.name).tag(p.id)}}
            Button("Refresh stories and templates"){refresh()}.disabled(busy)
            if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
        }
        Section("Create interactive film"){
            TextField("Title",text:$title);Picker("Mode",selection:$mode){Text("Blank canvas").tag("blank");Text("From script").tag("script");Text("Template").tag("template")}
            Picker("Ratio",selection:$ratio){Text("Portrait · 9:16").tag("9:16");Text("Landscape · 16:9").tag("16:9")}
            if mode=="script"{TextEditor(text:$script).frame(minHeight:100)}
            if mode=="template"{Picker("Template",selection:$templateID){Text("Choose template").tag("");ForEach(templates){t in Text(t.title).tag(t.id)}}}
            Button("Create story"){confirm=true}.disabled(busy || projectID.isEmpty || (mode=="script" && script.isEmpty) || (mode=="template" && templateID.isEmpty))
        }
        Section("Stories"){ForEach(stories){s in Button{current=s}label:{HStack{VStack(alignment:.leading){Text(s.title).font(.headline);Text("\(Int(s.raw.number("nodeCount"))) scenes · \(Int(s.raw.number("endingCount"))) endings").font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").font(.caption)}}}}
    }.navigationTitle("Interactive films").toolbar{Button("Done"){dismiss()}}.task{await loadProjects()}.onChange(of:projectID){_,_ in refresh()}
        .confirmationDialog("Create this new story on your private engine?",isPresented:$confirm,titleVisibility:.visible){Button("Create"){create()};Button("Cancel",role:.cancel){}}
        .sheet(item:$current,onDismiss:{refresh()}){row in InteractiveEditor(client:client,projectID:projectID,storyID:row.id)}
    }}
    func loadProjects()async {do{projects=try await client.list();if let p=initialProject,projects.contains(where:{$0.id==p.id}){projectID=p.id}else if let p=projects.first{projectID=p.id}}catch{status=error.localizedDescription}}
    func refresh(){guard !projectID.isEmpty else{return};let selected=projectID;busy=true
        Task{@MainActor in defer{busy=false};do{
            let result=try await client.json(client.storyPath(selected))
            let catalog=try await client.json("/api/interactive/templates",query:[.init(name:"locale",value:"en-US")])
            guard selected==projectID else{return}
            stories=result.objects("stories").compactMap{DocumentRow($0)};templates=catalog.objects("templates").compactMap{DocumentRow($0)};status="\(stories.count) stories"
        }catch{status=error.localizedDescription}}
    }
    func create(){busy=true;let p=projectID
        Task{@MainActor in defer{busy=false};do{
            var payload:JSONMap=["mode":mode,"aspectRatio":ratio,"renderVideos":false]
            if !title.isEmpty{payload["title"]=title};if mode=="script"{payload["scriptText"]=script};if mode=="template"{payload["templateId"]=templateID}
            let response=try await client.json(client.storyPath(p),method:"POST",body:payload)
            if let s=DocumentRow(response.object("story")){current=s;status="Story created"}else{status="Server returned no story"}
        }catch{status=error.localizedDescription}}
    }
}
struct InteractiveEditor:View {
    @Environment(\.dismiss) var dismiss
    let client:EngineClient;let projectID:String;let storyID:String
    @State private var story:JSONMap=[:]
    @State private var revision=""
    @State private var validation:JSONMap=[:]
    @State private var simulation:JSONMap=[:]
    @State private var selected:DocumentRow?
    @State private var status=""
    @State private var dirty=false
    @State private var busy=false
    @State private var confirmSave=false
    @State private var confirmExport=false
    @State private var confirmReload=false
    @State private var confirmGenerate=false
    @State private var generationNode:DocumentRow?
    @State private var generationTarget="image"
    @State private var export:URL?
    @State private var showVariables=false
    @State private var showPlayer=false
    @State private var deleteSceneID:String?
    var rows:[DocumentRow]{story.objects("nodes").compactMap{DocumentRow($0)}}
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:14){
        Text(story.string("title","Interactive storyboard")).font(.title2.bold())
        if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
        if !rows.isEmpty{
            StoryGraph(story:story)
            HStack{Text("\(rows.count) scenes").font(.headline);Spacer();Button("Variables"){showVariables=true};Button("Add scene",systemImage:"plus"){addScene()}}
            Picker("Entry scene",selection:Binding(get:{story.string("startNodeId")},set:{story["startNodeId"]=$0;dirty=true})){ForEach(rows){Text($0.title).tag($0.id)}}.pickerStyle(.menu)
            ForEach(rows){row in Button{selected=row}label:{
                StoryRowCard(row:row)
            }.buttonStyle(.plain).contextMenu{Button("Delete scene",role:.destructive){deleteSceneID=row.id}}}
            HStack{Button("Save") {confirmSave=true}.buttonStyle(.borderedProminent).disabled(!dirty || busy);Button("Validate"){operate("validate",body:["strictMedia":false])}.buttonStyle(.bordered).disabled(dirty || busy);Button("Simulate"){operate("simulate",body:["enumerateAll":true,"maxStatesBudget":10000])}.buttonStyle(.bordered).disabled(dirty || busy)}
            if !validation.isEmpty {validationCard()}
            if !simulation.isEmpty{Text("Reachable endings: \(simulation[ "reachableEndingIds"] as? [String] ?? []).").font(.caption).card()}
            Button("Preview native player",systemImage:"play.rectangle"){showPlayer=true}.buttonStyle(.bordered)
            Button("Export playable ZIP"){confirmExport=true}.buttonStyle(.borderedProminent).disabled(dirty || busy)
            if let export{ShareLink(item:export){Label("Save playable export",systemImage:"square.and.arrow.down")}}
        }
    }.padding(16)}.navigationTitle("Story workspace").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("Done"){if dirty{confirmReload=true}else{dismiss()}}};ToolbarItem(placement:.primaryAction){Button{if dirty{confirmReload=true}else{load()}}label:{Image(systemName:"arrow.clockwise")}.disabled(busy)}}.task{load()}
        .confirmationDialog("Remove this scene from the local draft? Connected scenes must be disconnected first.",isPresented:Binding(get:{deleteSceneID != nil},set:{if !$0{deleteSceneID=nil}}),titleVisibility:.visible){Button("Remove",role:.destructive){if let id=deleteSceneID{removeScene(id)};deleteSceneID=nil};Button("Cancel",role:.cancel){deleteSceneID=nil}}
        .confirmationDialog("Save edited story to the engine?",isPresented:$confirmSave,titleVisibility:.visible){Button("Save"){save()};Button("Cancel",role:.cancel){}}
        .confirmationDialog("Discard unsaved changes and reload?",isPresented:$confirmReload,titleVisibility:.visible){Button("Discard",role:.destructive){load()};Button("Cancel",role:.cancel){}}
        .confirmationDialog("Export the saved interactive story?",isPresented:$confirmExport,titleVisibility:.visible){Button("Export"){run{export=try await client.storyExport(projectID,storyID,format:"zip");status="Interactive export ready"}};Button("Cancel",role:.cancel){}}
        .sheet(item:$selected){row in StoryNodeEditor(node:row.raw,targets:rows,variables:story.objects("variables"),client:client,projectID:projectID,onSave:{editNode($0)},onGenerate:{target in generationNode=row;generationTarget=target;confirmGenerate=true})}
        .sheet(isPresented:$showPlayer){InteractivePlayer(client:client,projectID:projectID,story:story)}
        .sheet(isPresented:$showVariables){StoryVariablesEditor(variables:story.objects("variables")){story["variables"]=$0;dirty=true}}
        .confirmationDialog("Generate \(generationTarget) on remote engine? Provider charges may apply. Save edits first.",isPresented:$confirmGenerate,titleVisibility:.visible){Button("Generate"){if let node=generationNode{if dirty{status="Save edits before generation."}else{operate("generate-node",body:["nodeId":node.id,"target":generationTarget,"inheritParentLastFrame":true,"useCastReferences":true])}}};Button("Cancel",role:.cancel){}}
    }}
    func validationCard()->some View{
        VStack(alignment:.leading,spacing:6){Text(validation["valid"] as? Bool == true ? "Validation passed":"Validation needs review").font(.headline);ForEach(Array(validation.objects("issues").prefix(30).enumerated()),id:\.offset){item in Text(item.element.string("severity").uppercased()+": "+item.element.string("message")).font(.caption);Text(item.element.string("fixHint")).font(.caption2).foregroundStyle(.secondary)}}.card()
    }
    func load(){run{setDocument(try await client.json(client.storyPath(projectID,storyID)));status="Story loaded"}}
    func setDocument(_ envelope:JSONMap){let doc=envelope.object("story");if !doc.isEmpty{story=doc;revision=doc.string("revision");dirty=false};let report=envelope.object("validation");if !report.isEmpty{validation=report}}
    func removeScene(_ id:String){
        let list=story.objects("nodes");guard list.count>1,story.string("startNodeId") != id else{status="Choose a different entry scene first.";return}
        for n in list where n.string("id") != id{
            if StoryEditing.linkedTargets(n).contains(id){
                status="Disconnect incoming links before deleting.";return
            }
        }
        story["nodes"]=list.filter{$0.string("id") != id};dirty=true
    }
    func addScene(){var list=story.objects("nodes");list.append(StoryEditing.newNode(index:list.count));story["nodes"]=list;dirty=true}
    func editNode(_ updated:JSONMap){var list=story.objects("nodes");if let i=list.firstIndex(where:{$0.string("id")==updated.string("id")}){list[i]=updated;story["nodes"]=list;dirty=true}}
    func save(){run{
        try StoryEditing.graphCheck(story)
        let latest=try await client.json(client.storyPath(projectID,storyID)).object("story")
        guard latest.string("revision")==revision else{throw StudioError.message("Story changed on server. Reload before overwriting.")}
        setDocument(try await client.json(client.storyPath(projectID,storyID),method:"PUT",body:["story":story]))
        status="Saved and validated"
    }}
    func operate(_ suffix:String,body:JSONMap){run{
        let result=try await client.json(client.storyPath(projectID,storyID)+"/"+suffix,method:"POST",body:body,timeout:600)
        setDocument(result);if suffix=="simulate"{simulation=result.object("simulation")};status="Operation complete"
    }}
    func run(_ action:@escaping @MainActor ()async throws->Void){busy=true;Task{@MainActor in defer{busy=false};do{try await action()}catch{status=error.localizedDescription}}}
}
struct StoryGraph:View {
    let story:JSONMap
    var rows:[DocumentRow]{story.objects("nodes").compactMap{DocumentRow($0)}}
    var body:some View{ScrollView(.horizontal){Canvas {context,size in
        let nodes=Array(rows.prefix(120));let columns=4
        let pts=Dictionary(uniqueKeysWithValues:nodes.enumerated().map{ index,row in (row.id,CGPoint(x:Double(index%columns)*142+65,y:Double(index/columns)*86+42)) })
        for row in nodes{guard let start=pts[row.id]else{continue}
            let targets=StoryEditing.linkedTargets(row.raw)
            for target in targets{if let end=pts[target]{var p=Path();p.move(to:start);p.addLine(to:end);context.stroke(p,with:.color(Theme.accent.opacity(0.65)),lineWidth:1.4)}}
        }
        for row in nodes{guard let center=pts[row.id]else{continue};let rect=CGRect(x:center.x-58,y:center.y-22,width:116,height:44)
            let shape=Path(roundedRect:rect,cornerRadius:10);context.fill(shape,with:.color(Theme.panel));context.stroke(shape,with:.color(row.raw.string("role")=="ending" ? .orange:Theme.accent),lineWidth:1)
            context.draw(Text(String(row.title.prefix(18))).font(.system(size:10,weight:.semibold)),at:center)
        }
    }.frame(width:580,height:CGFloat(max(1,(min(rows.count,120)+3)/4))*86).padding(5)}.background(Theme.bg,in:RoundedRectangle(cornerRadius:10))}
}
struct StoryNodeEditor:View {
    @Environment(\.dismiss) var dismiss
    @State var node:JSONMap
    let targets:[DocumentRow];let variables:[JSONMap];let client:EngineClient;let projectID:String
    let onSave:(JSONMap)->Void;let onGenerate:(String)->Void
    @State private var media:URL?
    @State private var notice=""
    @State private var selectedFormat="image"
    @State private var eventEditor=false
    var body:some View{NavigationStack{Form{
        TextField("Scene title",text:str("title"));Picker("Role",selection:str("role")){ForEach(["main","branch","converge","ending"],id:\.self){Text($0)}}
        TextField("Summary",text:str("summary"),axis:.vertical);TextField("Visual prompt",text:str("visualPrompt"),axis:.vertical);TextField("Speaker",text:str("speaker"));TextField("Dialogue",text:str("dialogue"),axis:.vertical)
        Picker("Next scene",selection:Binding(get:{node.string("nextNodeId")},set:{node["nextNodeId"]=$0.isEmpty ? NSNull() as Any:$0 as Any})){Text("No next scene").tag("");ForEach(targets){Text($0.title).tag($0.id)}}
        Section("Choices"){ForEach(Array(node.objects("choices").indices),id:\.self){i in
            TextField("Choice",text:choice(i,"label"))
            Picker("Target",selection:choice(i,"targetNodeId")){Text("Choose target").tag("");ForEach(targets){Text($0.title).tag($0.id)}}
            if !variables.isEmpty{
                Picker("Require variable",selection:Binding(get:{condition(i).string("variableId")},set:{setConditionVariable(i,$0)})){Text("No condition").tag("");ForEach(variables.compactMap{DocumentRow($0,titleKey:"name")}){v in Text(v.title).tag(v.id)}}
                if !condition(i).string("variableId").isEmpty{
                    Picker("Condition",selection:Binding(get:{condition(i).string("op","eq")},set:{updateCondition(i,"op",$0)})){ForEach(["eq","neq","gt","gte","lt","lte"],id:\.self){Text($0)}}
                    if variables.first(where:{$0.string("id")==condition(i).string("variableId")})?.string("type")=="boolean"{Toggle("Required value",isOn:Binding(get:{condition(i)["value"] as? Bool ?? false},set:{updateCondition(i,"value",$0)}))}
                    else{TextField("Required value",value:Binding<Double>(get:{condition(i).number("value")},set:{updateCondition(i,"value",$0)}),format:.number).keyboardType(.decimalPad)}
                }
            }
            Button("Remove choice",role:.destructive){var list=node.objects("choices");if list.indices.contains(i){list.remove(at:i);node["choices"]=list}}
        };Button("Add choice"){var list=node.objects("choices");list.append(StoryEditing.choice(targets.first?.id ?? ""));node["choices"]=list}}
        Section("Decision timing"){
            StoryDecisionControls(trigger:Binding(get:{node.object("choiceTrigger")},set:{node["choiceTrigger"]=$0}),choices:node.objects("choices"),targets:targets,duration:max(0.1,node.object("media").number("durationMs",5000)/1000))
            StoryBranchControls(spec:Binding(get:{node.object("branchInteraction")},set:{node["branchInteraction"]=$0}),choices:node.objects("choices"))
        }
        Section("Timed interactions"){
            ForEach(Array(node.objects("events").enumerated()),id:\.offset){item in
                HStack{Text(item.element.string("kind")+" · "+item.element.string("label","Event")+" · "+String(item.element.number("triggerAtMs")/1000)+"s");Spacer();Button(role:.destructive){var events=node.objects("events");if events.indices.contains(item.offset){events.remove(at:item.offset);node["events"]=events}}label:{Image(systemName:"trash")}.buttonStyle(.borderless)}
            };Button("Add hotspot / QTE"){eventEditor=true}
        }
        Section("Media"){LabeledContent("Current type",value:node.object("media").string("kind"));if let path=node.object("media")["assetPath"] as? String{Button("Load preview"){Task{@MainActor in do{media=try await client.storyMedia(projectID,path)}catch{notice=error.localizedDescription}}}}
            if let media{if ["png","jpg","jpeg","webp"].contains(media.pathExtension.lowercased()),let image=UIImage(contentsOfFile:media.path){Image(uiImage:image).resizable().scaledToFit()}else{VideoPlayer(player:AVPlayer(url:media)).frame(height:200)}}
            Picker("Generate",selection:$selectedFormat){Text("Image").tag("image");Text("Video").tag("video")}
            Button("Request generation"){onGenerate(selectedFormat);dismiss()}
            if !notice.isEmpty{Text(notice).font(.caption)}
        }
    }.sheet(isPresented:$eventEditor){StoryEventForm(targets:targets,duration:max(1,node.object("media").number("durationMs",5000)/1000)){e in var events=node.objects("events");events.append(e);node["events"]=events}}.navigationTitle("Edit scene").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){if node.string("role")=="ending",node["ending"]==nil{node["ending"]=["id":"ending-"+UID(),"title":node.string("title"),"kind":"neutral"]};onSave(node);dismiss()}}}}}
    func condition(_ i:Int)->JSONMap{let list=node.objects("choices");guard list.indices.contains(i)else{return [:]};return list[i].object("condition").objects("clauses").first ?? [:]}
    func updateCondition(_ i:Int,_ key:String,_ value:Any){var list=node.objects("choices");guard list.indices.contains(i)else{return};var group=list[i].object("condition");var clauses=group.objects("clauses");if clauses.isEmpty{clauses.append(["op":"eq","value":0])};clauses[0][key]=value;group["mode"]=group.string("mode","all");group["clauses"]=clauses;list[i]["condition"]=group;node["choices"]=list}
    func setConditionVariable(_ i:Int,_ value:String){
        var list=node.objects("choices");guard list.indices.contains(i)else{return}
        if value.isEmpty{var group=list[i].object("condition");var clauses=group.objects("clauses");if !clauses.isEmpty{clauses.removeFirst()};if clauses.isEmpty{list[i].removeValue(forKey:"condition")}else{group["clauses"]=clauses;list[i]["condition"]=group};node["choices"]=list}
        else{updateCondition(i,"variableId",value);updateCondition(i,"op","eq");let v=variables.first{$0.string("id")==value};updateCondition(i,"value",v?["initialValue"] ?? 0)}
    }
    func str(_ field:String)->Binding<String>{Binding(get:{node.string(field)},set:{node[field]=$0})}
    func choice(_ i:Int,_ field:String)->Binding<String>{Binding(get:{let list=node.objects("choices");return list.indices.contains(i) ? list[i].string(field):""},set:{v in var list=node.objects("choices");if list.indices.contains(i){list[i][field]=field=="targetNodeId" && v.isEmpty ? NSNull() as Any:v as Any;node["choices"]=list}})}
}
struct StoryVariablesEditor:View {
    @Environment(\.dismiss) var dismiss
    @State var variables:[JSONMap]
    let save:([JSONMap])->Void
    var body:some View{NavigationStack{Form{ForEach(variables.indices,id:\.self){i in
        TextField("Name",text:Binding(get:{variables[i].string("name")},set:{variables[i]["name"]=$0}))
        if variables[i].string("type")=="boolean"{Toggle("Initial value",isOn:Binding(get:{variables[i]["initialValue"] as? Bool ?? false},set:{variables[i]["initialValue"]=$0}))}
        else{Slider(value:Binding(get:{variables[i].number("initialValue")},set:{variables[i]["initialValue"]=$0}),in:0...100,step:1)}
    };Button("Add numeric variable"){variables.append(["id":"var-"+String(UID().prefix(8)),"name":"Score","type":"number","initialValue":0,"min":0,"max":100,"showInHud":true])};Button("Add boolean variable"){variables.append(["id":"flag-"+String(UID().prefix(8)),"name":"Flag","type":"boolean","initialValue":false,"showInHud":true])}}.navigationTitle("Story variables").toolbar{Button("Save"){save(variables);dismiss()}}}}
}

struct StoryRowCard:View {
    let row:DocumentRow
    var role:String{row.raw.string("role")}
    var details:String{
        let choices=row.raw.objects("choices").count
        let media=row.raw.object("media").string("kind")
        return role+" · "+String(choices)+" choices · "+media
    }
    var body:some View{
        HStack{Image(systemName:role=="ending" ? "flag.checkered":"film").foregroundStyle(Theme.accent)
            VStack(alignment:.leading){Text(row.title).font(.headline);Text(details).font(.caption).foregroundStyle(.secondary)}
            Spacer();Image(systemName:"chevron.right").font(.caption)
        }.card()
    }
}

struct StoryDecisionControls:View{
    @Binding var trigger:JSONMap
    let choices:[JSONMap];let targets:[DocumentRow];let duration:Double
    var body:some View{
        Picker("Show choices",selection:Binding(get:{trigger.string("mode","at_end")},set:{trigger["mode"]=$0})){
            Text("At end").tag("at_end");Text("During scene").tag("at_time")
        }
        if trigger.string("mode")=="at_time"{Slider(value:Binding(get:{min(duration,trigger.number("triggerAtMs")/1000)},set:{trigger["triggerAtMs"]=$0*1000}),in:0...duration);Text(String(format:"Trigger %.1f s",trigger.number("triggerAtMs")/1000))}
        Toggle("Timed decision",isOn:Binding(get:{trigger.number("countdownMs")>0},set:{if $0{trigger["countdownMs"]=5000}else{trigger.removeValue(forKey:"countdownMs");trigger.removeValue(forKey:"timeoutTargetNodeId");trigger.removeValue(forKey:"timeoutChoiceId")}}))
        if trigger.number("countdownMs")>0{
            Stepper("Time: \(Int(trigger.number("countdownMs")/1000)) sec",value:Binding(get:{Int(trigger.number("countdownMs")/1000)},set:{trigger["countdownMs"]=$0*1000}),in:1...60)
            Picker("Timeout choice",selection:Binding(get:{trigger.string("timeoutChoiceId")},set:{if $0.isEmpty{trigger.removeValue(forKey:"timeoutChoiceId")}else{trigger["timeoutChoiceId"]=$0;trigger.removeValue(forKey:"timeoutTargetNodeId")}})){
                Text("None").tag("");ForEach(choices.compactMap{DocumentRow($0,titleKey:"label")}){Text($0.title).tag($0.id)}
            }
            if trigger.string("timeoutChoiceId").isEmpty{
                Picker("Timeout scene",selection:Binding(get:{trigger.string("timeoutTargetNodeId")},set:{if $0.isEmpty{trigger.removeValue(forKey:"timeoutTargetNodeId")}else{trigger["timeoutTargetNodeId"]=$0}})){Text("None").tag("");ForEach(targets){Text($0.title).tag($0.id)}}
            }
        }
    }
}
struct StoryEventForm:View{
    @Environment(\.dismiss) var dismiss
    let targets:[DocumentRow];let duration:Double;let save:(JSONMap)->Void
    @State private var kind="hotspot"
    @State private var label="Interaction"
    @State private var trigger=1.0
    @State private var target=""
    @State private var failTarget=""
    @State private var x=50.0
    @State private var y=50.0
    @State private var width=30.0
    @State private var height=20.0
    @State private var taps=3
    @State private var seconds=3.0
    var body:some View{NavigationStack{Form{
        Picker("Interaction",selection:$kind){Text("Hotspot").tag("hotspot");Text("Quick time event").tag("qte")}
        TextField("Label",text:$label)
        Slider(value:$trigger,in:0...max(1,duration),step:0.1);Text(String(format:"Trigger %.1fs",trigger))
        Picker(kind=="qte" ? "Success scene":"Target scene",selection:$target){Text("Choose scene").tag("");ForEach(targets){Text($0.title).tag($0.id)}}
        if kind=="hotspot"{Slider(value:$x,in:0...100);Text("X "+String(Int(x)));Slider(value:$y,in:0...100);Text("Y "+String(Int(y)));Slider(value:$width,in:5...80);Text("Width "+String(Int(width)));Slider(value:$height,in:5...80);Text("Height "+String(Int(height)))}
        else{Picker("Failed scene",selection:$failTarget){Text("Choose scene").tag("");ForEach(targets){Text($0.title).tag($0.id)}};Stepper("Required taps: \(taps)",value:$taps,in:1...20);Stepper("Time window: \(seconds)s",value:$seconds,in:1...10,step:1)}
    }.navigationTitle("Timed event").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Add"){var event:JSONMap=["id":"event-"+UID(),"kind":kind,"triggerAtMs":trigger*1000,"label":label,"pauseClip":true]
        if kind=="hotspot"{event["hotspot"]=["xPct":x,"yPct":y,"widthPct":width,"heightPct":height,"label":label,"targetNodeId":target]}
        else{event["qte"]=["prompt":label,"key":"tap","requiredTaps":taps,"windowMs":seconds*1000,"successTargetNodeId":target,"failTargetNodeId":failTarget]}
        save(event);dismiss()}.disabled(target.isEmpty || (kind=="qte" && failTarget.isEmpty))}}}}
}
