import Foundation
import simd

extension Airfield {
    /// Reserve a berth for each service before assigning spare capacity.
    /// Occupancy is applied *after* this pass so a departure at one gate
    /// does not reshuffle aircraft parked across the rest of the apron.
    func parkingPlan()->[Int:Int] {
        guard !carriers.isEmpty else{return [:]}
        var assigned=[Int:Int](),taken=[Int:Int]()
        let gates=stands.sorted{a,b in
            a.kind.width==b.kind.width ? a.id<b.id:a.kind.width<b.kind.width
        }
        for gate in gates {
            var choice:Int?,fewest=Int.max
            for line in carriers where line.enabled && gate.accepts(line.type) {
                let n=taken[line.id,default:0]
                if n>=line.fleet || n>=fewest {continue}
                choice=line.id;fewest=n
                if n==0 {break}
            }
            if let choice {assigned[gate.id]=choice;taken[choice,default:0]+=1}
        }
        return assigned
    }
}
extension Sortie {
    /// Wind-relative attitude is not the slope of the ground path. A
    /// descending approach has positive incidence, more in the flare.
    /// Rotate about the main wheels while the aircraft still has weight on
    /// them. The undercarriage extends before the runway threshold.
    func airframe(at clock:Double,phase:Float)->AutoInstance? {
        guard let p=position(at:clock) else{return nil}
        let departure=Float(clock-began)<=(times.last ?? 0)
        let strip=ground.waypoints.last ?? ground.end
        let progress=clamp(dot((p.origin-strip).plane,(ground.end-strip).plane)/max(1,distance_squared(strip.plane,ground.end.plane)),0,1)
        let runway=mixF(strip.y,ground.end.y,progress)
        let height=max(0,p.origin.y-runway)
        let airborne=smooth((p.speed/type.rotation-0.74)/0.264)
        let pitch:Float
        if departure {
            pitch=mixF(0.103,0.145,smooth(height/36))
        }else{
            pitch=mixF(0.073,0.039,smooth(height/16))
        }
        let grade=mixF(p.grade,pitch,airborne)
        let main=type.length*(type.twoDecks ? 0.109:0.082)
        let lift=main*max(0,pitch*airborne)*(1-smooth(height/3.1))
        var item=AutoInstance(type.model,p.origin+[0,lift+0.048,0],dir:p.dir,slope:grade,
                              velocity:p.speed,paint:.civicTransit,rgb:color,time:phase)
        let stow=departure ? smooth((height-8)/45):smooth((height-125)/106)
        item.configure(type,gear:stow,phase:phase)
        return item
    }
}
