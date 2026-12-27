import simd
import Foundation

enum ShareRule:Int,CaseIterable,Codable,Sendable {
    case open,orderly,suspended
    var label:String {
        switch self {case .open:"hireOpen";case .orderly:"hireOrderly";case .suspended:"hireClosed"}
    }
    var icon:String {
        switch self {case .open:"bicycle";case .orderly:"person.badge.shield.checkmark.fill";case .suspended:"nosign"}
    }
    /// A shortfall of formal places adds pressure at the time of return.
    /// The same draw is evaluated for the district and governance regime.
    func strayChance(education:Float,load:Float)->Float {
        if self == .suspended {return 0}
        let crowd=clamp((load-0.58)/0.42,0,1)
        let base=0.033+0.287*(1-clamp(education,0,1))+0.123*crowd
        return base*(self == .orderly ? 0.221:1)
    }
}
struct CyclePolicy:Sendable,Equatable,Codable {
    var sharing:ShareRule = .open
    var groundOnly=false
    var cameras=false,airWatch=false
    func applying(_ city:Self)->Self {
        CyclePolicy(sharing:sharing.rawValue>city.sharing.rawValue ? sharing:city.sharing,
                    groundOnly:groundOnly || city.groundOnly,
                    cameras:cameras || city.cameras,airWatch:airWatch || city.airWatch)
    }
    func entryRisk(_ l:Lot)->Float {
        guard !groundOnly,l.residents>0,l.multiStorey,
              let owners=l.settlement?.schooling?.electricOwners else{return 0}
        // This affects only the emergency-readiness component, at most
        // 0.73 points out of 100 in the overall sense of safety.
        return min(0.028,0.007+0.178*Float(owners)/Float(l.residents))
    }
}
extension Lot {
    var multiStorey:Bool {
        (customization?.floors ?? asset?.floors ?? kind.floors)>1 && housing>0
    }
}
struct CycleCosts:Sendable,Equatable,Codable {
    var people=0,houses=0,electric=0,bays=0,slots=0,parked=0,outside=0,closed=0
    var available=0
    var fieldCost:Int64=0,storageCost:Int64=0,operations:Int64=0
    var daily:Int64 {fieldCost+storageCost+operations}
    var safetyLoss:Float {
        guard outside>0 else{return 0}
        return min(0.054,0.019*Float(outside)/Float(max(1,bays-closed)))
    }
    mutating func bill(_ rule:CyclePolicy) {
        // Cents per day. All three line items enter Town.close once.
        let working=max(0,bays-closed)
        operations=Int64(working*950+slots*63)
        fieldCost=rule.sharing == .orderly && people+working>0 ? Int64(1680+people*2+working*2140+outside*300):0
        storageCost=rule.groundOnly && houses>0 ? Int64(1210+houses*88+electric*47):0
    }
    mutating func include(_ v:CycleCosts) {
        people+=v.people;houses+=v.houses;electric+=v.electric
        bays+=v.bays;slots+=v.slots;parked+=v.parked;outside+=v.outside
        closed+=v.closed;available+=v.available
        fieldCost+=v.fieldCost;storageCost+=v.storageCost;operations+=v.operations
    }
}
struct CycleReport:Sendable,Equatable,Codable {
    var wards=[CycleCosts]()
    var total=CycleCosts()
    func local(_ i:Int)->CycleCosts {wards.indices.contains(i) ? wards[i]:CycleCosts()}
    init(_ town:Town) {
        wards=Array(repeating:CycleCosts(),count:town.districts.count)
        for l in town.lots where l.residents>0 && wards.indices.contains(l.district) {
            wards[l.district].people+=l.residents
            if l.multiStorey {
                wards[l.district].houses+=1
                wards[l.district].electric+=Int(l.settlement?.schooling?.electricOwners ?? 0)
            }
        }
        if let hub=town.cycling {
            for bay in hub.bays where wards.indices.contains(bay.zone) {
                let i=bay.zone
                wards[i].bays+=1
                if !bay.online {wards[i].closed+=1;continue}
                wards[i].slots+=bay.capacity
                wards[i].parked+=bay.parked
                wards[i].outside+=bay.outside
                wards[i].available+=bay.available
            }
        }
        for i in wards.indices {
            wards[i].bill(town.cyclePolicy(i))
            total.include(wards[i])
        }
    }
}
extension Town {
    func cyclePolicy(_ district:Int)->CyclePolicy {
        let global=council?.cycles ?? CyclePolicy()
        guard districts.indices.contains(district),let policy=districts[district].cycles else{return global}
        return policy.applying(global)
    }
}

// Hourly land-use statistics are unchanged by a booking. Apply just the
// inventory change to its ward and the city total, even for a moving rider
// who crosses the boundary between two different enforcement regimes.
extension CycleReport {
    mutating func inventory(_ ward:Int,_ rule:CyclePolicy,available:Int,parked:Int,outside:Int) {
        guard wards.indices.contains(ward) else{return}
        let old=wards[ward].fieldCost
        wards[ward].available+=available;total.available+=available
        wards[ward].parked+=parked;total.parked+=parked
        if outside != 0 {
            wards[ward].outside+=outside;total.outside+=outside
            wards[ward].bill(rule)
            total.fieldCost+=wards[ward].fieldCost-old
        }
    }
}
extension Town {
    private mutating func recordBikes(_ site:Int,available:Int,parked:Int=0,outside:Int=0) {
        guard cycleReport != nil,let i=cycling?.index(site),let bay=cycling?.bays[i],bay.online else{
            cycleReport=CycleReport(self);return
        }
        let rule=cyclePolicy(bay.zone)
        cycleReport?.inventory(bay.zone,rule,available:available,parked:parked,outside:outside)
    }
    mutating func reserveBike(_ trip:BikeRide)->Bool {
        guard cycling?.reserve(trip)==true else{return false}
        recordBikes(trip.from,available:-1)
        return true
    }
    mutating func beginRide(_ key:Int)->Bool {
        guard let trip=cycling?.claims[key],cycling?.depart(key)==true,
              let i=cycling?.index(trip.from),let capacity=cycling?.bays[i].capacity else{return false}
        recordBikes(trip.from,available:0,parked:-1,outside:trip.pickup>=capacity ? -1:0)
        return true
    }
    mutating func finishRide(_ key:Int) {
        guard let trip=cycling?.claims[key],trip.rolling else{return}
        if cycling?.settle(key)==true,let i=cycling?.index(trip.to),let capacity=cycling?.bays[i].capacity {
            recordBikes(trip.to,available:1,parked:1,outside:trip.drop>=capacity ? 1:0)
        } else {cycleReport=CycleReport(self)}
    }
    mutating func cancelRide(_ key:Int) {
        guard let trip=cycling?.claims[key] else{return}
        cycling?.cancel(key)
        // An interrupted trip may have to park at a third site when
        // another rider has already taken the space vacated on departure.
        if trip.rolling {cycleReport=CycleReport(self)}
        else {recordBikes(trip.from,available:1)}
    }
}
