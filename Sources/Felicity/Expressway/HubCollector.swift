import Foundation
import simd
import FelicityContracts

/// Two neighbouring surface spokes can share the same pair of ramps only
/// if a driver can change spokes *before* the split and *after* the merge.
/// This is a real two-way street, with two ordinary junctions and no
/// lane-graph shortcuts. Its optional tag just records who may rebuild it.
struct HubCollector:Codable,Equatable,Sendable {
    let center:V2
    let a,b:ArmID
    var valid:Bool {
        a.valid && b.valid && a.road != b.road && abs(center.x)<=WorldScale.half && abs(center.y)<=WorldScale.half
    }
    func owned(by point:V2)->Bool {distance_squared(center,point)<4}
    func connects(_ first:ArmID,_ last:ArmID)->Bool {
        (a==first && b==last) || (b==first && a==last)
    }
    static var style:Section {
        var s=Section.preset(.street)
        s.stacking = .independent
        s.trees=false
        return s
    }
    func editable(_ road:Road,_ plan:Plan,_ net:Network,_ town:Town?)->Bool {
        guard road.section==Self.style,road.orders?.isEmpty != false,road.border==nil,road.manual==nil,
              road.openings?.isEmpty != false,road.reservation==nil,road.navigation?.isEmpty != false,
              plan.junctionSettings?.contains(where:{$0.roads.contains(road.id)}) != true,
              town?.lots.contains(where:{$0.road==road.id}) != true else{return false}
        if let town {
            if town.rules[road.id] != nil || town.gateways?.contains(where:{$0.road==road.id})==true {return false}
            for line in town.lines where line.callsAt?.contains(where:{$0.road==road.id})==true {return false}
        }
        // A player may have built another side street or split a host.
        // In either case the ground connection is now independent.
        let nodes=net.byRoad[road.id] ?? []
        guard nodes.count==2 else{return false}
        var hosts=Set(nodes.flatMap{net.junctions[$0].arms.map(\.road)})
        hosts.subtract([road.id,a.road,b.road])
        // Two arcs can share a station on a seven- or eight-arm junction.
        return nodes.contains{net.junctions[$0].arms.contains{$0.road==a.road}} &&
            nodes.contains{net.junctions[$0].arms.contains{$0.road==b.road}} &&
            hosts.allSatisfy{key in plan.roads.contains{$0.id==key && $0.collector?.owned(by:center)==true}}
    }
}

extension InterchangeDraft {
    struct GroundPair {
        let from,to:InterchangeSite.Leg
    }
    var collectorPairs:[GroundPair] {
        guard design != .crossStraight,let main,site.legs.count>4 else{return []}
        let spokes=site.legs
        let elevated=spokes.filter{main.contains($0.id)}
        var result=[GroundPair]()
        for (i,a) in spokes.enumerated() {
            let b=spokes[(i+1)%spokes.count]
            guard !main.contains(a.id),!main.contains(b.id),a.id.road != b.id.road,
                  a.level<site.center.y+1.5,b.level<site.center.y+1.5,
                  (a.enters && b.leaves) || (b.enters && a.leaves),
                  !elevated.contains(where:{abs(cross2(a.axis,$0.axis))<0.24 || abs(cross2(b.axis,$0.axis))<0.24}),
                  cross2(a.axis,b.axis)>0.22,dot(a.axis,b.axis) > -0.64 else{continue}
            result.append(GroundPair(from:a,to:b))
        }
        return result
    }
    func collector(_ road:Road)->Bool {road.collector?.owned(by:site.center.plane)==true}

    /// Keep the junction at a common station on a spoke shared by two
    /// adjacent arcs. A short or obstructed spoke can use a smaller radius.
    func placeCollectors(in plan:inout Plan,land:Land,net:Network,prior:[Road],sites:TransferSites?)throws->[ArmID:Float] {
        let pairs=collectorPairs
        guard !pairs.isEmpty else{return site.limits}
        let index=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0)})
        let existing=plan.roads.compactMap(\.collector).filter{$0.owned(by:site.center.plane)}
        var positions=[ArmID:Float]()
        for pair in pairs {
            try Task.checkCancellation()
            let a=pair.from,b=pair.to
            guard !existing.contains(where:{$0.connects(a.id,b.id)}),
                  let low=index[a.id.road],let high=index[b.id.road] else{continue}
            let first=Chainage(low.path),second=Chainage(high.path)
            let old=prior.first{$0.collector?.connects(a.id,b.id)==true}
            for scale:Float in [1,0.93,0.84,0.73,0.61] {
                let offset=min(radius-8,min(a.space,b.space))*scale
                let u=positions[a.id] ?? offset,v=positions[b.id] ?? offset
                guard min(u,v)>182,abs(u-v)<min(u,v)*0.45 else{continue}
                let m=a.station+u*Float(a.id.along),n=b.station+v*Float(b.id.along)
                guard low.span(at:first.index(m))==nil,high.span(at:second.index(n))==nil else{continue}
                let p=first.point(m),q=second.point(n)
                let ta=first.normal(m)*Float(a.id.along),tb=second.normal(n)*Float(b.id.along)
                let chord=q.plane-p.plane
                let heading=unit(chord)
                guard dot(heading,ta)>0.43,dot(heading,tb)>0.43 else{continue}
                // A circular cubic for equal radii. Its end tangents are
                // exactly normal to the actual incoming street bearings.
                let angle=acos(clamp(dot(ta,tb),-1,1)),c=cos(angle*0.25)
                let control=length(chord)/(3*c*c)
                let path=Alignment.sampled(length(chord)*1.35){t in
                    Alignment.cubic(p.plane,p.plane+control*ta,q.plane-control*tb,q.plane,t)
                }
                guard path.count>=4,path.allSatisfy({land.territory.owns($0,margin:7)}) else{continue}
                let style=HubCollector.style
                let elevations=Alignment.grade(path,style,land,from:p.y,to:q.y)
                var road=Road(id:old?.id ?? plan.nextID,path:elevations,section:style)
                road.surveyWorks(land)
                let form=Survey(road.path)
                guard form.grade<9.5,form.radius>29,!road.hasTunnel,sites?.clears(road) != false else{continue}
                let owner=HubCollector(center:site.center.plane,a:a.id,b:b.id)
                guard owner.fits(road,net) else{continue}
                road.collector=owner
                plan.roads.append(road)
                if old==nil {plan.nextID+=1}
                positions[a.id]=u;positions[b.id]=v
                break
            }
        }
        var limits=site.limits
        // Allow distance for a driver to turn onto the street, get into
        // the outside lane and reach the first nose without a U-turn.
        for (id,distance) in positions {limits[id]=min(limits[id] ?? radius,distance-68)}
        return limits
    }
}

extension HubCollector {
    func fits(_ road:Road,_ net:Network)->Bool {
        let head=road.path[0],tail=road.path[road.path.count-1]
        for p in road.path {
            var blocked=false
            net.around(p.plane){other in
                if blocked {return}
                let pad=road.section.half+other.half+1.5
                if other.road==a.road && distance_squared(head.plane,p.plane)<4*pad*pad {return}
                if other.road==b.road && distance_squared(tail.plane,p.plane)<4*pad*pad {return}
                let line=other.b.plane-other.a.plane
                let t=clamp(dot(p.plane-other.a.plane,line)/max(0.001,length_squared(line)),0,1)
                let obstacle=lerp(other.a,other.b,t)
                if distance_squared(p.plane,obstacle.plane)<pad*pad && abs(p.y-obstacle.y)<8.25 {blocked=true}
            }
            if blocked {return false}
        }
        return true
    }
}
