import Foundation
import simd
import FelicityContracts

extension Lot {
    /// Only these transfers occupy finite places at the receiving facility.
    /// Cremation, for example, does not require a vacant burial plot.
    func availableIntake(for task:CallKind)->Int? {
        switch task {
        case .deathcare where kind == .cemetery:return max(0,beds-Int(desk.buried))
        case .evacuate:return max(0,beds-desk.sheltered)
        case .detaineeVan,.reentry:return max(0,beds-desk.custody)
        default:return nil
        }
    }
}

struct ResponsePool {
    struct Base {
        let index:Int
        let address:Int
        let district:Int
        let center:V2
        let serves:Set<Int>
        var shifts:[Float]
        var offDuty:Bool
        var smart:Bool
        var intake=[CallKind:Int]()
        var pads=[Int]()
        var pool=[CallKind:[VehicleModel]]()
    }
    struct Assignment {
        var base:Int,shift:Int
        var kind:CallKind
        var outbound:HaulPath?,inbound:HaulPath?
        var time:Float,cost:Float
        var model:VehicleModel,pad:Int?
    }
    var bases=[Base]()
    var providers=[CallKind:[Int]]()
    var locations=[Int:Int]()
    var emergency:CarrierIndex.Table?
    var civil:CarrierIndex.Table?
    let open:ServiceRoads
    let emergencyRoads:ServiceRoads
    let graph:StreetGraph
    let weather:Environment
    let hour:Int
    let fleet:FleetSelection
    let restrictions:PolicyRoads
    init(_ town:Town,_ g:StreetGraph,active:[ServiceRun]) {
        graph=g;weather=town.environment;hour=town.hour;fleet=town.pool;restrictions=g.policies(town)
        open=ServiceRoads(g,town);emergencyRoads=ServiceRoads(g,town,rescue:true)
        var busy=[Int:Int](),hubs=[Int32]()
        var occupied=[Int:Set<Int>]()
        var reserved=[Int:[CallKind:Int]]()
        for trip in active {
            busy[trip.provider,default:0]+=1
            if let k=trip.landingPad {occupied[trip.provider,default:[]].insert(k)}
            reserved[trip.provider,default:[:]][trip.kind,default:0]+=trip.amount
        }
        var stationCover=town.metroWatch().policeCars
        for (i,l) in town.lots.enumerated() {
            locations[l.id]=i
            if !l.inService || l.kind.category != 3 || l.reliability<0.22 || l.born+3>town.hour {continue}
            let modes=l.operatingRoles
            let budget=town.fiscalPolicy?.service[l.kind] ?? town.budget
            let district=town.districts[l.district]
            let provision=Int(Float(l.availableVehicles*budget*district.service)*0.0001)
            let padCount=l.flightLine?.count ?? 0
            let total=padCount>0 && !modes.contains(where:{!$0.flight}) ? min(provision,padCount):provision
            var free=min(128,total-busy[l.id,default:0])
            if stationCover>0 && (l.kind == .police || l.kind == .policeHQ) {
                let reassigned=min(stationCover,max(0,free-1))
                free-=reassigned;stationCover-=reassigned
            }
            let available=(0..<padCount).filter{occupied[l.id]?.contains($0) != true}
            if modes.isEmpty || free<1 {continue}
            let key=g.corridor(l)
            let k=bases.count
            var eligible=[CallKind:[VehicleModel]]()
            var intake=[CallKind:Int]()
            for job in modes where eligible[job]==nil {
                if let free=l.availableIntake(for:job) {
                    let remaining=free-(reserved[l.id]?[job] ?? 0)
                    guard remaining>0 else{continue}
                    intake[job]=remaining
                }
                if job == .binTransfer && (l.engineer.waste == .transferStation || l.engineer.waste == .collectionDepot){continue}
                if l.civic.emergencyOnly && !job.disaster {continue}
                let options=town.models(job.duty,at:l)
                if options.isEmpty {continue}
                providers[job,default:[]].append(k)
                eligible[job]=options
            }
            if key>=0 {hubs.append(Int32(key))}
            bases.append(Base(index:i,address:key,district:l.district,center:l.center,serves:l.civic.serves,
                              shifts:Array(repeating:0,count:free),offDuty:false,smart:l.civic.upgrades.contains(.routeConsole),intake:intake,pads:available,pool:eligible))
        }
        if !hubs.isEmpty {
            civil=g.carriers.table(g,rules:town.rules,user:.serviceVan,targets:hubs)
            emergency=g.carriers.table(g,rules:town.rules,user:.rescue,targets:hubs)
        }
    }
    mutating func dispatch(_ target:DispatchTarget,lots:[Lot],number:Int)->ServiceRun? {
        var options=[(Float,Int,CallKind,Int)]()
        let secondary:CallKind?=target.task == .paramedic ? .airMedic:target.task == .fireEngine ? .airSuppression:target.task == .searchUnit ? .rescueAir:nil
        func shortList(_ task:CallKind){
            if task.flight && (weather.velocity>23 || weather.state == .thunderstorm || weather.state == .blizzard){return}
            for k in providers[task] ?? [] {
                let hub=bases[k]
                if hub.intake[task]==0 {continue}
                if task.flight && hub.pads.isEmpty {continue}
                if hub.offDuty || (hub.address<0 && !task.flight) || lots[hub.index].id==target.place {continue}
                if !hub.serves.isEmpty && !hub.serves.contains(target.district) {continue}
                let d=distance(hub.center,target.point)
                let reach=lots[hub.index].asset?.radius ?? 18000
                if !task.flight && d>7800 || task.flight && d>reach {continue}
                let distanceCost=d/(task.flight ? 41:11)
                let originPenalty:Float=(target.district==hub.district ? 0:87)+(task.flight ? 215:0)
                let score=distanceCost+originPenalty+(hub.smart ? -10:0)
                if options.count>=5 && options.last!.0<score {continue}
                guard let shift=hub.shifts.indices.min(by:{hub.shifts[$0]<hub.shifts[$1]}) else{continue}
                let count=score+hub.shifts[shift]*0.23
                if options.count>=5 && options.last!.0<count{continue}
                let pos=options.firstIndex{$0.0>count} ?? options.count
                options.insert((count,k,task,shift),at:pos)
                if options.count>5 {options.removeLast()}
            }
        }
        shortList(target.task)
        if let secondary,target.relief {shortList(secondary)}
        var winner:Assignment?
        for (score,k,kind,shift) in options {
            let hub=bases[k]
            let source=hub.address
            let air=kind.flight
            let d=distance(hub.center,target.point)
            guard let accepted=hub.pool[kind],!accepted.isEmpty else{continue}
            let pad:Int?
            let model:VehicleModel
            if air {
                guard let line=lots[hub.index].flightLine else{continue}
                var ready=[(Int,VehicleModel)]()
                for spot in hub.pads {
                    if let aircraft=line.assigned(spot,from:accepted,shift:hour/24),
                        aircraft.canDepart(weather,span:d) {ready.append((spot,aircraft))}
                }
                guard let chosen=fleet.select(kind.duty,seed:number &* 881 &+ hour &* 31 &+ hub.index,
                                               eligible:target.bestResponse(ready.map{$0.1},lots,locations)),
                      let slot=ready.first(where:{$0.1==chosen}) else{continue}
                pad=slot.0;model=slot.1
            }else{
                var choices=accepted
                if !air,kind.user != .rescue,restrictions.affected,let field=kind.duty.regulatedClass {
                    choices=choices.filter{restrictions.allows(field,$0.power,on:source) && restrictions.allows(field,$0.power,on:target.address)}
                    if choices.contains(where:{!$0.fuel}),restrictions.controlled(field,.fuelDrive) {
                        choices.removeAll{$0.fuel}
                    }
                }
                guard let selected=fleet.select(kind.duty,seed:number &* 881 &+ hour &* 31 &+ hub.index,
                                                eligible:target.bestResponse(choices,lots,locations)) else{continue}
                pad=nil;model=selected
            }
            var out:HaulPath?,back:HaulPath?
            let seconds:Float
            if air {seconds=d/model.airCruise*2+model.flightOverhead}
            else{
                let road=kind.user == .rescue ? emergencyRoads:open
                let index=kind.user == .rescue ? emergency:civil
                let fuel:UInt32=kind.user == .rescue ? 0:UInt32(kind.duty.regulatedClass?.bit(model.power) ?? 0)
                guard let forward=index?.route(source,target.address,road,fuel:fuel),
                      let returnTrip=index?.route(target.address,source,road,fuel:fuel) else{continue}
                out=forward;back=returnTrip
                let lower=Float(forward.metres+returnTrip.metres)/max(1,model.topSpeed/3.6)
                seconds=max(lower,forward.seconds+returnTrip.seconds)
            }
            let route=seconds+kind.seconds*(hub.smart ? 0.74:1)
            if hub.shifts[shift]>0 && hub.shifts[shift]+route>3600 {continue}
            let cost=route+score*0.52+(air ? 90:0)
            if winner==nil || cost<winner!.cost {
                winner=Assignment(base:k,shift:shift,kind:kind,outbound:out,inbound:back,time:route,cost:cost,model:model,pad:pad)
            }
            if seconds<135 || !kind.disaster {break}
        }
        guard let match=winner else{return nil}
        let provider=bases[match.base].index
        let eta=bases[match.base].shifts[match.shift]+match.time
        bases[match.base].shifts[match.shift]=eta
        if eta>=3460 && bases[match.base].shifts.allSatisfy({$0>=3460}){bases[match.base].offDuty=true}
        let site=lots[provider]
        var amount:Int
        switch match.kind.handler {
        case .evacuate:amount=min(target.quantity,match.model.passengerLimit)
        case .mailRoute:amount=min(target.quantity,match.model.carrying*12)
        case .postalPickup:amount=min(target.quantity,match.model.carrying*20)
        case .refuse,.binTransfer:amount=min(10_500_000,target.quantity)
        case .deathcare:amount=min(2,target.quantity)
        case .paramedic:amount=min(2,match.model.passengerLimit,target.quantity)
        case .beatCar:amount=min(3,match.model.passengerLimit,target.quantity)
        case .detaineeVan,.reentry:amount=min(7,match.model.detaineeLimit,target.quantity)
        default:amount=target.quantity
        }
        if let remaining=bases[match.base].intake[match.kind] {
            amount=min(amount,remaining)
            bases[match.base].intake[match.kind]=remaining-amount
        }
        let pad=match.pad
        if let pad {bases[match.base].pads.removeAll{$0==pad}}
        let origin=pad.map{site.landing($0,at:0).plane} ?? site.center
        return ServiceRun(id:number,kind:match.kind,provider:site.id,destination:target.place,road:target.road,
                          origin:origin,goal:target.point,start:hour,seconds:eta,amount:amount,caseID:target.incident,
                          person:target.patient,alarm:target.alarm,route:match.outbound,reverse:match.inbound,landingPad:pad,vehicle:match.model)
    }
}

