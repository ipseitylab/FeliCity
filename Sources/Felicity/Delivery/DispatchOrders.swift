import Foundation
import simd

private struct OrderPath {
    let trip:Journey
    let stop:Int
    init?(_ driver:VehicleModel,shop:Lot,to home:Lot,others:[Lot],base:Lot,street g:StreetGraph,town t:Town,
          land:Land,sky:inout UrbanSky?,time:Double,id:Int,closed:Set<Int>,survey:QueueSurvey) {
        let pickup=shop.id != base.id
        if driver.aerial {
            if sky==nil {sky=UrbanSky(t.lots,land)}
            let air=sky!
            func roof(_ site:Lot)->V3 {
                let position=site.center+perp(site.tangent)*(site.footprint.y*0.239)
                return xyz(position,site.roof(on:land)+0.51)
            }
            let a=roof(base),b=roof(shop),c=roof(home)
            if !pickup {trip=air.roundTrip(b,c,model:driver,terrain:land);stop=1;return}
            var list=[V3](),markers=Set<Int>()
            for (from,to) in [(a,b),(b,c),(c,a)] {
                let flight=air.roundTrip(from,to,model:driver,terrain:land)
                guard let index=flight.stops.first else{return nil}
                list+=flight.points[(list.isEmpty ? 0:1)...index]
                if markers.count<2 {markers.insert(list.count-1)}
            }
            let metres=zip(list,list.dropFirst()).reduce(Float.zero){$0+simd_distance($1.0,$1.1)}
            trip=Journey(points:list,roads:[],seconds:metres/driver.airCruise,stops:markers);stop=2
            return
        }
        guard let a=g.address(base),let b=g.address(shop),let c=g.address(home),b != c else{return nil}
        let large=driver.group == .largeTrucks
        let role:RoadUser=driver.roadMode ?? (large ? .freightTruck:.serviceVan)
        var profile=TravelProfile(user:role,stock:driver,driverID:id,clock:time)
        profile.avoidLanes=t.blockedLanes
        guard g.policies(t).restrict(&profile,mode:large ? .freight:.lastMile,power:driver.power) else{return nil}
        profile.occupation=survey.lanes;profile.turnDelays=survey.delays
        profile.variation=0.038
        let router=CurbRoute(g:g,t:t,closed:closed,profile:profile)
        guard !pickup || (a != b && a != c) else{return nil}
        let separate=pickup
        let first=separate ? router.drive(a,b,leaving:base,entering:shop):nil
        guard !separate || first != nil,let outbound=router.drive(b,c,leaving:shop,entering:home,after:first),let inbound=router.drive(c,separate ? a:b,leaving:home,entering:separate ? base:shop,after:outbound,returning:true) else{return nil}
        let small=driver.group == .deliveryFleet
        var route=first ?? outbound
        if separate {route.call(outbound,at:shop,model:driver,along:g,land:land)}
        var head=home,source=c,back=inbound
        for lot in others {
            guard let next=g.address(lot),next != source,let leg=router.drive(source,next,leaving:head,entering:lot,after:route),
                  let finalLeg=router.drive(next,separate ? a:b,leaving:lot,entering:separate ? base:shop,after:leg,returning:true) else{return nil}
            let delay=leg.seconds+finalLeg.seconds-back.seconds
            let limit:Float=small ? 48:121
            if delay>limit || route.points.count+leg.points.count+finalLeg.points.count>8150{return nil}
            route.call(leg,at:head,model:driver,along:g,land:land);back=finalLeg
            head=lot;source=next
        }
        route.call(back,at:head,model:driver,along:g,land:land)
        route.based(at:separate ? base:shop,along:g,land:land)
        stop=separate ? 2:1
        guard route.stops.count==stop+others.count,route.points.count<=8192 else{return nil}
        trip=route
    }
}

