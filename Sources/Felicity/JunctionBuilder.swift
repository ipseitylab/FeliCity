import simd
import Foundation

/// A single topology compiler feeds the turn markings, routing graph and path overlay.
/// The ordering is from the median toward the passenger side, regardless of storage direction.
struct JunctionBuilder {
    let node:Junction
    static func compatible(_ a:StripKind,_ b:StripKind)->Bool {
        a == b || (a.busway && b.busway) || (a == .drive && b.busway) || (a.busway && b == .drive)
            || (a.cycleFacility && b.cycleFacility)
            || (a == .drive && b == .nonMotor) || (a == .nonMotor && b == .drive)
    }
    static func lanes(_ arm:Arm,incoming:Bool)->[Int] {
        let sign=arm.along*(incoming ? -1:1)
        let ids=(0..<arm.style.count).filter{(arm.displayed?[$0] ?? arm.style.sign($0))==sign}
        return sign==1 ? ids:Array(ids.reversed())
    }
    func links()->[Connector] {
        let schedules=node.arms.flatMap{$0.style.laneControl?.values.compactMap(\.tidal) ?? []}
        if schedules.isEmpty {return build(hour:nil)}
        // Union of the actual legal turn sets, including the all-red
        // clearance. Off-direction lanes are filtered in both routers.
        var seen=[LaneEnd:Set<LaneEnd>](),merged=[Connector]()
        var states=Set<[Bool]>()
        for hour in [-1]+Array(0..<(schedules.contains(where:{$0.weekdays}) ? 168:24)) {
            let key=schedules.map{$0.active(hour:max(0,hour))}+[hour<0]
            if !states.insert(key).inserted {continue}
            for link in build(hour:hour) {
                if seen[link.from,default:[]].insert(link.to).inserted {merged.append(link)}
            }
        }
        return merged
    }
    private func build(hour:Int?)->[Connector] {
        func candidates(_ arm:Arm,_ input:Bool)->[Int] {
            guard let hour else{return Self.lanes(arm,incoming:input)}
            let sign=input ? -arm.along:arm.along
            let ids=(0..<arm.style.count).filter{arm.style.direction($0,at:hour)==sign}
            return sign==1 ? ids:Array(ids.reversed())
        }
        var result=[Connector]()
        for source in node.arms {
            let approach=node.entry(source.id)
            let input=candidates(source,true)
            let reserved=node.rightLaneIndex(source)
            for dst in node.arms {
                let turn=Maneuver(source:source,destination:dst)
                if turn == .turnAround && !approach.uTurns {continue}
                if source.style.kind == .rail && dst.style.kind != .rail && !dst.style.traveling.contains(where:{$0.strip.kind == .railTrack}) {continue}
                let exit=candidates(dst,false)
                if exit.isEmpty {continue}
                let through=turn == .through && source.style.kind != .slip && dst.style.kind != .slip
                let outer=turn == .rightTurn || (turn != .turnAround && !through && cross2(-source.outward,dst.outward)>0)
                for index in input {
                    let origin=source.id.end(index)
                    let rule=node.active?.movement(origin)
                    let fallback=source.style.laneControl?[index]
                    if let arrows=rule?.arrows,!arrows.permits(turn) {continue}
                    let isFixed=rule?.explicit != nil
                    let forceRoad=fallback?.destination.flatMap{road in node.arms.contains{$0.road==road} ? road:nil}
                    if !isFixed,rule?.arrows==nil,let id=forceRoad,id != dst.road {continue}
                    let kind=source.style.role(index)
                    if index==reserved && turn != .rightTurn {continue}
                    let same=input.filter{source.style.role($0)==kind && (!through || $0 != reserved)}
                    var outlets=exit.filter{Self.compatible(kind,dst.style.role($0))}
                    if !isFixed && forceRoad==nil {
                        // Preserve lane roles through asymmetric sections. A bus may merge
                        // into ordinary traffic only where the dedicated facility ends.
                        let keepsRole=outlets.contains{dst.style.role($0)==kind}
                        // An opposing bus lane does not authorize an automatic mixed turn.
                        // Keep it available to explicit, compatible lane links only.
                        let joinsMixed=kind.busway && !keepsRole &&
                            !(0..<dst.style.count).contains{dst.style.role($0)==kind}
                        let entersTransit=kind == .drive && !keepsRole && outlets.contains{dst.style.role($0).busway}
                        if kind.cycleFacility {
                            if outlets.contains(where:{dst.style.role($0)==kind}) {outlets.removeAll{dst.style.role($0) != kind}}
                            else if kind == .nonMotor {
                                // A one-way protected lane in the other direction
                                // is not a licence to cross into opposing traffic.
                                if (0..<dst.style.count).contains(where:{dst.style.role($0) == .nonMotor}) {continue}
                                let edge=outlets.last(where:{dst.style.role($0) == .drive})
                                outlets.removeAll{dst.style.role($0) == .drive && $0 != edge}
                            }
                        }else{
                            if entersTransit || (joinsMixed && outlets.contains(where:{dst.style.role($0).busway})) {
                                outlets.removeAll{!dst.style.role($0).busway}
                            }else{
                                outlets.removeAll{dst.style.role($0) != kind && !joinsMixed && !entersTransit}
                            }
                        }
                    }
                    // At the beginning of a protected track, one extra
                    // connector carries the electric cycle from the kerbside
                    // motor lane. Permission masks keep cars off that link.
                    if kind == .drive && !isFixed && forceRoad==nil && index==same.last &&
                       !(0..<source.style.count).contains(where:{source.style.role($0) == .nonMotor}),
                       let cycle=exit.last(where:{dst.style.role($0) == .nonMotor}) {
                        let p=Self.path(node,source,index,dst,cycle,turn)
                        if p.count>1 {result.append(Connector(from:origin,to:dst.id.end(cycle),points:p))}
                    }
                    if outlets.isEmpty {continue}
                    let inputs=same.count,outputs=outlets.count
                    let automatic=rule?.arrows==nil && forceRoad==nil && !isFixed
                    let turnLane=outer && kind == .drive && turn == .rightTurn ? reserved ?? same.last:(outer ? same.last:same.first)
                    if !through && automatic && index != turnLane {continue}
                    let rank=same.firstIndex(of:index) ?? 0
                    for (j,other) in outlets.enumerated() {
                        let target=dst.id.end(other)
                        if let list=rule?.explicit {
                            if !list.contains(target) {continue}
                        } else if forceRoad != nil,rule?.arrows==nil,let lane=fallback?.lane {
                            if lane != other {continue}
                        } else if through {
                            if !approach.changeInside {
                                if inputs>=outputs {
                                    if j != rank*outputs/inputs {continue}
                                } else if rank != j*inputs/outputs {continue}
                            }
                        } else if j != (outer ? outputs-1:0) {continue}
                        let p=Self.path(node,source,index,dst,other,turn)
                        if p.count>1 {result.append(Connector(from:origin,to:target,points:p))}
                    }
                }
            }
        }
        return result
    }

