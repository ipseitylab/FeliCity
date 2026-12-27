import Foundation
import simd
import CivicCore
import FelicityContracts

struct RegionalCount:Codable,Sendable,Equatable {
    var arrivals=0,departures=0,waiting=0
    var revenue:Int64=0
    var valid:Bool {
        min(arrivals,departures,waiting)>=0 && max(arrivals,departures,waiting)<1_000_000 && (0...4_000_000_000).contains(revenue)
    }
}

extension Railway {
    /// A reused corridor gets one quota, even when several services share its platforms.
    func outsideLinks(_ existing:[OutsideLink])throws->[OutsideLink] {
        var gates=existing
        for station in stations.values.sorted(by:{$0.id<$1.id}) where station.border != nil {
            if gates.contains(where:{$0.railGate==station.id}){continue}
            guard let span=tracks.values.first(where:{$0.b==station.id}),let p=span.path.first,
                  gates.count<128 else{throw Violation("capacity")}
            let step=max(1,(span.path.count+60)/61)
            var corridor=stride(from:span.path.count-1,to:0,by:-step).map{span.path[$0].plane}
            corridor.append(p.plane)
            let id=(gates.map(\.id).max() ?? 0)+1
            let gate=OutsideLink(id:id,mode:.passengerRail,road:0,far:true,corridor:corridor,railGate:station.id)
            guard gate.valid else{throw Violation("badMetro")}
            gates.append(gate)
        }
        return gates
    }
}
extension Town {
    func verifyRailLinks()throws {
        let gates=(gateways ?? []).compactMap(\.railGate)
        let endpoints=Set(rapid.stations.values.filter{$0.border != nil}.map(\.id))
        guard gates.count==endpoints.count,Set(gates)==endpoints else{throw Violation("badMetro")}
    }
    /// Regional passengers use the same per-run, per-direction segment ledger as local
    /// passengers. Local bookings already made by the simulation have priority. This also
    /// carries reservations across an hour boundary without duplicating revenue.
    mutating func boardRegional(_ state:inout Meeting)throws {
        guard let rail=metro,var links=gateways,links.contains(where:{$0.railGate != nil}) else{return}
        var gates=[Int:Int]()
        for j in links.indices {
            guard let key=links[j].railGate else{continue}
            gates[key]=j;links[j].lastIn=0;links[j].lastOut=0
        }
        var lookup=[RunKey:[Int:Int]]()
        for (i,call) in state.calls.enumerated() {
            let run=RunKey(line:call.line,back:call.back,start:call.start)
            lookup[run,default:[:]][Int(call.stop)]=i
        }
        let offered=regionalDemand()
        let now=hour*3600
        for i in lines.indices {
            let line=lines[i]
            guard let route=line.route,route.stops.contains(where:{gates[$0] != nil}) else{continue}
            lines[i].interchange=RegionalCount()
            guard let table=line.dispatches,table.finishing != true,table.hour==hour,table.interval>0,line.seatCount>0 else{continue}
            let stops=table.stopIDs.map{route.stops[$0]}
            let local=stops.indices.filter{rail.stations[stops[$0]]?.border==nil}
            guard !local.isEmpty else{continue}
            var stats=state.stops[line.id] ?? []
            while stats.count<stops.count {stats.append(Ridership())}
            var flow=RegionalCount()
            for edge in [0,stops.count-1] {
                guard let key=gates[stops[edge]],links[key].enabled else{continue}
                let quota=links[key].capacity*ExternalMode.passengerRail.throughput/100
                for inbound in [true,false] {
                    guard inbound ? links[key].inbound:links[key].export else{continue}
                    let used=inbound ? links[key].lastIn:links[key].lastOut
                    let demand=offered.request(line,inbound:inbound,hub:stops[edge])
                    let total=max(0,min(quota,demand)-used)
                    if total==0 {continue}
                    let reverse=inbound ? edge>0:edge==0
                    let delta=reverse ? -1:1
                    let every=table.interval
                    let shift=line.phase(table,back:reverse)
                    let first=(now-shift+every-1)/every*every+shift
                    let count=max(0,(now+3599-first+every)/every)
                    var queued=0
                    for k in 0..<count {
                        let start=first+k*every
                        let town=local[(hour+line.id+stops[edge]+k)%local.count]
                        let a=inbound ? edge:town,b=inbound ? town:edge
                        let run=RunKey(line:Int32(line.id),back:reverse ? 1:0,start:Int64(start))
                        let segment=stride(from:a,to:b,by:delta)
                        var left=line.seatCount
                        for s in segment {
                            if let index=lookup[run]?[s] {left=min(left,line.seatCount-Int(state.calls[index].aboard))}
                        }
                        queued+=total*(k+1)/count-total*k/count
                        let riders=max(0,min(left,queued))
                        guard riders>0 else{continue}
                        queued-=riders
                        let fare=Int64(riders)*Int64(line.fare)
                        flow.revenue+=fare
                        if inbound {flow.arrivals+=riders;links[key].lastIn+=riders}
                        else{flow.departures+=riders;links[key].lastOut+=riders}
                        stats[a].board+=riders;stats[a].receipts+=fare;stats[b].off+=riders
                        for s in stride(from:a,through:b,by:delta) {
                            let ix:Int
                            if let index=lookup[run]?[s] {ix=index}
                            else {
                                guard state.calls.count<1_048_576 else{throw Violation("capacity")}
                                ix=state.calls.count
                                lookup[run,default:[:]][s]=ix
                                state.calls.append(StationCall(FelCall(start:run.start,line:run.line,back:run.back,stop:Int32(s),
                                                                       boarded:0,alighted:0,aboard:0,changing:0,waited:0,earned:0,spare:0)))
                            }
                            if s==a {
                                state.calls[ix].boarded+=Int32(riders)
                                state.calls[ix].regionalBoarded+=Int32(riders)
                                state.calls[ix].earned=Int32(clamping:Int64(state.calls[ix].earned)+fare)
                            }
                            if s==b {state.calls[ix].alighted+=Int32(riders)}
                            else {
                                state.calls[ix].aboard+=Int32(riders)
                                state.calls[ix].regionalAboard+=Int32(riders)
                                stats[s].volume+=riders
                                stats[s].peak=max(stats[s].peak,Int(state.calls[ix].aboard))
                            }
                        }
                    }
                    flow.waiting+=count==0 ? total:queued
                }
            }
            lines[i].interchange=flow;state.stops[line.id]=stats
            roadIncome+=flow.revenue
        }
        gateways=links
    }
    private func regionalDemand()->RailMarket {
        RailMarket(h:hour%24,residents:population,jobs:employed,visitors:market.guests,attendance:market.attendance)
    }
}
private struct RailMarket {
    let h,residents,jobs,visitors,attendance:Int
    func request(_ line:Line,inbound:Bool,hub:Int)->Int {
        let morning=(6...9).contains(h),evening=(16...19).contains(h)
        let commuter=line.body == .commuter
        let intensity:Float
        if h<5 || h>22 {intensity=0.08}
        else if commuter && (inbound ? morning:evening){intensity=2.35}
        else if commuter && (morning || evening){intensity=0.82}
        else if morning || evening {intensity=1.38}
        else{intensity=commuter ? 0.53:0.94}
        let area=commuter ? (inbound ? jobs:residents/2):residents/3+visitors
        let event=(inbound ? (16...18):(20...22)).contains(h) ? attendance/7:0
        let possible=min(4800,area/84+event+min(42,residents/32))
        let fareFactor=clamp(1.21-Float(line.fare)/2400,0.31,1.16)
        return Int((Float(possible)*intensity*fareFactor*(0.84+hashF(hub*67+h)*0.31)).rounded())
    }
}