extension DeliveryDesk {
    mutating func send(_ market:OrderMarket,town t:Town,people:Population,traffic:inout Traffic,
                       graph g:StreetGraph,land:Land) {
        if active.isEmpty || traffic.running.count>=Traffic.cap{return}
        let closed=Set(t.incidents.keys).union(t.lift.filter{$0.value}.keys)
        var working=traffic.assignedPeople,loading=[Int:Int](),inFlight=[Int:Int](),sky:UrbanSky?
        var crews=Set<Int>()
        for car in traffic.running {
            guard let d=car.driver,d.deliveryID != nil else{continue}
            if let courier=d.courierID {working.insert(courier)}
            // The driver and vehicle stay at the original depot's expense
            // until physically home, including archived and voided tickets.
            if crews.insert(d.id).inserted {inFlight[car.origin,default:0]+=1}
        }
        var atDock=Set<Int>()
        for job in active {
            guard let key=job.vehicle,atDock.insert(key).inserted else{continue}
            if traffic.simulationTime-(job.dispatched ?? 0)<2.75 {loading[job.base,default:0]+=1}
            if crews.insert(key).inserted {inFlight[job.base,default:0]+=1}
            if job.courier>0 {working.insert(job.courier)}
        }
        let hour=t.hour
        var queues:QueueSurvey?
        var probes=0
        let due=active.indices.filter{active[$0].vehicle==nil && active[$0].ready<=hour}.sorted{a,b in
            let lhs=active[a],rhs=active[b]
            if lhs.due != rhs.due {return lhs.due<rhs.due}
            return lhs.attempted==rhs.attempted ? lhs.id<rhs.id:lhs.attempted<rhs.attempted
        }
        for i in due {
            var order=active[i]
            if order.vehicle != nil || order.ready>hour {continue}
            if probes>=21 || traffic.running.count>=Traffic.cap {break}
            order.stage = .waitingForDriver;order.attempted+=1
            defer {active[i]=order}
            guard let j=market.map[order.shop],let k=market.map[order.address],let depot=market.map[order.base] else{
                order.problem = .baseClosed;continue
            }
            let shop=t.lots[j],home=t.lots[k],base=t.lots[depot]
            let role=order.purpose.duty
            let seed=order.id &* 881 &+ order.attempted &* 313
            let ceiling=min(21,probes+4)
            var sent=false
            guard shop.inService,base.inService,base.reliability>0.18 else{order.problem = .baseClosed;continue}
            guard loading[base.id,default:0]<base.loadingBays,
                  inFlight[base.id,default:0]<base.deliveryFleetLimit else{order.problem = .crewBusy;continue}
            let all=t.models(role,at:base)
            let span=(distance(base.center,shop.center)+distance(shop.center,home.center)+distance(home.center,base.center))*0.5
            let eligible=all.filter{v in
                if !autonomous && (v == .cargoQuad || v == .deliveryBot) {return false}
                if v == .cargoQuad && (order.purpose == .oversizeParcel || order.item == .furniture || order.item == .steel || order.item == .lumber) {return false}
                return v.canDepart(t.environment,span:span)
            }
            if eligible.isEmpty {
                order.problem=all.contains(where:{$0.aerial && !$0.canDepart(t.environment,span:span)}) ? .weatherHold:.noAllowedVehicle
                continue
            }
            var candidates=eligible
            while !candidates.isEmpty && probes<ceiling {
                // One travelling robot should not tie up a scarce fleet slot
                // on a long route when a rider or a drone is available.
                let meal=order.purpose == .hotMeal
                let busy=inFlight[base.id,default:0]+1>=base.deliveryFleetLimit
                let flight=meal && candidates.contains(.cargoQuad) &&
                    (order.attempted>2 || busy || span>360)
                let choices=meal && span>215 && candidates.count>1 ? candidates.filter{$0 != .deliveryBot}:candidates
                guard let model=flight ? .cargoQuad:VehicleModel.choose(choices,seed:seed) else{break}
                candidates.removeAll{$0==model}
                var courier=0
                let automatic=model == .deliveryBot || model == .cargoQuad
                if !automatic {
                    courier=people.localOperator(base,seed:seed,busy:working,exclude:order.buyer) ?? 0
                    if courier==0 {order.problem = .noDriver;continue}
                }
                var manifest=DispatchGroup(i,home:home,model:model,orders:active,town:t,market:market,courier:courier)
                if queues==nil {queues=QueueSurvey(traffic.running)}
                var itinerary:OrderPath?
                repeat {
                    probes+=1
                    itinerary=OrderPath(model,shop:shop,to:home,others:manifest.drops.dropFirst().map(\.lot),
                                      base:base,street:g,town:t,land:land,sky:&sky,time:traffic.simulationTime,
                                      id:order.id,closed:closed,survey:queues!)
                    if itinerary != nil || manifest.drops.count==1 || probes>=ceiling {break}
                    manifest.drops.removeLast()
                }while true
                guard let path=itinerary else{
                    order.problem = .notOnNetwork;continue
                }
                let speed=model.aerial ? model.airCruise:min(model.topSpeed/3.6,model.group == .largeTrucks ? 10.3:12.8)
                guard traffic.add(path.trip,origin:base.id,to:home.id,kind:model.vehicleIndex,rate:speed,
                                  color:role.paint.color,model:model,look:role.paint) else{
                    order.problem = .curbBlocked;continue
                }
                let index=traffic.running.count-1
                traffic.running[index].driver?.deliveryID=order.id
                traffic.running[index].driver?.courierID=courier>0 ? courier:nil
                traffic.running[index].driver?.unloading=path.stop
                let vehicle=traffic.running[index].driver?.id
                let started=traffic.simulationTime
                var packages=[Consignment]()
                for (n,stop) in manifest.drops.enumerated() {
                    for key in stop.items {
                        var part=key==i ? order:active[key]
                        part.courier=courier;part.vehicle=vehicle;part.model=model
                        part.dropNumber=n+1;part.routeStops=manifest.drops.count
                        part.problem=nil;part.dispatched=started
                        part.stage=path.stop==1 ? .leavingShop:.collecting
                        if key==i{order=part}
                        else{
                            part.attempted+=1;active[key]=part
                            packages.append(Consignment(order:part.id,stop:path.stop+n))
                        }
                    }
                }
                if !packages.isEmpty {traffic.running[index].driver?.consignments=packages}
                if courier != 0 {working.insert(courier)}
                loading[base.id,default:0]+=1;inFlight[base.id,default:0]+=1
                sent=true;break
            }
            if !sent {balance.delayed+=1}
        }
    }
}
extension City {
    mutating func serveOrders(_ graph:StreetGraph,generate:Bool=true){
        if people.isEmpty && town.orders?.active.isEmpty != false {return}
        var book=town.couriers
        let market=OrderMarket(town,graph:graph,vehicles:traffic.running)
        if generate {book.request(market,town:&town,people:people)}
        book.send(market,town:town,people:people,traffic:&traffic,graph:graph,land:land)
        town.orders=book
    }
}
