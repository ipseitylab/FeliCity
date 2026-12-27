import SwiftUI
import simd

enum PriorityPreset:String,CaseIterable {
    case priorityYield,priorityStop,priorityRight,priorityRoundabout,priorityReset
}

extension JunctionSettings {
    /// Leave staging, vehicle exclusions, the stop bar and the signal plan intact.
    mutating func clearLinks(on arm:ArmID?=nil,lane:LaneEnd?=nil) {
        movements=movements.compactMap{original in
            if let arm,original.source.arm != arm {return original}
            if let lane,original.source != lane {return original}
            var item=original
            item.arrows=nil;item.explicit=nil
            return item==MovementRule(source:item.source) ? nil:item
        }
    }
    mutating func straight(_ node:Junction,only:ArmID?=nil) {
        for arm in node.arms where only==nil || only==arm.id {
            guard node.arms.contains(where:{Maneuver(source:arm,destination:$0) == .through}) else{continue}
            for i in JunctionBuilder.lanes(arm,incoming:true) {
                let end=arm.id.end(i)
                guard node.choices(end).contains(where:{target in
                    node.arms.contains{$0.id==target.arm && Maneuver(source:arm,destination:$0) == .through}
                }) else{continue}
                modify(end){$0.arrows=ArrowSet(rawValue:Maneuver.through.bit);$0.explicit=nil}
            }
            var entry=node.entry(arm.id)
            entry.changeInside=false
            modify(arm.id){$0=entry}
        }
    }
    mutating func dedicate(_ node:Junction,only:ArmID?=nil) {
        for arm in node.arms where only==nil || only==arm.id {
            let lanes=arm.passengerLanes(incoming:true).filter{arm.available($0,true)}
            guard lanes.count>=2 else{continue}
            let exits=node.arms.filter{!$0.passengerLanes(incoming:false).isEmpty}
            let turns=Set(exits.map{Maneuver(source:arm,destination:$0)})
            let left=turns.contains(.leftTurn),right=turns.contains(.rightTurn)
            guard left || right else{continue}
            for lane in lanes {
                var arrows=ArrowSet()
                if lane==lanes.first {
                    arrows.permit(.leftTurn,left)
                    arrows.permit(.turnAround,node.entry(arm.id).uTurns)
                }
                if lane==lanes.last {arrows.permit(.rightTurn,right)}
                if turns.contains(.through) {
                    if arrows.isEmpty || (lanes.count==2 && left && right && lane==lanes.last) {arrows.permit(.through,true)}
                }else if arrows.isEmpty {arrows.permit(left ? .leftTurn:.rightTurn,true)}
                modify(arm.id.end(lane)){$0.arrows=arrows;$0.explicit=nil}
            }
        }
    }
    mutating func prioritize(_ node:Junction,road:Int,preset:PriorityPreset,combined:Bool=false) {
        let reset=preset == .priorityReset
        for arm in node.arms {
            let main=arm.road==road
            var rule=node.entry(arm.id)
            rule.priority=reset ? .regular:main ? .priority:preset == .priorityStop ? .fullStop:.giveWay
            if combined || preset == .priorityRoundabout {
                rule.enterBlocked=false;rule.uTurns=false;rule.changeInside=false
                if main && preset == .priorityRoundabout {rule.crosswalk=false}
            }
            modify(arm.id){$0=rule}
            if !main,preset == .priorityRight,node.rightOutlet(arm) {
                for i in arm.passengerLanes(incoming:true) {
                    modify(arm.id.end(i)){$0.arrows=ArrowSet(rawValue:Maneuver.rightTurn.bit);$0.explicit=nil}
                }
            }
        }
        if combined {dedicate(node)}
        // A priority junction must actually yield. Preserve the timed plan so
        // enabling the lights later recovers the player's timings.
        if !reset,let prior=signal ?? node.streetProgram {
            var dark=prior;dark.enabled=false;signal=dark
        }
    }
}

