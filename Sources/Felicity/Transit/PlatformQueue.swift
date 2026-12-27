import Foundation
import simd

/// Rendering samples a scheduled boarding group. It does not own residents,
/// sell tickets, or add a second source of passenger demand.
struct PlatformQueue {
    struct Berth:Hashable {
        let line,ordinal:Int
        let inbound:Bool
    }
    struct Group {
        let arrival,wait,dwell:Double
        let count:Int
        func waiting(_ time:Double)->Int {
            let until=arrival-time
            guard until<wait,until > -dwell else{return 0}
            let ratio=until>=0 ? 1-until/wait:1+until/dwell
            return min(count,Int(ceil(Double(count)*ratio)))
        }
    }
    // The same bookings can survive an edit to dwell time. Compare the
    // timetable once per service instead of checking it for every rider.
    private struct Timing:Equatable {
        let report:TransitReport?
        let dwell:Double
        let seats:Int
        init(_ line:Line?) {
            guard let line,line.mode.usesStopPost,line.enabled,line.intact else{
                report=nil;dwell=0;seats=0;return
            }
            report=line.dispatches;dwell=Double(line.dwellSeconds);seats=line.seatCount
        }
    }
    private var rows=[StationCall]()
    private var groups=[Berth:[Group]]()
    private var timings=[Int:Timing]()
    private var hour = -1
    mutating func refresh(_ calls:[StationCall],hour:Int,lines:[Int:Line]) {
        if self.hour==hour,calls.count==rows.count,
           calls.withUnsafeBufferPointer({a in rows.withUnsafeBufferPointer{b in a.baseAddress==b.baseAddress}}),
           timings.allSatisfy({Timing(lines[$0.key])==$0.value}) {return}
        self.hour=hour;rows=calls
        groups.removeAll(keepingCapacity:true)
        timings.removeAll(keepingCapacity:true)
        for c in calls where c.boarded>0 {
            let k=Int(c.stop),id=Int(c.line)
            if timings[id]==nil {timings[id]=Timing(lines[id])}
            guard let timing=timings[id],let report=timing.report,
                  report.stopIDs.indices.contains(k),report.arrivals.indices.contains(k) else{continue}
            let inward=c.back != 0
            let offset=inward ? max(0,report.journey-report.arrivals[k]):report.arrivals[k]
            let wait=Double(c.waited)/Double(c.boarded)
            let window=clamp(wait>0 ? wait*2:Double(report.interval)*0.71,12,1200)
            let key=Berth(line:id,ordinal:report.stopIDs[k]+1,inbound:inward)
            let visit=Group(arrival:Double(c.start)+Double(offset),wait:window,
                            dwell:timing.dwell,count:min(Int(c.boarded),timing.seats))
            groups[key,default:[]].append(visit)
        }
    }
    func count(_ post:StopPost,at time:Double)->Int {
        var total=0
        for stop in post.services {
            let berth=Berth(line:stop.line,ordinal:stop.ordinal,inbound:stop.inbound)
            for visit in groups[berth] ?? [] {total+=visit.waiting(time)}
        }
        return total
    }
    mutating func present(_ city:City,lines:[Int:Line],posts:[StopPost],in walkers:FootTraffic,cars:MotorPool) {
        guard !posts.isEmpty else{return}
        refresh(city.town.calls ?? [],hour:city.town.hour,lines:lines)
        guard !groups.isEmpty else{return}
        let time=Double(city.town.hour)*3600+Double(city.calendar.within)/Double(CityCalendar.ticksPerSecond)
        for stop in posts where stop.canopy && walkers.visitors.count<1024 {
            let px=cars.visible(stop.origin,radius:stop.rapid != nil ? 14:6)
            if px<3.9 {continue}
            let available=count(stop,at:time)
            guard available>0 else{continue}
            let limit=stop.rapid != nil ? 22:5
            for i in 0..<min(limit,available) {
                let visitor=PlatformVisitor(stop,i)
                let pixels=cars.visible(visitor.feet+V3(0,0.93,0),radius:1.12)
                guard pixels>3.9 else{continue}
                let lod=pixels>133 ? 0:pixels>39 ? 1:pixels>10 ? 2:3
                let slot=visitor.actor.model.rawValue*4+lod
                walkers.groups[slot].append(.init(index:~walkers.visitors.count))
                walkers.visitors.append(visitor);walkers.count+=1
            }
        }
    }
}

struct PlatformVisitor {
    let feet:V3,direction:V2
    let actor:StreetActor
    // Keep the boarding strip, turnstiles, seats, poster mast, and
    // stair landings clear. Each occupied spot has a persistent variation.
    static let bays:[Float]=[-3.51,4.97,-6.07,2.56,0.17,-1.52,7.06,-7.71,9.83,11.36,-10.98,
                              3.48,-4.32,5.89,-2.48,1.49,7.99,-8.56,-0.748,-10.04,10.6,-6.93]
    static let pavement:[Float]=[-3.08,-1.91,-5.07,-3.99,-1.234]
    init(_ post:StopPost,_ index:Int) {
        let id=(post.road &* 3571 &+ Int(post.origin.x*17) &+ Int(post.origin.z*27) &+ post.side &* 823 &+ index &* 4733) & 0x3fffffff
        let r=hashF(id &* 801 &+ 281),q=hashF(id &* 911 &+ 17)
        actor=StreetActor(StreetPerson(id,17+Int(54*q)))
        let along,inset,ground:Float
        if let station=post.rapid {
            along=Self.bays[index]+(q-0.5)*0.124
            inset=min(0.91+r*0.736,station.moduleScale*1.693)*(station.left ? -1:1)
            ground=0.156
        }else{
            along=Self.pavement[index]+(q-0.5)*0.095
            inset=(0.349+r*0.386)*post.coverScale
            ground=0.085
        }
        let across=perp(post.front)
        feet=post.origin+xyz(post.front*along+across*inset,ground+post.grade*along)
        let side:Float=post.rapid?.left==true ? 1:-1
        direction=unit(across*side+post.front*(q*1.24-1.06))
    }
}

