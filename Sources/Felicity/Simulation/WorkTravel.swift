import CivicCore

/// Mean one-way time in the most recent hour with assigned home–work
/// journeys. Keep it through the next rush hour, then retire stale samples.
struct WorkTravel:Codable,Equatable,Sendable {
    let hour:UInt32
    let seconds:UInt32
    var cost:Float {min(1,Float(seconds)/3600)}
    func current(at now:Int)->Bool {
        now>=Int(hour) && now-Int(hour)<24
    }
}

extension Town {
    /// Read only new assignments, before the mobile ledger carries long
    /// journeys into another hour. A trip contributes once to each endpoint.
    mutating func recordWorkTravel(_ trips:[FelRadioTrip],people:Population) {
        struct Total {
            var seconds=0,count=0
            mutating func add(_ duration:Int) {seconds+=duration;count+=1}
        }
        var totals=[Int:Total]()
        for trip in trips where trip.finish>trip.depart && trip.depart>=0 {
            guard let index=people.find(Int(trip.actor)) else{continue}
            let person=people[index]
            let home=person.home,job=person.employer
            guard job>0,home>0,home != job,
                  (trip.origin==home && trip.destination==job) ||
                  (trip.origin==job && trip.destination==home) else{continue}
            let seconds=Int(trip.finish)-Int(trip.depart)
            totals[home,default:Total()].add(seconds)
            totals[job,default:Total()].add(seconds)
        }
        for i in lots.indices {
            if let total=totals[lots[i].id] {
                lots[i].workTravel=WorkTravel(hour:UInt32(hour),seconds:UInt32(total.seconds/total.count))
            }else if lots[i].workTravel?.current(at:hour)==false {
                lots[i].workTravel=nil
            }
        }
    }
}