extension Studio {
    func clearConnections(_ arm:ArmID?=nil) {
        changeIntersection{$0.clearLinks(on:arm)}
        director.straightPreset=nil
    }
    func straightConnections() {
        guard !busy,let node=signalNode,let selection=director.source else{return}
        let current=node.settings
        // Pressing the shortcut a second time should restore the previous
        // connections on every other arm, including hand-drawn links.
        if let prior=director.straightPreset,prior.after==current {
            var one=prior.before
            one.straight(node,only:selection.arm)
            changeIntersection{$0=one}
            director.straightPreset=nil
        }else{
            var both=current
            both.straight(node)
            changeIntersection{$0=both}
            director.straightPreset=(current,both)
        }
    }
    func dedicatedConnections(_ arm:ArmID?=nil) {
        guard let node=signalNode else{return}
        changeIntersection{$0.dedicate(node,only:arm)}
    }
    func quickPriority(_ preset:PriorityPreset,whole:Bool=false,combined:Bool=false,principal:Bool=false) {
        guard let node=signalNode,let src=director.source else{return}
        let road:Int
        if preset == .priorityRoundabout || node.isCircle {
            road=node.arms.first(where:{$0.mouth?.ring==true})?.road ?? src.road
        }else if principal {
            road=node.arms.max{a,b in
                let first=node.arms.filter{$0.road==a.road}.count
                let second=node.arms.filter{$0.road==b.road}.count
                return first==second ? a.style.half<b.style.half:first<second
            }?.road ?? src.road
        }else{road=src.road}
        let indices=whole || preset == .priorityRoundabout ? built.net.byRoad[road] ?? []:signalIndex.map{[$0]} ?? []
        applyPriority(preset,targets:indices.map{($0,road)},combined:combined)
    }
    // A click in the middle of a road edits its two bordering junctions.
    // Use the actual road ID at each end, including across reversed seams.
    func sectionPriorityTargets(_ part:AccessSection)->[(junction:Int,road:Int)] {
        let net=built.net
        var result=[(Int,Int)](),seen=Set<Int>()
        for (range,_) in net.controlReach(part,plan:city.plan) {
            guard let road=city.plan.roads.first(where:{$0.id==range.road}) else{continue}
            let axis=road.id==part.road.id ? part.axis:Chainage(net.design.alignment(road))
            for i in net.byRoad[road.id] ?? [] {
                let node=net.junctions[i]
                guard !node.continuous,!node.ramp,node.returnPoint==nil,
                      let arm=node.arms.first(where:{$0.road==road.id}) else{continue}
                let j=clamp(Int(arm.pos),0,axis.path.count-2)
                let station=axis.station(j,clamp(arm.pos-Float(j),0,1))
                guard station>=range.from-0.05,station<=range.to+0.05,seen.insert(i).inserted else{continue}
                result.append((i,road.id))
            }
        }
        return result
    }
    func applyPriority(_ preset:PriorityPreset,targets:[(junction:Int,road:Int)],combined:Bool=false) {
        guard !busy else{return}
        var plan=city.plan,affected=Set<Int>()
        for (i,road) in targets where built.net.junctions.indices.contains(i) {
            let junction=built.net.junctions[i]
            guard !junction.ramp,!junction.continuous,junction.returnPoint==nil else{continue}
            var settings=junction.settings
            settings.prioritize(junction,road:road,preset:preset,combined:combined)
            plan.set(settings,at:junction);affected.formUnion(settings.roads)
        }
        commitTraffic(plan,roads:affected)
    }
    func resetJunctionAccess() {
        guard let node=signalNode else{return}
        changeIntersection{settings in
            for arm in node.arms {
                var entry=node.entry(arm.id)
                entry.uTurns=false;entry.crosswalk=arm.style.crosswalk != false
                entry.crosswalkStyle=nil;entry.enterBlocked=false;entry.changeInside=false
                settings.modify(arm.id){$0=entry}
            }
            settings.signal?.timedRightArms=[]
        }
    }
    func trafficKey(_ event:NSEvent)->Bool {
        guard tool == .traffic,panel,fleetPage == .controlRoom,optionBook==nil,signalNode != nil else{return false}
        let flags=event.modifierFlags.intersection([.control,.option,.shift,.command])
        if director.page == .turns,event.keyCode==1,flags == .control {
            if !event.isARepeat {straightConnections()}
            return true
        }
        guard flags.isEmpty,event.keyCode==51 || event.keyCode==117 else{return false}
        if director.page == .turns {
            if !event.isARepeat {clearConnections()}
            return true
        }
        if director.page == .prioritySigns {
            if !event.isARepeat {resetJunctionAccess()}
            return true
        }
        return false
    }
    func trafficShortcut(_ point:V2,flags:NSEvent.ModifierFlags)->Bool {
        guard tool == .traffic,fleetPage == .controlRoom,panel,!busy,
              director.page == .phasing || director.page == .turns || director.page == .prioritySigns else{return false}
        let ctrl=flags.contains(.control),shift=flags.contains(.shift),alt=flags.contains(.option)
        guard ctrl || (director.page == .turns && alt) || (director.page == .prioritySigns && shift) else{return false}
        let nodes=built.net.junctions
        let hit=built.net.nearest(point,limit:34)
        let alongRoad=shift && director.page == .prioritySigns || alt && director.page == .turns
        let choices=alongRoad ? hit.flatMap{built.net.byRoad[$0.road]} ?? []:Array(nodes.indices)
        guard let i=choices.min(by:{distance_squared(nodes[$0].center.plane,point)<distance_squared(nodes[$1].center.plane,point)}),
              alongRoad || distance(nodes[i].center.plane,point)<max(45,nodes[i].span*2.6) else{return false}
        selectJunction(i,point:point)
        if alongRoad,let hit,let port=nodes[i].inputs.filter({$0.road==hit.road}).min(by:{
            distance_squared(nodes[i].port($0).plane,point)<distance_squared(nodes[i].port($1).plane,point)
        }) {portClick(port)}
        switch director.page {
        case .phasing:
            if nodes[i].streetProgram != nil {splitProgram(alt ? .leftTurn:.through)}
        case .turns:dedicatedConnections(alt ? director.source?.arm:nil)
        case .prioritySigns:quickPriority(nodes[i].isCircle ? .priorityRoundabout:.priorityYield,
                                          whole:shift,combined:ctrl && shift,principal:ctrl && !shift)
        default:break
        }
        return true
    }
}
extension HUD {
    @ViewBuilder func quickConnections(_ source:LaneEnd)->some View {
        HStack{
            chip("straightLinks",false){s.straightConnections()}.help(t("straightLinksHint"))
            chip("resetLinks",false){s.clearConnections()}
        }
        HStack{
            chip("dedicateArm",false){s.dedicatedConnections(source.arm)}
            chip("dedicateAll",false){s.dedicatedConnections()}
        }
    }
    @ViewBuilder func priorityPresets(_ ring:Bool,apply:@escaping (PriorityPreset)->Void)->some View {
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4){
            ForEach(PriorityPreset.allCases,id:\.self){preset in
                if preset != .priorityRoundabout || ring {chip(preset.rawValue,false){apply(preset)}}
            }
        }
    }
    @ViewBuilder func sectionPriorities(_ part:AccessSection)->some View {
        SectionHeading(s:s,part:part)
        caption("priorityEnds")
        priorityPresets(part.road.ring){preset in
            let targets=s.sectionPriorityTargets(part)
            if targets.isEmpty {s.toast("pickNode")}
            else{s.applyPriority(preset,targets:targets)}
        }
        Text(t("priorityHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder func priorityTools(_ node:Junction,_ src:LaneEnd)->some View {
        let entry=node.entry(src.arm)
        let preference=approachBinding(src.arm,\.priority,entry.priority)
        caption("primaryStop")
        HStack(spacing:3){
            ForEach(RightOfWay.allCases,id:\.self){rule in
                chip(rule.rawValue,preference.wrappedValue==rule){preference.wrappedValue=rule}
            }
        }
        if node.program(town.rules) != nil {
            Text(t("prioritySignalHint")).font(.caption).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
            chip("disableLights",false){s.signalEdit{$0.enabled=false}}
        }
        caption("mainPriority")
        priorityPresets(node.isCircle){s.quickPriority($0)}
        HStack{
            chip("priorityWhole",false){s.quickPriority(.priorityYield,whole:true)}
            chip("priorityLinked",false){s.quickPriority(.priorityYield,whole:true,combined:true)}
        }
        Text(t("priorityHelp")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        Divider()
        title("junctionPassage","arrow.triangle.branch")
        feature("permitTurnback",approachBinding(src.arm,\.uTurns,entry.uTurns))
        feature("crosswalk",approachBinding(src.arm,\.crosswalk,entry.crosswalk))
        feature("blockEntry",approachBinding(src.arm,\.enterBlocked,entry.enterBlocked))
        feature("changeBox",approachBinding(src.arm,\.changeInside,entry.changeInside))
        if let program=node.program(town.rules) {
            check("turnOnRed",program.freeRight(src.arm)){v in s.signalEdit{$0.timeRight(src.arm,!v)}}
        }
        chip("resetJunctionAccess",false){s.resetJunctionAccess()}
    }
}
