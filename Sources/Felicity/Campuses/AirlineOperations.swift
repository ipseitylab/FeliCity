import Foundation
import simd

extension Airfield {
    mutating func operate(_ active:[Lot],town:Town,at clock:Double,book:inout CivicJournal) {
        prepare(active,town:town)
        disembark(at:clock,hour:town.hour)
        aircraft.removeAll{clock-$0.began>=Double($0.length) || clock<$0.began}
        let assigned=parkingPlan()
        var reservations=aircraft.map(MovementSlot.init)
        let frozen=town.environment.state == .blizzard || town.environment.state == .thunderstorm
        let links=(town.gateways ?? []).filter{$0.mode == .airCorridor && $0.enabled}
        var rotations=[Int:Int]()
        lastGate=cargo.flatMap{id in links.first(where:{$0.terminal==id})?.id}
        let freightSites=cargoSites
        loading=town.exchange.incoming.reduce(0){sum,f in
            guard let w=f.air,freightSites.contains(w.terminal),w.stage == .overseas || w.stage == .exportShed else{return sum}
            return sum+f.amount
        }
        for line in carriers where line.enabled && !line.type.cargo {
            rotations[line.id]=max(0,line.fleet-aircraft.filter{$0.carrier==line.id}.count)
        }
        // When several lines share one taxiway, give the next free slot
        // to the longest-waiting service. Keep stable IDs and UI order.
        let departures=carriers.indices.sorted{a,b in
            let x=carriers[a].lastHour ?? -1,y=carriers[b].lastHour ?? -1
            return x==y ? carriers[a].id<carriers[b].id:x<y
        }
        for i in departures {
            var line=carriers[i]
            if !line.enabled {continue}
            let rent=Int64(line.fleet)*line.type.cost/470
            book.extra+=rent*24;line.expenses+=rent
            defer {carriers[i]=line}
            let terminal=assignedTerminal(line)
            let open=links.filter{$0.terminal==terminal && $0.limit>0 && ($0.export || $0.inbound)}
            if let id=line.corridor,!open.contains(where:{$0.id==id}) {continue}
            if line.type.cargo && open.isEmpty {continue}
            guard issue(line)==nil,clock.isFinite else{continue}
            let cadence=max(2,line.interval/max(1,line.fleet))
            if let last=line.lastHour,town.hour-last<cadence {continue}
            if !line.type.cargo && rotations[line.id]==0 {continue}
            if frozen {
                if town.hour%cadence==0 {cancelled+=1}
                continue
            }
            let limit=line.type.cargo ? line.type.capacity:min(line.type.capacity,counters?.remaining(terminal) ?? 0)
            guard limit>0 else{counters?.blocked+=1;continue}
            let freightBatch=line.type.cargo ? terminal.map{town.exchange.airBookings($0,for:line,connections:open)}:nil
            let corridor=links.first{$0.id==line.corridor}
            let outbound = !line.type.cargo && corridor?.export != false
            let inbound = !line.type.cargo && corridor?.inbound != false
            let leaving:[DepartureCard]
            if outbound {
                let roster=migration?.queue ?? []
                leaving=Array(roster.lazy.filter{$0.terminal==nil || $0.terminal==terminal}.prefix(limit/4))
            }else{leaving=[]}
            let arriving=inbound ? applicants(in:town,for:line,limit:limit):0
            let carried=freightBatch?.total ?? (outbound ? min(limit-leaving.count,line.queued):0)
            // Regional flights carry connecting passengers as well as locally
            // sold tickets. Freight is sourced only from cleared waybills.
            let connection = !outbound ? 0:min(limit-carried-leaving.count,max(0,(town.market.guests/9+level*7+(hotel ? 14:0))*max(0,19_000-line.price)/14000))
            guard carried+connection+arriving+leaving.count>0 else{continue}
            guard var flight=safeDeparture(line,at:clock,assigned:assigned,slots:reservations) else{
                counters?.blocked+=1;continue
            }
            reservations.append(MovementSlot(flight))
            counters?.runwayUse[flight.ground.strip,default:0]+=1
            if let gate=terminal,!line.type.cargo {
                let departing=carried+connection+leaving.count
                counters?.checked[gate,default:0]+=departing
                if counters?.gates[flight.ground.stand] != gate {
                    counters?.remote+=departing
                    let bus=Int64((departing+49)/50)*1800
                    line.expenses+=bus;book.extra+=bus*24
                }
                flight.cabin=FlightCabin(terminal:gate,leaving:leaving.map(\.actor),arriving:arriving,other:carried+connection)
                if !leaving.isEmpty {
                    let cleared=Set(leaving.map(\.actor))
                    migration?.queue.removeAll{cleared.contains($0.actor)}
                }
            }
            flight.load=freightBatch
            aircraft.append(flight);line.departed+=1;line.lastHour=town.hour
            line.lastOut=freightBatch?.outgoing ?? (carried+connection+leaving.count)
            line.lastIn=freightBatch?.incoming ?? arriving
            line.mostRecent=carried+connection+leaving.count;line.total+=line.mostRecent
            if line.type.cargo {loading-=carried;freight+=carried}
            else {line.queued-=carried;passengers+=line.mostRecent}
            let sold=Int64(line.type.cargo ? carried:connection+leaving.count+arriving)*Int64(line.price)
            book.collections+=sold*24;line.sales+=sold
            let operating=line.type.cost*Int64(400+line.sector)/1040*Int64(hangar ? 91:108)/100
            book.extra+=operating*24;line.expenses+=operating
        }
        book.upkeep+=pavements.reduce(0){$0+$1.cost/870}
    }
}
