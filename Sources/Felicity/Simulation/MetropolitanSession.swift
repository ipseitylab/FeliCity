import Foundation
import simd
import MetalKit
import FelicityContracts

struct MetropolitanSession:Sendable {
    var city:City
    var world:BuiltWorld
    init(blocks:Int,seed:Bool=true)throws {
        try self.init(project:MapProject(MapCatalogue.standard(blocks)),seed:seed)
    }
    init(project:MapProject,sandbox:Bool=false,seed:Bool=true)throws{
        var prepared=try CityGenerator.layout(project,sandbox:sandbox,seedTraffic:seed)
        world=try prepared.buildWorld()
        if seed && !prepared.city.town.lots.isEmpty {
            try Task.checkCancellation()
            prepared.city.scheduleTraffic(world.streets,seed:true)
            prepared.city.holdPassengers(since:0)
            prepared.city.dispatch(world.streets)
        }
        city=prepared.city
    }
}
extension Studio {
    func install(_ prepared:MetropolitanSession){
        publishCity(prepared.city,world:prepared.world,fresh:true)
    }
}

@MainActor
enum LiveProfile {
    static func run(_ desktop:Desktop,_ folder:URL,blocks:Int,duration:Double)async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let s=desktop.studio
        s.busy=true
        func find(_ view:NSView)->Surface? {
            if let v=view as? Surface {return v}
            for sub in view.subviews {if let v=find(sub){return v}}
            return nil
        }
        try await Task.sleep(for:.milliseconds(450))
        guard let view=find(desktop.window.contentView!) else {throw Violation("missing surface")}
        view.isPaused=true;view.autoResizeDrawable=false
        let started=CACurrentMediaTime()
        s.install(try await Task.detached(priority:.userInitiated){try MetropolitanSession(blocks:blocks)}.value)
        s.busy=false;s.speed=1
        print("Live calendar • \(s.city.calendar.rate.secondsPerHour) real seconds per city hour")
        s.changeTool(.camera)
        let r=s.renderer
        print("Client \(r.device.name) • \(ProcessInfo.processInfo.operatingSystemVersionString) • \(ProcessInfo.processInfo.physicalMemory>>30) GiB")
        print("Live MTKView with SwiftUI HUD, simulation worker, Metal hydrology and ecological transport, all 18 passes. No display sync. Includes frame stalls and hourly simulation. Excludes world build, shader warmup, screenshots and save verification.")
        print(String(format:"City startup %.3f s | %d resident records, %d sites, %d roads, %d agents, %d signals",CACurrentMediaTime()-started,s.city.people.count,s.city.town.lots.count,s.city.plan.roads.count,s.city.traffic.running.count,s.built.net.junctions.filter{$0.program(s.city.town.rules) != nil}.count))
        fflush(stdout)
        func present()async throws {
            let frame=r.frame
            let start=CACurrentMediaTime()
            repeat {
                if s.failed || s.paused || r.lastError != nil {throw Violation("live failure \(s.message) \(r.lastError ?? "")")}
                autoreleasepool{s.draw(view)}
                if r.frame==frame {try await Task.sleep(for:.microseconds(185))}else{await Task.yield()}
                if CACurrentMediaTime()>start+15 {throw Violation("drawable timeout")}
            }while r.frame==frame
        }
        func drain()throws {
            for slot in r.slots {guard slot.ready.wait(timeout:.now()+5) == .success else{throw Violation("gpu")};slot.ready.signal()}
        }
        let sizes=(ProcessInfo.processInfo.environment["FEL_LIVE_WIDTH"].flatMap(Int.init).map{[$0]}) ?? [1920,3840,5120]
        for w in sizes {
            let h=w*9/16
            view.releaseDrawables();view.drawableSize=CGSize(width:w,height:h)
            (view.layer as? CAMetalLayer)?.drawableSize=CGSize(width:w,height:h)
            (view.layer as? CAMetalLayer)?.displaySyncEnabled=false
            for _ in 0..<18 {try await present()}
            // Short benchmarks start the sampled hour near its end so a
            // real settlement occurs while measuring every resolution.
            if duration<Double(s.city.calendar.rate.secondsPerHour)+2 {
                let ticks=max(12,min(s.city.calendar.rate.secondsPerHour*25-1,Int(duration*10)))
                s.city.calendar.within=CityCalendar.units-ticks*s.city.calendar.rate.rawValue
                print("Short sample · seeded phase \(s.city.clockLabel), \(ticks) steps to settlement")
            }
            try drain()
            guard let t=r.targets,t.outputW==w,t.outputH==h,t.kind == .temporal,t.reconstructing else{throw Violation("output mismatch")}
            s.capture=folder.appendingPathComponent("Northbank-\(w).png")
            try await present()
            try drain()
            let firstHour=s.city.town.hour,firstTick=s.city.tick,firstFrame=r.frame
            let firstVisits=s.city.traffic.statistics.lifetime
            let firstArrivals=s.city.traffic.arrivals,first=Soak.rss()
            var intervals=[Double](),peak=first,previousHour=firstHour
            var updates=0,assignment=0,sourceCount=0,signals=0
            var work=Array(repeating:0.0,count:18)
            let samples=Samples();r.stats=samples
            let start=CACurrentMediaTime()
            var last=start
            while CACurrentMediaTime()-start<duration {
                s.viewRig.camera.yaw+=0.00051
                try await present()
                let now=CACurrentMediaTime()
                intervals.append((now-last)*1000);last=now
                if s.city.town.hour>previousHour {
                    previousHour=s.city.town.hour;peak=max(peak,Soak.rss())
                    updates+=s.city.census.settlement?.updated ?? 0
                    assignment+=s.city.traffic.statistics.requested
                    sourceCount+=s.city.traffic.statistics.microscopic
                    signals+=s.city.traffic.statistics.red
                    for j in work.indices {work[j]+=s.latestTiming.elapsed[j]}
                }
            }
            try drain()
            let seconds=CACurrentMediaTime()-start,count=r.frame-firstFrame
            r.stats=nil
            intervals.sort()
            let (times,errors)=samples.read()
            let a=s.city.traffic.statistics
            let hours=s.city.town.hour-firstHour
            guard times.count==count,intervals.count==count,count>0,errors==0,hours>=1,s.city.tick>firstTick,
              s.latestTiming.valid,s.city.people.count==s.city.town.population,s.city.census.net==s.city.people.count,
              blocks<40 || s.city.people.count>=1_000_000,a.err==0,s.city.town.reports?.residual==0,s.city.town.closing?.residual==0
              else{throw Violation("live audit \(hours) h \(count) submitted, \(times.count) complete, Population \(s.city.people.count)")}
            print(String(format:"%d × %d from %d × %d | %d frames, %.2f s, %.2f FPS | GPU p50 %.2f p95 %.2f ms | present p50 %.2f p95 %.2f p99 %.2f max %.2f ms",w,h,t.width,t.height,count,seconds,Double(count)/seconds,times[count/2],times[count*95/100],intervals[count/2],intervals[count*95/100],intervals[count*99/100],intervals.last!))
            print("Progress \(firstHour)→\(s.city.town.hour) h, \(s.city.tick-firstTick) hydrology steps, \(updates) daily resident settlements, \(assignment) requests, \(a.lifetime-firstVisits) assigned or rejected in lane model, \(sourceCount) promoted, \(signals) controlled movements, \(s.city.traffic.arrivals-firstArrivals) street arrivals, \(s.city.traffic.running.count) active detailed agents, \(s.skippedEpochs) stale jobs")
            print("RSS \(first>>20)…\(peak>>20) MiB. Metal peak \(r.high>>20) MiB. Routing \(s.built.streets.mobility.bytes>>20) MiB. Resident slabs \(s.city.people.residentBytes>>20) MiB.")
            print("S01…S18 mean ms: "+work.map{String(format:"%.2f",$0/Double(hours))}.joined(separator:" "))
            fflush(stdout)
        }
        s.paused=true
        let url=folder.appendingPathComponent("Northbank.fel")
        let snapshot=s.city
        try await Task.detached {
            try WorldFile.write(snapshot,to:url)
            let copy=try WorldFile.read(url)
            guard copy.people==snapshot.people,copy.roadFlow==snapshot.roadFlow,copy.town.lots==snapshot.town.lots,
                  copy.traffic.running.map(\.position)==snapshot.traffic.running.map(\.position) else{throw Violation("live restore mismatch")}
        }.value
        print("Live save verified at \(snapshot.tick), \(snapshot.people.count) residents, \(snapshot.town.population) on municipal books.")
        desktop.window.orderOut(nil)
    }
}
