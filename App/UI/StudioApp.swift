import SwiftUI
import UIKit
import AVKit
import UniformTypeIdentifiers

@main @MainActor struct OpenTVStudioApp:App {
    @StateObject private var store=StudioStore()
    var body:some Scene {WindowGroup{StudioRoot().environmentObject(store).tint(Theme.accent).preferredColorScheme(.dark)}}
}
enum Theme {
    static let bg=Color(red:0.045,green:0.056,blue:0.075)
    static let panel=Color(red:0.083,green:0.099,blue:0.124)
    static let accent=Color(red:0.42,green:0.91,blue:0.76)
    static let subtle=Color.white.opacity(0.06)
    static func color(_ kind:NodeKind)->Color {
        switch kind {case .text:return .gray;case .script:return .yellow;case .image:return .cyan;case .video:return .purple;case .director:return accent;case .editor:return .orange;case .audio:return .pink;case .stage3d:return .blue}
    }
}
struct Card:ViewModifier {
    func body(content:Content)->some View{content.padding(14).background(Theme.panel,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.07)))}
}
extension View {func card()->some View{modifier(Card())}}
enum SectionTab:String,CaseIterable {case canvas="Canvas",story="Storyboard",assets="Assets",edit="Timeline",director="Director"
    var icon:String{switch self{case .canvas:return "point.3.connected.trianglepath.dotted";case .story:return "rectangle.grid.2x2";case .assets:return "photo.on.rectangle.angled";case .edit:return "timeline.selection";case .director:return "sparkles"}}
}
struct StudioRoot:View {
    @EnvironmentObject var store:StudioStore
    @State private var tab:SectionTab = .canvas
    @State private var isSettings=false
    @State private var showWorkflowGallery=false
    @State private var showOpenDesignAccount=false
    @AppStorage("engineBase") private var homeEngineBase=""
    @State private var importBundle=false
    @State private var newProject=false
    @State private var newName=""
    @State private var ratio="9:16"
    @State private var share=false
    @State private var renameID:String?
    @State private var deleteID:String?
    @State private var renameName=""
    @State private var demoPrepared=false
    var body:some View {
        NavigationStack {
            ZStack {Theme.bg.ignoresSafeArea()
                if let project=store.project {
                    VStack(spacing:0){
                        header(project)
                        Group {
                            switch tab {case .canvas:CanvasScreen();case .story:StoryboardScreen();case .assets:AssetsScreen();case .edit:TimelineScreen();case .director:DirectorScreen()}
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                        HStack(spacing:0){ForEach(SectionTab.allCases,id:\.self){t in
                            Button {tab=t} label:{VStack(spacing:5){Image(systemName:t.icon).font(.system(size:20,weight:.medium));Text(t.rawValue).font(.system(size:10,weight:.semibold))}.foregroundStyle(tab==t ? Theme.accent:.secondary).frame(maxWidth:.infinity).padding(.vertical,9)}
                        }}.padding(.horizontal,6).background(Theme.panel)
                    }
                } else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:20) {
                            HStack {VStack(alignment:.leading,spacing:4){Text("OPENTV / MOBILE").font(.caption.weight(.semibold)).tracking(3).foregroundStyle(Theme.accent);Text("Studio").font(.system(size:40,weight:.semibold,design:.rounded))};Spacer();Button{isSettings=true}label:{Image(systemName:"gearshape").font(.title2).padding(12).background(Theme.panel,in:Circle())}}
                            VStack(alignment:.leading,spacing:14){Image(systemName:"movieclapper.fill").font(.system(size:32)).foregroundStyle(Theme.accent)
                                Text("Make a film.").font(.title.bold());Text("Write, direct, edit and render on your phone.").foregroundStyle(.secondary).font(.subheadline)
                                HStack {Button{newName="";newProject=true}label:{Label("New project",systemImage:"plus").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)
                                    Button{importBundle=true}label:{Image(systemName:"square.and.arrow.down")}.buttonStyle(.bordered)}
                            }.card()
                            Text("Your projects").font(.title2.bold())
                            if store.projects.isEmpty {Text("No local projects yet. Start with a blank canvas or a workflow.").font(.subheadline).foregroundStyle(.secondary)}
                            ForEach(store.projects){p in Button{
                                tab = .canvas;store.selectedID=p.id
                            }label:{HStack{Image(systemName:"film.stack").font(.title2).foregroundStyle(Theme.accent).frame(width:46,height:46).background(Theme.subtle,in:RoundedRectangle(cornerRadius:12));VStack(alignment:.leading){Text(p.meta.name).font(.headline);Text("\(p.canvases.count) canvas · \(p.assets.count) assets · \(p.meta.aspectRatio)").font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)}.card()}.buttonStyle(.plain).contextMenu{Button("Rename",systemImage:"pencil"){renameName=p.meta.name;renameID=p.id};Button("Delete project",systemImage:"trash",role:.destructive){deleteID=p.id}}}
                            HStack { Text("Workflows").font(.title2.bold()); Spacer(); Button("Browse all", systemImage:"square.grid.2x2"){showWorkflowGallery=true}.font(.caption) }
                            Button("OpenDesign account & billing", systemImage:"person.crop.circle"){showOpenDesignAccount=true}.font(.subheadline)
                            Text("Included upstream templates · editable offline").font(.caption).foregroundStyle(.secondary)
                            ForEach(store.templates){t in Button {tab = .canvas;store.create(name:t.displayName,template:t)} label:{VStack(alignment:.leading,spacing:8){HStack{Text(t.aspectRatio).font(.caption.monospaced()).foregroundStyle(Theme.accent);Spacer();Image(systemName:"arrow.up.right").foregroundStyle(.secondary)};Text(t.displayName).font(.headline);Text(t.displayDescription).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.leading).card()}.buttonStyle(.plain)}
                        }.padding(18)
                    }
                }
            }.navigationBarHidden(true)
        }
        .onAppear {
            #if DEBUG
            if !demoPrepared,ScreenshotFixture.enabled{demoPrepared=true;ScreenshotFixture.install(store);if let p=ScreenshotFixture.page{tab=p}}
            #endif
        }
        .sheet(isPresented:$isSettings){SettingsScreen()}
        .sheet(isPresented:$showWorkflowGallery){NativeTemplateCatalog(client:homeEngine)}
        .sheet(isPresented:$showOpenDesignAccount){OpenDesignAccountScreen(client:homeEngine)}
        .alert("Rename project",isPresented:Binding(get:{renameID != nil},set:{if !$0{renameID=nil}})){TextField("Project name",text:$renameName);Button("Save"){if let id=renameID{store.rename(id,to:renameName)};renameID=nil};Button("Cancel",role:.cancel){renameID=nil}}
        .confirmationDialog("Permanently delete this local project and its files?",isPresented:Binding(get:{deleteID != nil},set:{if !$0{deleteID=nil}}),titleVisibility:.visible){Button("Delete",role:.destructive){if let id=deleteID{store.delete(id)};deleteID=nil};Button("Cancel",role:.cancel){deleteID=nil}}
        .sheet(isPresented:$newProject){NavigationStack {Form{TextField("Project name",text:$newName);Picker("Aspect ratio",selection:$ratio){ForEach(["9:16","16:9","1:1","4:3"],id:\.self){Text($0)}}}.navigationTitle("New project").toolbar{ToolbarItem(placement:.cancellationAction){Button("Cancel"){newProject=false}};ToolbarItem(placement:.confirmationAction){Button("Create"){store.create(name:newName.trimmingCharacters(in:.whitespacesAndNewlines),ratio:ratio);tab = .canvas;newProject=false}.disabled(newName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}}}.presentationDetents([.medium])}
        .fileImporter(isPresented:$importBundle,allowedContentTypes:[.zip],allowsMultipleSelection:false){result in
            switch result {case .success(let urls):if let u=urls.first{store.importArchive(u)};case .failure(let e):store.error=e.localizedDescription}
        }
        .alert("OpenTV Studio",isPresented:Binding(get:{store.error != nil},set:{if !$0{store.error=nil}})){Button("OK"){store.error=nil}}message:{Text(store.error ?? "")}
        .sheet(isPresented:$share){if let url=store.exported {ShareSheet(items:[url])}}
    }
    private var homeEngine:EngineClient { EngineClient(config:EngineConfig(url:homeEngineBase,token:Secrets.get("engine"),proxyToken:Secrets.get("proxy"))) }
    func header(_ p:StudioProject)->some View {
        HStack(spacing:12) {
            Button{store.selectedID=nil}label:{Image(systemName:"chevron.left").font(.headline).padding(10).background(Theme.subtle,in:Circle())}.accessibilityLabel("Projects")
            VStack(alignment:.leading,spacing:3){Text(p.meta.name).font(.headline).lineLimit(1);HStack(spacing:5){Circle().fill(Theme.accent).frame(width:6,height:6);Text("LOCAL WORKSPACE · "+p.meta.aspectRatio).font(.system(size:9,weight:.semibold)).tracking(1).foregroundStyle(.secondary)}}
            Spacer()
            Menu {Button("Export project",systemImage:"square.and.arrow.up"){store.shareArchive();if store.exported != nil {share=true}};Button("Workflow gallery",systemImage:"square.grid.2x2"){showWorkflowGallery=true};Button("OpenDesign account",systemImage:"person.crop.circle"){showOpenDesignAccount=true};Button("Settings & engine",systemImage:"gearshape"){isSettings=true}}label:{Image(systemName:"ellipsis.circle").font(.title2)}
        }.padding(.horizontal,14).padding(.vertical,10).background(Theme.panel)
    }
}
struct ShareSheet:UIViewControllerRepresentable {
    let items:[Any]
    func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:items,applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}
