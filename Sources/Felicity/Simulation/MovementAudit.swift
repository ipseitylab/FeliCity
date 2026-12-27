import Foundation
import simd

/// Independent of the drive solver's wait counter and of route distance.
/// Rerouting can reset both, but cannot make a stationary vehicle cross a metre.
/// A bus boarding its passengers is excluded until its doors close.
struct MovementAudit {
    private struct Stamp {
        let anchor:V3
        let time:Double
        let spawn:Double
    }
    struct Blockage {
        let id,road:Int
        let point:V3
        let seconds:Double
        let reason:String
        var display:String{
            String(format:"%d / road %d at %.1f,%.1f (%.1fm) • %.1fs • ",id,road,point.x,point.z,point.y,seconds)+reason
        }
    }
    private var previous=[Int:Stamp]()
    private(set) var peak:Blockage?
    private(set) var total:Int64=0
    private(set) var episodes180=0,episodes300=0,episodes600=0,now600=0,peak600=0
    var tracked:Int {previous.count}
    var summary:String {
        "No 1m progress: \(episodes180) episodes ≥180s, \(episodes300) ≥300s, \(episodes600) ≥600s, \(now600) active, peak simultaneous \(peak600). Longest: \(peak?.display ?? "—")"
    }
    @discardableResult mutating func sample(_ cars:[Move],at time:Double,queues:TrafficQueues?=nil)->[Blockage] {
        var next=[Int:Stamp]()
        next.reserveCapacity(cars.count)
        var new=[Blockage]()
        now600=0
        for m in cars {
            guard let driver=m.driver,driver.dwell<=0 else{continue}
            total+=1
            let position=m.position,id=driver.id
            guard let last=previous[id],last.spawn==driver.spawnAt,last.time<=time,
                  distance_squared(position,last.anchor)<1 else{
                next[id]=Stamp(anchor:position,time:time,spawn:driver.spawnAt)
                continue
            }
            next[id]=last
            let span=time-last.time
            let was=max(0,timestamp-last.time)
            if span>=180 && was<180 {episodes180+=1}
            if span>=300 && was<300 {episodes300+=1}
            if span>=600 {now600+=1}
            if span>(peak?.seconds ?? 0) || (span>=600 && was<600) {
                let reason=queues?.lines.first{$0.id==id}?.cause.rawValue
                    ?? (m.onSite != nil ? "access":m.model?.rawValue ?? "agent \(m.kind)")
                let row=Blockage(id:id,road:m.road,point:position,seconds:span,reason:reason)
                if span>(peak?.seconds ?? 0) {peak=row}
                if span>=600 && was<600 {episodes600+=1;new.append(row)}
            }
        }
        peak600=max(peak600,now600)
        previous=next;timestamp=time
        return new
    }
    private var timestamp:Double=0
}

struct WorkingSetAudit {
    var dailyMiB=[Double]()
    mutating func record(bytes:UInt64){dailyMiB.append(Double(bytes)/1_048_576)}
    /// Fit the second half only, after initial asset residency and demand growth.
    var trend:String {
        let window=dailyMiB.suffix(dailyMiB.count/2)
        guard window.count>=4 else{return "RSS trend pending"}
        let x=Double(window.count-1)/2,mean=window.reduce(0,+)/Double(window.count)
        var xy=0.0,xx=0.0
        for (i,value) in window.enumerated() {
            let dt=Double(i)-x
            xy+=dt*(value-mean);xx+=dt*dt
        }
        return String(format:"RSS last %d days %.1f…%.1f MiB, %.3f MiB/day slope",window.count,window.min() ?? 0,window.max() ?? 0,xy/xx)
    }
}
