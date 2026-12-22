import SwiftUI
import UniformTypeIdentifiers

struct RemakeStudio:View {
    @Environment(\.dismiss) private var dismiss
    let client:EngineClient
    @State private var sessions:[DocumentRow]=[]
    @State private var reference=""
    @State private var videoURL=""
    @State private var selectedFile:URL?
    @State private var filePicker=false
    @State private var inputMode="story"
    @State private var title=""
    @State private var ratio="9:16"
    @State private var startSec=""
    @State private var endSec=""
    @State private var force=false
    @State private var status=""
    @State private var busy=false
    @State private var consent=false
    @State private var analysis:DocumentRow?
    @State private var samples:[DocumentRow]=[]
    @State private var sampleID=""
    var body:some View{NavigationStack{List{
        Section("Analyze reference"){
            Picker("Source",selection:$inputMode){Text("Story text").tag("story");Text("Authorized video URL").tag("url");Text("Video file").tag("file");Text("Engine sample").tag("sample")}
            TextField("Title",text:$title).disabled(busy)
            if inputMode=="story"{TextEditor(text:$reference).frame(minHeight:125)}
            else if inputMode=="url"{TextField("https://…",text:$videoURL).keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)}
            else if inputMode=="file"{Button{filePicker=true}label:{Label(selectedFile?.lastPathComponent ?? "Choose video from Files",systemImage:"film")}.disabled(busy);Text("MP4, MOV, M4V, WebM or MKV · request limit 500 MB. Upload is staged on disk and sent only after confirmation.").font(.caption).foregroundStyle(.secondary)}
            else{Button("Load engine samples"){loadSamples()}.disabled(busy);Picker("Sample",selection:$sampleID){Text("Choose…").tag("");ForEach(samples){sample in Text(sample.raw.string("titleEn",sample.title)).tag(sample.id)}}}
            if inputMode != "story"{
                TextField("Start seconds (optional)",text:$startSec).keyboardType(.decimalPad)
                TextField("End seconds (optional)",text:$endSec).keyboardType(.decimalPad)
            }
            Picker("Ratio",selection:$ratio){ForEach(["9:16","16:9","1:1"],id:\.self){Text($0)}}
            Toggle("Re-analyze instead of using cached result",isOn:$force)
            Button("Analyze reference"){consent=true}.disabled(busy || !hasSource)
            Text("Analyze only content you have rights or permission to use. Analysis happens on the configured engine, not on your phone.").font(.caption).foregroundStyle(.secondary)
            if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption)}
        }.disabled(busy)
        Section("Previous projects"){Button("Refresh sessions"){load()}.disabled(busy);ForEach(sessions){s in Button{analysis=s}label:{VStack(alignment:.leading){Text(s.title).font(.headline);Text(s.raw.string("stage")+" · \(Int(s.raw.number("runCount"))) versions").font(.caption).foregroundStyle(.secondary)}}.disabled(busy)}}
    }.navigationTitle("Remake studio").toolbar{Button("Done"){dismiss()}}.task{load()}
        .fileImporter(isPresented:$filePicker,allowedContentTypes:videoTypes){selection in
            do{selectedFile=try selection.get();status="Video selected"}catch{status=error.localizedDescription}
        }
        .confirmationDialog("Send the reference to the model on your engine? This may incur provider charges.",isPresented:$consent,titleVisibility:.visible){Button("Analyze"){analyze()};Button("Cancel",role:.cancel){}}
        .sheet(item:$analysis,onDismiss:{load()}){row in AdaptationEditor(client:client,analysisID:row.id)}
    }}
    var videoTypes:[UTType]{[.movie]+["webm","mkv","m4v"].compactMap{UTType(filenameExtension:$0)}}
    var hasSource:Bool{
        switch inputMode{case "file":return selectedFile != nil;case "sample":return !sampleID.isEmpty;case "url":return !videoURL.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty;default:return !reference.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    }
    func load(){run{let r=try await client.json("/api/remake/adapt/sessions");sessions=r.objects("sessions").compactMap{DocumentRow($0,idKey:"analysisId",titleKey:"sourceTitle")};status="\(sessions.count) reference sessions"}}
    func loadSamples(){run{let r=try await client.json("/api/remake/samples");samples=r.objects("samples").compactMap{DocumentRow($0)};status="\(samples.count) engine samples"}}
    func analyze(){run{
        var body:JSONMap=["aspectRatio":ratio,"force":force];var fields:[String:String]=["aspectRatio":ratio,"force":force ? "true":"false"]
        if !title.isEmpty{let safeTitle=String(title.prefix(256));body["title"]=safeTitle;fields["title"]=safeTitle}
        if inputMode != "story"{
            var bounds:[String:Double]=[:]
            for (key,value) in [("startSec",startSec),("endSec",endSec)] where !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{
                guard let n=Double(value.replacingOccurrences(of:",",with:".")),n.isFinite,n>=0,key != "endSec" || n>0 else{throw StudioError.message("Invalid time range")}
                bounds[key]=n;body[key]=n;fields[key]=String(n)
            }
            if let end=bounds["endSec"],end-(bounds["startSec"] ?? 0)<1{throw StudioError.message("Select at least one second of reference video")}
        }
        let result:JSONMap
        if inputMode=="file"{
            guard let file=selectedFile else{throw StudioError.message("Choose a reference file first")}
            status="Preparing authorized video upload…"
            result=try await client.remakeUpload("/api/remake/adapt/analyze",source:file,kind:.video,fields:fields)
        }else{
            if inputMode=="story"{body["storyText"]=String(reference.prefix(15000))}
            else if inputMode=="sample"{body["sampleId"]=sampleID}
            else{guard let u=URLComponents(string:videoURL),u.scheme=="https",u.host != nil,u.user==nil,u.password==nil else{throw StudioError.message("Authorized HTTPS video URL required")};body["videoUrl"]=videoURL}
            result=try await client.json("/api/remake/adapt/analyze",method:"POST",body:body,timeout:600)
        }
        guard let doc=DocumentRow(result.object("analysis"),titleKey:"sourceTitle")else{throw StudioError.message("Engine returned no analysis")}
        analysis=doc;status=(result["reused"] as? Bool)==true ? "Cached analysis reused":"Analysis complete"
    }}
    func run(_ action:@escaping @MainActor ()async throws->Void){busy=true;Task{@MainActor in defer{busy=false};do{try await action()}catch{status=error.localizedDescription}}}
}
private enum RemakePendingAction: Equatable {
    case draft, save, build, replan, suggestions, revision, portrait, discard
    var title:String{
        switch self{
        case .draft:return "Generate script adaptation with your configured AI models? Provider charges may apply."
        case .save:return "Save the edited adaptation draft?"
        case .build:return "Build the reviewed production workflow on your engine? This may initialize production assets."
        case .replan:return "Replan for the selected model? The engine generates a new version and may incur charges."
        case .suggestions:return "Generate more creative directions with AI? Provider charges may apply."
        case .revision:return "Ask for a shot revision? This is a proposal only and may incur provider charges."
        case .portrait:return "Upload this portrait to your engine? Only upload references you have permission to use."
        case .discard:return "Discard unsaved draft edits?"
        }
    }
    var button:String{
        switch self {case .draft:return "Draft script";case .save:return "Save";case .build:return "Build";case .replan:return "Replan";case .suggestions:return "Generate";case .revision:return "Propose";case .portrait:return "Upload";case .discard:return "Discard"}
    }
}
struct AdaptationEditor:View {
    @Environment(\.dismiss) private var dismiss
    let client:EngineClient;let analysisID:String
    @State private var analysis:JSONMap=[:]
    @State private var draft:JSONMap=[:]
    @State private var runs:[DocumentRow]=[]
    @State private var runID=""
    @State private var suggestion=""
    @State private var direction=""
    @State private var style=""
    @State private var count=6
    @State private var ratio="9:16"
    @State private var videoModel=""
    @State private var imageModel=""
    @State private var audioModel=""
    @State private var audioMode="native"
    @State private var burn=true
    @State private var filmReview=true
    @State private var autoRetake=false
    @State private var editShot:ShotDraftSelection?
    @State private var editCast:CastDraftSelection?
    @State private var busy=false
    @State private var dirty=false
    @State private var status=""
    @State private var result:JSONMap=[:]
    @State private var pendingAction:RemakePendingAction?
    @State private var showPortraits=false
    @State private var selectedPortrait:CastDraftSelection?
    @State private var portraitURL:URL?
    @State private var additionalSuggestions:[DocumentRow]=[]
    @State private var revisionIndex=1
    @State private var revisionNote=""
    @State private var proposedRevision:JSONMap=[:]
    @State private var reviewNodes:[JSONMap]=[]
    @State private var reviewLoaded=false
    @State private var autoShotCount=false
    @State private var modelMode="auto"
    @State private var directVideo=false
    @State private var explicitVideoRoute=false
    var body:some View{NavigationStack{ScrollView{VStack(alignment:.leading,spacing:15){
        Text(analysis.string("sourceTitle","Adaptation")).font(.title2.bold())
        if busy{ProgressView()};if !status.isEmpty{Text(status).font(.caption).foregroundStyle(.secondary)}
        if !analysis.isEmpty{
            analysisCard
            suggestionsCard
            draftSettings
            if !draft.isEmpty{draftCard;shotsCard;castCard;qualityCard;workflowCard}
            if !result.isEmpty{builtCard;filmQualityCard;revisionCard}
        }
    }.padding(16).disabled(busy)}.navigationTitle("Adaptation workspace").navigationBarTitleDisplayMode(.inline).toolbar{
        ToolbarItem(placement:.cancellationAction){Button("Done"){if dirty{pendingAction = .discard}else{dismiss()}}.disabled(busy)}
        ToolbarItem(placement:.primaryAction){Button{load(runID.isEmpty ? nil:runID)}label:{Image(systemName:"arrow.clockwise")}.disabled(busy || dirty)}
    }.task{load(nil)}
        .sheet(item:$editShot){item in AdaptShotForm(shot:item.raw,characters:draft.objects("characters"),scenes:draft.objects("scenes")){updated in var list=draft.objects("shots");if list.indices.contains(item.index){list[item.index]=updated;draft["shots"]=list;dirty=true}}}
        .sheet(item:$editCast){item in AdaptCastForm(item:item){updated in var list=draft.objects(item.kind);if list.indices.contains(item.index){list[item.index]=updated;draft[item.kind]=list;dirty=true}}}
        .fileImporter(isPresented:$showPortraits,allowedContentTypes:[.png,.jpeg]+["webp"].compactMap{UTType(filenameExtension:$0)}){selected in
            do{portraitURL=try selected.get();pendingAction = .portrait}catch{status=error.localizedDescription}
        }
        .confirmationDialog(pendingAction?.title ?? "Confirm",isPresented:Binding(get:{pendingAction != nil},set:{if !$0{pendingAction=nil}}),titleVisibility:.visible,presenting:pendingAction){ action in
            Button(action.button,role:action == .discard ? .destructive:nil){perform(action)}
            Button("Cancel",role:.cancel){if action == .portrait{portraitURL=nil;selectedPortrait=nil}}
        }
        .interactiveDismissDisabled(dirty || busy)
    }}
    private func perform(_ action:RemakePendingAction){
        switch action{case .draft:generateDraft();case .save:saveDraft();case .build:build();case .replan:replan();case .suggestions:regenerate();case .revision:reviseShot();case .portrait:uploadPortrait();case .discard:dismiss()}
    }
    var analysisCard:some View{VStack(alignment:.leading,spacing:9){
        Text("Reference analysis").font(.headline);Text(analysis.string("logline")).font(.subheadline)
        let formula=analysis.object("viralFormula")
        ForEach(["openingHook","coreConflict","turningPoint","pacingNote"],id:\.self){key in if !formula.string(key).isEmpty{Text(key).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent);Text(formula.string(key)).font(.caption)}}
        let evidence=analysis.object("evidence")
        if !evidence.isEmpty{Text("Evidence: \(evidence.string("coverageMode","unknown")) · \(Int(evidence.number("frameCount"))) frames · \(Int(evidence.number("captionCount"))) captions").font(.caption);if !evidence.string("audioFallback").isEmpty{Label("Audio evidence: "+evidence.string("audioFallback"),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)}}
        DisclosureGroup("Story beats · \(analysis.objects("beats").count)"){ForEach(Array(analysis.objects("beats").enumerated()),id:\.offset){item in VStack(alignment:.leading){Text(item.element.string("timeRange")+" · "+item.element.string("stage")).font(.caption).foregroundStyle(Theme.accent);Text(item.element.string("summary")).font(.subheadline)}}}
    }.card()}
    var availableSuggestions:[DocumentRow]{
        var seen=Set<String>()
        let items=analysis.objects("suggestions").compactMap{DocumentRow($0)}+[DocumentRow(draft.object("suggestionSnapshot"))].compactMap{$0}+additionalSuggestions
        return items.filter{seen.insert($0.id).inserted}
    }
    var suggestionsCard:some View{VStack(alignment:.leading,spacing:8){Text("Creative direction").font(.headline)
        ForEach(availableSuggestions){s in Button{suggestion=s.id;style=s.raw.string("visualStyle")}label:{HStack{VStack(alignment:.leading){Text(s.title).font(.headline);Text(s.raw.string("hookPitch")).font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:suggestion==s.id ? "checkmark.circle.fill":"circle").foregroundStyle(Theme.accent)}}.buttonStyle(.plain)}
        TextField("Custom direction",text:$direction,axis:.vertical);TextField("Target style",text:$style,axis:.vertical);Button("Generate more directions"){pendingAction = .suggestions}.disabled(busy || dirty)
    }.card()}
    var draftSettings:some View{VStack(alignment:.leading,spacing:10){
        Text("Draft settings").font(.headline);Picker("Ratio",selection:$ratio){ForEach(["9:16","16:9","1:1"],id:\.self){Text($0)}}
        Toggle("Automatic shot count",isOn:$autoShotCount)
        if !autoShotCount{Stepper("Shots: \(count)",value:$count,in:1...60)}
        Picker("Video model mode",selection:$modelMode){Text("Automatic").tag("auto");Text("Fixed model").tag("fixed")}
        TextField("Video model ID",text:$videoModel).autocorrectionDisabled().textInputAutocapitalization(.never)
        Button("Generate draft"){pendingAction = .draft}.buttonStyle(.borderedProminent).disabled(busy || (suggestion.isEmpty && direction.isEmpty) || dirty || (modelMode=="fixed" && videoModel.isEmpty))
        if !runID.isEmpty{Button("Duplicate this version"){duplicate()}.disabled(busy || dirty);Button("Replan for selected model"){pendingAction = .replan}.disabled(busy || dirty || videoModel.isEmpty)}
        if !runs.isEmpty{Text("Versions").font(.caption.weight(.semibold));ForEach(runs){r in Button{load(r.id)}label:{HStack{Text(r.title);Spacer();if runID==r.id{Image(systemName:"checkmark")}}}.disabled(dirty || busy)}}
    }.card()}
    var draftCard:some View{VStack(alignment:.leading,spacing:8){Text("Adapted script").font(.headline);TextField("Title",text:field("adaptedTitle"));TextField("Logline",text:field("logline"),axis:.vertical);TextField("Visual style",text:field("visualStyle"),axis:.vertical)
        Button(dirty ? "Save unsaved changes":"Draft saved"){pendingAction = .save}.buttonStyle(.bordered).disabled(!dirty || busy)
    }.card()}
    var shotsCard:some View{VStack(alignment:.leading,spacing:10){Text("Storyboard · \(draft.objects("shots").count) shots").font(.headline)
        ForEach(Array(draft.objects("shots").enumerated()),id:\.offset){item in Button{editShot=ShotDraftSelection(index:item.offset,raw:item.element)}label:{VStack(alignment:.leading,spacing:5){HStack{Text("SHOT \(Int(item.element.number("index")))").font(.caption.bold()).foregroundStyle(Theme.accent);Spacer();Text("\(item.element.number("durationSec")) s").font(.caption)};Text(item.element.string("title")).font(.headline);Text(item.element.string("visualPrompt")).font(.caption).foregroundStyle(.secondary).lineLimit(3);if !item.element.string("dialogue").isEmpty{Text(item.element.string("dialogue")).font(.caption.italic())}}.frame(maxWidth:.infinity,alignment:.leading).card()}.buttonStyle(.plain)}
    }}
    var castCard:some View{VStack(alignment:.leading,spacing:7){Text("Cast & locations").font(.headline)
        ForEach(["characters","scenes"],id:\.self){kind in
            ForEach(Array(draft.objects(kind).enumerated()),id:\.offset){item in
                HStack{
                    Button{editCast=CastDraftSelection(index:item.offset,kind:kind,raw:item.element)}label:{HStack{Text(item.element.string("name"));Spacer();Text(kind).font(.caption2);Image(systemName:"chevron.right")}}
                    if kind=="characters"{Button{selectedPortrait=CastDraftSelection(index:item.offset,kind:kind,raw:item.element);showPortraits=true}label:{Image(systemName:item.element.string("photoUrl").isEmpty ? "person.crop.square.badge.plus":"person.crop.square.fill")}.buttonStyle(.bordered).accessibilityLabel("Upload authorized portrait")}
                }
            }
        }
    }.card()}
    var workflowCard:some View{VStack(alignment:.leading,spacing:8){Text("Production workflow").font(.headline)
        TextField("Image model (optional)",text:$imageModel);TextField("Video model (optional)",text:$videoModel);TextField("Audio model (optional)",text:$audioModel)
        Picker("Sound",selection:$audioMode){Text("Native video audio").tag("native");Text("AI voice (TTS)").tag("tts")}
        Toggle("Burn subtitles",isOn:$burn);Toggle("Film review",isOn:$filmReview);Toggle("Auto retake (may incur further costs)",isOn:$autoRetake).disabled(!filmReview)
        Toggle("Override video generation route",isOn:$explicitVideoRoute)
        if explicitVideoRoute{Toggle("Direct text-to-video",isOn:$directVideo)}
        Button("Build workflow"){pendingAction = .build}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black).disabled(busy || dirty || qualityFindings.contains{$0.blocking} || (modelMode=="fixed" && videoModel.isEmpty))
    }.card()}
    var qualityFindings:[RemakeDraftQC.Finding]{RemakeDraftQC.inspect(draft)}
    var qualityCard:some View{VStack(alignment:.leading,spacing:8){
        Text("Draft quality control").font(.headline)
        Text("Episode: "+String(format:"%.1f",draft.objects("shots").reduce(0.0){$0+$1.number("durationSec")})+" / 60 seconds").font(.caption)
        if qualityFindings.isEmpty{Label("Local structure checks passed",systemImage:"checkmark.circle").foregroundStyle(.green)}
        else{ForEach(qualityFindings){finding in Label(finding.text,systemImage:finding.blocking ? "xmark.circle":"exclamationmark.triangle").font(.caption).foregroundStyle(finding.blocking ? Color.red:Color.orange)}}
        let initial=draft.string("initialReview","not run")
        Text("Engine initial script review: "+initial).font(.subheadline)
        if !draft.string("initialReviewReason").isEmpty{Text("Reason: "+draft.string("initialReviewReason")).font(.caption)}
        Text("This is the first-draft review only; later edits are not reviewed automatically. Local checks are not rendered-film QC.").font(.caption).foregroundStyle(.secondary)
    }.card()}
    var builtCard:some View{VStack(alignment:.leading){
        Text("Workflow created").font(.headline);Text(result.string("adaptedTitle"));Text("Project: "+result.string("projectId")).font(.caption.monospaced()).textSelection(.enabled)
        Text("\(Int(result.number("nodeCount"))) nodes · \(Int(result.number("edgeCount"))) links").font(.caption)
        Text("Open this project in Engine to run the workflow and download output. Review records below refer to the built workflow rather than later draft edits.").font(.caption)
    }.card()}
    var filmQualityCard:some View{VStack(alignment:.leading,spacing:8){
        Text("Rendered film QC").font(.headline)
        Button("Refresh engine review"){refreshReview()}.disabled(busy)
        if reviewLoaded && reviewNodes.isEmpty{Text("No review returned. Run the workflow on the engine first; absence of findings is not a pass.").font(.caption).foregroundStyle(.secondary)}
        ForEach(Array(reviewNodes.enumerated()),id:\.offset){item in
            let node=item.element
            let frame=node.object("adaptFrameReview"),film=node.object("adaptFilmReview")
            VStack(alignment:.leading,spacing:4){
                Text(node.string("label",node.string("nodeType"))).font(.subheadline.bold())
                if (node["stale"] as? Bool)==true || (!film.isEmpty && !node.objects("outputAssets").contains(where:{$0.string("id")==film.string("assetId")})) {Text("Stale or unmatched output – re-run before relying on this review").foregroundStyle(.orange)}
                if !frame.isEmpty{Text("Frame: "+frame.string("status"));Text(frame.string("correction")).font(.caption)}
                if !film.isEmpty{
                    Text("Film: "+film.string("status"))
                    ForEach(Array(film.objects("issues").enumerated()),id:\.offset){issue in
                        Text(issue.element.string("kind")+" · "+String(format:"%.1f",issue.element.number("atSec"))+"s · "+issue.element.string("reason")).font(.caption.bold())
                        Text(issue.element.string("suggestion")).font(.caption)
                    }
                    let retake=film.object("retake");if !retake.isEmpty{Text("Retake shot \(Int(retake.number("shotNumber"))) · "+retake.string("outcome")).font(.caption)}
                }
            }.font(.caption).frame(maxWidth:.infinity,alignment:.leading).card()
        }
    }.card()}
    var revisionCard:some View{VStack(alignment:.leading,spacing:8){
        Text("Shot revision proposal").font(.headline)
        Text("Ask the engine for a safer revised staging while retaining dialogue and story. The proposal does not change the workflow automatically.").font(.caption)
        Stepper("Shot: \(revisionIndex)",value:$revisionIndex,in:1...max(1,result.objects("shots").count))
        TextField("Creative note (optional)",text:$revisionNote,axis:.vertical)
        Button("Propose shot revision"){pendingAction = .revision}.disabled(busy || runID.isEmpty)
        if !proposedRevision.isEmpty{
            Text(proposedRevision.string("summary")).font(.headline)
            Text(proposedRevision.string("action")).font(.caption)
            Text(proposedRevision.string("prompt")).font(.caption.monospaced()).textSelection(.enabled)
            Text("Review the proposal before manually adopting it in the linked engine canvas.").font(.caption).foregroundStyle(.secondary)
        }
    }.card()}
    func field(_ key:String)->Binding<String>{Binding(get:{draft.string(key)},set:{draft[key]=$0;dirty=true})}
    func load(_ id:String?){run{
        let query=id.map{[URLQueryItem(name:"runId",value:$0)]} ?? []
        let r=try await client.json("/api/remake/adapt/"+client.identifier(analysisID),query:query)
        applySession(r);status="Reference ready"
    }}
    func generateDraft(){run{
        var p:JSONMap=["analysisId":analysisID,"shotCount":autoShotCount ? ("auto" as Any):(count as Any),"aspectRatio":ratio,"videoModelMode":modelMode]
        if !suggestion.isEmpty{p["suggestionId"]=suggestion};if !direction.isEmpty{p["customDirection"]=direction};if !style.isEmpty{p["targetStyle"]=style};if !videoModel.isEmpty{p["videoModel"]=videoModel}
        if suggestion.isEmpty{p["useCustomOnly"]=true}
        let r=try await client.json("/api/remake/adapt/draft-script",method:"POST",body:p,timeout:600);try await reloadDraft(r);status="Draft generated"
    }}
    func saveDraft(){run{
        let r=try await client.json("/api/remake/adapt/"+client.identifier(analysisID)+"/draft",method:"PATCH",body:draft)
        draft=r.object("draft");runID=draft.string("runId",runID);dirty=false;status="Draft saved"
    }}
    func build(){run{
        var p:JSONMap=["analysisId":analysisID,"draft":draft,"aspectRatio":draft.string("aspectRatio",ratio),"audioSyncMode":audioMode,"burnSubtitles":burn,"autoFilmReview":filmReview,"autoRetake":filmReview && autoRetake,"videoModelMode":modelMode]
        if explicitVideoRoute{p["directVideo"]=directVideo}
        if !runID.isEmpty{p["runId"]=runID};if !imageModel.isEmpty{p["imageModel"]=imageModel};if !videoModel.isEmpty{p["videoModel"]=videoModel};if !audioModel.isEmpty{p["audioModel"]=audioModel}
        let r=try await client.json("/api/remake/adapt/build-workflow",method:"POST",body:p,timeout:600);result=r.object("workflow");reviewNodes=[];reviewLoaded=false;proposedRevision=[:];revisionIndex=1;status="Workflow prepared"
    }}
    func applySession(_ r:JSONMap){
        analysis=r.object("analysis");draft=r.object("draft");result=r.object("workflow")
        runs=r.objects("runs").compactMap{DocumentRow($0,idKey:"runId",titleKey:"adaptedTitle")}
        runID=r.string("activeRunId");ratio=draft.string("aspectRatio",analysis.string("aspectRatio","9:16"));modelMode=draft.string("videoModelMode","auto")
        if !draft.isEmpty{suggestion=draft.string("suggestionId");style=draft.string("visualStyle");count=max(1,min(60,draft.objects("shots").count));videoModel=draft.string("recommendedVideoModel")}
        if !result.isEmpty{imageModel=result.string("imageModel");audioModel=result.string("audioModel");audioMode=result.string("audioSyncMode","native");filmReview=result["autoFilmReview"] as? Bool ?? true;autoRetake=result["autoRetake"] as? Bool ?? false;burn=result["burnSubtitles"] as? Bool ?? true}
        reviewNodes=[];reviewLoaded=false;revisionIndex=1;proposedRevision=[:];dirty=false
    }
    func reloadDraft(_ r:JSONMap)async throws{
        draft=r.object("draft");runID=draft.string("runId");result=[:];reviewNodes=[];reviewLoaded=false;proposedRevision=[:];dirty=false
        guard !runID.isEmpty else{throw StudioError.message("Engine returned no draft version")}
        let detail=try await client.json("/api/remake/adapt/"+client.identifier(analysisID),query:[.init(name:"runId",value:runID)])
        applySession(detail)
    }
    func regenerate(){run{
        let all=availableSuggestions
        var fields:JSONMap=["excludeTitles":Array(all.suffix(20)).map{String($0.title.prefix(256))}]
        if !direction.isEmpty{fields["preferenceHint"]=String(direction.prefix(8000))}
        let r=try await client.json("/api/remake/adapt/"+client.identifier(analysisID)+"/regenerate-suggestions",method:"POST",body:fields,timeout:600)
        additionalSuggestions.append(contentsOf:r.objects("suggestions").compactMap{DocumentRow($0)})
        status="Additional directions ready"
    }}
    func duplicate(){run{
        let r=try await client.json("/api/remake/adapt/"+client.identifier(analysisID)+"/runs/"+client.identifier(runID)+"/duplicate",method:"POST",body:[:]);try await reloadDraft(r);status="Version duplicated"
    }}
    func replan(){run{
        let r=try await client.json("/api/remake/adapt/replan",method:"POST",body:["analysisId":analysisID,"runId":runID,"videoModel":videoModel,"draft":draft],timeout:600)
        try await reloadDraft(r);status="Replanned into a new version"
    }}
    func uploadPortrait(){run{
        defer{portraitURL=nil;selectedPortrait=nil}
        guard let selected=selectedPortrait,let url=portraitURL else{throw StudioError.message("Choose an authorized portrait")}
        var chars=draft.objects("characters");guard chars.indices.contains(selected.index),chars[selected.index].string("id")==selected.raw.string("id") else{throw StudioError.message("Draft changed; select the character again")}
        let r=try await client.remakeUpload("/api/remake/adapt/"+client.identifier(analysisID)+"/upload-cast",source:url,kind:.portrait)
        let prefix="/api/remake/adapt/"+(try client.identifier(analysisID))+"/media/"
        let photo=r.string("photoUrl");guard photo.hasPrefix(prefix),!photo.dropFirst(prefix.count).isEmpty,try client.identifier(String(photo.dropFirst(prefix.count)))==String(photo.dropFirst(prefix.count)) else{throw StudioError.message("Invalid portrait URL returned by engine")}
        chars[selected.index]["photoUrl"]=photo;chars[selected.index].removeValue(forKey:"libraryItemId");draft["characters"]=chars;dirty=true;status="Portrait uploaded. Save the draft to retain it."
    }}
    func refreshReview(){run{
        let path="/api/projects/"+(try client.identifier(result.string("projectId")))+"/canvases/"+(try client.identifier(result.string("canvasId")))
        let r=try await client.json(path);reviewNodes=r.object("canvas").objects("nodes").map{$0.object("data")}.filter{!$0.object("adaptFrameReview").isEmpty || !$0.object("adaptFilmReview").isEmpty}
        reviewLoaded=true;status="Review records refreshed"
    }}
    func reviseShot(){run{
        let r=try await client.json("/api/remake/adapt/revise-shot",method:"POST",body:["analysisId":analysisID,"runId":runID,"index":revisionIndex,"note":String(revisionNote.prefix(300))],timeout:600)
        proposedRevision=r.object("proposal");guard !proposedRevision.isEmpty else{throw StudioError.message("Engine returned no proposal")};status="Proposal ready for review"
    }}
    func run(_ action:@escaping @MainActor ()async throws->Void){busy=true;Task{@MainActor in defer{busy=false};do{try await action()}catch{status=error.localizedDescription}}}
}
struct ShotDraftSelection:Identifiable{var id:Int{index};let index:Int;let raw:JSONMap}
struct CastDraftSelection:Identifiable{var id:String{kind+"-"+String(index)};let index:Int;let kind:String;let raw:JSONMap}
struct AdaptShotForm:View {
    @Environment(\.dismiss) var dismiss
    @State var shot:JSONMap
    let characters:[JSONMap]
    let scenes:[JSONMap]
    let save:(JSONMap)->Void
    var body:some View{NavigationStack{Form{
        Section("Shot details"){
            TextField("Shot title",text:str("title"));Stepper("Duration: \(shot.number("durationSec")) s",value:Binding(get:{shot.number("durationSec",5)},set:{shot["durationSec"]=$0}),in:1...60)
            Picker("Location",selection:str("sceneId")){ForEach(scenes.compactMap{DocumentRow($0,titleKey:"name")}){scene in Text(scene.title).tag(scene.id)}}
            Picker("Story beat",selection:Binding(get:{shot.string("stage","setup")},set:{shot["stage"]=$0})){ForEach(["hook","setup","escalation","twist","climax","cliffhanger","resolution"],id:\.self){Text($0.capitalized).tag($0)}}
            Slider(value:Binding(get:{shot.number("tensionScore",50)},set:{shot["tensionScore"]=$0}),in:0...100,step:1){Text("Tension")}
            Text("Tension: \(Int(shot.number("tensionScore",50))) / 100").font(.caption)
            TextField("Camera",text:str("camera"));TextField("Image prompt",text:str("visualPrompt"),axis:.vertical);TextField("Motion prompt",text:str("motionPrompt"),axis:.vertical)
        }
        castSection
        dialogueSection
        continuitySection
    }.navigationTitle("Shot editor").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){save(shot);dismiss()}}}}}
    var castSection:some View{Section("Cast in shot"){
        ForEach(characters.compactMap{DocumentRow($0,titleKey:"name")}){char in
            Toggle(char.title,isOn:Binding(get:{(shot["characterIds"] as? [String] ?? []).contains(char.id)},set:{enabled in
                var ids=shot["characterIds"] as? [String] ?? [];ids.removeAll{$0==char.id};if enabled{ids.append(char.id)};shot["characterIds"]=ids
            }))
        }
    }}
    var dialogueSection:some View{Section("Dialogue"){
        TextField("Speaker name",text:str("speakerName"))
        if shot.objects("lines").isEmpty{TextField("Dialogue",text:str("dialogue"),axis:.vertical)}
        ForEach(Array(shot.objects("lines").enumerated()),id:\.offset){item in
            let i=item.offset
            VStack(alignment:.leading,spacing:5){
                TextField("Speaker",text:lineString(i,"speakerName"));TextField("Exact line",text:lineString(i,"text"),axis:.vertical)
                Stepper("Start: \(item.element.number("startSec"))s",value:lineNumber(i,"startSec"),in:0...60,step:0.5)
                Stepper("End: \(item.element.number("endSec"))s",value:lineNumber(i,"endSec"),in:0.5...60,step:0.5)
                Button("Remove line",role:.destructive){updateLines{if $0.indices.contains(i){$0.remove(at:i)}}}
            }
        }
        Button("Add timed dialogue line"){updateLines{list in
            guard list.count<60 else{return}
            let old=lineFallback
            if list.isEmpty,!old.isEmpty{list.append(["speakerName":shot.string("speakerName","Narrator"),"text":old,"startSec":0,"endSec":shot.number("durationSec",5)])}
            else{list.append(["speakerName":characters.first?.string("name") ?? "Narrator","text":"","startSec":0,"endSec":shot.number("durationSec",5)])}
        }}.disabled(shot.objects("lines").count>=60)
        if !shot.objects("lines").isEmpty{Text("Timed dialogue is the source of truth. Keep every line within the shot duration.").font(.caption).foregroundStyle(.secondary)}
    }}
    var lineFallback:String{shot.string("dialogue")}
    var continuitySection:some View{Section("Continuity"){
        Picker("Handoff",selection:Binding(get:{shot.string("handoff","continue")},set:{shot["handoff"]=$0})){Text("Continue").tag("continue");Text("Reverse").tag("reverse");Text("Reset").tag("reset")}
        Toggle("Cut cue for next shot",isOn:Binding(get:{!shot.object("cutToNext").isEmpty},set:{enabled in
            if enabled{shot["cutToNext"]=["kind":"action","leadOut":"","nextFrame":"","match":""]}else{shot.removeValue(forKey:"cutToNext")}
        }))
        if !shot.object("cutToNext").isEmpty{
            Picker("Cut type",selection:cut("kind")){Text("Action").tag("action");Text("Reaction").tag("reaction")}
            TextField("Previous shot lead-out",text:cut("leadOut"),axis:.vertical)
            TextField("Next shot opening frame",text:cut("nextFrame"),axis:.vertical)
            TextField("Shared visible detail",text:cut("match"),axis:.vertical)
            Text("Use cut cues only between adjacent shots in the same location, and omit dialogue.").font(.caption).foregroundStyle(.secondary)
        }
    }}
    func str(_ key:String)->Binding<String>{Binding(get:{shot.string(key)},set:{shot[key]=$0})}
    func cut(_ key:String)->Binding<String>{Binding(get:{shot.object("cutToNext").string(key)},set:{value in var c=shot.object("cutToNext");c[key]=String(value.prefix(320));shot["cutToNext"]=c})}
    func updateLines(_ change:(inout [JSONMap])->Void){var lines=shot.objects("lines");change(&lines);if lines.isEmpty{shot.removeValue(forKey:"lines");shot["dialogue"]=""}else{shot["lines"]=lines;shot["dialogue"]=lines.map{$0.string("text")}.joined(separator:"\n");shot["speakerName"]=lines.first?.string("speakerName") ?? ""}}
    func lineString(_ index:Int,_ key:String)->Binding<String>{Binding(get:{let lines=shot.objects("lines");return lines.indices.contains(index) ? lines[index].string(key):""},set:{v in updateLines{if $0.indices.contains(index){$0[index][key]=v}}})}
    func lineNumber(_ index:Int,_ key:String)->Binding<Double>{Binding(get:{let lines=shot.objects("lines");return lines.indices.contains(index) ? lines[index].number(key):0},set:{v in updateLines{if $0.indices.contains(index){$0[index][key]=v}}})}
}
struct AdaptCastForm:View{
    @Environment(\.dismiss) var dismiss
    @State private var raw:JSONMap
    let kind:String;let save:(JSONMap)->Void
    init(item:CastDraftSelection,save:@escaping(JSONMap)->Void){_raw=State(initialValue:item.raw);kind=item.kind;self.save=save}
    var body:some View{NavigationStack{Form{TextField("Name",text:str("name"));TextField("Description",text:str("description"),axis:.vertical);TextField("Appearance / visual prompt",text:str("visualPrompt"),axis:.vertical);if kind=="characters"{TextField("Role",text:str("role"));TextField("Voice",text:str("voiceStyle"))}}.navigationTitle(kind=="characters" ? "Character":"Location").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}};ToolbarItem(placement:.confirmationAction){Button("Save"){save(raw);dismiss()}}}}}
    func str(_ k:String)->Binding<String>{Binding(get:{raw.string(k)},set:{raw[k]=$0})}
}
