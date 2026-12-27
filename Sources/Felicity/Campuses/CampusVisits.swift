import Foundation
import simd
import CivicCore
import FelicityContracts

enum CampusPurpose:Int,Codable,Sendable {case care=6,match,departure}
struct CampusVisit:Codable,Equatable,Sendable {
    let actor,site:Int
    let purpose:CampusPurpose
    let route:Int?
    let start:Int
    let ticket:Int
    var attended:Int?
    var duration:Int {
        switch purpose {case .care:1;case .match:4;case .departure:6}
    }
    var valid:Bool {
        (1...Int(Int32.max)).contains(actor) && (1...1_000_000_000).contains(site) &&
        (0...50_000_000).contains(start) && (0...95000).contains(ticket) &&
        (0...50_000_000).contains(attended ?? 0) && (1...1_000_000).contains(route ?? 1)
    }
}
extension Population {
    mutating func debitVisit(_ id:Int,amount:Int64,day:Int,event:Int)->Int64 {
        guard let actor=Int32(exactly:id),actor>0,let money=Int32(exactly:amount),money>=0,
              let day=Int32(exactly:day),day>=0,(20...22).contains(event) else{return 0}
        return withTransaction(or:0){Int64(fel_roll_civic($0,actor,money,day,Int32(event)))}
    }
    mutating func invite(_ count:Int,to site:Int,hour:Int,purpose:CampusPurpose,minimum:Int)->[Int32] {
        guard (1...2048).contains(count),!isEmpty,(1...1_000_000_000).contains(site),
              (0...50_000_000).contains(hour),let minimum=Int32(exactly:minimum),minimum>=0 else{return []}
        return withTransaction(or:[]){ref in
            [Int32](unsafeUninitializedCapacity:count){a,n in
                n=Int(fel_roll_invite(ref,Int32(site),Int32(hour),Int32(count),Int32(purpose.rawValue),minimum,a.baseAddress))
            }
        }
    }
    @discardableResult mutating func stay(_ actor:Int,until end:Int)->Bool {
        guard let person=Int32(exactly:actor),let hour=Int32(exactly:end) else{return false}
        return withTransaction(or:false){fel_roll_stay($0,person,hour)==1}
    }
    @discardableResult mutating func returnTrip(_ actor:Int,from site:Int,at hour:Int)->Bool {
        guard let actor=Int32(exactly:actor),actor>0,(1...1_000_000_000).contains(site),
              (0...50_000_000).contains(hour) else{return false}
        return withTransaction(or:false){fel_roll_homebound($0,actor,Int32(site),Int32(hour))==1}
    }
    func stayUntil(_ actor:Int)->Int? {
        guard let a=card(actor),a.flags&Int32(FEL_CARD_STAY) != 0 else{return nil}
        return Int(a.status)
    }
}
extension Campus {
    mutating func issue(_ count:Int,to site:Int,for purpose:CampusPurpose,hour:Int,people:inout Population,
                        route:Int?=nil,ticket:Int=0)->Int {
        guard (0...95000).contains(ticket),(1...1_000_000).contains(route ?? 1) else{return 0}
        let group=people.invite(min(count,2048-reservations.count),to:site,hour:hour,purpose:purpose,minimum:ticket)
        for id in group {
            reservations.append(CampusVisit(actor:Int(id),site:site,purpose:purpose,route:route,start:hour,ticket:ticket))
        }
        return group.count
    }
    mutating func cancelReservation(_ v:CampusVisit) {
        if v.purpose == .care {medicine?.missed+=1}
        if let route=v.route,let i=flights?.carriers.firstIndex(where:{$0.id==route}) {
            if let n=flights?.carriers[i].reserved,n>0 {flights?.carriers[i].reserved=n-1}
            flights?.carriers[i].missed+=1
        }
    }
    /// At relief time the previous hour's completed movements are visible.
    /// A reservation never counts as a paid or treated arrival on its own.
    mutating func settle(hour:Int,people:inout Population,lots:inout [Lot],indices:[Int:Int],
                         districts:[District],policy:HealthPolicy,cityShares:InsuranceShares,
                         ledger:inout MedicalLedger?,book:inout CivicJournal) {
        if reservations.isEmpty{return}
        var next=[CampusVisit]()
        for var v in reservations {
            guard let actor=people.find(v.actor),let card=people.card(v.actor),let slot=indices[v.site],
                  lots[slot].inService else{
                if v.attended==nil {cancelReservation(v)}
                continue
            }
            if v.attended != nil {next.append(v);continue}
            if card.location != Int32(v.site) || card.flags&2 != 0 {
                if hour-v.start>=8 {cancelReservation(v)}
                else{next.append(v)}
                continue
            }
            let l=lots[slot]
            switch v.purpose {
            case .care:
                let address=indices[people[actor].home].map{lots[$0].district} ?? l.district
                let terms=districts[address].health ?? policy
                let district=districts[address]
                let shares=district.health == .publicInsurance ? district.insurance ?? cityShares:cityShares
                let cover=CoverageTerms(subscriber:CareReceipt.sponsor(people[actor],lots,indices:indices),policy:terms,shares:shares)
                if let bill=medicine?.treat(v.actor,at:l,policy:terms,people:&people,hour:hour,urgent:false,cover:cover){
                    book.extra+=bill.municipalPayment*24
                    bill.book(&lots,at:slot,ward:address,ledger:&ledger)
                }
            case .match:
                guard l.campusOpen(at:hour),l.workers>0,college?.athletics.admitsSpectator==true,
                      college?.athletics.accepts(v,hour:hour)==true else{
                    // Do not debit late or displaced spectators. The travel
                    // pass releases them for a return journey next hour.
                    v.attended=max(0,hour-v.duration+1);next.append(v);continue
                }
                let amount=people.debitVisit(v.actor,amount:Int64(v.ticket),day:hour/24,event:21)
                if amount==Int64(v.ticket) {
                    college?.athletics.attended+=1;college?.athletics.allTime+=1;college?.athletics.gate+=amount
                    college?.register.current.budget.gate+=amount
                    book.collections+=amount*24
                }
            case .departure:
                if let id=v.route,let i=flights?.carriers.firstIndex(where:{$0.id==id}) {
                    let amount=people.debitVisit(v.actor,amount:Int64(v.ticket),day:hour/24,event:22)
                    if amount==Int64(v.ticket) {
                        flights?.carriers[i].queued+=1;flights?.carriers[i].sales+=amount
                        book.collections+=amount*24
                    }else{flights?.carriers[i].missed+=1}
                    if let n=flights?.carriers[i].reserved,n>0 {flights?.carriers[i].reserved=n-1}
                }
            }
            people.stay(v.actor,until:hour+v.duration)
            v.attended=hour;next.append(v)
        }
        reservations=next
    }
    mutating func invite(_ active:[Lot],hour:Int,population:Int,people:inout Population) {
        if !reservations.isEmpty {
            var keep=[CampusVisit]()
            for v in reservations {
                if let at=v.attended,hour-at>=v.duration,(people.stayUntil(v.actor) ?? 0)<=hour {
                    people.returnTrip(v.actor,from:v.site,at:hour)
                }else{keep.append(v)}
            }
            reservations=keep
        }
        if medicine != nil && (8...17).contains(hour%24) {
            for l in active {
                guard let w=l.wing,let specialty=w.clinic,w.unit != .bedTower,let team=medicine?.teams[specialty] else{continue}
                let visits=min(38,l.workers/4+team.stars+(team.expertUntil>hour ? 4:0))
                let slots=min(visits,max(1,population/1900+1))
                _=issue(slots,to:l.id,for:.care,hour:hour,people:&people)
            }
        }
        if let season=college?.athletics,let site=season.venue,season.coaching>0,let game=season.fixture,
           (1...3).contains(game-hour),active.contains(where:{$0.id==site}) {
            let audience=min(season.sport.capacity-season.reserved,population*(44+level*9)/max(1,550+season.ticket/8))
            let tickets=issue(audience,to:site,for:.match,hour:hour,people:&people,ticket:season.ticket)
            college?.athletics.reserved+=tickets
        }
        if let hub=flights,hub.passenger != nil {
            for (i,line) in hub.carriers.enumerated() where line.enabled && !line.type.cargo && hub.issue(line)==nil {
                guard let site=hub.assignedTerminal(line) else{continue}
                let seats=line.type.capacity*min(line.fleet,3)-line.queued-line.reserved
                let interest=Float(population+600)*0.00047*Float(1+hub.level)*Float(hub.counters?.transfers.contains(site)==true ? 1.5:1)
                let demand=min(seats,Int(interest*clamp(2-Float(line.price)/9800,0,1.9)))
                let requests=issue(demand,to:site,for:.departure,hour:hour,people:&people,route:line.id,ticket:line.price)
                flights?.carriers[i].reserved+=requests
            }
        }
    }
}
extension City {
    mutating func operateCampuses(_ book:inout CivicJournal)throws {
        guard var groups=town.campuses,!groups.isEmpty else{return}
        let indices=Dictionary(uniqueKeysWithValues:town.lots.indices.map{(town.lots[$0].id,$0)})
        var team=[Int:[Int]]()
        for (i,l) in town.lots.enumerated() {
            if let id=l.wing?.campus {team[id,default:[]].append(i)}
        }
        for j in groups.indices {
            var c=groups[j]
            let member=team[c.id] ?? []
            let active=member.map{town.lots[$0]}.filter{$0.campusOpen(at:town.hour)}
            let h=town.hour
            c.medicine?.update(active,at:h,people:&people,book:&book)
            c.settle(hour:h,people:&people,lots:&town.lots,indices:indices,districts:town.districts,
                     policy:town.cityPolicy.health ?? .publicInsurance,cityShares:town.insurance(),
                     ledger:&town.healthFund,book:&book)
            // The university ledger closes after the current admissions
            // and attendance pass, using the same register as households.
            try c.flights?.connectFreight(&town.exchange,at:traffic.simulationTime)
            c.flights?.operate(active,town:town,at:traffic.simulationTime,book:&book)
            try c.flights?.connectFreight(&town.exchange,at:traffic.simulationTime)
            for index in member {
                guard let wing=town.lots[index].wing else{continue}
                let performance:Int
                if let department=wing.specialty,let team=c.medicine?.teams[department] {
                    performance=68+team.stars*9+team.quality/4+(team.expertUntil>h ? 12:0)
                }else if let school=c.college,wing.unit.seats>0 {
                    performance=72+school.level*9+school.openness/3
                }else {performance=95+5*c.level}
                if wing.performance != performance {town.lots[index].wing?.performance=performance}
            }
            groups[j]=c
        }
        town.campuses=groups
    }
    mutating func scheduleCampusTravel(){
        guard var groups=town.campuses,!groups.isEmpty,!people.isEmpty else{return}
        let members=Dictionary(grouping:town.lots.filter{$0.wing != nil && $0.campusOpen(at:town.hour)},by:{$0.wing!.campus})
        for j in groups.indices {
            let crew=members[groups[j].id] ?? []
            groups[j].invite(crew,hour:town.hour,population:town.population,people:&people)
        }
        town.campuses=groups
    }
}
