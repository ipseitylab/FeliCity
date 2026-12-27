import CivicCore
import Foundation
import simd

/// Walking proximity to a scheduled boarding point. The hourly trip planner
/// still checks the detailed footway path, connections and seat availability.
struct PassengerAccess:Hashable,Sendable {
    let line:Int
    let point:V2
    let component:Int
    let hall:Bool
    let seconds:Float
    var radius:Float {hall ? 650:445}

    /// Timetable edits take effect even while the simulation is paused.
    /// Ignore revenue and rider counters, which do not move a boarding point.
    static func scheduleKey(_ town:Town)->Int {
        var key=Hasher()
        key.combine(town.hour)
        key.combine(town.cityPolicy.checkBags)
        if town.cityPolicy.checkBags {key.combine(town.screeners?.filled)}
        for l in town.lines where l.operating(town.hour) {
            key.combine(l.id)
            key.combine(l.stops)
            key.combine(l.direction)
            key.combine(l.dispatches?.stopIDs)
            key.combine(l.dispatches?.finishing)
            key.combine(l.seatCount)
            if let route=l.route {
                for id in route.stops {
                    let station=town.metro?.stations[id]
                    key.combine(station?.access)
                    key.combine(station?.elevators)
                }
            }
        }
        return key.finalize()
    }

    static func displayed(_ town:Town,_ graph:StreetGraph)->[Self] {
        if let cached=town.services,cached.scheduleKey==scheduleKey(town),
           cached.network==ObjectIdentifier(graph.mobility) {return cached.entrances}
        return entrances(town,graph)
    }

    // Match the entrance search limits in TransitAtlas.
    func score(at p:V2)->Float {
        let metres=distance(p,point)
        let walk=metres/1.4+seconds
        guard metres<=radius,walk <= (hall ? 630:500) else{return 0}
        return exp(-walk*1.4/310)
    }

    /// Index only the blocks touched by an entrance. A large city may have
    /// thousands of platforms on the same connected street network.
    struct Index:Sendable {
        private var cells=[SIMD3<Int>:[PassengerAccess]]()
        private static func cell(_ v:Float)->Int {Int(floor(v/512))}
        init(_ entries:[PassengerAccess]) {
            for e in entries {
                let low=e.point-e.radius,high=e.point+e.radius
                for x in Self.cell(low.x)...Self.cell(high.x) {
                    for z in Self.cell(low.y)...Self.cell(high.y) {
                        cells[[x,z,e.component],default:[]].append(e)
                    }
                }
            }
        }
        func score(at p:V2,component:Int)->Float {
            guard !cells.isEmpty,let local=cells[[Self.cell(p.x),Self.cell(p.y),component]] else{return 0}
            return local.reduce(0){max($0,$1.score(at:p))}
        }
    }

    static func entrances(_ town:Town,_ graph:StreetGraph)->[Self] {
        guard !town.lines.isEmpty else{return []}
        // Land use is assessed before this hour's dispatch. Preview the same
        // roster on a copy so queries cannot change fleet or ticket records.
        var preview=town
        if town.lines.contains(where:{$0.operating(town.hour) && $0.dispatches?.hour != town.hour}) {
            preview.prepareTransit(graph:graph)
        }
        preview.lines.removeAll{!$0.operating(town.hour) || $0.seatCount==0}
        var doors=[FelPortal]()
        let stops=MobilityIndex.services(preview,graph,doors:&doors)
        var result=[Self]()
        func include(_ i:Int,_ run:Int32,_ point:V2,_ seconds:Float) {
            let stop=stops[i]
            let onward=stop.phase>=0 && i+1<stops.count && stops[i+1].line==stop.line
            let returning=stop.back>=0 && i>0 && stops[i-1].line==stop.line
            guard onward || returning,graph.lanes.runs.indices.contains(Int(run)),
                  let component=graph.component[graph.lanes.runs[Int(run)].road] else{return}
            result.append(Self(line:Int(stop.line),point:point,component:component,
                               hall:stop.concourse>0,seconds:seconds))
        }
        for (i,s) in stops.enumerated() {include(i,s.run,[s.x,s.z],s.access)}
        for d in doors {include(Int(d.platform),d.run,[d.x,d.z],d.seconds)}
        return result
    }
}
