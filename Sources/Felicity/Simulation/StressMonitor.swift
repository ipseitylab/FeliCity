import Foundation
import Metal
import FelicityContracts

/// Observe the same cache owners in a window and in the fixed-step driver.
/// Pressure drills alter the cache budgets, never the number of residents.
struct CacheRelief:Sendable {
    let water:WaterPool
    let routes:MobilityIndex
    let carriers:CarrierIndex
    init(_ streets:StreetGraph,_ solver:Solver){
        water=solver.pool;routes=streets.mobility;carriers=streets.carriers
    }
    func apply(_ pressure:Reservations.Pressure) {
        let reduced=pressure != .normal
        water.pressure(reduced)
        routes.retire(reduced)
        carriers.retire(reduced)
    }
    private static let updates=DispatchQueue(label:"city.felicity.cache-relief",qos:.utility)
    func schedule(_ pressure:Reservations.Pressure) {
        water.pressure(pressure != .normal)
        Self.updates.async{ self.apply(pressure) }
    }
}

/// Append-only telemetry for deliberately long tests. The time series stays
/// on disk. The process retains only a 600-tick sample and a 90-day window.
final class StressMonitor {
    private var pressure:Reservations.Pressure = .normal
    private let drill:Bool
    private let file:FileHandle?
    private var samples=[Double]()
    private var mortality=[Int]()
    private var previousDeaths:Int
    private(set) var alarms=0
    private(set) var peakFootprint:UInt64=0
    private var dayTotals=SIMD4<Double>.zero
    private var lastMonth:SIMD4<Double>?
    private var declines=SIMD4<Int>.zero
    private(set) var rows=0
    static func footprint()->UInt64{
        var state=task_vm_info_data_t()
        var n=mach_msg_type_number_t(MemoryLayout.size(ofValue:state)/MemoryLayout<integer_t>.size)
        let result=withUnsafeMutablePointer(to:&state){p in
            p.withMemoryRebound(to:integer_t.self,capacity:Int(n)){
                task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&n)
            }
        }
        return result==KERN_SUCCESS ? state.phys_footprint:0
    }
    init(_ city:City,log:URL?,drill:Bool)throws {
        self.drill=drill;previousDeaths=city.census.deaths
        guard let log else{file=nil;return}
        let heading="ticks,city_hour,mode,rss_bytes,footprint_bytes,metal_bytes,people_bytes,route_cache_bytes,carrier_cache_bytes,water_free,people,jobs,births,deaths,in,out,bank,companies,cash,insolvent,quality,electric,water,street,waiting,incidents,orders,unserved,done,peak_stop,hour_p50_ms,hour_p95_ms,hour_p99_ms\n"
        try Data(heading.utf8).write(to:log,options:.atomic)
        file=try FileHandle(forWritingTo:log)
        try file?.seekToEnd()
    }
    deinit {try? file?.close()}
    func control(at hour:Int,world:BuiltWorld,solver:Solver) {
        guard drill else{return}
        // A repeatable warning, critical and recovery exercise each quarter.
        let state:Reservations.Pressure
        switch (hour-1)%(24*90) {
        case 48..<72:state = .warning
        case 72..<96:state = .critical
        default:state = .normal
        }
        if state != pressure {
            let resource=CacheRelief(world.streets,solver)
            pressure=state
            let before=resource.routes.bytes+resource.carriers.bytes
            resource.apply(state)
            print("Cache drill • hour \(hour) • \(state) • retired \(before) route bytes • \(resource.water.cached) idle water buffers")
        }
    }
    private func daily(_ c:City,hour:Int,power:Double,water:Double){
        let deaths=c.census.deaths-previousDeaths
        previousDeaths=c.census.deaths
        if mortality.count==90 {
            let mean=Double(mortality.reduce(0,+))/90
            let variance=mortality.reduce(0.0){$0+pow(Double($1)-mean,2)}/90
            if Double(deaths)>mean+6*sqrt(variance) {
                print("Review mortality • day \(hour/24) • \(deaths) vs \(mean) ± \(sqrt(variance))")
                alarms+=1
            }
            mortality.removeFirst()
        }
        mortality.append(deaths)
        let t=c.town
        dayTotals+=SIMD4(Double(t.population),Double(t.employed),Double(t.exchange.posted?.closing ?? 0),min(power,water))
        if hour%720==0 {
            if let prior=lastMonth {
                for i in 0..<4 {
                    declines[i]=prior[i]>0 && dayTotals[i]<prior[i]*0.9 ? declines[i]+1:0
                    if declines[i]==3 {
                        print("Review three consecutive monthly declines • day \(hour/24) • series \(i)")
                        alarms+=1
                    }
                }
            }
            lastMonth=dayTotals;dayTotals = .zero
        }
    }
    func sample(_ c:City,world:BuiltWorld,solver:Solver,device:MTLDevice,hour:Int,ms:Double,stop:Double,closing:Bool)throws {
        samples.append(ms)
        guard hour%16==0 || hour%24==0 || closing else{return}
        let t=c.town,ledger=t.exchange.posted
        func coverage(_ type:UtilityBand)->Double{
            guard let u=t.reports?[type],u.requested>0 else{return 1}
            return min(1,Double(u.used)/Double(u.requested))
        }
        let power=coverage(.electricity),water=coverage(.drinking)
        if hour%24==0 {daily(c,hour:hour,power:power,water:water)}
        guard hour%16==0 || closing else{return}
        let cost=samples.sorted()
        samples.removeAll(keepingCapacity:true)
        let footprint=Self.footprint()
        peakFootprint=max(peakFootprint,footprint)
        let q=c.traffic
        let memory=[Soak.rss(),footprint,UInt64(device.currentAllocatedSize),UInt64(c.people.residentBytes),
                    UInt64(world.streets.mobility.bytes),UInt64(world.streets.carriers.bytes),UInt64(solver.pool.cached)]
        let population=[t.population,t.employed,c.census.births,c.census.deaths,c.census.arrivals,c.census.departures]
        let work=[q.running.count,q.running.lazy.filter{$0.wait>0.5}.count,t.accidents?.count ?? 0,t.orders?.active.count ?? 0,
                  t.publicWorks?.statistics.waiting ?? 0,q.arrivals]
        var data=[String(c.tick),String(t.hour),drill ? "\(pressure)":"baseline"]
        data+=memory.map(String.init);data+=population.map(String.init)
        data+=[String(t.balance),String(ledger?.lines ?? 0),String(ledger?.closing ?? 0),String(ledger?.insolvent ?? 0)]
        data+=[String(t.happiness),String(power),String(water)]
        data+=work.map(String.init)
        data+=[String(stop),String(cost[cost.count/2]),String(cost[cost.count*95/100]),String(cost[cost.count*99/100])]
        try file?.write(contentsOf:Data((data.joined(separator:",")+"\n").utf8))
        rows+=1
        if closing {
            try file?.synchronize()
            print("Long-run audit • \(rows) samples • peak footprint \(peakFootprint>>20) MiB • \(alarms) stability flags • cache exercise \(drill)")
        }
    }
}
