import Foundation
import simd
import CivicCore
import FelicityContracts

struct DepartureCard:Sendable,Equatable,Codable {
    let actor,hour:Int
    var terminal:Int?
    var valid:Bool {(1..<1_000_000_000).contains(terminal ?? 1) && (1...Int(Int32.max)).contains(actor) && (0...50_000_000).contains(hour)}
}
/// One aircraft's two independently capacity-limited legs. A ticket for
/// the return leg grants no citizenship until a lease can be signed.
struct FlightCabin:Sendable,Equatable,Codable {
    let terminal:Int
    let leaving:[Int]
    let arriving:Int
    let other:Int
    var departureRecorded:Bool?
    var outbound:Int {leaving.count+other}
    func valid(_ type:Airliner)->Bool {
        !type.cargo && (1..<1_000_000_000).contains(terminal) &&
        (0...type.capacity).contains(arriving) && (0...type.capacity).contains(other) &&
        outbound<=type.capacity && leaving.allSatisfy{(1...Int(Int32.max)).contains($0)}
        && Set(leaving).count==leaving.count
    }
}
struct AdmissionQueue:Sendable,Equatable,Codable {
    let hour:Int
    var waiting:Int
    var terminal:Int?
    var valid:Bool {(1..<1_000_000_000).contains(terminal ?? 1) && (0...50_000_000).contains(hour) && (1...4096).contains(waiting)}
}
struct AirMigration:Sendable,Equatable,Codable {
    var queue=[DepartureCard]()
    var arrivals=[AdmissionQueue]()
    var immigrated=0,emigrated=0,alternate=0,transferred=0
    var waiting:Int {arrivals.reduce(0){$0+$1.waiting}}
    var bytes:Int {80+16*(queue.count+arrivals.count)}
    var valid:Bool {
        queue.count<=4096 && arrivals.count<=128 && queue.allSatisfy(\.valid) &&
        arrivals.allSatisfy(\.valid) && Set(queue.map(\.actor)).count==queue.count &&
        [immigrated,emigrated,alternate,transferred].allSatisfy{(0...100_000_000_000).contains($0)}
    }
    mutating func age(_ h:Int,hotel:Bool) {
        // People waiting for a departure may switch to surface transport.
        // Unhoused visitors transfer onwards after a limited hotel stay.
        let n=queue.count
        queue.removeAll{h-$0.hour>=14*24}
        alternate+=n-queue.count
        while let first=arrivals.first,h-first.hour >= (hotel ? 7:2)*24 {
            transferred+=first.waiting
            arrivals.removeFirst()
        }
    }
    mutating func admit(_ count:Int,from terminal:Int?=nil) {
        var n=count
        for i in arrivals.indices where n>0 && (terminal==nil || (arrivals[i].terminal ?? 0)==terminal) {
            let used=min(arrivals[i].waiting,n)
            immigrated+=used;n-=used;arrivals[i].waiting-=used
        }
        arrivals.removeAll{$0.waiting==0}
    }
}
struct AirLease:Sendable {
    let terminal,count:Int
}
extension Airfield {
    var passengerService:Bool {
        passenger != nil && carriers.contains{$0.enabled && !$0.type.cargo && issue($0)==nil}
    }
    var incomingReservations:Int {
        aircraft.reduce(migration?.waiting ?? 0){$0+($1.cabin?.arriving ?? 0)}
    }
    mutating func disembark(at clock:Double,hour:Int) {
        guard passenger != nil || migration != nil || aircraft.contains(where:{$0.cabin != nil}) else{return}
        var m=migration ?? AirMigration()
        m.age(hour,hotel:hotel)
        for i in aircraft.indices {
            let flight=aircraft[i]
            guard let cabin=flight.cabin else{continue}
            let elapsed=clock-flight.began
            // Settle each leg at its own handoff. The return can take
            // hundreds of seconds and may span several saves.
            if cabin.departureRecorded != true,elapsed>=Double(flight.times.last ?? 0) {
                m.emigrated+=cabin.leaving.count
                aircraft[i].cabin?.departureRecorded=true
            }
            guard elapsed>=Double(flight.length) else{continue}
            let added=cabin.arriving
            if added>0 {
                if m.arrivals.count<128 {m.arrivals.append(.init(hour:hour,waiting:added,terminal:cabin.terminal))}
                else{m.transferred+=added}
                passengers+=added
                if let j=carriers.firstIndex(where:{$0.id==flight.carrier}) {carriers[j].total+=added}
            }
            aircraft[i].cabin=nil
        }
        migration=m
    }
    /// Count living space that can be offered near available employment.
    /// Competing flights share the same vacancy estimate. The final lease
    /// is allocated on arrival, when the buildable area may have changed.
    func applicants(in town:Town,for line:AirService,limit:Int)->Int {
        guard !line.type.cargo,passenger != nil,line.price<35_000 else{return 0}
        var vacancies=0,jobs=0
        for l in town.lots where l.inService && l.road>0 && l.reliability>=0.73 {
            if l.quality>=0.45 {vacancies+=max(0,l.standardHomes-l.residents)}
            jobs+=max(0,l.availableJobs-l.workers)
        }
        let booked=town.estates.reduce(0){total,group in
            total+(group.flights?.passenger==passenger ? 0:(group.flights?.incomingReservations ?? 0))
        }
        let room=min(vacancies,Population.limit-town.population)-booked-incomingReservations
        let seats=limit*(integrated ? 34:21)*(35_000-line.price)/3_500_000
        return max(0,min(room,seats,2*jobs+vacancies/8+(hotel ? 5:0)))
    }
}
struct ArrivalDesk {
    struct Gate {
        let campus,site,road:Int
        let origin:V2
        var waiting:Int
        var source:Int?
        var joined=0
    }
    var gates=[Gate]()
    var waiting=0
    init(_ town:Town) {
        guard let groups=town.campuses else{return}
        for (i,c) in groups.enumerated() {
            guard let field=c.flights,let queue=field.migration?.arrivals,!queue.isEmpty,let primary=field.passenger else{continue}
            var byGate=[Int:Int]()
            for arrival in queue {byGate[arrival.terminal ?? 0,default:0]+=arrival.waiting}
            let permitted=town.members(c.id).filter{$0.inService && $0.road>0 && $0.reliability>=0.50}
            for key in byGate.keys.sorted() {
                let n=byGate[key,default:0]
                guard let lot=permitted.first(where:{$0.id==key}) ?? permitted.first(where:{$0.id==primary}) else{continue}
                gates.append(.init(campus:i,site:lot.id,road:lot.road,origin:lot.center,waiting:n,source:key))
                waiting+=n
            }
        }
    }
    mutating func rent(_ home:inout Lot,room:inout Int,streets:StreetGraph?)->AirLease? {
        guard room>0,waiting>0,home.road>0,home.reliability>=0.73,home.quality>=0.45,
              home.inService,home.residents<home.standardHomes else{return nil}
        let capacity=Int((Float(home.standardHomes)*min(home.reliability,0.53+home.quality*0.58)).rounded())
        let slots=min(room,capacity-home.residents,max(1,home.standardHomes/10))
        guard slots>0 else{return nil}
        var selected:Int?,nearest:Float = .greatestFiniteMagnitude
        for (i,gate) in gates.enumerated() where gate.waiting>0 && gate.site != home.id {
            if let streets {
                guard let component=streets.component[home.road],streets.component[gate.road]==component else{continue}
            }else if gate.road != home.road {continue}
            let d=distance_squared(home.center,gate.origin)
            if d<nearest {selected=i;nearest=d}
        }
        guard let i=selected else{return nil}
        let n=min(slots,gates[i].waiting)
        gates[i].waiting-=n;gates[i].joined+=n;waiting-=n
        room-=n;home.residents+=n
        return AirLease(terminal:gates[i].site,count:n)
    }
    func close(_ town:inout Town) {
        for g in gates where g.joined>0 {
            town.campuses?[g.campus].flights?.migration?.admit(g.joined,from:g.source)
        }
    }
}

