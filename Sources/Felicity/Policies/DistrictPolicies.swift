import Foundation
import simd
import FelicityContracts

enum FleetClass:Int,Sendable,Codable,CaseIterable {
    case household,taxi,freight,lastMile,bus,civic
    var label:String {["householdLimit","taxiLimit","truckLimit","lastMileLimit","busLimit","worksLimit"][rawValue]}
    var icon:String {["car.fill","car.top.radiowaves.front.fill","truck.box.fill","shippingbox.fill","bus.fill","wrench.adjustable.fill"][rawValue]}
    func bit(_ p:PowerSource)->UInt16 {
        let bit:UInt16=p == .fuelDrive ? 1:p == .hybridDrive ? 2:0
        return bit << (rawValue*2)
    }
}
enum EmissionRule:UInt16,Sendable,Codable,CaseIterable {
    case unrestricted=0,excludeCombustion=1,electricOnly=3
    var label:String {
        switch self {case .unrestricted:"allowAllPower";case .excludeCombustion:"banFuelOnly";case .electricOnly:"electricOnly"}
    }
}
struct TrafficLaw:Codable,Equatable,Sendable {
    private(set) var bits:UInt16=0
    static let motorcycleMask:UInt16=1<<12
    var motorcyclesBanned:Bool{
        get{bits & Self.motorcycleMask != 0}
        set{if newValue {bits |= Self.motorcycleMask}else{bits &= ~Self.motorcycleMask}}
    }
    var valid:Bool {bits>>13==0 && FleetClass.allCases.allSatisfy{(bits>>($0.rawValue*2))&3 != 2}}
    subscript(_ mode:FleetClass)->EmissionRule {
        get{EmissionRule(rawValue:(bits>>(mode.rawValue*2))&3) ?? .unrestricted}
        set{
            let shift=mode.rawValue*2
            bits=(bits & ~(UInt16(3)<<shift)) | (newValue.rawValue<<shift)
        }
    }
    func applying(_ city:TrafficLaw)->Self {Self(bits:bits|city.bits)}
    func denies(_ mode:FleetClass,power:PowerSource)->Bool {bits & mode.bit(power) != 0}
    static func fleet(_ rule:EmissionRule)->Self {
        var r=Self()
        for group in FleetClass.allCases {r[group]=rule}
        return r
    }
}
struct CouncilPolicy:Sendable,Equatable,Codable {
    var law=TrafficLaw()
    var cycles:CyclePolicy?
    var abatement:Set<Abatement>?
    var green=false,freeTransit=false
    var health:HealthPolicy?
    var insurance:InsuranceShares?
    var talent:TalentPlan = .standardGrowth
    var cab:TaxiTariff?
    var stationSecurity:Bool?
    var checkBags:Bool {stationSecurity ?? false}
    var fare:TaxiTariff {cab ?? TaxiTariff()}
    var valid:Bool {law.valid && fare.valid && insurance?.valid != false}
}
extension District {
    var law:TrafficLaw {traffic ?? TrafficLaw()}
    var validName:Bool {(name?.utf8.count ?? 0)<=120}
}
extension Town {
    var cityPolicy:CouncilPolicy {council ?? CouncilPolicy()}
    func law(_ id:Int)->TrafficLaw {
        guard districts.indices.contains(id) else{return cityPolicy.law}
        return districts[id].law.applying(cityPolicy.law)
    }
    func eco(_ id:Int)->Bool {cityPolicy.green || districts[id].green}
    func gratis(_ id:Int)->Bool {cityPolicy.freeTransit || districts[id].freeTransit}
    var zoning:DistrictMap {coverage ?? DistrictMap()}
    func jurisdiction(_ at:V2,fallback:Int)->Int {
        if let key=coverage?.cells[DistrictMap.key(at)] {return Int(key)}
        return region(at:at)?.district ?? fallback
    }
    mutating func adjustDistrict(_ id:Int,at p:V2,radius:Float,territory:Territory,erase:Bool=false)throws->DistrictAmendment {
        try brushDistrict(id,trail:[p],radius:radius,territory:territory,erase:erase)
    }
    mutating func brushDistrict(_ id:Int,trail:[V2],radius:Float,territory:Territory,erase:Bool=false)throws->DistrictAmendment {
        guard districts.indices.contains(id),radius.isFinite,(4...700).contains(radius),!trail.isEmpty,
              trail.count<=2048,trail.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else{throw Violation("invalidArea")}
        var map=zoning
        var update=DistrictAmendment()
        var selected=Set<Int>()
        for p in trail where territory.allows(p) {
            let a=DistrictMap.xy(p-radius),b=DistrictMap.xy(p+radius)
            let c=DistrictMap.key(p)
            for y in a.y...b.y {for x in a.x...b.x {
                let k=x+DistrictMap.columns*y
                let q=DistrictMap.center(k)
                if (distance_squared(q,p)<=radius*radius || c==k) && territory.allows(q) {selected.insert(k)}
            }}
        }
        guard !selected.isEmpty else{throw Violation("tileBoundary")}
        for k in selected.sorted() {
            let value:UInt8?=erase ? nil:UInt8(id)
            let previous=map.cells[k]
            if erase && previous != UInt8(id) {continue}
            if previous==value {continue}
            update.cells.append(.init(key:k,old:previous,new:value));map.cells[k]=value
        }
        guard map.cells.count<=DistrictMap.limit else{throw Violation("capacity")}
        for i in lots.indices {
            let l=lots[i]
            guard selected.contains(DistrictMap.key(l.center)) else{continue}
            if erase && l.district != id {continue}
            let to=erase ? (region(at:l.center)?.district ?? 0):id
            if to==l.district {continue}
            update.sites.append(.init(key:l.id,old:UInt8(l.district),new:UInt8(to)))
            lots[i].district=to
        }
        guard !update.cells.isEmpty || !update.sites.isEmpty else{throw Violation("sameDistrict")}
        map.revision &+= 1;coverage=map
        return update
    }
}

