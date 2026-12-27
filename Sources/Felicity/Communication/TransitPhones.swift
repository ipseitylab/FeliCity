import Foundation
import simd

import CivicCore

extension FelRadioRide {
    var validRide:Bool {
        if line==0 {return start==0 && board==0 && off==0 && wait==0}
        return line>0 && (-100_000_000...100_000_000).contains(start) &&
            wait<=4500 && board<32 && off<32 && board != off
    }
}

/// Track one handset through access, a platform, one or two booked runs,
/// and the walk from the last stop. Share the track sample among everyone
/// on board. Train render instances never add passengers.
struct TransitPhones {
    private struct Place {
        let center:V2
        let loss:Float
        let limit:Int
        var count:Int
    }
    private struct Gate:Hashable {
        let run:RunKey
        let stop:Int32
    }
    private let lines:[Int32:Line]
    private let second:Int
    private var trains=[RunKey:Place]()
    private var platforms=[Gate:Place]()
    private var running=[RunKey]()
    private var waiting=[Gate]()

    init(_ town:Town,second:Int) {
        self.second=second
        guard let calls=town.calls,!calls.isEmpty else{lines=[:];return}
        lines=Dictionary(town.lines.map{(Int32($0.id),$0)},uniquingKeysWith:{a,_ in a})
        let base=Int64(town.hour)*3600
        for c in calls {
            let j=Int(c.stop),back=c.back != 0
            guard let line=lines[c.line],line.enabled,line.brokenRoute != true,
                  let table=line.dispatches,table.stopIDs.indices.contains(j),table.arrivals.indices.contains(j) else{continue}
            let k=table.stopIDs[j]
            guard line.stops.indices.contains(k) else{continue}
            let run=RunKey(line:c.line,back:c.back,start:c.start-base)
            let elapsed=Float(Int64(second)-run.start)
            let at=back ? table.journey-table.arrivals[j]:table.arrivals[j]
            let station=line.route.flatMap{$0.stops.indices.contains(k) ? town.metro?.stations[$0.stops[k]]:nil}
            if station?.closed==true {continue}
            let underground=station?.tier.underground ?? (line.mode == .subway)
            if elapsed<at,c.boarded>0 {
                // Regional tickets lack individual gate times. Spread their
                // arrivals over the headway. Locals use actual route waits.
                let span=clamp(0.5*Float(table.interval),12,1200)
                let external=Int(ceil(Float(c.regionalBoarded)*max(0,1-(at-elapsed)/span)))
                let gate=Gate(run:run,stop:c.stop)
                waiting.append(gate)
                platforms[gate]=Place(center:station?.home ?? line.stops[k],loss:underground ? 0.69:1,
                                      limit:Int(c.boarded),count:external)
            }
            let next=back ? j-1:j+1
            guard c.aboard>0,elapsed>=at,table.arrivals.indices.contains(next),
                  table.stopIDs.indices.contains(next) else{continue}
            let end=back ? table.journey-table.arrivals[next]:table.arrivals[next]
            guard elapsed<end,line.stops.indices.contains(table.stopIDs[next]) else{continue}
            let p=line.phonePosition(from:k,to:table.stopIDs[next],fraction:(elapsed-at)/(end-at),rail:town.metro)
            let loss:Float=underground ? (station?.tier == .deepBore ? 0.21:0.34):1
            running.append(run)
            trains[run]=Place(center:p,loss:loss,limit:Int(c.aboard),count:Int(c.regionalAboard))
        }
    }

    /// nil means the handset has been placed on a train or a platform.
    mutating func street(_ trip:FelRadioTrip,from:V2,to:V2,now:Int)->V2? {
        var p=from
        var time=Float(trip.depart)
        let t=Float(now)
        func walk(_ end:V2,_ arrival:Float)->V2 {
            lerp(p,end,clamp((t-time)/max(1,arrival-time),0,1))
        }
        for i in 0..<(trip.second.line>0 ? 2:1) {
            let leg=i==0 ? trip.first:trip.second
            let a=Int(leg.board),b=Int(leg.off),back=a>b
            guard let line=lines[leg.line],line.enabled,line.brokenRoute != true,
                  let table=line.dispatches,table.arrivals.indices.contains(max(a,b)),
                  table.stopIDs.indices.contains(max(a,b)),line.stops.indices.contains(table.stopIDs[a]),
                  line.stops.indices.contains(table.stopIDs[b]) else{break}
            let start=Float(leg.start)
            let on=start+(back ? table.journey-table.arrivals[a]:table.arrivals[a])
            let off=start+(back ? table.journey-table.arrivals[b]:table.arrivals[b])
            let stop=line.stops[table.stopIDs[a]]
            if t<on-Float(leg.wait) {return walk(stop,on-Float(leg.wait))}
            let run=RunKey(line:leg.line,back:back ? 1:0,start:Int64(Int(leg.start)+second-now))
            if t<on {
                let key=Gate(run:run,stop:Int32(a))
                guard let gate=platforms[key],gate.count<gate.limit else{return stop}
                platforms[key]?.count+=1
                return nil
            }
            if t<off {
                guard let car=trains[run],car.count<car.limit else{return stop}
                trains[run]?.count+=1
                return nil
            }
            p=line.stops[table.stopIDs[b]]
            time=off
        }
        return walk(to,Float(trip.finish))
    }

    func apply(to demand:inout MobileDemand) {
        // Manifest order keeps proportional slot rounding stable on reload.
        for key in running {
            guard let g=trains[key] else{continue}
            demand.add(g.count,at:g.center,group:.passengers,kbps:2200,penetration:g.loss)
        }
        for key in waiting {
            guard let g=platforms[key] else{continue}
            demand.add(g.count,at:g.center,group:.platform,kbps:2660,penetration:g.loss)
        }
    }
}

extension Line {
    func phonePosition(from a:Int,to b:Int,fraction:Float,rail:Railway?)->V2 {
        let straight=lerp(stops[a],stops[b],fraction)
        guard let route,let rail,a != b,min(a,b)>=0,max(a,b)<=route.links.count else{return straight}
        let span=min(a,b)..<max(a,b)
        var offset=legLength(span,rail:rail)*(a<b ? fraction:1-fraction)
        for j in span {
            let key=route.links[j]
            guard let track=rail.tracks[abs(key)] else{return straight}
            if offset<=track.distance || j==span.upperBound-1 {
                return track.sample(at:key>0 ? offset:track.distance-offset).0.plane
            }
            offset-=track.distance
        }
        return straight
    }
}
