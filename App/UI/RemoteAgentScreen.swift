import SwiftUI

struct RemoteAgentScreen:View {
    @Environment(\.dismiss) private var dismiss
    let client:EngineClient
    let project:ProjectMeta
    let canvas:CanvasDoc

    @State private var session:AgentConversation?
    @State private var job:RemoteJob?
    @State private var prompt=""
    @State private var notice=""
    @State private var connection="Not connected"
    @State private var mode="plan"
    @State private var history:[AgentConversation]=[]
    @State private var historySelection=""
    @State private var agents:[RemoteAgentOption]=[]
    @State private var agentID=""
    @State private var modelID=""
    @State private var reasoning=""
    @State private var loadingCatalog=false
    @State private var work=false
    @State private var confirmSend=false
    @State private var stopConfirm=false
    @State private var pendingQueueSend:RemoteQueuedMessage?
    @State private var pendingQueueDelete:RemoteQueuedMessage?
    @State private var pendingQueueEdit:RemoteQueuedMessage?
    @State private var editingText=""
    @State private var approval:ApprovalEntry?
    @State private var choiceCard:RemoteChoiceCard?
    
    private struct PendingChoice{let text:String;let response:RemoteChoiceResponse}
    private var active:Bool{
        ["running","waiting"].contains(session?.state ?? "") ||
            ["queued","running","waiting"].contains(job?.status ?? "")
    }
    private var usableAgents:[RemoteAgentOption]{
        agents.filter{$0.installed && $0.auth != "missing" && $0.probeState != "auth_required" && $0.probeState != "failed"}
    }
    private var selectedAgent:RemoteAgentOption?{usableAgents.first{$0.id==agentID}}
    private var selectedReasoning:[String]{
        selectedAgent?.choices.first{$0.id==modelID}?.reasoning ?? []
    }
    private var canSend:Bool{
        !work && !prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && session?.textOnly != true
    }

