import Foundation
import simd

struct CargoReceipt:Codable,Sendable,Equatable {
    var order:Int
    var vehicle:Int
    var returned:Bool
    var rail:Bool?
}
extension Commerce {
    mutating func service(_ responses:[CargoReceipt],moving:[Move]){
        if incoming.isEmpty{return}
        var drivers=[Int:(id:Int,fraction:Float)]()
        for car in moving {
            if let d=car.driver,let cargo=d.cargoID {
                let fraction=clamp(car.distance/max(0.1,car.length),0,1)
                drivers[cargo]=(d.id,fraction)
                for other in d.wagons?.waybills ?? [] {drivers[other]=(d.id,fraction)}
            }
        }
        var events=[Int:CargoReceipt]()
        for answer in responses{events[answer.order]=answer}
        for i in incoming.indices where incoming[i].status == .hauling {
            guard let serial=incoming[i].serial else{continue}
            if let response=events[serial],response.vehicle==incoming[i].vehicle {
                incoming[i].state=response.returned ? .held:.received
                incoming[i].progress=response.returned ? 0:1
                incoming[i].vehicle=nil
                if response.returned {incoming[i].journey=nil}
            }else if let current=drivers[serial],current.id==incoming[i].vehicle {
                incoming[i].progress=current.fraction
            }else{
                incoming[i].vehicle=nil;incoming[i].state = .held;incoming[i].journey=nil
            }
        }
    }
    mutating func invalidatePaths(){
        for i in incoming.indices where incoming[i].status != .received {incoming[i].journey=nil}
    }
}
extension Traffic {
    mutating func postFreight(_ town:inout Town) {
        if let receipts=cargoReceipts,town.harbor != nil,receipts.contains(where:{$0.rail==true}) {
            var tickets=[Int:Int]()
            for r in receipts where r.rail==true && !r.returned {tickets[r.order]=r.vehicle}
            var signed=0
            for f in town.exchange.incoming where f.sea != nil && f.status == .hauling {
                if let id=f.serial,let v=f.vehicle,tickets[id]==v {signed+=f.amount}
            }
            town.harbor?.records.railFreight+=signed
        }
        town.exchange.service(cargoReceipts ?? [],moving:running)
        cargoReceipts=nil
    }
    /// Detailed trucks hold the very same manifest that was removed from the
    /// supplier. Their invoice cannot settle until the receiving dock signs.
    mutating func freight(_ town:inout Town,graph g:StreetGraph,locations:[Int:Int],closures:Set<Int>,seed:Bool,land:Land?=nil,people:Population?=nil) {
        let used=running.reduce(0){$0+($1.driver?.cargoID != nil ? 1:0)}
        var budget=min(seed ? 20:4,min(Self.cap-running.count,72-used))
        if budget<=0 {return}
        let access=g.policies(town)
        let entries=town.exchange.incoming
        if entries.isEmpty {return}
        let sites=Dictionary(uniqueKeysWithValues:town.lots.indices.map{(town.lots[$0].id,$0)})
        var pending=[(index:Int,vehicle:Int)]()
        let entriesByID=Dictionary(uniqueKeysWithValues:(town.gateways ?? []).map{($0.id,$0)})
        // Reserve a small share of detailed haulage for real cross-border
        // orders. Most long consignments still use the regional ETA model.
        let outside=running.lazy.filter{$0.driver?.cargoID != nil && ($0.origin==0 || $0.destination==0)}.count
        var longHaul=outside<4 ? 1:0
        pending=railTransfer(town,graph:g,sites:sites,gates:entriesByID,closures:closures,quota:budget)
        budget-=Set(pending.map(\.vehicle)).count
        let trains=Set(pending.map(\.index))
        var operators=assignedPeople
        var attempts=0
        for i in entries.indices {
            let f=entries[i]
            if budget<=0 {break}
            if trains.contains(i) || f.status != .loading || f.sea?.offshore==true || f.air?.stage.waitsForAircraft==true || f.item.digital || f.vehicle != nil {continue}
            guard let id=f.serial else{continue}
            let terminal=f.port.flatMap{entriesByID[$0]}.flatMap{link in link.terminal.flatMap{locations[$0]} ?? link.node(g)}
            let a=f.source==0 ? terminal:locations[f.source],b=f.destination==0 ? terminal:locations[f.destination]
            guard let source=a,let target=b,source != target else{continue}
            let distant=(f.journey?.metres ?? 0)>(seed ? 2300:1400)
            if distant {
                guard longHaul>0,let key=f.port,let gate=entriesByID[key],gate.mode == .highwayGate,
                      gate.limit>0,let terminal,g.roadGates.contains(terminal),
                      (f.source==0 && gate.inbound || f.destination==0 && gate.export) else{continue}
                longHaul-=1
            }
            attempts+=1
            if attempts>12 {break}
            let business=sites[f.source].map{town.lots[$0]}
            let employee=business.flatMap{people?.localOperator($0,seed:id,busy:operators)}
            if let people,!people.isEmpty,business != nil && employee==nil {continue}
            let duty:FleetDuty=(business?.kind == .postHub || (business?.duties.contains(.logisticsDuty)==true &&
                f.amount>12 && [.smartphone,.microchip,.electronics,.textiles,.furniture,.medicine,.paper].contains(f.item))) ? .logisticsDuty:.freightDuty
            let pool=town.models(duty,at:business)
            let eligible=pool.filter{$0.carrying>=f.amount && access.legal([f.journey],for:.freight,power:$0.power)}
            guard let model=VehicleModel.choose(eligible,seed:id &* 331 &+ f.source) else{continue}
            var profile=TravelProfile(user:.freightTruck,stock:model,driverID:id,clock:simulationTime)
            let gateLot=f.port.flatMap{entriesByID[$0]?.terminal}.flatMap{sites[$0]}.map{town.lots[$0]}
            let from=business.map{g.curb($0,at:source,leaving:true,parking:true)} ?? gateLot?.curbPoint
            let to=sites[f.destination].map{g.curb(town.lots[$0],at:target,leaving:false)} ?? gateLot?.curbPoint
            let exit=sites[f.destination].map{g.curb(town.lots[$0],at:target,leaving:true)} ?? gateLot?.curbPoint
            guard access.restrict(&profile,mode:.freight,power:model.power),
                  var trip=g.curbTrip(source,target,from:from,to:to,profile:profile,town:town,usage:counts,closed:closures) else{continue}
            if let business,let yard=PropertyDrive(business,along:g,land:land),!yard.layout.visibleParking {
                trip.leave(yard,slot:0)
            }
            if let k=sites[f.destination],let yard=PropertyDrive(town.lots[k],along:g,land:land),!yard.layout.visibleParking {
                if let back=g.curbTrip(target,source,from:exit,to:from,profile:profile,town:town,usage:counts,closed:closures),
                   trip.points.count+back.points.count<7970 {
                    trip.call(back,at:town.lots[k],model:model,along:g,land:land)
                    if let business,let depot=PropertyDrive(business,along:g,land:land),!depot.layout.visibleParking {
                        trip.enter(depot,slot:0)
                    }
                }else{trip.enter(yard,slot:0)}
            }
            if add(trip,origin:f.source,to:f.destination,kind:1,rate:10,color:model.rgb(id,paint:duty.paint),shipment:id,model:model,look:duty.paint),let vehicle=running.last?.driver?.id {
                if let employee {operators.insert(employee);running[running.count-1].driver?.operatorID=employee}
                pending.append((i,vehicle))
                budget-=1
                if budget<=0 {break}
            }
        }
        for (index,vehicle) in pending {
            town.exchange.incoming[index].vehicle=vehicle;town.exchange.incoming[index].state = .hauling
        }
    }
}
