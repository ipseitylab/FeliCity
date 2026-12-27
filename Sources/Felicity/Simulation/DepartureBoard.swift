import Foundation
import simd

/// Reserved trips are off the road until the resident's departure minute.
/// Store the civil timestamp rather than a wall-clock deadline. A calendar
/// change does not rebook a parking space or move a vehicle on the map.
extension Traffic {
    static let waitingLimit=768
    static func offers(population:Int,hour:Int,secondsPerHour:Float)->Int {
        let busy=[7,8,9,15,16,17,18].contains(hour%24)
        let scale:Float=busy ? 1:hour%24<6 ? 0.17:0.55
        let residents=min(580,18+sqrt(Float(population))*0.53)
        let length=clamp(secondsPerHour/120,0.04,1.2)
        return max(3,min(waitingLimit,Int(residents*scale*length)))
    }
    var reservedCount:Int {running.count+(departures?.count ?? 0)}
    mutating func setDeparture(_ h:Int,_ minute:Int,actor:Int) {
        guard let k=running.indices.last,let driver=running[k].driver,
              driver.passengerID==actor else{return}
        let jitter=Int(hashF(actor &* 9617 &+ h &* 887)*Float(60*CityCalendar.ticksPerSecond-1))
        running[k].driver?.dueAt=h*CityCalendar.units+clamp(minute,0,59)*60*CityCalendar.ticksPerSecond+jitter
    }
    static func departureOrder(_ a:Move,_ b:Move)->Bool {
        let ta=a.driver?.dueAt ?? 0,tb=b.driver?.dueAt ?? 0
        if ta != tb {return ta>tb}
        return (a.driver?.id ?? 0)>(b.driver?.id ?? 0)
    }
    mutating func separateDepartures() {
        if !running.contains(where:{$0.driver?.dueAt != nil}) {return}
        var waiting=departures ?? []
        waiting.append(contentsOf:running.filter{$0.driver?.dueAt != nil})
        running.removeAll{$0.driver?.dueAt != nil}
        waiting.sort(by:Self.departureOrder)
        departures=waiting
    }
    mutating func joinDepartures() {
        guard let waiting=departures else{return}
        running.append(contentsOf:waiting)
        departures=nil
    }
    /// Use exactly the same door and bumper checks on a delayed departure.
    /// An occupied kerb delays this driver only, not an entire release batch.
    func entryFree(_ car:Move,atStart:Bool)->Bool {
        let pos=car.position
        let door=atStart ? car.guide?.access?.first:nil
        let leaving=door?.singleGate==true && door?.start==0 ? door?.lot:nil
        let footprint=car.dimensions
        let axis=car.dir
        for other in running where other.driver?.dueAt==nil {
            let delta=other.position-pos
            if let leaving,length_squared(delta.plane)<8100,
               other.guide?.access?.contains(where:{$0.lot==leaving && $0.singleGate==true && $0.end>other.distance && $0.start-other.distance<59})==true {return false}
            if abs(delta.y)>3.14 {continue}
            if car.kind==4 || other.kind==4 {
                if length_squared(delta)<0.36 {return false}
                continue
            }
            if length_squared(delta.plane)>160*160 {continue}
            let span=(other.dimensions+footprint)*0.5
            if abs(dot(delta.plane,axis))<span.x+0.78 && abs(dot(delta.plane,perp(axis)))<span.y+0.146 {return false}
        }
        return true
    }
    mutating func releaseDue(_ c:CityCalendar,hour:Int,graph:StreetGraph,town:Town) {
        let now=hour*CityCalendar.units+c.within
        guard let last=departures?.last?.driver?.dueAt,last<=now else{return}
        var retry=[Move]()
        while let due=departures?.last?.driver?.dueAt,due<=now {
            guard var m=departures?.popLast() else{break}
            // A reversible lane may be draining since the time of booking.
            if !graph.lanes.tidal.isEmpty,let guide=m.guide {
                let valid=guide.segments.allSatisfy{segment in
                    for key in [segment.entry,segment.exit] {
                        guard graph.lanes.lanes.indices.contains(key) else{return false}
                        let lane=graph.lanes.lanes[key]
                        if let flow=town.rules[lane.road]?.directed?[lane.number],flow != lane.sign {return false}
                    }
                    return true
                }
                if !valid {resolve(m,interrupted:true);denied+=1;continue}
            }
            if entryFree(m,atStart:true) {
                m.driver?.dueAt=nil;m.driver?.spawnAt=simulationTime
                running.append(m)
            }else if let d=m.driver,simulationTime-d.spawnAt>Double(c.rate.secondsPerHour)+120 {
                resolve(m,interrupted:true);denied+=1
            }else{
                m.driver?.dueAt=now+max(1,c.rate.rawValue*14)
                retry.append(m)
            }
        }
        if !retry.isEmpty {
            departures?.append(contentsOf:retry)
            departures?.sort(by:Self.departureOrder)
        }
        if departures?.isEmpty==true {departures=nil}
    }
}
