import Foundation
import simd
import FelicityContracts

/// Inspect the actual exit reservation, headway and signal verdict without
/// mutating the saved city. Useful with checkpoints from any long play session.
enum TrafficDiagnosis {
    /// Queue replay schedules no new demand or emergency calls. The expiry
    /// of an existing timed restriction still follows the saved city rate.
    /// Keep this projection separate from the city's ledger and calendar.
    struct ClosureClock {
        private var calendar:CityCalendar
        private var hour:Int
        init(_ city:City){calendar=city.calendar;hour=city.town.hour}
        mutating func step(_ city:inout City,graph:StreetGraph) {
            guard city.town.incidentCount>0 else{city.tickTraffic(1,graph);return}
            var ticks=CityCalendar.ticksPerSecond
            while ticks>0 {
                let batch=min(ticks,calendar.ticksToHour)
                city.tickTraffic(Float(batch)/Float(CityCalendar.ticksPerSecond),graph)
                ticks-=batch
                if calendar.advance(batch) {
                    hour+=1
                    city.town.expireIncidents(at:hour)
                }
            }
        }
    }
    static func run(_ file:URL,seconds:Int)throws {
        var c=try WorldFile.read(file)
        let g=StreetGraph(c.plan,try Network(c.plan,land:c.land))
        print("Checkpoint • \(file.lastPathComponent), hour \(c.town.hour), time \(c.traffic.time)s, on the street \(c.traffic.running.count), completed \(c.traffic.arrivals), removed \(c.traffic.meter.removed)")
        for k in Use.allCases {
            let sites=c.town.lots.filter{$0.kind==k && $0.trading}
            if sites.isEmpty {continue}
            print("\(k) \(sites.count) leases, insolvent \(sites.filter{$0.enterprise?.solvent==false}.count) avg profit \(sites.reduce(Int64.zero){$0+$1.profit}/Int64(sites.count)) staff \(sites.reduce(0){$0+$1.workers}) / \(sites.reduce(0){$0+$1.jobs})")
        }
        if let ids=ProcessInfo.processInfo.environment["FEL_TRIP_TRACE"] {
            let keys=Set(ids.split(separator:",").compactMap{Int($0)})
            for m in c.traffic.running {
                guard let d=m.driver,keys.contains(d.id),let path=m.guide else{continue}
                print(String(format:"Trace %d at %.2f %.2f, length %.2f",d.id,m.position.x,m.position.z,m.dimensions.x))
                if m.guide?.gates.isEmpty==false {
                    let station=m.routeStation
                    print("Station",d.id,"recorded",m.distance,"geometry",station,
                          "drift",station-m.distance,"length",m.length,"route",m.route.metres)
                    let diversion=m.bypass(in:g,town:c.town,survey:QueueSurvey(c.traffic.running),clock:c.traffic.simulationTime,trace:true)
                    print("Choice",diversion?.approach()?.link ?? -1,"gate",d.gate,"segment",d.leg,"dwell",d.dwell)
                }
                if let coupling=RoadCoupling(m.model) {
                    let front=coupling.rig(m)
                    let yaw=d.joint?.yaw ?? coupling.initial(m,front)
                    let body=coupling.spine(front,yaw:yaw,inset:0.38*m.dimensions.y/2)
                    print("Drawbar",d.id,"heading",front.axis,"rear yaw",yaw,"body",body)
                }
                if let hold=d.weave {print("Shift",d.id,hold)}
                if path.segments.indices.contains(d.leg) {
                    let segment=path.segments[d.leg]
                    print("Path",d.id,segment,"at",m.distance,"to end",segment.end-m.distance,"length",m.length)
                }
                for (id,obstacle) in c.traffic.obstructed ?? [:] where distance_squared(m.position,obstacle.position)<65*65 {
                    print("Kerb",id,obstacle)
                }
                if let access=m.onSite {
                    if let l=c.town.lots.first(where:{$0.id==access.lot}) {
                        print("Property",l.id,l.kind,l.center,l.tangent,l.drivePlan,"reverse",access.reverseEnd.map{$0-m.distance} ?? 0)
                    }
                    print("Yard \(access.lot) relative \(access.start-m.distance)..<\(access.end-m.distance), reverse \(m.reversing)")
                }
                let samples=(max(0,m.cursor-2)..<min(m.route.count,m.cursor+12)).map{j in
                    String(format:"(%.1f %.1f)",m.route[j].x,m.route[j].z)
                }
                print("Next points",samples.joined(separator:" "))
                if let lane=m.currentLane,g.lanes.lanes.indices.contains(lane) {
                    let run=g.lanes.runs[g.lanes.lanes[lane].corridor]
                    print("Lane \(lane) along \(run.lanes) options \(g.lanes.turnsFrom[lane]) next \(d.nextDetour ?? -1) rebooked \(d.detours ?? 0)")
                }
                for k in max(0,d.gate-1)..<min(d.gate+2,path.gates.count) {
                    let gate=path.gates[k]
                    guard g.lanes.turns.indices.contains(gate.link) else{continue}
                    let turn=g.lanes.turns[gate.link]
                    let node=g.lanes.junctions[turn.junction].node
                    let link=node.links[turn.local]
                    let line=String(format:"g%d j%d link%d lane%d → %d, %.2f-%.2f",k,turn.junction,gate.link,turn.src,turn.dst,gate.line-m.distance,gate.exit-m.distance)
                    let pts=link.points.enumerated().compactMap{j,p in
                        (j%4==0 || j==link.points.count-1) ? String(format:"(%.1f %.1f)",p.x,p.z):nil
                    }
                    print(line,pts.joined(separator:" "))
                }
            }
        }
        let initialRemoved=c.traffic.meter.removed
        let initialClosures=c.town.incidentCount
        var closureClock=ClosureClock(c)
        var config=c.traffic.preferences
        config.despawn=false;c.traffic.options=config
        let prior=Set(c.traffic.running.filter{$0.wait>120}.compactMap{$0.driver?.id})
        let targets=Set((ProcessInfo.processInfo.environment["FEL_TRACE_STEPS"] ?? "").split(separator:",").compactMap{Int($0)})
        for time in 0...seconds {
            if time>0 {closureClock.step(&c,graph:g)}
            if !targets.isEmpty {
                let active=c.traffic.running,field=StreetOccupancy(c.traffic.running,obstructions:c.traffic.obstructed)
                let curb=DrivewayYield(active,snapshot:field,lanes:g.lanes,trace:targets)
                let verdict=IntersectionArbiter(vehicles:active,snapshot:field,graph:g.lanes,town:c.town,time:c.traffic.simulationTime,dt:0.1,options:c.traffic.preferences,clocks:c.traffic.clocks,curbs:curb.limits)
                for i in active.indices {
                    let v=active[i]
                    guard let d=v.driver,targets.contains(d.id) else{continue}
                    let decision=verdict.verdicts[i]
                    let gate=v.approach()
                    var holders=[Int]()
                    if let gate {
                        holders=active.compactMap{m->Int? in
                            if m.approach()?.junction==gate.junction && m.driver?.granted==true {return m.driver?.id}
                            return nil
                        }
                    }
                    let ahead=field.drivingLeader(i,for:v)
                    print("Tick",time,d.id,"m",v.distance,"lead",ahead.id ?? -1,"gap",ahead.gap,"curb",curb.limits[d.id] ?? -1,"hold",holders,"free",gate.map{field.freeExit(of:$0,for:i,network:g.lanes)} ?? false,"red",decision?.red ?? false,"grant",decision?.granted ?? false,"stop",decision?.stopDistance ?? -1,"speed",v.rate,"dwell",d.dwell,"stopIndex",d.stopIndex,"detour",d.detours ?? 0)
                }
            }
            if time>0 && time != seconds {continue}
            if initialClosures>0 {
                print("Timed road and frontage restrictions \(initialClosures) → \(c.town.incidentCount) • \(c.calendar.rate.secondsPerHour) street s per city hour")
            }
            let active=c.traffic.running
            let field=StreetOccupancy(active,obstructions:c.traffic.obstructed)
            let chains=ProcessInfo.processInfo.environment["FEL_WAIT_CHAINS"]=="1"
            let traced=chains ? Set(active.lazy.filter{$0.wait>30}.compactMap{$0.driver?.id}):Set<Int>()
            let curb=DrivewayYield(active,snapshot:field,lanes:g.lanes,trace:traced)
            let arbiter=IntersectionArbiter(vehicles:active,snapshot:field,graph:g.lanes,town:c.town,time:c.traffic.simulationTime,dt:0.1,options:c.traffic.preferences,clocks:c.traffic.clocks,curbs:curb.limits)
            let waiting=active.indices.filter{active[$0].wait>90}.sorted{active[$0].wait>active[$1].wait}
            print("Additional street time \(time) s. Removed \(c.traffic.meter.removed-initialRemoved). Over 90 s \(waiting.count), no longer waiting \(prior.count-waiting.filter{prior.contains(active[$0].driver?.id ?? -1)}.count)")
            let stuck=waiting.filter{!field.members[$0].pedestrian}
            let cars=active.filter{$0.travelsOnRoad && $0.kind != 4 && $0.kind != 9}
            let taxisRemaining=cars.filter{$0.driver?.cab != nil && $0.driver?.passengerID != nil}
            print("After \(time) s • remaining \(active.count) • motor \(cars.count) stalled \(stuck.count) • cabs \(taxisRemaining.count) • road users cleared \(c.traffic.arrivals) • diversions \(c.traffic.meter.recovery) • furthest wait \(Int(waiting.first.map{active[$0].wait} ?? 0)) s")
            let critical=Set(waiting.prefix(25).compactMap{active[$0].approach()?.junction})
            let holders=active.indices.filter{(active[$0].driver?.granted ?? false) && critical.contains(active[$0].approach()?.junction ?? -1)}
            let taxis=active.indices.filter{active[$0].driver?.cab != nil}
            let dispatch=active.indices.filter{active[$0].driver?.deliveryID != nil || active[$0].driver?.taskID != nil}
            var mapped=[Int:Int]()
            for i in active.indices {
                if let id=active[i].driver?.id {mapped[id]=i}
            }
            if chains {
                print("Queue fields id wait road lane speed leader gap curb yielding lot gate exit holder allowed red stop")
                for i in active.indices where active[i].travelsOnRoad {
                    let m=active[i],v=arbiter.verdicts[i]
                    guard let d=m.driver else{continue}
                    let gate=m.approach(),lead=field.drivingLeader(i,for:m)
                    let block=gate.flatMap{field.exitBlocker(of:$0,for:i,network:g.lanes)}
                    if let gate,m.wait>=30 {
                        print("Permit",d.id,gate.junction,gate.link,gate.line-m.distance-m.dimensions.x/2,
                              gate.exit-m.distance,m.position.x,m.position.z)
                    }
                    print("Queue",d.id,Int(m.wait),m.road,m.currentLane ?? -1,m.rate,lead.id ?? -1,lead.gap,
                          curb.limit(for:d.id) ?? -1,curb.yieldingTo(for:d.id) ?? -1,m.onSite?.lot ?? -1,
                          gate?.junction ?? -1,block ?? -1,d.granted ? 1:0,v?.granted==true ? 1:0,
                          v?.red==true ? 1:0,v?.stopDistance ?? -1)
                }
            }
            var ahead=Set<Int>()
            for start in taxis+waiting.prefix(30) {
                var head=start
                while ahead.insert(head).inserted,let next=field.drivingLeader(head,for:active[head]).id,let j=mapped[next] {head=j}
            }
            var show=Set<Int>()
            let selection=taxis+Array(ahead.sorted())+Array(dispatch)
            for i in selection+waiting.prefix(18)+holders.prefix(35) {
                if !show.insert(i).inserted{continue}
                let v=active[i],d=v.driver ?? DriverState(id:-1)
                let gate=v.approach(),front=field.drivingLeader(i,for:v),decision=arbiter.verdicts[i]
                let p=v.position,dir=v.dir
                var close=[Int]()
                field.nearby(p){body in
                    if body.id != d.id && distance_squared(p,body.position)<100 {close.append(body.id)}
                }
                let label=String(format:"%d • kind %d line %d job %d road %d lane %d (%.2f,%.2f) dir (%.2f,%.2f) %.0fs %.1f/%.1f m, ahead %.1fm, near ",d.id,v.kind,v.line,d.cargoID ?? 0,v.road,v.currentLane ?? -1,p.x,p.z,dir.x,dir.y,v.wait,v.distance,v.length,front.gap)
                var report=""
                if let gate {
                    let free=field.freeExit(of:gate,for:i,network:g.lanes)
                    report=String(format:" gate %d / %d %.2f→%.2f ",gate.junction,gate.link,gate.line-v.distance,gate.exit-v.distance)
                    report+="\(gate.turn.rawValue) free \(free) claimed \(d.granted) red \(decision?.red ?? false) wait \(decision?.stopDistance ?? -1) priority \(decision?.stopped ?? -1)"
                }
                var name=v.model?.rawValue ?? "base"
                if let parcel=d.deliveryID {name+=" drop\(parcel)[\(d.stopIndex) / \(d.unloading ?? -1)]"}
                if let trip=d.cab {name+=" cab#\(trip.job)[\(d.stopIndex) / \(trip.metres)]"}
                if let call=d.assignment {name+=" "+call.rawValue}
                print(name+" "+label+"\(close.prefix(5)) leader \(front.id ?? -1)"+report+" wear \(c.town.wear[v.road] ?? 0) blocked \(c.town.incidents[v.road] != nil)")
            }
        }
    }
}
