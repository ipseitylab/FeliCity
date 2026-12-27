import Foundation
import simd
import FelicityContracts

extension City {
    mutating func departments(_ graph:StreetGraph,book:inout CivicJournal)throws{
        let damage=town.lots.reduce(0){$0+($1.damaged ? 1:0)}
        var office=town.publicWorks ?? PublicWorks()
        let report=try office.process(&town,network:graph,people:&people,vehicles:traffic.running,
                                          receipts:traffic.reports ?? [])
        traffic.reports=nil
        let current=Set(office.operations.compactMap{$0.truck != nil ? $0.id:nil})
        if traffic.running.contains(where:{$0.driver?.taskID.map{!current.contains($0)} ?? false}) {
            traffic.running.removeAll{$0.driver?.taskID.map{!current.contains($0)} ?? false}
        }
        town.publicWorks=office
        book.extra+=report.expense*24;book.collections+=report.income*24
        if report.protected>0 || damage != town.lots.reduce(0,{$0+($1.damaged ? 1:0)}) {book.newStructures=true}
        if let alert=town.market.alert,alert.until<=town.hour {town.market.alert=nil}
    }
    mutating func deploy(_ graph:StreetGraph) {
        guard let works=town.publicWorks,works.enabled,!works.operations.isEmpty else{return}
        let active=traffic.running.reduce(0){$0+($1.driver?.taskID==nil ? 0:1)}
        let cap=min(6,works.detailed-active,Traffic.cap-traffic.running.count)
        if cap<=0{return}
        var selected=[(Int,Int)](),attempts=0
        var sky:UrbanSky?
        var operators=traffic.assignedPeople
        let barriers=Set(town.lift.filter{$0.value}.keys)
        for i in works.operations.indices {
            let job=works.operations[i]
            guard job.start==town.hour,job.truck==nil else{continue}
            let span=distance(job.origin,job.goal)
            if span>1800 && !job.kind.flight {continue}
            if span<24 {continue}
            let site=town.lots.first{$0.id==job.provider}
            let duty=job.kind.duty
            guard let model=job.vehicle ?? town.choose(duty,at:site,seed:job.id) else{continue}
            let postal=(job.kind == .mailRoute || job.kind == .postalPickup) && model != .deliveryBot && model != .cargoQuad
            let employee=postal ? site.flatMap{people.localOperator($0,seed:job.id,busy:operators)}:nil
            if postal && !people.isEmpty && employee==nil {continue}
            var journey=Journey(points:[],roads:[],seconds:0)
            if job.kind.flight {
                guard model.canDepart(town.environment,span:span) else{continue}
                let pad=site.map{$0.landing(job.landingPad ?? 0,at:$0.buildingGrade(land,on:graph)+0.16)} ?? xyz(job.origin,land.h(job.origin)+11)
                let dest=town.lots.first{$0.id==job.destination}
                let lift:Float=job.alarm==nil ? 2:model.isDrone ? 5:model.isRotor ? 20:12
                let target=xyz(job.goal,(dest?.roof(on:land) ?? land.h(job.goal)+6)+lift)
                if sky==nil {sky=UrbanSky(town.lots,land)}
                journey=sky!.roundTrip(pad,target,model:model,terrain:land,patrol:job.kind == .patrolFlight)
            }else{
                let emergency=job.kind.user == .rescue
                let closed=emergency ? barriers:barriers.union(town.incidents.keys)
                let destination=town.lots.first{$0.id==job.destination}
                let roadStart=site.flatMap(graph.address)
                let roadEnd=destination.flatMap(graph.address)
                guard let a=roadStart ?? graph.closest(job.origin,limit:70),let b=roadEnd ?? graph.closest(job.goal,limit:70),a != b else{continue}
                var profile=TravelProfile(user:job.kind.user,stock:model,driverID:job.id,clock:traffic.simulationTime)
                profile.dispatched=job.kind == .fireEngine || job.kind == .paramedic
                if !emergency {
                    profile.avoidLanes=town.blockedLanes
                    if !graph.policies(town).restrict(&profile,mode:duty.regulatedClass,power:model.power){continue}
                }
                attempts+=1
                if attempts>10{break}
                let from=site.map{graph.curb($0,at:a,leaving:true,parking:true)} ?? job.origin
                let to=destination.map{graph.curb($0,at:b,leaving:false)} ?? job.goal
                let out=destination.map{graph.curb($0,at:b,leaving:true)} ?? job.goal
                guard var outward=graph.curbTrip(a,b,from:from,to:to,profile:profile,town:town,usage:traffic.counts,closed:closed),
                      let back=graph.curbTrip(b,a,from:out,to:from,profile:profile,town:town,usage:traffic.counts,closed:closed) else{continue}
                if let dest=town.lots.first(where:{$0.id==job.destination}),distance_squared(dest.center,job.goal)<70*70 {
                    outward.call(back,at:dest,model:model,along:graph,land:land)
                }else{outward.stops.insert(outward.points.count-1);outward.join(back)}
                if let site {outward.based(at:site,along:graph,land:land)}
                journey=outward
            }
            let speed:Float=job.kind.flight ? model.airCruise:min(model.topSpeed/3.6,job.kind.user == .rescue ? 17:10.5)
            if traffic.add(journey,origin:job.provider,to:job.destination,kind:model.vehicleIndex,
                           rate:speed,color:duty.paint.color,service:job.id,model:model,look:duty.paint),
               let id=traffic.running.last?.driver?.id {
                selected.append((i,id))
                if let employee {
                    operators.insert(employee)
                    traffic.running[traffic.running.count-1].driver?.operatorID=employee
                }
                traffic.running[traffic.running.count-1].driver?.assignment=job.kind
            }
            if selected.count>=cap {break}
        }
        for (i,id) in selected{town.publicWorks?.operations[i].truck=id}
    }
}
