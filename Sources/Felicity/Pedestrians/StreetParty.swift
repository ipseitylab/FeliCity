import Foundation
import CivicCore
import simd

/// A travelling party is attached to a particular trip. It does not own
/// extra residents. Member IDs take part in the same reservation as the lead.
enum SmallVehicle:UInt8,Codable,Sendable {
    case foot,bicycle,shared,kickScooter,electric,motorcycle,buggy,cane
    var seated:Bool {self == .bicycle || self == .shared || self == .electric || self == .motorcycle}
    var riding:Bool {seated || self == .kickScooter}
    var pedals:Bool {self == .bicycle || self == .shared}
    var motor:Bool {self == .electric || self == .motorcycle}
}
enum SchoolDress:UInt8,Codable,Sendable {
    case casual,nursery,primary,junior,senior
    init(_ k:Use?) {
        switch k {
        case .kindergarten:self = .nursery
        case .school:self = .primary
        case .middleSchool:self = .junior
        case .seniorHigh:self = .senior
        default:self = .casual
        }
    }
}
struct StreetPerson:Codable,Sendable,Equatable {
    let key:Int32
    var age:UInt8
    let dress:SchoolDress
    var id:Int {Int(key)}
    init(_ id:Int,_ years:Int,_ uniform:SchoolDress = .casual) {
        key=Int32(clamping:id);age=UInt8(clamping:years);dress=uniform
    }
    init(_ resident:Resident,_ uniform:SchoolDress = .casual) {
        self.init(resident.number,resident.years,uniform)
    }
    var child:Bool {age<14}
    var older:Bool {age>=65}
    var variation:Float {hashF(id &* 749 &+ 109)}
    var style:Int {min(3,Int(hashF(id &* 1031 &+ 762)*4))}
    var size:Float {
        let u=hashF(id &* 1237 &+ 71)
        switch age {
        case 0...2:return 0.388+Float(age)*0.073
        case 3...5:return 0.535+Float(age-3)*0.043+0.033*u
        case 6...12:return 0.644+Float(age-6)*0.035+0.046*u
        case 13...15:return 0.832+Float(age-13)*0.026+0.073*u
        default:return (style==1 || style==3 ? 0.915:0.972)+u*0.105-(older ? 0.046:0)
        }
    }
}
enum WalkPurpose:UInt8,Codable,Sendable {
    case single,outing,dropOff,collect
}
struct StreetParty:Codable,Sendable,Equatable {
    var lead:StreetPerson
    var mode:SmallVehicle = .foot
    var companion:StreetPerson?
    var partner:StreetPerson?
    var journey:WalkPurpose = .single
    var stop:Int?
    var courier:Bool=false
    var isGroup:Bool {companion != nil}
    var roundTrip:Bool {journey != .single}
    var valid:Bool {
        guard lead.age<=115,(companion?.age ?? 0)<=115,(partner?.age ?? 0)<=115 else{return false}
        if !isGroup {return !roundTrip && partner==nil && stop==nil && mode != .buggy}
        guard let companion,lead.id != companion.id,companion.id>0,lead.id>0 else{return false}
        if let partner,(partner.id<=0 || partner.id==lead.id || partner.id==companion.id){return false}
        return (mode == .foot || mode == .buggy) && roundTrip && (stop ?? 0)>0
    }
    func reserve(in busy:inout Set<Int>){
        if let companion {busy.insert(companion.id)}
        if let partner {busy.insert(partner.id)}
    }
    var pace:Float {
        if isGroup {return mode == .buggy ? 1.08+lead.variation*0.198:1.017+lead.variation*0.207}
        if mode == .cane {return 0.644+lead.variation*0.232}
        if mode == .kickScooter {return 3.99+lead.variation*1.37}
        if mode.pedals {return 3.48+lead.variation*1.94}
        if mode == .electric {return 5.29+lead.variation*1.52}
        return (lead.older ? 0.972:lead.child ? 1.11:1.263)+lead.variation*0.317
    }
}
extension Population {
    func companions(of resident:Resident,at id:Int,excluding busy:Set<Int>)->[StreetPerson] {
        guard let site=Int32(exactly:id),site>0 else{return []}
        var rows:(Int32,Int32)=(0,0)
        let count=withUnsafeMutableBytes(of:&rows){buf in
            fel_roll_companions(pointerView,Int32(resident.number),site,buf.bindMemory(to:Int32.self).baseAddress)
        }
        if count==0 {return []}
        var people=[StreetPerson]()
        for k in 0..<count {
            let relative=self[Int(k==0 ? rows.0:rows.1)]
            if !busy.contains(relative.number){people.append(StreetPerson(relative))}
        }
        return people
    }
}
extension Move {
    var party:StreetParty? {
        if let assigned=driver?.street {return assigned}
        let id=driver?.passengerID ?? driver?.courierID ?? driver?.id ?? 0
        if kind==4 || kind==9 {
            return StreetParty(lead:.init(id,31),mode:kind==9 ? .bicycle:.foot)
        }
        if let motor=model?.roadMode {
            let delivery=driver?.deliveryID != nil || look == .foodService
            return StreetParty(lead:.init(id,24+abs(id%33)),mode:motor == .motorcycle ? .motorcycle:.electric,courier:delivery)
        }
        return nil
    }
}