extension PublicWorks {
    /// All unserved demands remain at their building or incident. There is no
    /// unbounded queue of repeated failed orders. Keys prevent duplicate vehicles.
    mutating func demands(_ t:inout Town,_ g:StreetGraph,book:inout WorksAudit)->[DispatchTarget] {
        let pending=Set(operations.map(\.key))
        let h=t.hour
        let parcels=t.lots.count
        var jobs=[DispatchTarget]();jobs.reserveCapacity(min(Self.limit,parcels/5))
        func add(_ target:DispatchTarget){
            if !pending.contains(target.key) && jobs.count<Self.limit*2 {jobs.append(target)}
        }
        let hazard=t.environment.fireRisk
        let covered=t.services?.values ?? []
        var watches=0
        for l in t.lots where l.inService && (l.kind == .police || l.kind == .policeHQ) {watches=min(128,watches+1)}
        for k in 0..<parcels {
            let i=(k+h*139)%parcels
            let l=t.lots[i]
            let cell=g.corridor(l)
            let deaths=l.settlement?.deaths ?? 0
            let sick=l.settlement?.requests ?? 0
            let green=t.eco(l.district)
            var s=l.desk
            let active=l.inService && l.born+3<=h
            if deaths>0 {s.deaths+=deaths}
            if sick>0 {s.patients+=sick;s.patientID=l.settlement?.patient ?? 0}
            let waste=Int64(l.residents*41+l.workers*l.worksWaste)*(green || l.kind == .eco ? 76:100)/100
            s.refuse+=waste;book.generated+=waste
            let service=covered.indices.contains(i) ? covered[i]:Catchment()
            let weekly=(h+l.id*17)%168
            let risk:Float=0.018+0.14*max(0,1-l.quality)+0.10*(1-service.safety)
            let cash:Float=h-s.lastBank<96 && s.lastBank>0 ? 0.54:1
            s.crime=clamp(mixF(s.crime,risk*cash*(h-s.lastPatrol<42 ? 0.52:1),0.039),0,1)
            if active && (h+l.id)%6==0 && hashF(h*7159+l.id*617)<s.crime*Float(max(1,l.residents+l.workers))*0.0008 {s.suspects+=1}
            if active && weekly%24==0 {
                s.mail+=max(0,Int(Float(l.residents+l.workers)*0.24*(1-(l.delivery?.signal ?? 0)*0.64)))
                let danger=l.ignitionChance(risk:hazard,coverage:service.fire)
                if s.fire==0 && hashF(l.id*7099+h*1729)<danger {
                    s.fire=0.178+0.149*hashF(l.id*773+h)
                }
            }
            if s.fire>0 && active && t.environment.fires?.sites.contains(where:{$0.lot==l.id && $0.burning}) != true {
                if t.structureFire(at:i,heat:s.fire)==nil {s.fire=0}
            }
            func call(_ kind:CallKind,_ n:Int,_ urgency:Int=0,person:Int=0) {
                guard n>0,l.road>0 else{return}
                add(DispatchTarget(task:kind,place:l.id,address:cell,point:l.center,district:l.district,
                                   road:l.road,quantity:n,urgency:urgency,patient:person))
            }
            if l.damaged && t.market.autoResponse {call(.searchUnit,1,31)}
            if let alert=t.market.alert,alert.until>h,l.residents>s.sheltered,distance_squared(alert.point,l.center)<alert.reach*alert.reach {
                call(.evacuate,l.residents-s.sheltered,26)
            }
            if s.patients>0 {call(.paramedic,s.patients,min(49,10+s.patients),person:s.patientID)}
            if s.deaths>0 {call(.deathcare,s.deaths,min(40,s.deaths))}
            if s.suspects>0 {call(.beatCar,s.suspects,min(32,s.suspects))}
            if watches>0,active,l.road>0,l.kind != .police,l.kind != .policeHQ,
               (l.residents+l.workers>0 || s.crime>0.058),s.lastPatrol==0 || h-s.lastPatrol>=18,
               !pending.contains(ServiceRun.key(.patrolFlight,l.id)) {
                call(.patrolFlight,1,Int(s.crime*29))
                watches-=1
            }
            if l.kind == .police || l.kind == .policeHQ {call(.detaineeVan,s.custody)}
            if l.kind == .jail || l.kind == .courthouse {call(.reentry,s.custody)}
            if l.kind == .post && s.outbox>=140 {call(.postalPickup,s.outbox)}
            if s.mail>0 && (weekly%24==0 || h-s.lastMail>54) {call(.mailRoute,s.mail,min(28,s.mail/10))}
            if (l.kind.category==1 || l.kind == .finance) && h-s.lastBank>72 && weekly%24==5 {call(.cashTransit,1)}
            if l.precinct == .plaza && h-s.lastSupplied>24 {call(.plazaVan,l.residents+l.workers)}
            let capacity=max(24000,Int(waste)*26)
            if s.refuse>=Int64(capacity) || s.refuse>9000 && weekly%24==0 {
                call(.refuse,Int(s.refuse),min(55,Int(s.refuse)/capacity))
            }
            if l.kind == .servicePoint || l.kind == .garbage && l.engineer.waste == .transferStation {
                if s.store>=3_000_000 {call(.binTransfer,Int(s.store))}
            }
            let backlog=clamp(Float(s.refuse)/Float(capacity)*0.036,0,0.52)
            let trouble=min(0.45,Float(s.deaths)*0.012+Float(s.patients)*0.012+s.crime*0.36+s.fire*0.81)
            s.availability=clamp(1-backlog-trouble,0,1)
            t.lots[i].serviceRecord=s
        }
        jobs+=t.alarms(g,pending:pending)
        // Keep dispatching outstanding care after the tow opens the lane.
        // The pending service key prevents duplicate vehicles for one case.
        for a in t.accidents ?? [] where !a.completed {
            guard a.matches(g) else{continue}
            let ward=t.jurisdiction(a.point.plane,fallback:t.watch?.zone(on:a.road,near:a.point) ?? 0)
            if !a.towed {add(DispatchTarget(task:.wrecker,place:0,address:a.corridor,point:a.point.plane,district:ward,
                         road:a.road,quantity:1,urgency:26,incident:a.id))}
            if !a.medical && a.injuries>0 {
                add(DispatchTarget(task:.paramedic,place:0,address:a.corridor,point:a.point.plane,district:ward,
                    road:a.road,quantity:a.injuries,urgency:55,patient:a.patient ?? 0,incident:a.id))
            }
        }
        for id in t.wear.keys.sorted() {
            guard let base=g.first[id],let n=g.size[id],let k=g.routing.address(base+n/2) else{continue}
            let pt=g.nodes[base+n/2].xyz.plane
            let worn=t.wear[id,default:0]>0.27,icy=t.roadIce(id)>0.28
            guard worn || icy else{continue}
            let ward=t.jurisdiction(pt,fallback:t.watch?.zone(on:id,near:g.nodes[base+n/2].xyz) ?? 0)
            if worn {
                add(DispatchTarget(task:.pavingCrew,place:0,address:k,point:pt,district:ward,road:id,quantity:n,urgency:6))
            }
            if icy {
                add(DispatchTarget(task:.gritter,place:0,address:k,point:pt,district:ward,road:id,quantity:n,urgency:12))
            }
        }
        return jobs
    }
}
