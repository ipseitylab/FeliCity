import Foundation

/// Count directed trips across the proposed junction, without accepting a
/// detour through the city. Use the same lane changes, turn permissions and
/// active tidal direction as the router. This runs once per completed preview.
struct HubAccess:Sendable {
    let possible,open:Int
    let unavailable:[String]
    let streetCount:Int
    private struct Point {
        let index,node:Int
        let forbiddenIn,forbiddenOut:Set<Int>
        let enters,leaves:Bool
    }
    init(_ job:InterchangeDraft,plan:Plan,graph:StreetGraph,rules:[Int:Control])throws {
        let roads=Set(job.site.legs.map{$0.id.road})
        var outside=Set<Int>(),arcs=0,axes=[Int:Chainage]()
        for r in plan.roads {
            if roads.contains(r.id) {axes[r.id]=Chainage(r.path)}
            else if job.collector(r) {arcs+=1}
            else if !job.shows(r) {outside.insert(r.id)}
        }
        streetCount=arcs
        let topology=graph.lanes
        var profile=TravelProfile()
        profile.dynamic=false
        var points=[Point]()
        for (index,arm) in job.site.legs.enumerated() {
            let id=arm.id.road,sign=arm.id.along
            guard let axis=axes[id],let key=graph.first[id] else{continue}
            // Sample at the outside of the last taper, on this arm's side
            // of any neighbouring junction or service-road intersection.
            let m=arm.station+Float(sign)*min(arm.space+17,job.radius+45)
            let node=key+Int(axis.position(m).rounded())
            let available=topology.corridors(node,road:id).flatMap{topology.runs[$0].lanes}
                .filter{topology.hasPassage($0,profile,rules,[])}
            let incoming=Set(available.filter{topology.lanes[$0].sign == -sign})
            let outgoing=Set(available.filter{topology.lanes[$0].sign == sign})
            points.append(Point(index:index+1,node:node,forbiddenIn:outgoing,forbiddenOut:incoming,
                                enters:!incoming.isEmpty,leaves:!outgoing.isEmpty))
        }
        var trips=0,missing=[String]()
        for a in points where a.enters {
            try Task.checkCancellation()
            for b in points where b.leaves && b.index != a.index {
                trips+=1
                profile.avoidLanes=a.forbiddenIn.union(b.forbiddenOut)
                if topology.search(a.node,b.node,in:graph,profile:profile,rules:rules,usage:[:],wear:[:],
                                   closures:outside,expansionLimit:2048)==nil {
                    missing.append("\(a.index)→\(b.index)")
                }
            }
        }
        possible=trips;open=trips-missing.count;unavailable=missing
    }
}

