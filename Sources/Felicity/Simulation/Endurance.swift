import Foundation
import Metal
import simd
import QuartzCore
import FelicityContracts

/// The headless driver owns one writable world. It uses the same hour graph,
/// solver and 100 ms vehicle integrator as a window, with no display pacing.
enum Endurance {
    /// Security staff work in shared concourses. They appear once in the
    /// resident register, separately from the jobs attached to lots.
    static func employmentMatches(_ town:Town)->Bool {
        let stations=town.screeners?.filled ?? 0
        guard town.screeners?.valid != false,stations<=town.metroWatch().posts else{return false}
        return town.lots.reduce(stations){$0+$1.workers}==town.employed
    }
    struct Record {
        var firstResidents=0,minimum=Int.max,maximum=0,leastWorkers=Int.max
        var largestFleet=0,worstStop:Float=0,peakDeaths=0
        var peakRSS:UInt64=0,peakMetal=0
        var schedules:Int64=0,checked:Int64=0,controlled:Int64=0
        var drive:Int64=0,walk:Int64=0,bike:Int64=0,publicTransport:Int64=0
        var hourly=[Double](),cost=Array(repeating:0.0,count:18)
        var movement=MovementAudit(),memory=WorkingSetAudit()
        var gates=0,lastTrips=0,baselineDeaths=0
        mutating func take(_ c:City,_ h:HourResult,milliseconds:Double,device:MTLDevice)throws {
            let n=c.town.population,v=c.traffic.statistics
            guard Endurance.employmentMatches(c.town) else {
                let sites=c.town.lots.reduce(0){$0+$1.workers}
                throw Violation("employment at hour \(c.town.hour): \(sites) at sites, \(c.town.screeners?.filled ?? 0) at stations, \(c.town.employed) on the register")
            }
            guard h.timings.valid,c.people.count==n,n==c.census.net,
                c.town.closing?.residual==0,c.census.settlement?.residual==0,
                c.town.reports?.residual==0,c.town.deliveryBalanced,c.traffic.reservedCount<=Traffic.cap,v.err==0
                else{throw Violation("hourly accounting \(c.town.hour)")}
            gates+=1
            minimum=min(minimum,n);maximum=max(maximum,n);leastWorkers=min(leastWorkers,c.town.employed)
            largestFleet=max(largestFleet,c.traffic.running.count)
            peakRSS=max(peakRSS,Soak.rss());peakMetal=max(peakMetal,device.currentAllocatedSize)
            schedules+=Int64(v.requested)
            checked+=Int64(c.census.settlement?.updated ?? 0)
            controlled+=Int64(v.red)
            drive+=Int64(v.driving);walk+=Int64(v.walking)
            bike+=Int64(v.cycling);publicTransport+=Int64(v.transit)
            hourly.append(milliseconds)
            for i in cost.indices{cost[i]+=h.timings.elapsed[i]}
            for m in c.traffic.running where m.wait>worstStop {worstStop=m.wait}
            let stale=movement.sample(c.traffic.running,at:c.traffic.simulationTime,queues:c.traffic.queues)
            for b in stale.prefix(5){print("No movement h\(c.town.hour) • \(b.display)")}
            if gates%24==0 {
                memory.record(bytes:Soak.rss())
                peakDeaths=max(peakDeaths,c.census.deaths-baselineDeaths)
                baselineDeaths=c.census.deaths
                guard c.town.happiness.isFinite,c.people.audit(serial:c.census.serial),c.people.validReservations,c.roadFlow.allSatisfy(\.valid),
                      c.land.water.allSatisfy({$0.x>=0 && $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite})
                    else{throw Violation("daily stability audit \(c.town.hour)")}
            }
            if gates%720==0 {
                guard c.traffic.arrivals>lastTrips else{throw Violation("monthly standstill")}
                lastTrips=c.traffic.arrivals
                try c.town.validate()
            }
        }
    }
    static func verify(_ city:City,url:URL)throws {
        let start=CACurrentMediaTime()
        try WorldFile.write(city,to:url,mode:.compact)
        let encoded=CACurrentMediaTime()
        let check=try WorldFile.read(url)
        guard check.tick==city.tick,check.calendar==city.calendar,check.people==city.people,check.town.lots==city.town.lots,
            check.town.exchange.incoming==city.town.exchange.incoming,check.town.publicWorks?.operations==city.town.publicWorks?.operations,
            check.town.accidents==city.town.accidents,check.town.orders==city.town.orders,
            check.traffic.clocks==city.traffic.clocks,check.traffic.running.map(\.driver?.joint)==city.traffic.running.map(\.driver?.joint),check.traffic.running.map(\.driver?.courierID)==city.traffic.running.map(\.driver?.courierID),
            check.traffic.parked==city.traffic.parked,check.traffic.parkingLedger==city.traffic.parkingLedger,
            check.town.harbor==city.town.harbor,check.town.funds==city.town.funds,check.traffic.running.map(\.position)==city.traffic.running.map(\.position),
            check.roadFlow==city.roadFlow,check.land.water==city.land.water,check.census.net==city.census.net
            else{throw Violation("endurance restore")}
        let bytes=try URL(fileURLWithPath:url.path).resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        print(String(format:"Restart checkpoint %.2f MiB • %.2f s encode, %.2f s read and compare",Double(bytes)/1048576,encoded-start,CACurrentMediaTime()-encoded))
    }
    static func run(_ args:[String])async throws {
        guard args.count>=4,let blocks=Int(args[2]),let days=Int(args[3]),(1...3650).contains(days),
            let device=MTLCreateSystemDefaultDevice() else{throw Violation("usage: --endurance 13|42 days [save.fel]")}
        let dest=args.count>4 ? URL(fileURLWithPath:args[4]):nil
        let initTime=CACurrentMediaTime()
        let solver=try Solver(device)
        var spec=try MapCatalogue.standard(blocks)
        if args.count>5 {
            guard let seed=UInt32(args[5]) else {throw Violation("Bad seed")}
            spec.seed=seed
        }
        try spec.validate()
        let restart=ProcessInfo.processInfo.environment["FEL_RESTART_CHECKPOINT"]
        var (city,world)=try {()throws -> (City,BuiltWorld) in
            if let restart {
                let city=try WorldFile.read(URL(fileURLWithPath:restart))
                print("Replayed baseline at hour \(city.town.hour)")
                return (city,try BuiltWorld(city))
            }
            let p=try MetropolitanSession(project:MapProject(spec));return (p.city,p.world)
        }()
        var industries=try IndustrySurvey(dest?.appendingPathExtension("industries.csv"))
        let queues=try QueueHistory(dest?.appendingPathExtension("queues.csv"),level:ProcessInfo.processInfo.environment["FEL_QUEUE_LOG"])
        let monitor=try StressMonitor(city,log:dest?.appendingPathExtension("csv"),drill:ProcessInfo.processInfo.environment["FEL_CACHE_DRILL"]=="1")
        print("Map \(city.land.region.sheet.manifest.id) • seed \(city.land.region.sheet.manifest.seed) • independent hourly simulation")
        var options=city.traffic.preferences
        options.despawn=ProcessInfo.processInfo.environment["FEL_DESPAWN"]=="1"
        city.traffic.options=options
        let capture=Set((ProcessInfo.processInfo.environment["FEL_CAPTURE_HOURS"] ?? "")
            .split(separator:",").prefix(12).compactMap{Int($0)})
        var record=Record()
        record.firstResidents=city.people.count;record.baselineDeaths=city.census.deaths
        let begin=CACurrentMediaTime()
        print("\(device.name) / \(ProcessInfo.processInfo.operatingSystemVersionString) / Metal 4.1 / \(days) days / \(blocks) blocks per side")
        print("Automatic vehicle removal \(options.despawn ? "on":"off").")
        print("Headless fixed 25 Hz water, 10 Hz street agents, every hour S01…S18. No presentation or synthetic trips added by the harness.")
        print(String(format:"Built in %.3f s: %d residents, %d workplaces, %d sites, %d signals, %d lane connections",begin-initTime,city.people.count,city.town.employed,city.town.lots.count,world.net.junctions.filter{$0.program(city.town.rules) != nil}.count,world.streets.lanes.turns.count))
        fflush(stdout)
        let firstTick=city.tick,firstHour=city.town.hour,firstWithin=city.calendar.within
        let stride=AuditTime.stride(city.calendar)
        print("Calendar • \(stride) civil seconds per physical second • \(3600.0/Double(stride)) s per hour • \(stride==city.calendar.rate.rawValue ? "player":"compressed audit")")
        for hour in 1...(days*24) {
            monitor.control(at:hour,world:world,solver:solver)
            let start=CACurrentMediaTime()
            var left=city.calendar.remaining(at:stride)
            var span:Float=0
            while left>0 {
                let k=min(left,25)
                let floor=world.geometry.floor
                let core=city.land.water,regional=city.land.outerWater
                async let central=solver.step(floor.heights,core,steps:k)
                async let outer=solver.stepOuter(floor,regional,steps:k)
                left-=k;span=Float(k)*0.04
                if left>0 {city.tickTraffic(span,world.streets)}
                city.land.water=try await central;city.land.outerWater=try await outer
                city.tick+=UInt64(k)
                guard city.calendar.advance(k,at:stride)==(left==0) else{throw Violation("calendar drift")}
            }
            let pass=try autoreleasepool {try city.advanceClock(world.streets,stepSeconds:span,network:world.net,secondsPerHour:3600/Float(stride))}
            if pass.rebuild {world.geometry=try Geometry(city,net:world.net)}
            try industries.post(city.town,hour:hour)
            try queues?.record(city,world.streets)
            let stalls=record.movement.episodes300
            try record.take(city,pass,milliseconds:(CACurrentMediaTime()-start)*1000,device:device)
            try monitor.sample(city,world:world,solver:solver,device:device,hour:hour,ms:record.hourly.last!,
                               stop:record.movement.peak?.seconds ?? 0,closing:hour==days*24)
            if capture.contains(city.town.hour),let dest {
                try WorldFile.write(city,to:dest.deletingPathExtension().appendingPathExtension("h\(city.town.hour).fel"))
            }
            if stalls==0,record.movement.episodes300>0,let dest {
                try WorldFile.write(city,to:dest.deletingPathExtension().appendingPathExtension("stalled.fel"))
            }
            if hour<=4 || hour%24==0 && (hour/24<=10 || hour%(24*10)==0 || hour==days*24) {
                let t=city.town,f=city.traffic,v=f.statistics
                print(String(format:"h %05d pop %d jobs %d quality %.3f deaths %d treasury %lld net %lld stock %d trips %lld delivered %lld lost %lld street %d delivered %d peak wait %.1fs rss %llu MiB GPU %llu MiB avg %.2fms",hour,t.population,t.employed,t.happiness,city.census.deaths,t.balance,t.revenue-t.expenses,t.exchange.balance,v.lifetime,v.lifetimeCompleted,v.lifetimeBlocked,f.running.count,f.arrivals,record.worstStop,Soak.rss()>>20,device.currentAllocatedSize>>20,(CACurrentMediaTime()-begin)*1000/Double(hour)))
                if let department=t.publicWorks {
                    let works=department.statistics
                    print("Services \(works.active) in flight, \(department.serviceCount) returns, \(works.waiting) requests \(works.dispatched) assigned \(works.declined) deferred, \(t.accidents?.count ?? 0) incidents \(f.crashes) crashes, \(works.closing/1000) kg awaiting treatment, \(works.recycled/1000) kg recovered, \(works.residual) g drift, \(works.letters) letters, \(works.saved) medical, \(department.operations.filter{$0.truck != nil}.count) detailed.")
                }
                if let book=t.exchange.posted {
                    print("Businesses \(book.lines) insolvent \(book.insolvent) payroll \(book.industryPayroll)/\(book.publicPayroll) cash change \(book.closing-book.opening) shop \(book.retail)/\(book.shoppers) purchases \(book.domesticPurchases) export \(book.exports) import \(book.imports) pending \(t.exchange.incoming.count) trucks \(f.running.filter{$0.driver?.cargoID != nil}.count) ledger \(book.residual) customs \(book.duty)")
                }
                if hour%120==0 || hour==days*24 {print(record.movement.summary+" • "+record.memory.trend)}
                if hour%120==0 || hour==days*24 {print("Pass ms "+record.cost.map{String(format:"%.2f",$0/Double(hour))}.joined(separator:" "))}
                fflush(stdout)
            }
            if let dest,hour==days*24 || hour%(24*365)==0 {try autoreleasepool{try verify(city,url:dest)}}
        }
        let netUnits=Int(city.tick-firstTick)*stride+firstWithin-city.calendar.within
        guard netUnits==days*24*CityCalendar.units,city.town.hour-firstHour==days*24,
              record.gates==days*24,record.minimum*100>=record.firstResidents*80 else{throw Violation("endurance guard")}
        print("Individual progress samples \(record.movement.total). "+record.movement.summary)
        print(record.memory.trend)
        record.hourly.sort()
        print("Hourly audits \(record.gates) • population \(record.minimum)…\(record.maximum) • employed ≥\(record.leastWorkers) • peak deaths/day \(record.peakDeaths) • daily settlements \(record.checked)")
        print("Requests \(record.schedules), car \(record.drive), walk \(record.walk), bike \(record.bike), public \(record.publicTransport). Controlled movements \(record.controlled). Street peak \(record.largestFleet), active \(city.traffic.running.count), removals \(city.traffic.meter.removed).")
        print(String(format:"Elapsed %.2f s • simulation hour p50 %.2f p95 %.2f p99 %.2f ms • peak RSS %llu MiB Metal %llu MiB",CACurrentMediaTime()-begin,record.hourly[record.gates/2],record.hourly[record.gates*95/100],record.hourly[record.gates*99/100],record.peakRSS>>20,record.peakMetal>>20))
        guard record.movement.episodes300==0 else{throw Violation("at least one 300s wait requires review")}
    }
}
