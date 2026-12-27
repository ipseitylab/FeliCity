import SwiftUI
import simd
import FelicityContracts

/// Evaluate on settled city hours only. The editor stores a copy in PROP,
/// separate from the next draft, so loading midway cannot re-arm a disaster.
struct ScenarioRules:Codable,Equatable,Sendable {
    var happiness=0,coverage=0,consecutive=1
    var surplus=false,solvent=false
    var hazard:Hazard?
    var delay=6
    var radius:Float=100
    var retention=0
    var valid:Bool {
        (0...100).contains(happiness) && (0...100).contains(coverage) && (1...168).contains(consecutive)
        && (1...72).contains(delay) && (10...160).contains(radius) && (0...100).contains(retention)
        && hazard != .structureBlaze
    }
}
struct ScenarioProgress:Codable,Equatable,Sendable {
    let rules:ScenarioRules
    let start:Int,initial:Int,center:V2
    var elapsed=0,dispatched=false
    var failedTarget:String?
    var valid:Bool {
        rules.valid && (0...50_000_000).contains(start) && (0...Population.limit).contains(initial)
        && (0...rules.consecutive).contains(elapsed) && Territory().allows(center)
        && [nil,"scenarioLostFunds","scenarioLostPeople","scenarioExpired"].contains(failedTarget)
    }
    static func reliability(_ t:Town)->Int {
        guard let report=t.reports else{return 0}
        func ratio(_ band:UtilityBand)->Double {
            let f=report[band]
            return f.requested==0 ? 0:min(1,Double(f.used)/Double(f.requested))
        }
        return Int(100*min(ratio(.electricity),ratio(.drinking)))
    }
    mutating func check(_ town:Town,goal:Int,deadline:Int)->Int {
        if rules.solvent && !town.unlimited && town.balance<0 {failedTarget="scenarioLostFunds";return -1}
        if town.population*100<rules.retention*initial {failedTarget="scenarioLostPeople";return -1}
        let recovered=rules.hazard==nil || (dispatched && town.market.alert==nil &&
            !town.lots.contains(where:{$0.damaged && distance_squared(center,$0.center)<rules.radius*rules.radius}))
        let eligible=town.population>=goal && town.happiness*100>=Float(rules.happiness)
            && (!rules.surplus || town.revenue>=town.expenses)
            && (rules.coverage==0 || Self.reliability(town)>=rules.coverage)
        elapsed=eligible && recovered ? elapsed+1:0
        if elapsed>=rules.consecutive {return 1}
        if town.day>=deadline {failedTarget="scenarioExpired";return -1}
        return 0
    }
}
extension City {
    mutating func beginChallenge(_ rules:ScenarioRules,goal:Int,days:Int)throws {
        let center=rig.camera.focus.plane
        guard rules.valid,(1...2_000_000).contains(goal),(1...730).contains(days),
              town.day+days<=1_000_000,Territory().allows(center),
              rules.hazard != .wildfire || (land.h(center)>0 && land.depth(center)<0.21) else{throw Violation("scenarioInvalid")}
        decor.challenge=ScenarioProgress(rules:rules,start:town.hour,initial:town.population,center:center)
        decor.goal=goal;decor.deadline=town.day+days;decor.outcome=0
    }
    mutating func scriptHazard()->Bool {
        guard decor.outcome==0,let timeline=decor.challenge,let event=timeline.rules.hazard,
              !timeline.dispatched,town.hour>=timeline.start+timeline.rules.delay,
              town.market.alert==nil else{return false}
        triggerHazard(event,at:timeline.center,radius:timeline.rules.radius)
        decor.challenge?.dispatched=true
        return true
    }
}
struct ScenarioEditor:View {
    @ObservedObject var s:Studio
    @State private var draft=ScenarioRules()
    private var h:HUD{HUD(s:s)}
    var body:some View {
        let town=s.city.town,active=s.city.decor
        VStack(alignment:.leading,spacing:10){
            h.intSlider("target",$s.goal,1000...2_000_000,1000,"")
            h.intSlider("deadline",$s.deadline,5...730,5," "+s.text("days"))
            h.intSlider("scenarioQuality",$draft.happiness,0...100,1)
            h.intSlider("scenarioCoverage",$draft.coverage,0...100,1)
            h.intSlider("scenarioStreak",$draft.consecutive,1...168,1," h")
            h.feature("scenarioSurplus",$draft.surplus)
            h.feature("scenarioSolvent",$draft.solvent)
            h.intSlider("scenarioRetention",$draft.retention,0...100,5)
            Picker(s.text("scenarioCrisis"),selection:$draft.hazard){
                Text(s.text("scenarioPeace")).tag(Hazard?.none)
                ForEach(Hazard.allCases.filter{$0 != .structureBlaze},id:\.self){k in Text(s.text(k.rawValue)).tag(Optional(k))}
            }
            if draft.hazard != nil {
                h.intSlider("scenarioDelay",$draft.delay,1...72,1," h")
                h.slider("radius",$draft.radius,10...160,5)
                Text(s.text("scenarioLocation")).font(.caption).foregroundStyle(dim)
            }
            h.chip("beginScenario",true){
                do {try s.city.beginChallenge(draft,goal:s.goal,days:s.deadline);s.dirty=true;s.version+=1}
                catch{s.toast("scenarioInvalid")}
            }
            if active.goal>0 {
                Divider()
                h.row("target","\(town.population) / \(active.goal)")
                h.row("deadline",String(max(0,active.deadline-town.day)))
                if let c=active.challenge {
                    h.row("scenarioStreak","\(c.elapsed) / \(c.rules.consecutive) h")
                    h.row("scenarioQuality","\(Int(town.happiness*100)) / \(c.rules.happiness)%")
                    h.row("scenarioCoverage","\(ScenarioProgress.reliability(town)) / \(c.rules.coverage)%")
                    if let alert=c.rules.hazard {
                        h.chip(alert.rawValue,c.dispatched){s.jumpTo(c.center,range:c.rules.radius*4)}
                    }
                    if let issue=c.failedTarget {h.caption(issue)}
                }
                if active.outcome != 0 {h.caption(active.outcome==1 ? "succeeded":"lost")}
                h.chip("save",false){s.savePanel()}
            }
        }.onAppear {
            if let c=s.city.decor.challenge{
                draft=c.rules;s.goal=active.goal
                s.deadline=clamp(active.deadline-c.start/24,5,730)
            }
        }
    }
}
