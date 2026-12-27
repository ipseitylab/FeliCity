import Foundation

/// A row represents the next leg after this stop, in travel order. The
/// occupancy already includes alighting and re-use of the released places.
struct StationVisit:Equatable,Identifiable {
    var id:RunKey
    var departure:Int64
    var destination:Int
    var boarded,alighted,aboard,seats:Int
    var left:Int {max(0,seats-aboard)}
    var time:String {
        let minutes=(departure%86400)/60
        return String(format:"%02d:%02d",Int(minutes/60),Int(minutes%60))
    }
}

extension Line {
    func board(stop:Int,hour:Int,calendar:CityCalendar,calls:[StationCall],limit:Int=3)->[StationVisit] {
        guard enabled && intact && seatCount>0,let schedule=dispatches,schedule.interval>0,
              let k=schedule.stopIDs.firstIndex(of:stop),schedule.arrivals.indices.contains(k),limit>0 else{return []}
        let now=Int64(hour)*3600+Int64(calendar.within/CityCalendar.ticksPerSecond)
        let every=Int64(schedule.interval)
        var visits=[StationVisit]()
        let records=calls.filter{$0.line==id && $0.stop==k}
        for back in [false,true] where runs(back:back) {
            let goal=back ? 0:schedule.stopIDs.count-1
            if k==goal {continue}
            let offset=Int64((back ? schedule.journey-schedule.arrivals[k]:schedule.arrivals[k]).rounded())
            let first=Int64(phase(schedule,back:back))
            var starts=Set<Int64>()
            if schedule.finishing != true {
                var s=max(0,(now-first-offset+every-1)/every)*every+first
                // At opening, a downstream stop can be many headways from the
                // terminal. Closed hours before now don't count as departures.
                while starts.count<limit {
                    if operating(Int(s/3600)){starts.insert(s)}
                    else if s>=now {break}
                    s+=every
                }
            }
            for c in records where (c.back==1)==back && c.start+offset>=now {starts.insert(c.start)}
            for s in starts.sorted().prefix(limit) {
                let row=records.first{($0.back==1)==back && $0.start==s}
                let key=RunKey(line:Int32(id),back:back ? 1:0,start:s)
                visits.append(.init(id:key,departure:s+offset,destination:schedule.stopIDs[goal],
                                boarded:Int(row?.boarded ?? 0),alighted:Int(row?.alighted ?? 0),
                                aboard:Int(row?.aboard ?? 0),seats:seatCount))
            }
        }
        visits.sort{a,b in a.departure==b.departure ? a.id.back<b.id.back:a.departure<b.departure}
        return Array(visits.prefix(limit))
    }
}

