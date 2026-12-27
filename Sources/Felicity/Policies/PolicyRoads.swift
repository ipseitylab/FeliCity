import Foundation
import simd

/// Per-corridor mask, shared by the lane graph, the commuter kernel, carrier
/// assignment and existing-trip checks. Compress the negative lists by class.
struct PolicyRoads:Sendable {
    var global:UInt16=0
    var incidents=FrontageHazards()
    var masks=[UInt16]()
    private var restricted=[Int:Set<Int>]()
    var affected:Bool {global != 0 || !restricted.isEmpty}
    static let empty=Self()
    init(){}
    init(_ t:Town,_ g:StreetGraph) {
        incidents=FrontageHazards(t,g)
        global=t.cityPolicy.law.bits
        let rules=t.districts.map{$0.law.bits & ~global}
        guard rules.contains(where:{$0 != 0}) else{return}
        let runs=g.lanes.runs
        masks=Array(repeating:0,count:runs.count)
        for lot in t.lots where rules[lot.district] != 0 {
            let id=g.corridor(lot)
            guard masks.indices.contains(id) else{continue}
            masks[id] |= rules[lot.district]
        }
        let zones=t.regions.filter{rules[$0.district] != 0}
        if t.coverage?.cells.isEmpty==false || !zones.isEmpty {
            func paint(_ p:V2,_ run:Int){
                if let id=t.coverage?.cells[DistrictMap.key(p)] {
                    masks[run] |= rules[Int(id)]
                }else if let zone=zones.last(where:{$0.outline.contains(p)}) {
                    masks[run] |= rules[zone.district]
                }
            }
            for i in g.nodes.indices {
                let a=g.nodes[i]
                let id=Int(g.routing.vertex[i])
                if !masks.indices.contains(id){continue}
                paint(a.xyz.plane,id)
                if i>0,g.nodes[i-1].road==a.road {
                    let b=g.nodes[i-1].xyz.plane,d=distance(b,a.xyz.plane)
                    if d>DistrictMap.cell*0.64 {
                        let n=Int(ceil(d/(DistrictMap.cell*0.64)))
                        for j in 1..<n {paint(lerp(b,a.xyz.plane,Float(j)/Float(n)),id)}
                    }
                }
            }
        }
        for (i,m) in masks.enumerated() where m != 0 {
            var local=m
            while local != 0 {
                let key=local.trailingZeroBitCount
                restricted[key,default:[]].insert(i)
                local &= local-1
            }
        }
    }
    func law(at run:Int)->UInt16 {
        global | (masks.indices.contains(run) ? masks[run]:0)
    }
    func controlled(_ mode:FleetClass,_ p:PowerSource)->Bool {
        let b=mode.bit(p)
        return b != 0 && (b & global != 0 || restricted[b.trailingZeroBitCount] != nil)
    }
    func allows(_ mode:FleetClass,_ p:PowerSource,on run:Int)->Bool {law(at:run)&mode.bit(p)==0}
    func legal(_ paths:[HaulPath?],for mode:FleetClass,power:PowerSource)->Bool {
        let b=mode.bit(power)
        if b==0 {return true}
        if global&b != 0 {return false}
        if restricted[b.trailingZeroBitCount]==nil {return true}
        return paths.allSatisfy{path in
            path?.corridors.allSatisfy{law(at:Int($0))&b==0} ?? true
        }
    }
    func restrict(_ profile:inout TravelProfile,mode:FleetClass?,power:PowerSource)->Bool {
        if profile.user != .rescue,!incidents.blocked.isEmpty {
            profile.avoidLanes.formUnion(incidents.blocked)
        }
        if profile.user == .motorcycle {
            if global & TrafficLaw.motorcycleMask != 0 {profile.prohibited=true;return false}
            if let destinations=restricted[TrafficLaw.motorcycleMask.trailingZeroBitCount] {
                profile.avoidRuns.formUnion(destinations)
            }
        }
        guard let mode else{return true}
        let b=mode.bit(power)
        if b==0 {return true}
        if global&b != 0 {profile.prohibited=true;return false}
        if let areas=restricted[b.trailingZeroBitCount] {profile.avoidRuns.formUnion(areas)}
        return true
    }
    func accepts(_ line:Line,power:PowerSource,in g:StreetGraph)->Bool {
        guard let mode=line.mode.duty?.regulatedClass else{return true}
        if !power.combustion {return true}
        for station in line.servedStops {
            if let node=g.closest(station,limit:44),!allows(mode,power,on:Int(g.routing.vertex[node])) {return false}
        }
        return mode.bit(power)&global==0
    }
}
extension PowerSource {
    var combustion:Bool {self == .fuelDrive || self == .hybridDrive}
}
/// Lanes are immutable for the lifetime of a StreetGraph. Keep just the result
/// and a compact signature of the policy inputs. No retained city snapshot.
final class PolicyCache:@unchecked Sendable {
    private var previous=PolicyRoads.empty
    private var code:Int?
    private let lock=NSLock()
    func invalidate(){lock.withLock{code=nil}}
    func rules(_ town:Town,graph g:StreetGraph)->PolicyRoads {
        let city=town.cityPolicy.law
        let local=town.districts.contains{($0.law.bits & ~city.bits) != 0}
        if !local && town.frontageIncidents==nil {
            var policy=PolicyRoads.empty
            policy.global=city.bits
            return policy
        }
        var digest=Hasher()
        digest.combine(town.frontageIncidents)
        digest.combine(town.coverage?.revision ?? 0);digest.combine(town.coverage?.cells.count ?? 0)
        digest.combine(town.lots.count);digest.combine(city.bits)
        digest.combine(town.regions.count)
        for r in town.regions {digest.combine(r.id);digest.combine(r.district)}
        for d in town.districts {digest.combine(d.law.bits)}
        let key=digest.finalize()
        return lock.withLock {
            if code != key {previous=PolicyRoads(town,g);code=key}
            return previous
        }
    }
}
extension StreetGraph {
    func policies(_ t:Town)->PolicyRoads {ordinances.rules(t,graph:self)}
}
extension FleetSelection {
    /// A courier on the aggregate schedule can only use the cleanest
    /// powertrain that is actually available at the loading dock.
    func accessMask(_ duty:FleetDuty,lot:Lot?=nil)->UInt32 {
        guard let mode=duty.regulatedClass else{return 0}
        let allowed=enabled[duty] ?? duty.choices
        var best:PowerSource?
        for v in allowed where lot?.fleet?.enabled[duty]?.contains(v) != false {
            if !v.fuel {return 0}
            if best==nil || v.power == .hybridDrive {best=v.power}
        }
        return best.map{UInt32(mode.bit($0))} ?? .max
    }
}