extension Town {
    /// Capture a bounded set of real former residents before the C++ roll
    /// reuses their rows. Cash, home access and price affect mode choice.
    mutating func departingResidents(_ people:Population,_ street:StreetGraph,total:Int) {
        guard total>0,let hubs=campuses else{return}
        let n=min(total,4096)
        let roster=[FelDeparture](unsafeUninitializedCapacity:n){a,count in
            count=Int(fel_roll_leaving(people.pointerView,a.baseAddress,Int32(n)))
        }
        if roster.isEmpty {return}
        var available=[(index:Int,fare:Int,gate:Lot,integrated:Bool,left:Int)]()
        let byID=Dictionary(uniqueKeysWithValues:lots.indices.map{(lots[$0].id,$0)})
        for (i,c) in hubs.enumerated() {
            guard let a=c.flights,a.passengerService else{continue}
            let lines=a.carriers.filter{line in
                line.enabled && !line.type.cargo && a.issue(line)==nil &&
                (line.corridor==nil || gateways?.contains(where:{$0.id==line.corridor && $0.export && $0.enabled})==true)
            }
            let byGate=Dictionary(grouping:lines,by:{a.assignedTerminal($0) ?? 0})
            for terminal in byGate.keys.sorted() {
                guard let index=byID[terminal],let routes=byGate[terminal],let fare=routes.map(\.price).min() else{continue}
                let capacity=min(4096,routes.reduce(0){$0+$1.fleet*$1.type.capacity/2})
                let held=a.migration?.queue.filter{($0.terminal ?? a.passenger)==terminal}.count ?? 0
                let transfer=a.counters?.transfers.contains(terminal) ?? a.integrated
                available.append((i,fare,lots[index],transfer,capacity-held))
            }
        }
        if available.isEmpty {return}
        var additions=[[DepartureCard]](repeating:[],count:available.count)
        var left=hubs.map{4096-($0.flights?.migration?.queue.count ?? 0)}
        for id in roster {
            guard let index=byID[Int(id.home)] else{continue}
            let home=lots[index]
            guard let sector=street.component[home.road] else{continue}
            var best:Int?,cost:Float = .greatestFiniteMagnitude
            for (i,a) in available.enumerated() where left[a.index]>0 && a.left>0 && street.component[a.gate.road]==sector && id.assets>=a.fare {
                let burden=Float(a.fare)+distance(a.gate.center,home.center)*(a.integrated ? 0.18:0.36)
                if burden<cost {best=i;cost=burden}
            }
            guard let i=best else{continue}
            let share=clamp((available[i].integrated ? 0.58:0.43)-cost/53000,0,0.62)
            guard hashF(Int(id.actor) &* 181+733)<share else{continue}
            additions[i].append(DepartureCard(actor:Int(id.actor),hour:hour,terminal:available[i].gate.id))
            left[available[i].index]-=1
            available[i].left-=1
        }
        for (i,a) in available.enumerated() where !additions[i].isEmpty {
            var m=campuses?[a.index].flights?.migration ?? AirMigration()
            m.queue+=additions[i]
            campuses?[a.index].flights?.migration=m
        }
    }
}
