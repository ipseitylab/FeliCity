import Foundation
import simd

/// A lane assignment sign shares its support with the other movements on
/// the same approach. Its data is recomputed only when a lane actually
/// changes direction or a temporary closure is in force.
struct AdvanceGuide:Sendable {
    struct Face:Sendable {
        let end:LaneEnd,offset:Float,role:StripKind,mask:ArrowSet
    }
    let junction:Int,road:Int
    let pole:V3,direction:V2
    let length:Float
    let faces:[Face]
    let dynamic:Bool
    func arrows(_ face:Face,node:Junction,rules:[Int:Control])->ArrowSet {
        if !dynamic && rules.isEmpty {return face.mask}
        return node.motorArrows(face.end,rules:rules)
    }
}

extension Junction {
    func motorArrows(_ end:LaneEnd,rules:[Int:Control]?=nil)->ArrowSet {
        var mask=ArrowSet()
        guard let src=arms.first(where:{$0.id==end.arm}) else{return []}
        let rule=active?.movement(end)
        let access=src.style.rights(end.lane,direction:-end.along,orders:src.mouthOrders ?? []).allowed
            .intersection(rule?.allowed ?? .all)
        if access.isEmpty {return []}
        for link in links where link.from==end {
            guard let arm=arms.first(where:{$0.id==link.to.arm}),!arm.style.role(link.to.lane).cycleFacility,
                  arm.style.role(link.to.lane) != .railTrack else{continue}
            let exit=arm.style.rights(link.to.lane,direction:arm.along,orders:arm.mouthOrders ?? [])
            if exit.allowed.isDisjoint(with:access) {continue}
            if let rules,!permits(link,rules:rules) || rules[end.road]?.blockedTurns.contains(link.to.road)==true {continue}
            mask.permit(turn(link),true)
        }
        return mask
    }
}

extension RoadsidePlan {
    mutating func advanceSigns(_ road:Road,_ rail:Chainage,_ net:Network) {
        let style=road.section
        guard style.count>1,style.kind != .slip,style.kind != .rail else{return}
        let along=net.byRoad[road.id] ?? []
        let nodes=along.map{net.junctions[$0]}
        let blend=SectionBlend(road,nodes,station:rail.stations,physical:rail.path)
        let mounts=limits.suffix(whileForRoad:road.id)
        for k in along {
            let n=net.junctions[k]
            guard n.paved,!n.isCircle,n.arms.count>=3 else{continue}
            for a in n.arms where a.road==road.id {
                guard let mouth=a.mouth else{continue}
                let sign = -a.along
                let lanes=JunctionBuilder.lanes(a,incoming:true).filter{!style.reversible($0) &&
                    (style.role($0) == .drive || style.role($0).busway)}
                guard lanes.count>=2 || lanes.first.map({style.role($0).busway})==true else{continue}
                let at=rail.closest(mouth.center)
                let edge=style.half-style.sidewalk(sign)+0.54
                let faces=lanes.compactMap{i->AdvanceGuide.Face? in
                    let end=a.id.end(i)
                    let mask=n.motorArrows(end)
                    if mask.isEmpty || style.rights(i,direction:sign,orders:a.mouthOrders ?? []).allowed.isEmpty {return nil}
                    return .init(end:end,offset:edge-style.offset(i)*Float(sign),role:style.role(i),mask:mask)
                }
                guard let reach=faces.map(\.offset).max(),
                      faces.contains(where:{$0.role.busway || $0.mask.permits(.leftTurn) || $0.mask.permits(.rightTurn)}) else{continue}
                for upstream:Float in [42,34,28,52] {
                    let d=at+upstream*Float(a.along)
                    guard d>=6,d<rail.length-6,blend.sample(d)==nil else{continue}
                    let p=rail.point(d)
                    if mounts.contains(where:{distance_squared($0.origin,p)<7*7}) {continue}
                    if nodes.contains(where:{near in
                        if distance_squared(near.center,n.center)<1 {return false}
                        let station=(rail.closest(near.center.plane)-at)*Float(a.along)
                        return station>0 && station<upstream+near.span+12
                    }) {continue}
                    if road.policyBounds.contains(where:{($0*rail.length-d)*($0*rail.length-at)<0}) {continue}
                    let dir=rail.tangent(d)*Float(a.along)
                    let pole=p-xyz(perp(dir)*edge,0)
                    let tidal=n.arms.contains{$0.style.laneControl?.values.contains{$0.tidal != nil}==true}
                    guides.append(AdvanceGuide(junction:k,road:road.id,pole:pole,direction:dir,
                                               length:reach+0.68,faces:faces,dynamic:tidal))
                    break
                }
            }
        }
    }
}
private extension Array where Element==SpeedMount {
    func suffix(whileForRoad road:Int)->ArraySlice<SpeedMount> {
        var j=count
        while j>0 && self[j-1].road==road {j-=1}
        return self[j...]
    }
}

