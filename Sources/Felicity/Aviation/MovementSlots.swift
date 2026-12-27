import simd
import Foundation

/// Swept clearance on both halves of a round trip. A 4 km taxiway is not
/// one mutex. Independently drawn pavement can also meet in the same place.
struct MovementSlot:Sendable {
    struct Leg:Sendable {
        let a:V3,b:V3
        let enter:Double,leave:Double
        func position(_ time:Double)->V3 {
            lerp(a,b,Float((time-enter)/max(0.000001,leave-enter)))
        }
    }
    let legs:[Leg]
    let runway:[ClosedRange<Double>]
    let gate,strip:Int
    let radius:Float
    let lo,hi:V2

    init(_ item:Sortie) {
        gate=item.ground.stand;strip=item.ground.strip
        radius=max(item.type.length,item.type.spec.span)*0.5+1.75
        let start=item.began,finish=start+Double(item.length)
        let threshold=item.ground.waypoints.last ?? item.ground.end
        let firstRoll=item.points.indices.dropFirst(item.pushed).min{
            distance_squared(item.points[$0],threshold)<distance_squared(item.points[$1],threshold)
        } ?? 0
        var outward=[Leg](),back=[Leg]()
        var lower=item.points[0].plane,upper=lower
        var roll:Double?,clear:Double=0
        for i in 1..<item.times.count {
            let a=item.points[i-1],b=item.points[i]
            let t0=Double(item.times[i-1]),t1=Double(item.times[i])
            if i==firstRoll+1 {roll=t0}
            if b.y>max(threshold.y,item.ground.end.y)+125 && roll != nil {break}
            lower=simd_min(lower,b.plane);upper=simd_max(upper,b.plane)
            outward.append(Leg(a:a,b:b,enter:start+t0,leave:start+t1))
            // Inbound motion rounds into the stand nose first. Sample this
            // part of the live curve, instead of reversing the pushback.
            let from=i<=item.pushed+2 ? item.position(at:finish-t1)?.origin ?? b:b
            let to=i<=item.pushed+2 ? item.position(at:finish-t0)?.origin ?? a:a
            back.append(Leg(a:from,b:to,enter:finish-t1,leave:finish-t0))
            clear=t1
        }
        let begin=roll ?? min(clear,Double(item.times.last ?? 0))
        let spacing=item.type.large ? 27.0:17.0
        runway=[(start+begin-spacing)...(start+clear+spacing),(finish-clear-spacing)...(finish-begin+spacing)]
        legs=outward+back.reversed()
        lo=lower;hi=upper
    }
    func intersects(_ other:MovementSlot)->Bool {
        if gate==other.gate {return true}
        if strip==other.strip && runway.contains(where:{a in other.runway.contains(where:a.overlaps)}) {return true}
        let span=radius+other.radius
        if simd_reduce_max(simd_max(lo-other.hi,other.lo-hi))>span {return false}
        var i=0,j=0
        // Linear time merge, checking the analytic closest approach in
        // every overlapping interval, including crossings between samples.
        while i<legs.count && j<other.legs.count {
            let a=legs[i],b=other.legs[j]
            let t=max(a.enter,b.enter),u=min(a.leave,b.leave)
            if t<=u {
                let origin=a.position(t)-b.position(t)
                let motion=a.position(u)-b.position(u)-origin
                let f=clamp(-dot(origin,motion)/max(0.0000001,length_squared(motion)),0,1)
                if length_squared(origin+motion*f)<span*span {return true}
            }
            if a.leave<=b.leave {i+=1}
            if b.leave<=a.leave {j+=1}
        }
        return false
    }
}

extension Airfield {
    func safeDeparture(_ line:AirService,at clock:Double)->Sortie? {
        safeDeparture(line,at:clock,assigned:parkingPlan(),slots:aircraft.map(MovementSlot.init))
    }
    func safeDeparture(_ line:AirService,at clock:Double,assigned:[Int:Int],slots:[MovementSlot])->Sortie? {
        guard clock.isFinite,clock>=0,aircraft.count<Self.maxActive,
              aircraft.lazy.filter({$0.carrier==line.id}).count<line.fleet else{return nil}
        let taken=Set(aircraft.map(\.ground.stand))
        let airport=assignedTerminal(line)
        let nearby=line.type.cargo ? counters?.warehouses:counters?.gates
        var counts=[Int:Int]()
        for slot in slots {counts[slot.strip,default:0]+=1}
        let sequence=board.filter{!taken.contains($0.stand) && fits(line.type,$0)}.sorted{a,b in
            let aOwn=assigned[a.stand]==line.id,bOwn=assigned[b.stand]==line.id
            let aClose=nearby?[a.stand]==airport,bClose=nearby?[b.stand]==airport
            if aClose != bClose {return aClose}
            let ac=counts[a.strip,default:0],bc=counts[b.strip,default:0]
            if ac != bc {return ac<bc}
            if aOwn != bOwn {return aOwn}
            return a.stand<b.stand
        }
        for path in sequence {
            guard let flight=Sortie.depart(line,on:path,now:clock) else{continue}
            let slot=MovementSlot(flight)
            if !slots.contains(where:slot.intersects) {return flight}
        }
        return nil
    }
}

