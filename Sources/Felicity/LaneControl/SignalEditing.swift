import SwiftUI
import simd

/// Map by compass order and by the position of each lane from the median.
/// Neither the source road IDs nor the original lane indices are portable.
struct SignalCopy {
    struct Side {
        let id:ArmID
        let lanes:[Int]
        let roles:[StripKind]
        init(_ arm:Arm) {
            id=arm.id
            lanes=JunctionBuilder.lanes(arm,incoming:true)
            roles=lanes.map(arm.style.role)
        }
    }
    let sides:[Side]
    let program:SignalProgram
    static func ordered(_ node:Junction)->[Side] {
        func bearing(_ arm:Arm)->Float {
            let v=atan2(arm.outward.x,-arm.outward.y)
            return v<0 ? v+2*Float.pi:v
        }
        return node.arms.sorted{bearing($0)<bearing($1)}.map(Side.init)
    }
    init(_ node:Junction,_ program:SignalProgram) {
        self.program=program;sides=Self.ordered(node)
    }
    func mapped(to node:Junction,rotate:Int=0)->SignalProgram? {
        let into=Self.ordered(node)
        guard sides.count==into.count,!sides.isEmpty else{return nil}
        var destinations=[ArmID:Side]()
        for (i,side) in sides.enumerated() {
            let index=(i+rotate%sides.count+sides.count)%sides.count
            destinations[side.id]=into[index]
        }
        var next=program
        next.timedRightArms=program.rightTimings.compactMap{destinations[$0]?.id}.sorted()
        for p in program.phases.indices {
            var mapped=[SignalHead]()
            for var h in program.phases[p].heads {
                guard let target=destinations[h.arm],let from=sides.first(where:{$0.id==h.arm}) else{return nil}
                if let lanes=h.laneGreens {
                    var table=[Int:ArrowSet]()
                    for (lane,mask) in lanes {
                        guard let rank=from.lanes.firstIndex(of:lane),target.lanes.indices.contains(rank),
                              target.roles[rank]==from.roles[rank] else{return nil}
                        table[target.lanes[rank]]=mask
                    }
                    h.laneGreens=table
                }
                h.arm=target.id;mapped.append(h)
            }
            next.phases[p].heads=mapped
        }
        return next.valid ? next:nil
    }
}

