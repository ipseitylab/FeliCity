import Foundation
import simd
import Metal
import QuartzCore
import FelicityContracts

/// Replay a playable city through the same worker as the live window. All
/// orders, calls and trips in this report are initiated by the simulation.
enum ServiceShift {
    static func run(_ args:[String])async throws {
        guard let d=MTLCreateSystemDefaultDevice(),args.count>=4,let hours=Int(args[3]),
              (1...17520).contains(hours) else{throw Violation("usage: --fleet-days folder hours [intro|metro|region-N|file.fel]")}
        let start=CACurrentMediaTime()
        let directory=URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let worker=SimulationWorker(try Solver(d))
        let choice=args.count>=5 ? args[4]:"intro"
        var city:City
        switch choice {
        case "intro":city=try City.introduction()
        case "metro":city=try City.metropolis()
        case let seed where seed.hasPrefix("region-"):
            guard let blocks=Int(seed.dropFirst(7)),(6...48).contains(blocks) else{throw Violation("districtSize")}
            let scene=try CityGenerator.layout(MapProject(MapCatalogue.standard(blocks)),sandbox:true)
            city=scene.city
            city.scheduleTraffic(scene.graph,seed:true)
            city.holdPassengers(since:0);city.dispatch(scene.graph)
        default:city=try WorldFile.read(URL(fileURLWithPath:choice))
        }
        var world=try BuiltWorld(city)
        let phase=city.tick
        let stride=AuditTime.stride(city.calendar)
        print("Calendar • \(stride) civil seconds per physical second • \(3600.0/Double(stride)) s per hour")
        var active=Set<Int>(),dispatched=Set<Int>()
        var multi=Set<Int>(),taxicabs=[VehicleModel:Int](),responders=[VehicleModel:Int]()
        var types=[VehicleModel:Int](),calls=[CallKind:Int](),delivered=[VehicleModel:Int]()
        var faults=[DispatchIssue:Int](),closedOrders=Set<Int>()
        var holds=[String:Set<Int>]() 
        var checkpoint=false,maxScore=0,peak=0
        var expired=Set<Int>(),before=[Int:HomeOrder](),servedBy=[Int:Int]()
        var priorExpired=city.town.couriers.balance.expiredMeals ?? 0,maximumJobs=[FieldRole:Int](),maximumFilled=[FieldRole:Int]()
        let path=directory.appendingPathComponent("OnDuty.fel")
        let opening=city.town.couriers.balance
        let first=city.town.hour,initialCensus=city.census
        func keys<T:RawRepresentable>(_ values:[T:Int])->String where T.RawValue==String {
            values.map{"\($0.key.rawValue) \($0.value)"}.sorted().joined(separator:", ")
        }
        print("\(d.name) • \(choice) • hour \(first) • \(city.town.lots.count) lots / \(city.people.count) residents")
        let typesBySite=Dictionary(grouping:city.town.lots.filter{!$0.duties.isEmpty},by:\.kind)
        print("Sites with fleets "+keys(typesBySite.mapValues{$0.count}))
        fflush(stdout)
        for i in 1...hours {
            var left=city.calendar.remaining(at:stride)
            while left>0 {
                let n=min(25,left)
                let result=try await worker.process(city:city,world:world,steps:n,auditStride:stride)
                if n==left && result.report?.timings.valid != true{throw Violation("missed hour")}
                city=result.state
                if let update=result.geometry {world.geometry=update}
                left-=n
            }
            let desk=city.town.couriers
            let works=city.town.publicWorks ?? PublicWorks()
            guard city.traffic.cabBalanced,city.town.deliveryBalanced,desk.valid,city.town.hour==first+i,
                  city.town.population==city.people.count,city.traffic.statistics.err==0 else{throw Violation("dispatch accounting")}
            var here=Set<VehicleModel>(),flying=0,couriers=0
            let underway=city.traffic.running
            let ids=Set(underway.compactMap{$0.driver?.id})
            guard ids.count==underway.compactMap({$0.driver?.id}).count else{throw Violation("duplicate vehicle id")}
            peak=max(peak,underway.count)
            for car in underway {
                guard let key=car.driver?.id,let model=car.model else{continue}
                if dispatched.insert(key).inserted {
                    types[model,default:0]+=1
                    if let role=car.driver?.assignment {calls[role,default:0]+=1;responders[model,default:0]+=1}
                    if car.driver?.cab != nil {taxicabs[model,default:0]+=1}
                    if !(car.driver?.consignments?.isEmpty ?? true) {multi.insert(key)}
                }
                if car.driver?.deliveryID != nil {couriers+=1}
                if model.aerial {flying+=1}
                if car.driver?.deliveryID != nil || car.driver?.taskID != nil || car.driver?.cab != nil || car.line>0 {here.insert(model)}
            }
            let next=desk.balance.expiredMeals ?? 0
            if next>priorExpired {
                let retained=Set(desk.active.map(\.id)).union(desk.history.map(\.id))
                let dropped=before.values.filter{$0.purpose == .hotMeal && !$0.paid && !retained.contains($0.id)}
                for old in dropped {expired.insert(old.id)}
            }
            priorExpired=next
            before=Dictionary(uniqueKeysWithValues:desk.active.map{($0.id,$0)})
            var posts=[FieldRole:Int](),filled=[FieldRole:Int]()
            for l in city.town.lots {
                guard let team=l.localTeam else{continue}
                posts[team.role,default:0]+=team.posts;filled[team.role,default:0]+=l.deliveryStaff
                guard l.deliveryStaff<=l.workers && l.deliveryStaff<=team.posts else{throw Violation("unfilled shift")}
            }
            for (key,count) in posts {
                maximumJobs[key]=max(maximumJobs[key] ?? 0,count)
                maximumFilled[key]=max(maximumFilled[key] ?? 0,filled[key,default:0])
            }
            for job in desk.active {
                if let contractor=servedBy[job.id],contractor != job.base {throw Violation("contractor changed")}
                servedBy[job.id]=job.base
            }
            for job in desk.active where job.vehicle==nil {
                if let problem=job.problem {
                    let seller=city.town.lots.first{$0.id==job.shop}
                    let driver=city.town.lots.first{$0.id==job.base}
                    let category=job.purpose.rawValue+" "+(seller?.kind.rawValue ?? "?")+" via "+(driver?.kind.rawValue ?? "?")+" "+problem.rawValue
                    holds[category,default:[]].insert(job.id)
                }
            }
            for order in desk.active+desk.history where order.paid || order.stage == .orderVoid {
                if closedOrders.insert(order.id).inserted {
                    if let model=order.model,order.paid {delivered[model,default:0]+=1}
                    if !order.paid,let problem=order.problem {faults[problem,default:0]+=1}
                    if order.problem == .staleParcel {expired.insert(order.id)}
                }
            }
            for job in works.operations where job.truck != nil {active.insert(job.id)}
            let score=4*here.count+min(10,flying)+min(couriers,15)+min(12,desk.balance.delivered/2)
            if !checkpoint && (couriers>0 && i>=12 || i==max(1,hours/2)) {
                let checkpointURL=directory.appendingPathComponent("Checkpoint.fel")
                try WorldFile.write(city,to:checkpointURL)
                let copy=try WorldFile.read(checkpointURL)
                guard copy.people==city.people,copy.town.orders==city.town.orders,
                      copy.town.publicWorks?.operations==city.town.publicWorks?.operations,
                      copy.traffic.cabMeter==city.traffic.cabMeter,copy.town.council==city.town.council,copy.town.coverage==city.town.coverage,
                      copy.traffic.running.map(\.model)==underway.map(\.model),
                      copy.traffic.running.map(\.position)==underway.map(\.position) else{throw Violation("reload mismatch")}
                city=copy;world=try BuiltWorld(copy)
                print("Checkpoint reopened at +\(i) h, \(couriers) deliveries in transit")
                checkpoint=true
            }
            if score>maxScore && (score>=maxScore+3 || maxScore<20) {
                try WorldFile.write(city,to:path);maxScore=score
            }
            if i==1 || i==6 || i%24==0 || i==hours {
                let b=desk.balance
                print("h+\(i) population \(city.people.count) street \(underway.count) air \(flying) | orders \(b.accepted) pending \(desk.active.filter{!$0.paid}.count) courier vehicles \(couriers) delivered \(b.delivered) void \(b.cancelled) | meal \(b.meals) parcel \(b.parcels) large \(b.large) | public works \(works.operations.count) dispatched \(active.count) | stock \(city.town.exchange.balance) completed \(city.traffic.arrivals)")
                let l=city.town.lots
                let merchants=l.filter{$0.acceptsOrders}
                print("Suppliers \(merchants.count), meals \(merchants.filter{$0.menu != nil}.count), parcels \(merchants.filter{$0.parcelItem != nil}.count), available \(OrderMarket(city.town).stock.map(\.rawValue).sorted())")
                print("Posts "+keys(posts)+" • staffed "+keys(filled)+" • working age \(city.town.laborForce), employed \(city.town.employed), owner drivers \(city.town.ownerDrivers ?? 0), seeking \(city.town.seekingWork)")
                fflush(stdout)
            }
        }
        print("Peak posts "+keys(maximumJobs)+" • peak staffed "+keys(maximumFilled)+" • reassigned 0")
        let end=city.town.couriers.balance
        try Endurance.verify(city,url:directory.appendingPathComponent("ShiftEnd.fel"))
        print("Residents • arrivals \(city.census.arrivals-initialCensus.arrivals), departures \(city.census.departures-initialCensus.departures), births \(city.census.births-initialCensus.births), deaths \(city.census.deaths-initialCensus.deaths) • net error \(city.census.net-city.people.count)")
        print("Vehicles: "+keys(types))
        let h=city.traffic.cabs
        print("Cab hires \(h.hired) • arrived \(h.arrived) • cancelled \(h.cancelled) • outstanding \(h.hired-h.arrived-h.cancelled) • fares \(h.earnings) • expenses \(h.operating) • fare drift \(h.billed-h.waived-h.earnings) cents")
        print("On demand: "+keys(taxicabs))
        let app=h.online
        print("Booked taxi \(app.taxis), autonomous \(app.pods), private \(app.owners) • owner fares \(app.paid), net \(app.driverNet), tax \(app.withheld), fee \(app.platform), unclaimed \(app.unclaimed), costs \(app.costs), drift \(app.residual) cents")
        print("Public calls: "+keys(calls))
        print("Responders: "+keys(responders))
        print("Combined deliveries: \(multi.count) vehicles")
        print("Delivered by: "+keys(delivered))
        faults[.expiredMeal]=(end.expiredMeals ?? 0)-(opening.expiredMeals ?? 0)
        print("Cancelled: "+keys(faults))
        print("Expired meals in transit \((end.lateMeals ?? 0)-(opening.lateMeals ?? 0)), total \(faults[.expiredMeal] ?? 0)")
        for (label,set) in holds.sorted(by:{$0.key<$1.key}) {
            print("Held \(label) • \(set.count) distinct • \(set.intersection(expired).count) expired")
        }
        print("Paid \(end.paid) • vendors \(end.merchants) • carriers \(end.carriers) • riders \(end.earnings) • drift \(end.difference) cents • sealed \(city.town.couriers.sealed)")
        print("Peak \(peak) active trips • distinct modeled vehicles \(dispatched.count) • \(hours) hourly audits, \(city.tick-phase) water ticks • \(String(format:"%.2f",CACurrentMediaTime()-start)) s")
    }
}
