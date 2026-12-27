import Foundation
import simd

extension SignalProgram {
    /// Start of the through green for the chosen *direction*. If a through
    /// movement is not served, a corridor must not silently enable it.
    func opens(_ source:ArmID)->Int? {
        var at=0
        for p in phases {
            if p.heads.contains(where:{$0.arm==source && $0.green.permits(.through)}) {return at}
            at+=p.total
        }
        return nil
    }
    /// Fit a common cycle to the local splits. Retain the number and order
    /// of protected turns, walk calls, amber time and all-red intervals.
    func fitCycle(_ seconds:Int)->SignalProgram? {
        guard valid,enabled,heldPhase==nil,actuation==nil else{return nil}
        if cycle==seconds{return self}
        let available=seconds-phases.reduce(0){$0+$1.amber+$1.clearance}
        guard (phases.count*3...phases.count*300).contains(available) else{return nil}
        var next=self
        let weight=phases.map{Float($0.duration)}
        let total=weight.reduce(0,+)
        let targets=weight.map{Float(available)*$0/total}
        for k in phases.indices {next.phases[k].duration=clamp(Int(targets[k]),3,300)}
        var difference=seconds-next.cycle
        while difference != 0 {
            let up=difference>0
            var largest:Float = -.infinity,winner:Int?
            for k in phases.indices {
                let current=next.phases[k].duration
                if up ? current>=300:current<=3 {continue}
                let delta=(targets[k]-Float(current))*(up ? 1:-1)
                if delta>largest {winner=k;largest=delta}
            }
            guard let winner else{return nil}
            next.phases[winner].duration+=up ? 1:-1
            difference+=up ? -1:1
        }
        return next
    }
}

struct GreenWave:Sendable {
    struct Stop:Sendable,Identifiable {
        let id:Int
        let metres:Float
        let seconds:Float
        let schedule:SignalProgram
    }
    var stops=[Stop]()
    var excluded=0
    init(_ graph:LaneTopology,from start:Int,source:LaneEnd,control:[Int:Control]) {
        guard graph.junctions.indices.contains(start),
              let group=graph.junctions[start].node.active?.signal,group.enabled,group.group>0,
              let begin=group.opens(source.arm),let range=graph.byRoad[source.road] else{return}
        let direction = -source.along
        let roadRule=control[source.road]
        let template=graph.trafficSettings[source.road]
        guard let template,(0..<template.count).contains(source.lane) else{return}
        let selected=template.role(source.lane)
        let actor:RoadUser=selected == .bus ? .publicBus:selected == .railTrack ? .train:selected == .brtLane ? .brtBus:selected.cycleFacility ? .cyclist:.privateCar
        let profile=TravelProfile(user:actor)
        func time(_ segment:Corridor)->Float?{
            var winner:Int?,delta=Int.max
            for k in segment.lanes {
                let lane=graph.lanes[k]
                guard lane.sign==direction,graph.hasPassage(k,profile,control,[]) else{continue}
                let d=abs(lane.number-source.lane)
                if d<delta {winner=k;delta=d}
            }
            guard let winner else{return nil}
            let velocity=graph.speed(graph.lanes[winner],control:roadRule)
            let pace=velocity==Float(PostedLimit.unlimited)/3.6 ? profile.speed:velocity
            return pace>0 ? (segment.end-segment.start)/pace:nil
        }
        // Follow stations along the actual 3D curve. A downstream signal
        // opens later, an upstream one earlier. Time is rounded once, after
        // integrating all intervening section limits.
        var seen:Set<Int>=[start]
        for sense in [direction,-direction] {
            var index=start,delay:Float=0,metres:Float=0
            let sign:Float=sense==direction ? 1:-1
            guard let first=range.first(where:{k in
                sense>0 ? graph.runs[k].from==start:graph.runs[k].to==start
            }) else{continue}
            var k=first
            for _ in 0..<range.count {
                let run=graph.runs[k]
                guard (sense>0 ? run.from:run.to)==index,let cost=time(run) else{break}
                index=sense>0 ? run.to:run.from
                guard graph.junctions.indices.contains(index),seen.insert(index).inserted else{break}
                metres+=sign*(run.end-run.start)
                delay+=sign*cost
                let node=graph.junctions[index].node
                let signal=node.active?.signal ?? node.program(control) ?? SignalProgram.automatic(node.arms)
                if node.paved,!node.ramp,!node.isCircle,(signal.group==0 || signal.group==group.group),
                   var fitted=signal.fitCycle(group.cycle),let green=fitted.opens(source.arm) {
                    fitted.group=group.group
                    let shift=group.offset-begin+green-Int(delay.rounded())
                    let cycle=group.cycle
                    let offset=(shift%cycle+cycle)%cycle
                    fitted.offset=offset>cycle/2 ? offset-cycle:offset
                    stops.append(Stop(id:index,metres:metres,seconds:delay,schedule:fitted))
                }else{excluded+=1}
                k+=sense
                if !range.contains(k) {
                    guard graph.ring.contains(source.road) else{break}
                    k=sense>0 ? range.lowerBound:range.upperBound-1
                }
            }
        }
        stops.sort{$0.metres<$1.metres}
    }
}
extension Studio {
    var progression:GreenWave?{
        guard let start=signalIndex,let source=director.source,
              (signalNode?.active?.signal?.group ?? 0)>0 else{return nil}
        return GreenWave(built.streets.lanes,from:start,source:source,control:city.town.rules)
    }
}