extension Studio {
    func holdSignal(_ phase:Int?) {
        signalEdit{$0.heldPhase=phase}
        if let phase {director.phase=phase;director.editingTiming=true}
    }
    func useSignal(_ copy:SignalCopy,rotate:Int=0) {
        guard let node=signalNode,let next=copy.mapped(to:node,rotate:rotate) else{toast("signalMismatch");return}
        signalEdit{$0=next}
        director.phase=next.heldPhase ?? min(director.phase,next.phases.count-1)
    }
    /// Apply a common cycle in one undoable edit. The other junctions keep
    /// their own movements and crossings, including rail and pedestrian heads.
    func linkSignals() {
        guard let node=signalNode,let main=node.program(city.town.rules),main.heldPhase==nil,main.actuation==nil else{return}
        var plan=city.plan,roads=Set<Int>()
        let keys=director.signalGroup.union([node.detectorKey])
        let group=main.group==0 ? (1...128).first{n in
            !(plan.junctionSettings ?? []).contains{$0.signal?.group==n}
        }:main.group
        guard let group else{toast("signalMismatch");return}
        for junction in built.net.junctions where keys.contains(junction.detectorKey) {
            guard let current=junction.program(city.town.rules),var fitted=current.fitCycle(main.cycle) else{
                toast("signalMismatch");return
            }
            fitted.group=group;fitted.offset=main.offset
            var settings=junction.settings;settings.signal=fitted
            plan.set(settings,at:junction);roads.formUnion(settings.roads)
        }
        guard !busy else{return}
        commitTraffic(plan,roads:roads,rebuild:false)
        director.signalGroup=[]
    }
    func editHead(_ id:ArmID,phase:Int,_ edit:(inout SignalHead)->Void) {
        signalEdit{plan in
            guard plan.phases.indices.contains(phase) else{return}
            var head=plan.phases[phase].heads.first{$0.arm==id} ?? SignalHead(arm:id,green:[])
            edit(&head)
            plan.phases[phase].heads.removeAll{$0.arm==id}
            plan.phases[phase].heads.append(head)
        }
    }
}
extension HUD {
    @ViewBuilder func signalTools(_ node:Junction,_ program:SignalProgram,_ clock:ProgramPosition)->some View {
        HStack(spacing:4){
            chip("manualSignal",program.heldPhase != nil){
                s.holdSignal(program.heldPhase==nil ? clock.phase:nil)
            }
            if let held=program.heldPhase {
                Text("\(held+1) / \(program.phases.count)").instrument(12).monospacedDigit()
                chip("advanceSignal",false){s.holdSignal((held+1)%program.phases.count)}
            }else{
                let selected=s.director.signalGroup.contains(node.detectorKey)
                chip(selected ? "unlinkSelection":"linkSelection",selected){
                    if selected {s.director.signalGroup.remove(node.detectorKey)}
                    else{s.director.signalGroup.insert(node.detectorKey)}
                }.disabled(program.actuation != nil)
            }
        }
        if program.heldPhase != nil {
            Text(t("heldSignalHelp")).font(.caption).foregroundStyle(StudioPalette.amber).fixedSize(horizontal:false,vertical:true)
        }
        if !s.director.signalGroup.isEmpty {
            HStack {
                Text(String(s.director.signalGroup.union([node.detectorKey]).count)).monospacedDigit()
                chip("alignSelection",false){s.linkSignals()}.disabled(program.actuation != nil || program.heldPhase != nil)
                chip("clearLightSelection",false){s.director.signalGroup=[]}
            }
        }
        HStack(spacing:4){
            chip("copyTiming",false){s.director.signalCopy=SignalCopy(node,program)}
            chip("pasteTiming",false){if let copy=s.director.signalCopy {s.useSignal(copy)}}.disabled(s.director.signalCopy==nil)
            icon("rotateTimingLeft","rotate.left"){s.useSignal(SignalCopy(node,program),rotate:-1)}
            icon("rotateTimingRight","rotate.right"){s.useSignal(SignalCopy(node,program),rotate:1)}
        }
    }
    @ViewBuilder func laneHeads(_ node:Junction,_ source:LaneEnd,_ phase:SignalPhase,_ index:Int,_ program:SignalProgram)->some View {
        if let arm=node.arms.first(where:{$0.id==source.arm}) {
            let lanes=JunctionBuilder.lanes(arm,incoming:true)
            let head=phase.heads.first{$0.arm==arm.id}
            let chosen=lanes.contains(source.lane) ? source.lane:lanes.first ?? 0
            let allowed=arm.style.rights(chosen,direction:-arm.along,orders:arm.mouthOrders ?? []).allowed
            let separated=head?.laneGreens?[chosen] != nil
            VStack(alignment:.leading,spacing:7) {
                LaneRibbon(s,arm.style,chosen,rule:town.rules[arm.road],inbound:arm,node:node){s.portClick(arm.id.end($0))}
                HStack(spacing:5) {
                    ForEach(RoadUser.passageOrder.filter{allowed.allows($0)},id:\.self){user in
                        Image(systemName:user.permissionIcon).font(.system(size:11)).help(t(user.rawValue))
                    }
                }.foregroundStyle(StudioPalette.aqua)
                check("laneLamp",separated){on in
                    s.editHead(arm.id,phase:index){item in
                        var lights=item.laneGreens ?? [:]
                        lights[chosen]=on ? item.green:nil
                        item.laneGreens=lights.isEmpty ? nil:lights
                    }
                }
                if separated,let head {
                    var mask:ArrowSet {
                        var value=head.arrows(chosen)
                        if program.freeRight(source.arm){value.permit(.rightTurn,true)}
                        return value
                    }
                    arrows(mask){turn in
                        s.signalEdit{p in
                            guard let j=p.phases[index].heads.firstIndex(where:{$0.arm==arm.id}) else{return}
                            if turn == .rightTurn {p.timeRight(arm.id,true)}
                            var updated=head.arrows(chosen)
                            updated.permit(turn,!mask.permits(turn))
                            p.phases[index].heads[j].laneGreens?[chosen]=updated
                        }
                    }
                }
            }.padding(8).recess(10)
        }
    }
    @ViewBuilder func phaseConditions(_ phase:SignalPhase,_ index:Int)->some View {
        check("phaseDemand",phase.demand != nil){on in
            s.signalEdit{$0.phases[index].demand=on ? PhaseDemand(minimum:min(5,phase.duration),maximum:phase.duration):nil}
        }
        if let demand=phase.demand {
            numeric("phaseMinimum",demand.minimum,3...demand.maximum,unit:" s"){value in
                s.signalEdit{$0.phases[index].demand?.minimum=value}
            }
            numeric("phaseMaximum",demand.maximum,demand.minimum...300,unit:" s"){value in
                s.signalEdit{$0.phases[index].demand?.maximum=value}
            }
            Picker(t("releaseWhen"),selection:Binding(get:{demand.test},set:{value in
                s.signalEdit{$0.phases[index].demand?.test=value}
            })){
                ForEach(PhaseTest.allCases,id:\.self){item in Text(t(item.rawValue)).tag(item)}
            }
            numeric("phaseSensitivity",demand.sensitivity,1...10){value in
                s.signalEdit{$0.phases[index].demand?.sensitivity=value}
            }
        }
    }
}