    var body:some View {
        NavigationStack {
            ScrollView{
                VStack(alignment:.leading,spacing:15){
                    statusPanel
                    sessionControls
                    if let s=session {
                        sessionContent(s)
                        queuePanel(s)
                    }
                    composer
                }.padding(16)
            }
            .navigationTitle("Remote director")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{Button("Done"){dismiss()}}
            .confirmationDialog(active ? "Queue this follow-up? It may run automatically and incur model charges." : "Send to the remote agent? Model charges may apply.",isPresented:$confirmSend,titleVisibility:.visible){
                Button(active ? "Queue follow-up":"Send"){send()}
                Button("Cancel",role:.cancel){}
            }
            .confirmationDialog("Stop this remote agent turn? Queued requests may remain on the server.",isPresented:$stopConfirm,titleVisibility:.visible){
                Button("Stop",role:.destructive){stop()}
                Button("Cancel",role:.cancel){}
            }
            .confirmationDialog("Approve only this remote action? It can modify files or use paid resources.",isPresented:isPresented($approval),titleVisibility:.visible){
                Button("Approve once"){if let a=approval{decide(a,true)};approval=nil}
                Button("Cancel",role:.cancel){approval=nil}
            }
            .confirmationDialog("Run this queued message now? It may interrupt the current turn and incur charges.",isPresented:isPresented($pendingQueueSend),titleVisibility:.visible){
                Button("Send now"){if let item=pendingQueueSend{dispatch(item)};pendingQueueSend=nil}
                Button("Cancel",role:.cancel){pendingQueueSend=nil}
            }
            .confirmationDialog("Remove this queued request from the server?",isPresented:isPresented($pendingQueueDelete),titleVisibility:.visible){
                Button("Remove",role:.destructive){if let item=pendingQueueDelete{remove(item)};pendingQueueDelete=nil}
                Button("Cancel",role:.cancel){pendingQueueDelete=nil}
            }
            .alert("Edit queued request",isPresented:isPresented($pendingQueueEdit)){
                TextField("Request",text:$editingText)
                Button("Save"){if let item=pendingQueueEdit{edit(item)};pendingQueueEdit=nil}.disabled(editingText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button("Cancel",role:.cancel){pendingQueueEdit=nil}
            }message:{Text("The edited request can be executed automatically after the active turn.")}
            .sheet(item:$choiceCard){card in
                AgentChoiceSheet(card:card){text,reply in
                    choiceCard=nil
                    sendChoice(PendingChoice(text:text,response:reply))
                }
            }
            .task(id:session?.id){await monitorSession()}
            .task(id:job?.id){await monitorJob()}
        }
    }

    private func isPresented<T>(_ value:Binding<T?>)->Binding<Bool>{
        Binding(get:{value.wrappedValue != nil},set:{if !$0{value.wrappedValue=nil}})
    }

    private var statusPanel:some View{
        VStack(alignment:.leading,spacing:5){
            Text("New requests · approval on request").font(.caption).foregroundStyle(Theme.accent)
            if let s=session{
                Label(connection,systemImage:connection=="Live SSE" ? "antenna.radiowaves.left.and.right" : "arrow.clockwise").font(.caption)
                Text("Session: "+(s.state ?? "idle")).font(.subheadline.bold())
                if let id=s.agentId{Text([id,s.modelId].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)}
                if let failure=s.turnError?.message ?? s.error{Text(failure).font(.caption).foregroundStyle(.orange)}
                if let code=s.turnError?.code ?? s.errorCode{Text(code).font(.caption.monospaced()).foregroundStyle(.secondary)}
                if let j=job{Text("Job: "+j.status).font(.caption)}
            }
            if !notice.isEmpty{Text(notice).font(.caption).foregroundStyle(.secondary)}
        }.frame(maxWidth:.infinity,alignment:.leading).card()
    }

    private var sessionControls:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Button("Load sessions"){loadHistory()}.disabled(work)
                Spacer()
                Button("New session"){
                    session=nil;job=nil;historySelection="";connection="Not connected";notice="Ready for new conversation"
                }.disabled(work || active)
            }
            if !history.isEmpty{
                Picker("Conversation history",selection:$historySelection){
                    Text("Choose session").tag("")
                    ForEach(history){s in Text(s.title).tag(s.id)}
                }.disabled(work || active)
                .onChange(of:historySelection){_,id in
                    if let s=history.first(where:{$0.id==id}) {
                        session=s;job=nil;mode=s.mode ?? "plan";connection="Connecting…";notice=""
                    }
                }
            }
            if session==nil {
                Button{loadAgents()}label:{
                    Label(loadingCatalog ? "Loading agents…" : "Discover remote agents",systemImage:"person.crop.circle.badge.checkmark")
                }.disabled(loadingCatalog || work)
                if !agents.isEmpty {
                    Picker("Agent",selection:$agentID) {
                        Text("Engine default").tag("")
                        ForEach(usableAgents){a in Text(a.label).tag(a.id)}
                    }.onChange(of:agentID){_,_ in modelID="";reasoning=""}
                    if let a=selectedAgent,!a.choices.isEmpty {
                        Picker("Model",selection:$modelID){
                            Text("Agent default").tag("")
                            ForEach(a.choices){m in Text(m.label).tag(m.id)}
                        }.onChange(of:modelID){_,_ in reasoning=""}
                    }
                    if !selectedReasoning.isEmpty {
                        Picker("Reasoning",selection:$reasoning){
                            Text("Default").tag("")
                            ForEach(selectedReasoning,id:\.self){Text($0).tag($0)}
                        }
                    }
                    Text("Available agents are discovered on your engine. No CLI is installed on this iPhone.").font(.caption2).foregroundStyle(.secondary)
                    DisclosureGroup("Unavailable or authentication required"){
                        ForEach(agents.filter{a in !usableAgents.contains(where:{$0.id==a.id})}){
                            Text($0.label+" · "+($0.probeState ?? $0.auth ?? "not installed")).font(.caption)
                        }
                    }.font(.caption)
                }
            }
            Picker("Agent mode",selection:$mode){
                Text("Plan").tag("plan")
                Text("Canvas only").tag("canvas-only")
                Text("Auto · on request").tag("auto")
            }.pickerStyle(.segmented).disabled(session != nil || work)
            if session?.textOnly==true{Text("This legacy text-only conversation is viewable. Start a production session to send requests.").font(.caption).foregroundStyle(.secondary)}
        }.card()
    }

    @ViewBuilder private func sessionContent(_ s:AgentConversation)->some View{
        if let activity=s.turnActivity{
            VStack(alignment:.leading,spacing:8){
                HStack{ProgressView();Text(activity.label ?? activity.activeToolName ?? activity.phase).font(.subheadline.bold())}
                if let plan=activity.plan {
                    ForEach(Array(plan.enumerated()),id:\.offset){_,item in
                        Label(item.content,systemImage:item.status=="completed" ? "checkmark.circle.fill" : item.status=="in_progress" ? "ellipsis.circle" : "circle").font(.caption)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).card()
        }
        ForEach(s.messages.filter{["assistant","user","tool"].contains($0.role) && (!$0.content.isEmpty || $0.toolEvent != nil || $0.choiceCard != nil)}){
            message in messageRow(message)
        }
        ForEach(s.approvals ?? []){a in approvalRow(a)}
        HStack{
            Button("Refresh conversation"){refresh()}.disabled(work)
            Spacer()
            if active{Button("Stop agent",role:.destructive){stopConfirm=true}.disabled(work)}
        }.font(.caption)
    }
    private func messageRow(_ m:AgentEntry)->some View{
        VStack(alignment:.leading,spacing:5){
            HStack{
                Text(m.role.uppercased()).font(.caption2.bold()).foregroundStyle(Theme.accent)
                if m.streaming==true || m.status=="streaming"{ProgressView().controlSize(.small)}
            }
            if let t=m.toolEvent{
                Label(t.label,systemImage:"wrench.and.screwdriver").font(.subheadline)
                Text(t.status).font(.caption)
                if let summary=t.summary{Text(summary).font(.caption).textSelection(.enabled)}
            }else if !m.content.isEmpty{
                Text(m.content).textSelection(.enabled)
            }
            if let card=m.choiceCard{
                Text(card.title).font(.subheadline.bold())
                if let title=card.subtitle{Text(title).font(.caption)}
                if card.submitted==nil{
                    Button("Review choices"){choiceCard=card}.buttonStyle(.bordered)
                        .disabled(work || active || session?.messages.last(where:{$0.choiceCard != nil})?.choiceCard?.id != card.id)
                }else{
                    Label("Choices submitted",systemImage:"checkmark.circle").font(.caption)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).card()
    }
    private func approvalRow(_ a:ApprovalEntry)->some View{
        VStack(alignment:.leading,spacing:6){
            Label(a.title,systemImage:"hand.raised").font(.headline)
            Text(a.detail).font(.caption)
            if let target=a.target{Text(target).font(.caption2)}
            HStack{
                Button("Reject",role:.destructive){decide(a,false)}.buttonStyle(.bordered)
                Button("Review approval"){approval=a}.buttonStyle(.borderedProminent)
            }.disabled(work)
        }.card()
    }

    @ViewBuilder private func queuePanel(_ s:AgentConversation)->some View{
        let entries=s.queuedMessages ?? []
        if !entries.isEmpty{
            VStack(alignment:.leading,spacing:10){
                Label("Queued requests (\(entries.count))",systemImage:"list.bullet.rectangle").font(.headline)
                ForEach(Array(entries.enumerated()),id:\.element.id){index,item in
                    VStack(alignment:.leading,spacing:6){
                        Text("\(index+1). "+item.content).font(.body).textSelection(.enabled)
                        if let agent=item.agentId{Text([agent,item.modelId].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)}
                        if item.permissionMode != "on-request"{
                            Text("Stored approval policy: "+(item.permissionMode ?? "engine default")).font(.caption2).foregroundStyle(.orange)
                        }
                        HStack{
                            Button("Edit"){editingText=item.content;pendingQueueEdit=item}.disabled(item.permissionMode != "on-request")
                            Button("Remove",role:.destructive){pendingQueueDelete=item}
                            Button("Send now"){pendingQueueSend=item}.disabled(item.permissionMode != "on-request")
                        }.font(.caption).buttonStyle(.bordered).disabled(work)
                    }
                    Divider()
                }
                Text("The engine controls execution order. Sending now can steer or preempt a turn.").font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).card()
        }
    }
    private var composer:some View{
        VStack(alignment:.leading,spacing:10){
            TextEditor(text:$prompt).frame(minHeight:110).scrollContentBackground(.hidden)
                .padding(10).background(Theme.panel,in:RoundedRectangle(cornerRadius:12))
            Button(active ? "Queue follow-up":"Send to agent"){confirmSend=true}
                .buttonStyle(.borderedProminent).disabled(!canSend)
            Text("Requests use on-request permissions. Queue entries may execute automatically, and a later approval is still a separate decision.").font(.caption2).foregroundStyle(.secondary)
        }
    }

    @MainActor private func accept(_ incoming:AgentConversation){
        guard let current=session,current.id==incoming.id else{return}
        // Upstream writes Date.toISOString() and sends ordered full snapshots.
        // Reject older HTTP responses racing with a newer live stream.
        if let old=current.updatedAt,let new=incoming.updatedAt,new<old{return}
        session=incoming
    }
    @MainActor private func monitorSession() async{
        guard let initial=session else{return}
        let id=initial.id
        while !Task.isCancelled,session?.id==id {
            guard let s=session else{return}
            connection="Connecting…"
            do{
                try await client.watchAgent(project,session:s,connected:{
                    if session?.id==id{connection="Live SSE"}
                },onSnapshot:{snapshot in
                    if !Task.isCancelled{accept(snapshot)}
                })
            }catch{
                if Task.isCancelled || session?.id != id{return}
                connection="Polling fallback"
                // Continue refreshing during network interruption, then reconnect SSE.
                for _ in 0..<5 {
                    if Task.isCancelled || session?.id != id{return}
                    if let existing=session,let refreshed=try? await client.agent(project,session:existing){
                        if !Task.isCancelled{accept(refreshed)}
                    }
                    do{try await Task.sleep(nanoseconds:3_000_000_000)}catch{return}
                }
            }
        }
    }
    @MainActor private func monitorJob() async{
        guard let initial=job else{return}
        while let current=job,current.id==initial.id,["queued","running","waiting"].contains(current.status),!Task.isCancelled{
            do{
                try await Task.sleep(nanoseconds:3_000_000_000)
                let refreshed=try await client.job(current)
                if !Task.isCancelled && job?.id==initial.id{job=refreshed}
            }catch{
                if !Task.isCancelled{notice="Job refresh unavailable; session stream remains independent."}
                return
            }
        }
    }
    private func run(_ action:@escaping @MainActor () async throws->Void){
        guard !work else{return}
        work=true
        Task{@MainActor in
            defer{work=false}
            do{try await action()}catch{notice=error.localizedDescription}
        }
    }
    private func loadHistory(){
        run{history=try await client.agentSessions(project,canvas:canvas);notice="\(history.count) sessions"}
    }
    private func loadAgents(){
        guard !loadingCatalog else{return}
        loadingCatalog=true
        Task{@MainActor in
            defer{loadingCatalog=false}
            do{
                agents=try await client.discoveredAgents()
                if !agentID.isEmpty,!usableAgents.contains(where:{$0.id==agentID}){agentID="";modelID="";reasoning=""}
                notice="\(usableAgents.count) available agents"
            }catch{notice="Agent discovery unavailable. The engine default can still be used. "+error.localizedDescription}
        }
    }
    private func send(){
        guard canSend else{return}
        let request=prompt
        let shouldQueue=active
        run{
            if shouldQueue{
                guard let existing=session else{throw StudioError.message("No active session")}
                let update=try await client.enqueueAgent(project,session:existing,canvas:canvas,prompt:request,mode:mode)
                accept(update)
                notice="Follow-up queued"
            }else{
                let existing:AgentConversation
                if let s=session{existing=s}
                else{
                    existing=try await client.startPlan(project,canvas:canvas,mode:mode,agentID:agentID,modelID:modelID,reasoning:reasoning)
                    session=existing
                }
                job=try await client.sendPlan(project,session:existing,canvas:canvas,prompt:request,mode:mode)
                notice="Request submitted"
            }
            if prompt==request{prompt=""}
        }
    }
    private func sendChoice(_ c:PendingChoice){
        guard let s=session,!active,s.textOnly != true else{return}
        guard let card=s.messages.last(where:{$0.choiceCard != nil})?.choiceCard,
              card.id==c.response.cardId,card.submitted==nil else{
            notice="Choice card changed. Review the latest choices."
            return
        }
        run{
            job=try await client.sendPlan(project,session:s,canvas:canvas,prompt:c.text,mode:mode,choice:c.response)
            notice="Choices submitted"
        }
    }
    private func stop(){
        guard let s=session else{return}
        run{
            accept(try await client.stopAgent(project,session:s))
            if let j=job{job=try? await client.job(j)}
            notice="Stop requested. Queued items remain unless removed."
        }
    }
    private func decide(_ a:ApprovalEntry,_ approved:Bool){
        guard let s=session else{return}
        run{accept(try await client.decide(project,session:s,approval:a,approved:approved))}
    }
    private func refresh(){
        run{
            if let s=session{accept(try await client.agent(project,session:s))}
            if let j=job{job=try await client.job(j)}
        }
    }
    private func dispatch(_ item:RemoteQueuedMessage){
        guard let s=session else{return}
        run {
            let result=try await client.dispatchQueued(project,session:s,item:item)
            accept(result.session)
            notice=result.queued ? "Engine retained request in queue":"Queued request dispatched"
        }
    }
    private func remove(_ item:RemoteQueuedMessage){
        guard let s=session else{return}
        run{accept(try await client.removeQueued(project,session:s,item:item))}
    }
    private func edit(_ item:RemoteQueuedMessage){
        let text=editingText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let s=session,!text.isEmpty else{return}
        run{accept(try await client.changeQueued(project,session:s,item:item,text:text))}
    }
}

private struct AgentChoiceSheet:View{
    @Environment(\.dismiss) private var dismiss
    let card:RemoteChoiceCard
    let submit:(String,RemoteChoiceResponse)->Void
    @State private var selections:[String:Set<String>]=[:]
    @State private var confirm=false
    @State private var useDefaults=false
    private var valid:Bool{
        card.groups.allSatisfy{g in !(selections[g.id] ?? []).isEmpty}
    }
    var body:some View{
        NavigationStack{
            List{
                if let subtitle=card.subtitle{Text(subtitle)}
                ForEach(card.groups){group in
                    Section(group.label){
                        ForEach(group.options){option in
                            Button{
                                if group.selectionMode=="single"{selections[group.id]=[option.id]}
                                else{
                                    if selections[group.id]?.contains(option.id)==true{selections[group.id]?.remove(option.id)}
                                    else{selections[group.id,default:[]].insert(option.id)}
                                }
                            }label:{
                                HStack{
                                    VStack(alignment:.leading){
                                        Text(option.label)
                                        if let text=option.description{Text(text).font(.caption).foregroundStyle(.secondary)}
                                    }
                                    Spacer()
                                    if selections[group.id]?.contains(option.id)==true{Image(systemName:"checkmark.circle.fill")}
                                }
                            }
                        }
                    }
                }
                Section{
                    Button(card.confirmActionLabel ?? "Review submission"){useDefaults=false;confirm=true}.disabled(!valid)
                    Button(card.defaultActionLabel){reset();if valid{useDefaults=true;confirm=true}}
                }
            }.navigationTitle(card.title).navigationBarTitleDisplayMode(.inline)
                .toolbar{Button("Cancel"){dismiss()}}
                .onAppear{reset()}
                .confirmationDialog("Submit these choices to the agent and continue the turn? Model charges may apply.",isPresented:$confirm,titleVisibility:.visible){
                    Button("Submit choices"){finish(useDefaults)}
                    Button("Cancel",role:.cancel){}
                }
        }
    }
    private func reset(){
        selections=card.groups.reduce(into:[:]){result,g in
            let ids=Set(g.options.map{$0.id})
            let defaults=g.defaultOptionIds.filter{ids.contains($0)}
            result[g.id]=Set(g.selectionMode=="single" ? Array(defaults.prefix(1)):defaults)
        }
    }
    private func finish(_ defaults:Bool){
        guard valid else{return}
        let selected=card.groups.reduce(into:[String:[String]]()){result,g in
            result[g.id]=g.options.map{$0.id}.filter{selections[g.id]?.contains($0)==true}
        }
        let labels=card.groups.map{g in
            g.label+": "+g.options.filter{selected[g.id]?.contains($0.id)==true}.map{$0.label}.joined(separator:", ")
        }.joined(separator:"\n")
        submit("Selected choices for "+card.title+":\n"+labels,RemoteChoiceResponse(cardId:card.id,selections:selected,usedDefaults:defaults))
        dismiss()
    }
}