    static func path(_ n:Junction,_ src:Arm,_ li:Int,_ dst:Arm,_ lo:Int,_ turn:Maneuver)->[V3] {
        let reach=n.span*(turn == .through ? 2.40:1.65)
        let u=src.mouth?.tangent ?? src.outward
        let v=dst.mouth?.tangent ?? dst.outward
        let a=(src.mouth?.stop ?? (n.center.plane+src.outward*reach))+perp(u)*Float(src.along)*src.style.offset(li)
        let b=(dst.mouth?.stop ?? (n.center.plane+dst.outward*reach))+perp(v)*Float(dst.along)*dst.style.offset(lo)
        var len=min(reach*1.32,max(0.55,distance(a,b)*(turn == .turnAround ? 0.70:0.422)))
        if n.paved,turn == .through {
            let origin=src.mouth!.stop,destination=dst.mouth!.stop
            len=distance(origin,destination)*n.handleFraction(src,dst)
            if src.road==dst.road && src.style.kind == .rail {len=distance(origin,destination)*0.40}
        }
        let bend:Float=n.active?.shape?.skew ?? 0
        let tilt=clamp(bend/60,-0.45,0.45)
        return (0...32).map { step in
            let t=Float(step)*(1.0/32)
            let p=Alignment.cubic(a,a-u*len*(1+tilt),b-v*len*(1-tilt),b,t)
            return xyz(p,n.center.y)
        }
    }
}
extension Junction {
    /// A wide skewed fork narrows toward the common arm. Shorter tangent
    /// handles keep the diverging bundle inside the kerb and make space for
    /// a physical separator. The editor displays these same trajectories.
    func handleFraction(_ a:Arm,_ b:Arm)->Float {
        if arms.count==3 && a.road != b.road && !isCircle &&
            arms.contains(where:{$0.id != a.id && $0.id != b.id && max(dot($0.outward,a.outward),dot($0.outward,b.outward))>0.46}) {
            return 0.135
        }
        return 0.36
    }
}