/// Only touched 16 m districts are stored. Map coordinates are signed world
/// metres and never depend on a particular map, camera or number of residents.
struct DistrictMap:Sendable,Equatable,Codable {
    static let columns=2048
    static let cell:Float=16
    static let limit=1_048_576
    var cells=[Int:UInt8]()
    var revision:UInt64=0
    static func xy(_ p:V2)->SIMD2<Int> {
        let v=(p+WorldScale.half)/cell
        return SIMD2(clamp(Int(floor(v.x)),0,columns-1),clamp(Int(floor(v.y)),0,columns-1))
    }
    static func key(_ p:V2)->Int {let q=xy(p);return q.x+q.y*columns}
    static func center(_ key:Int)->V2 {
        V2(Float(key%columns)+0.5,Float(key/columns)+0.5)*cell-WorldScale.half
    }
    func valid(_ count:Int)->Bool {
        cells.count<=Self.limit && cells.allSatisfy{(0..<(Self.columns*Self.columns)).contains($0.key) && Int($0.value)<count}
    }
}
struct DistrictAmendment:Sendable {
    struct Swap:Sendable {
        var key:Int,old,new:UInt8?
    }
    var cells=[Swap](),sites=[Swap]()
    func apply(_ t:inout Town,reverse:Bool) {
        var field=t.zoning
        for change in cells {field.cells[change.key]=reverse ? change.old:change.new}
        let places=Dictionary(uniqueKeysWithValues:sites.map{($0.key,Int((reverse ? $0.old:$0.new) ?? 0))})
        for i in t.lots.indices {
            if let id=places[t.lots[i].id],t.districts.indices.contains(id){t.lots[i].district=id}
        }
        field.revision &+= 1;t.coverage=field
    }
}
extension FleetDuty {
    var regulatedClass:FleetClass? {
        switch self {
        case .taxiDuty:.taxi
        case .coachDuty:.bus
        case .logisticsDuty,.freightDuty:.freight
        case .postDuty,.mealDuty,.parcelDuty:.lastMile
        case .worksDuty,.courtDuty:.civic
        default:nil
        }
    }
}
extension Move {
    var vehicleClass:FleetClass? {
        if driver?.assignment?.user == .rescue {return nil}
        if model?.aerial==true || model?.isRail==true {return nil}
        if let role=driver?.assignment?.duty {return role.regulatedClass}
        if driver?.deliveryID != nil {return model?.group == .largeTrucks ? .freight:.lastMile}
        switch roadUser {
        case .taxiCab,.rideHail:return .taxi
        case .publicBus,.brtBus:return .bus
        case .freightTruck:return .freight
        case .privateCar,.electricCycle,.motorcycle:return .household
        case .serviceVan:return .civic
        default:return nil
        }
    }
}
