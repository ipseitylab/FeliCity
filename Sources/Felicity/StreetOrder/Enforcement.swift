import Foundation
import simd

enum DrivingOffense:Int,Sendable,Codable,CaseIterable {
    case illegalParking,shoulder
    var fine:Int32 {self == .illegalParking ? 8000:20000}
}
struct RoadHabits:Sendable,Codable,Equatable {
    let education:Float
    var tested:Int?
    var recorded=false
    init(_ degree:Int,neighbours:Float?) {
        let individual=clamp(Float(degree)*0.25,0,1)
        education=individual*0.72+clamp(neighbours ?? individual,0,1)*0.28
    }
    func probability(_ offense:DrivingOffense,pressure:Float,camera:Bool,patrol:Bool)->Float {
        let stress=clamp(pressure,0,1)
        let risk:Float=offense == .illegalParking ? 0.058+0.328*stress:0.104+0.215*stress
        return risk*(1-0.90*education)*(camera ? 0.38:1)*(patrol ? 0.63:1)
    }
    static func seed(_ actor:Int,_ road:Int,_ hour:Int)->Int {
        (actor &* 58_363) ^ (road &* 7907) ^ (hour &* 503_209)
    }
}
struct PenaltyNotice:Sendable,Codable,Equatable {
    var actor:Int,ward:Int
    var kind:DrivingOffense
}
struct EnforcementCount:Sendable,Codable,Equatable {
    var parking=0,shoulder=0,issued=0
    var receipts:Int64=0
    mutating func append(_ v:Self) {
        parking+=v.parking;shoulder+=v.shoulder;issued+=v.issued;receipts+=v.receipts
    }
}
struct EnforcementHour:Sendable,Codable,Equatable {
    var districts=[EnforcementCount]()
    var city=EnforcementCount()
    init(_ n:Int){districts=Array(repeating:EnforcementCount(),count:n)}
    mutating func note(_ record:EnforcementCount,_ district:Int) {
        city.append(record)
        if districts.indices.contains(district){districts[district].append(record)}
    }
    func local(_ ward:Int?)->EnforcementCount {
        if let ward {return districts.indices.contains(ward) ? districts[ward]:EnforcementCount()}
        return city
    }
}
struct EnforcementJournal:Sendable,Codable,Equatable {
    var current:EnforcementHour
    var history=[EnforcementHour]()
    init(_ n:Int){current=EnforcementHour(n)}
    mutating func includeDistricts(_ n:Int) {
        // Older saves may still have the district count from the first ticket.
        if current.districts.count<n {
            current.districts.append(contentsOf:repeatElement(EnforcementCount(),count:n-current.districts.count))
        }
    }
    mutating func post(_ item:EnforcementCount,_ zone:Int){current.note(item,zone)}
    mutating func close()->Int64 {
        let income=current.city.receipts
        history.append(current)
        if history.count>24 {history.removeFirst()}
        current=EnforcementHour(current.districts.count)
        return income
    }
    func today(_ ward:Int?)->EnforcementCount {
        var item=current.local(ward)
        for hour in history.suffix(23) {item.append(hour.local(ward))}
        return item
    }
}
/// All fields are in cents at the same daily rate as Town.revenue.
/// The movement ledger (fares, tolls and parking charges) excludes penalties.
struct RevenueBreakdown:Sendable,Codable,Equatable {
    var households,enterprises,roads,fines,services:Int64
    var taxes:Int64 {households+enterprises}
    var total:Int64 {taxes+roads+fines+services}
}

extension Traffic {
    mutating func observe(_ kind:DrivingOffense,_ move:Move,at point:V3,road:Int,town:inout Town){
        guard let driver=move.driver,move.kind==0,move.roadUser == .privateCar,
              let id=driver.passengerID,driver.taskID==nil,driver.cab==nil else{return}
        let ward=town.jurisdiction(point.plane,fallback:town.watch?.zone(on:road,near:point) ?? -1)
        let law=town.cyclePolicy(ward)
        let lens=law.cameras && town.watch?.hasView(road,at:point)==true
        let aerial=law.airWatch && running.contains {
            ($0.driver?.patrolBase != nil || $0.driver?.assignment == .patrolFlight) &&
            $0.model == .patrolQuad && distance_squared($0.position.plane,point.plane)<172*172 &&
            $0.position.y>point.y+6
        }
        let base:Float=0.046+min(1,town.lawPresence(ward))*0.235
        let odds:Float=1-(1-base)*(lens ? 0.084:1)*(aerial ? 0.152:1)
        let seed=RoadHabits.seed(id,road,town.hour) ^ (driver.id &* 5647) ^ (kind.rawValue &* 53)
        let caught=hashF(seed &+ 0x361828)<odds
        let count=town.districts.count
        if town.enforcement==nil {town.enforcement=EnforcementJournal(count)}
        town.enforcement?.includeDistricts(count)
        var record=EnforcementCount()
        if kind == .illegalParking {record.parking=1}else{record.shoulder=1}
        if caught,(penalties?.count ?? 0)<Self.maxBays {
            if penalties==nil {penalties=[]}
            penalties?.append(PenaltyNotice(actor:id,ward:ward,kind:kind))
        }
        town.enforcement?.post(record,ward)
    }
}
extension City {
    mutating func collectPenalties(){
        guard let due=traffic.penalties else{return}
        traffic.penalties=nil
        let count=town.districts.count
        if town.enforcement==nil {town.enforcement=EnforcementJournal(count)}
        town.enforcement?.includeDistricts(count)
        for notice in due {
            let paid=people.collect(notice,day:town.day)
            if paid>0 {town.enforcement?.post(EnforcementCount(issued:1,receipts:paid),notice.ward)}
        }
    }
}
