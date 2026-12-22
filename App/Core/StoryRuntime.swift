import Foundation
import SwiftUI

enum StoryRules {
    static func evaluate(_ condition:JSONMap,_ variables:JSONMap)->Bool{
        let clauses=condition.objects("clauses")
        guard !clauses.isEmpty else{return true}
        let results=clauses.map{clause -> Bool in
            guard let a=variables[clause.string("variableId")] as? NSNumber,let b=clause["value"] as? NSNumber else{return false}
            let x=a.doubleValue,y=b.doubleValue
            switch clause.string("op"){
            case "eq":return x==y;case "neq":return x != y;case "gt":return x>y;case "gte":return x>=y;case "lt":return x<y;case "lte":return x<=y;default:return false
            }
        }
        return condition.string("mode")=="any" ? results.contains(true):!results.contains(false)
    }
    static func apply(_ effects:[JSONMap],variables:inout JSONMap,defs:[JSONMap]){
        for e in effects {
            let id=e.string("variableId");guard let definition=defs.first(where:{$0.string("id")==id}),let old=variables[id] as? NSNumber else{continue}
            let v=e["value"] as? NSNumber
            if definition.string("type")=="boolean"{
                switch e.string("op"){case "toggle":variables[id] = !old.boolValue;case "set":if let v{variables[id]=v.boolValue};default:break}
            }else{
                var result=old.doubleValue
                switch e.string("op"){case "set":if let v{result=v.doubleValue};case "add":result += v?.doubleValue ?? 0;case "sub":result -= v?.doubleValue ?? 0;default:continue}
                if let min=definition["min"] as? NSNumber{result=max(result,min.doubleValue)};if let max=definition["max"] as? NSNumber{result=Swift.min(result,max.doubleValue)}
                if result.isFinite{variables[id]=result}
            }
        }
    }
}
@MainActor final class StoryRuntime:ObservableObject {
    let story:JSONMap
    let nodes:[DocumentRow]
    let definitions:[JSONMap]
    @Published private(set) var currentID=""
    @Published private(set) var variables:JSONMap=[:]
    @Published private(set) var elapsed=0.0
    @Published private(set) var waitingChoices=false
    @Published private(set) var activeEvent:JSONMap?
    @Published private(set) var finished=false
    @Published private(set) var visits:[String]=[]
    @Published private(set) var countdown=0.0
    @Published private(set) var taps=0
    @Published private(set) var feedback=""
    @Published private(set) var entry=0
    private var seen=Set<String>()
    private var choicesShown=false
    private var waitingElapsed=0.0
    private var timeLimit=0.0
    init(story:JSONMap){self.story=story;nodes=story.objects("nodes").compactMap{DocumentRow($0)};definitions=story.objects("variables");restart()}
    var node:JSONMap{nodes.first(where:{$0.id==currentID})?.raw ?? [:]}
    var duration:Double{max(0.05,node.object("media").number("durationMs",5000)/1000)}
    var choices:[DocumentRow]{node.objects("choices").compactMap{DocumentRow($0,titleKey:"label")}.filter{StoryRules.evaluate($0.raw.object("condition"),variables) || $0.raw.string("lockedMode") != "hidden"}}
    func available(_ row:DocumentRow)->Bool{StoryRules.evaluate(row.raw.object("condition"),variables)}
    func restart(){variables=[:];for d in definitions{variables[d.string("id")]=d["initialValue"] ?? 0};visits=[];finished=false;feedback="";enter(story.string("startNodeId"))}
    func enter(_ id:String){
        guard !id.isEmpty,nodes.contains(where:{$0.id==id}),visits.count<1000 else{finished=true;waitingChoices=false;activeEvent=nil;return}
        currentID=id;visits.append(id);elapsed=0;waitingChoices=false;activeEvent=nil;seen=[];entry+=1;choicesShown=false;waitingElapsed=0;timeLimit=0;countdown=0;taps=0
    }
    func tick(_ seconds:Double,mediaTime:Double?=nil){
        guard !finished else{return}
        if let event=activeEvent{
            if event.string("kind")=="qte"{
                waitingElapsed+=seconds;countdown=max(0,timeLimit-waitingElapsed)
                if waitingElapsed>=timeLimit{resolveQTE(false)}
            }else if event.string("kind")=="hotspot",event["pauseClip"] as? Bool != true {
                elapsed=max(elapsed,min(duration,mediaTime ?? elapsed+seconds))
                let end=(event["endAtMs"] as? NSNumber)?.doubleValue ?? duration*1000
                if elapsed*1000>=end{activeEvent=nil}
            }
            return
        }
        if waitingChoices{
            if timeLimit>0 {waitingElapsed+=seconds;countdown=max(0,timeLimit-waitingElapsed);if countdown<=0{timeoutChoice()}}
            return
        }
        elapsed=max(elapsed,min(duration,mediaTime ?? elapsed+seconds))
        for event in node.objects("events").sorted(by:{$0.number("triggerAtMs")<$1.number("triggerAtMs")}){
            let id=event.string("id");guard !seen.contains(id),elapsed*1000>=event.number("triggerAtMs")else{continue}
            seen.insert(id);let previous=entry;process(event);if entry != previous || activeEvent != nil || finished{return}
        }
        let trigger=node.object("choiceTrigger")
        if !choicesShown,!choices.isEmpty,trigger.string("mode")=="at_time",elapsed*1000>=trigger.number("triggerAtMs"){showChoices();return}
        if elapsed>=duration-0.04 {
            if !choicesShown,!choices.isEmpty{showChoices()}
            else if node.string("role")=="ending" || node.string("nextNodeId").isEmpty{finished=true}
            else{enter(node.string("nextNodeId"))}
        }
    }
    private func process(_ event:JSONMap){
        switch event.string("kind"){
        case "variable_adjust":StoryRules.apply(event.objects("effects"),variables:&variables,defs:definitions)
        case "condition_route":
            let branches=event.objects("branches")
            let branch=branches.first{($0["isFallback"] as? Bool != true) && StoryRules.evaluate($0.object("condition"),variables)} ?? branches.first{$0["isFallback"] as? Bool == true}
            if let branch{StoryRules.apply(branch.objects("effects"),variables:&variables,defs:definitions);let target=branch.string("targetNodeId");if !target.isEmpty{enter(target)}}
        case "hotspot":activeEvent=event
        case "qte":activeEvent=event;taps=0;waitingElapsed=0;timeLimit=max(0.1,event.object("qte").number("windowMs",3000)/1000);countdown=timeLimit
        default:break
        }
    }
    func choose(_ row:DocumentRow){
        guard waitingChoices,available(row)else{return}
        StoryRules.apply(row.raw.objects("effects"),variables:&variables,defs:definitions);feedback=row.raw.string("feedbackText");enter(row.raw.string("targetNodeId"))
    }
    func hitHotspot(){
        guard let event=activeEvent,event.string("kind")=="hotspot"else{return}
        let hotspot=event.object("hotspot");StoryRules.apply(hotspot.objects("effects"),variables:&variables,defs:definitions);feedback=hotspot.string("feedbackText");activeEvent=nil
        if !hotspot.string("targetNodeId").isEmpty{enter(hotspot.string("targetNodeId"))}
    }
    func tapQTE(){guard let q=activeEvent,q.string("kind")=="qte"else{return};taps+=1;if taps>=Int(q.object("qte").number("requiredTaps",1)){resolveQTE(true)}}
    private func resolveQTE(_ success:Bool){
        guard let event=activeEvent else{return};let q=event.object("qte");StoryRules.apply(q.objects(success ? "successEffects":"failEffects"),variables:&variables,defs:definitions);activeEvent=nil;feedback=success ? "Success":"Time expired"
        enter(q.string(success ? "successTargetNodeId":"failTargetNodeId"))
    }
    private func showChoices(){waitingChoices=true;choicesShown=true;waitingElapsed=0;timeLimit=node.object("choiceTrigger").number("countdownMs")/1000;countdown=timeLimit}
    private func timeoutChoice(){let trigger=node.object("choiceTrigger");if let choice=choices.first(where:{$0.id==trigger.string("timeoutChoiceId")}),available(choice){choose(choice)}else{enter(trigger.string("timeoutTargetNodeId"))}}
    var shouldPause:Bool{finished || waitingChoices || (activeEvent != nil && (activeEvent?.string("kind")=="qte" || activeEvent?["pauseClip"] as? Bool == true))}
}
