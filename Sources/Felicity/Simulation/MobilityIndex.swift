import Foundation
import simd
import CivicCore
import FelicityContracts

struct LinkMeter:Sendable,Equatable {
    var counts=SIMD4<Int32>.zero   // flow per hour, carried queue, aggregate delay, passed
    var performance=V4.zero        // minutes, saturation, peak queue fraction, incident risk
    var valid:Bool {
        simd_reduce_min(counts)>=0 && (0...7).contains(performance.y) && (0...1).contains(performance.z) &&
        performance.x>=0 && performance.x<1e9 && (0...1).contains(performance.w)
    }
}
struct MobilityStats:Codable,Equatable,Sendable {
    var requested=0,driving=0,walking=0,cycling=0,transit=0,transfers=0
    var arrived=0,active=0,blocked=0,microscopic=0,cancelled=0,spilled=0,late=0
    var parked=0,drivers=0,evictions=0,searches=0,queued=0,rerouted=0,red=0
    var fare:Int64=0,tolls:Int64=0,parking:Int64=0,charged:Int64=0,distance:Int64=0,duration:Int64=0,delay:Int64=0
    var lifetime:Int64=0,lifetimeCompleted:Int64=0,lifetimeBlocked:Int64=0
    var policyConflicts:Int?
    var assigned:Int {driving+walking+cycling+transit}
    var err:Int{requested-assigned-microscopic-blocked}
    static let empty=Self()
    init(){}
    init(_ result:FelFlowResult,previous:Self) {
        policyConflicts=Int(result.policyConflicts)
        requested=Int(result.requested);driving=Int(result.privateTrips);walking=Int(result.walk)
        cycling=Int(result.cycle);transit=Int(result.riding);transfers=Int(result.transfers)
        arrived=Int(result.arrived);active=Int(result.active);blocked=Int(result.invalid)
        microscopic=Int(result.promoted);cancelled=Int(result.abandoned);spilled=Int(result.full)
        late=Int(result.late);parked=Int(result.parked);drivers=Int(result.drivers);evictions=Int(result.evictions)
        searches=Int(result.searches);queued=Int(result.peakQueue);rerouted=Int(result.reroutes);red=Int(result.signalStops)
        fare=result.fares;parking=result.parking;tolls=result.tolls;charged=result.charged
        distance=result.metres;duration=result.cost;delay=result.delay
        lifetime=previous.lifetime+Int64(requested)-Int64(microscopic)
        lifetimeCompleted=previous.lifetimeCompleted+Int64(arrived)
        lifetimeBlocked=previous.lifetimeBlocked+Int64(blocked+cancelled)
    }
}
struct Ridership:Codable,Equatable,Sendable {
    var board=0,off=0,transfers=0,refused=0,volume=0,peak=0
    var receipts:Int64=0
    init(){}
    init(_ value:FelBoard) {
        board=Int(value.board);off=Int(value.alight);transfers=Int(value.changing)
        refused=Int(value.denied);volume=Int(value.load);peak=Int(value.peak);receipts=value.income
    }
}
struct TripResolution:Codable,Equatable,Sendable {
    var actor:Int,destination:Int,interrupted:Bool,releaseBay:Bool?
    var cab:CabBooking?
    var hire:Int?
}
struct Meeting:Sendable {
    var totals=MobilityStats()
    var stops=[Int:[Ridership]]()
    var calls=[StationCall]()
    var phoneTrips=[FelRadioTrip]()
    var links=[LinkMeter]()
    var volumeByRoad=[Int:Int]()
}
extension Population {
    func offered(maximum:Int,stride:Int)->[FelVisit] {
        guard maximum>0,visits>0,let stride=Int32(exactly:stride),stride>0 else{return []}
        // The native sampler gives priority to street parking in the first
        // third of its capacity. Beyond three times the visit count neither
        // pass can select any additional trips.
        let capacity=Swift.min(maximum,visits*3)
        guard let limit=Int32(exactly:capacity) else{return []}
        return [FelVisit](unsafeUninitializedCapacity:capacity){out,n in
            n=Int(fel_roll_offer(pointerView,stride,limit,out.baseAddress))
        }
    }
}

/// The City and the renderer own snapshots. Only an immutable street graph retains
/// the expensive reverse search tables, serialized by this lock during cache fills.
final class MobilityIndex:@unchecked Sendable {
    private let lock=NSLock()
    private var cached:OpaquePointer?
    private var applied=[Int:Control]()
    private var size=0
    private var lowMemory=false
    var bytes:Int {lock.withLock{size}}
    deinit {if let cached {fel_atlas_destroy(cached)}}
    func retire(_ critical:Bool=false) {
        lock.withLock {
            if let cached {fel_atlas_destroy(cached)}
            cached=nil;size=0;lowMemory=critical
        }
    }
    static func laneKernel(_ g:StreetGraph,rules:[Int:Control],user:RoadUser)->([FelLaneState],[FelConnection],[SignalProgram?]) {
        let shape=g.lanes
        let walking=g.walkways
        var states=[FelLaneState](),arcs=[FelConnection]()
        let profile=TravelProfile(user:user,dispatched:user == .rescue)
        states.reserveCapacity(shape.lanes.count+walking.points.count)
        let signals=shape.junctions.map{$0.program(rules)}
        for (i,l) in shape.lanes.enumerated() {
            let r=shape.runs[l.corridor],c=shape.centroids[l.corridor]
            let length=max(0.1,r.end-r.start),speed=max(1,min(profile.speed,shape.speed(l,control:rules[l.road])))
            let allowed=shape.hasPassage(i,profile,rules,[])
            let clearance=Int32(l.role.cycleFacility ? 2700:g.styles[l.road]?.kind == .freeway ? 2250:1840)
            let v=FelLaneState(run:Int32(l.corridor),road:Int32(l.road),lane:Int32(i),side:Int32(l.sign),
                               capacity:clearance,kind:0,access:allowed ? (l.loanInlet<0 ? 1:2):0,toll:Int32(clamping:rules[l.road]?.toll ?? 0),
                               length:length,seconds:length/speed,x:c.x,z:c.y)
            states.append(v)
            if !allowed {continue}
            for exit in l.loanInlet<0 ? r.lanes:i..<(i+1) {
                if !shape.canChange(from:i,to:exit,meters:r.hi-r.lo,profile:profile,rules:rules,closed:[]) {continue}
                for link in shape.turnsFrom[exit] {
                    let action=shape.turns[link],pass=shape.lanes[action.dst]
                    guard shape.permits(action,profile),rules[l.road]?.blockedTurns.contains(pass.road) != true,
                          shape.hasPassage(action.dst,profile,rules,[]) else{continue}
                    if pass.loanInlet>=0 {
                        guard let site=shape.borrowLanes[pass.loanInlet]?.site,
                              site.canReach(from:l,via:shape.lanes[exit],meters:r.hi-r.lo,profile:profile) else{continue}
                    }
                    let jIdx=action.junction
                    let meta=shape.junctions[jIdx].turnMeta[action.local]
                    let priority=meta.sourcePriority
                    var delay:Float=priority == .fullStop ? 3.5:priority == .giveWay ? 2.4:priority == .priority ? 0.12:0.55
                    var capacity:Float=priority == .fullStop ? 0.37:priority == .giveWay ? 0.62:1
                    if user != .rescue,let lights=signals[jIdx] {
                        if shape.junctions[jIdx].usesDefaultProgram(rules) {
                            guard let value=meta.defaultWait else{continue}
                            delay=value
                            capacity=meta.defaultOpenRatio
                        } else {
                            let approach=ArmID(road:l.road,along:-l.sign)
                            let number=shape.lanes[exit].number
                            guard let value=lights.expectedWait(approach,action.turn,lane:number) else{continue}
                            delay=value
                            var open=0
                            for phase in lights.phases where phase.heads.contains(where:{$0.arm==approach && $0.arrows(number).permits(action.turn)}) {
                                open+=phase.duration
                            }
                            capacity=action.turn == .rightTurn && lights.freeRight(approach) ? 1:Float(open)/Float(lights.cycle)
                        }
                    }
                    let speedAtTurn=action.turn == .through ? speed:min(speed,action.turn == .turnAround ? 3.5:8)
                    let seconds=action.length/speedAtTurn+delay+Float(abs(l.number-shape.lanes[exit].number))*3.2
                    arcs.append(FelConnection(from:Int32(i),to:Int32(action.dst),gate:Int32(action.junction),turn:Int32(link),
                                              exit:Int32(exit),seconds:seconds,green:capacity,distance:action.length))
                }
            }
        }
        return (states,arcs,signals)
    }
    /// Preserve the graph offset when walking states follow driving lanes.
    /// Native access 2 keeps a crossing island in paths but out of door and
    /// platform searches, just like the portal index in FootNetwork.
    static func appendWalkways(_ walking:FootNetwork,signals:[SignalProgram?],
                               states:inout [FelLaneState],arcs:inout [FelConnection]) {
        let base=states.count
        for (i,v) in walking.points.enumerated() {
            let p=v.position
            states.append(FelLaneState(run:Int32(v.key.run),road:Int32(v.road),lane:Int32(i),side:Int32(v.key.side),capacity:0,kind:1,
                                       access:v.key.crossingOnly ? 2:1,toll:0,length:0,seconds:0,x:p.x,z:p.z))
            for edge in walking.links[i] {
                var time=edge.meters/1.42
                if edge.crossing>=0,let arm=edge.arm,let lights=signals[edge.crossing] {
                    guard let wait=lights.expectedWait(arm,.through,pedestrian:true) else{continue}
                    time+=wait
                }
                arcs.append(FelConnection(from:Int32(i+base),to:Int32(edge.goal+base),gate:Int32(edge.crossing),turn:-1,exit:-1,
                                          seconds:time,green:1,distance:edge.meters))
            }
        }
    }
    private func compile(_ g:StreetGraph,rules:[Int:Control])throws->OpaquePointer {
        if let cached,applied==rules{return cached}
        if let cached {fel_atlas_destroy(cached);self.cached=nil;size=0}
        let shape=g.lanes
        var (states,arcs,signals)=Self.laneKernel(g,rules:rules,user:.privateCar)
        Self.appendWalkways(g.walkways,signals:signals,states:&states,arcs:&arcs)
        // Build only the mobility layers required by the active plan. The
        // physical lane index stays the same across the native and Swift paths.
        let hasCycle=shape.lanes.contains{$0.role.cycleFacility}
        let needsBike=hasCycle || shape.lanes.contains{$0.allowed.allows(.electricCycle) != $0.allowed.allows(.privateCar)}
        let needsMotor=shape.lanes.contains{$0.allowed.allows(.motorcycle) != $0.allowed.allows(.privateCar)}
            || shape.turns.contains{$0.allowed.allows(.motorcycle) != $0.allowed.allows(.privateCar)}
        func addMode(_ mode:RoadUser,_ id:Int32){
            let (list,turns,_)=Self.laneKernel(g,rules:rules,user:mode)
            let base=Int32(states.count)
            for var lane in list {lane.kind=id;states.append(lane)}
            for var turn in turns {turn.from+=base;turn.to+=base;turn.exit+=base;arcs.append(turn)}
        }
        if needsBike {addMode(.electricCycle,2)}
        if hasCycle {addMode(.cyclist,3)}
        if needsMotor {addMode(.motorcycle,4)}
        let ram=ProcessInfo.processInfo.physicalMemory
        let allowed=lowMemory ? 96:ram<16<<30 ? 156:320
        guard let ptr=fel_atlas_create(states,Int32(states.count),arcs,Int32(arcs.count),Int32(shape.runs.count),Int64(allowed)<<20)
        else{throw Violation("capacity")}
        cached=ptr;applied=rules
        return ptr
    }
    /// Populate the same cache used by perform() without touching the resident
    /// roll, booking a parking place, or advancing any city clock. The real
    /// assignment checks the policy and portal signatures again under this
    /// lock. Never replace a newer cache, including one built after an edit.
    func prime(_ graph:StreetGraph,town:Town) {
        lock.withLock {
            guard !Task.isCancelled,!lowMemory,cached==nil,
                  let atlas=try? compile(graph,rules:town.rules) else{return}
            var portals=[FelPortal]()
            let entries=Self.doors(town,graph)
            let schedule=Self.services(town,graph,doors:&portals)
            guard !Task.isCancelled,
                  fel_atlas_prepare(atlas,entries,Int32(entries.count),schedule,Int32(schedule.count),
                                    portals,Int32(portals.count))==1 else {
                fel_atlas_destroy(atlas);cached=nil;size=0;return
            }
            size=Int(fel_atlas_resident(atlas))
        }
    }
    static func doors(_ town:Town,_ g:StreetGraph)->[FelDoor] {
        var doors=town.lots.map {l in
            var run:Int32 = -1,side:Int32=1
            if let k=g.address(l),l.active,l.born+3<=town.hour {
                run=g.routing.vertex[k]
                let n=g.nodes[k]
                side=dot(l.center-n.xyz.plane,n.normal)<0 ? -1:1
            }
            let privateOnly=l.parking?.reservedResidents ?? (l.housing>0 && l.kind != .mixed)
            let fare=privateOnly ? 0:l.kind == .garage ? (l.parking?.fee ?? town.parkingPrice):town.parkingPrice/3
            return FelDoor(id:Int32(l.id),run:run,side:side,spaces:Int32(l.spaces),restricted:privateOnly ? 1:0,
                           price:Int32(fare),discounted:town.gratis(l.district) ? 1:0,role:Int32(l.kind.category),
                           x:l.center.x,z:l.center.y,access:l.reliability)
        }
        if town.cityPolicy.checkBags {doors+=town.metroWatch().teams.map{$0.access(g)}}
        return doors
    }
    static func services(_ town:Town,_ graph:StreetGraph)->[FelStop] {
        var doors=[FelPortal]()
        return services(town,graph,doors:&doors)
    }
    /// A platform can have several outdoor entrances but only one timetable,
    /// boarding ledger and seat allocation.
    static func services(_ town:Town,_ graph:StreetGraph,doors:inout [FelPortal])->[FelStop] {
        var values=[FelStop]()
        let security=town.metroWatch()
        let checks=security.staffedHalls
        let staffing=min(1,Float(town.screeners?.filled ?? 0)/Float(max(1,security.posts)))
        for l in town.lines where l.enabled && l.seatCount>0 && l.mode != .freightRail && l.mode != .walking && l.mode != .bike {
            guard let roster=l.dispatches,roster.hour==town.hour else{continue}
            let fleet=l.configuration
            let headway=roster.interval
            let shift=roster.finishing != true && l.runs(back:false) ? l.phase(roster,back:false) : -1
            let returning=roster.finishing != true && l.runs(back:true) ? l.phase(roster,back:true) : -1
            for (j,k) in roster.stopIDs.enumerated(){
                let station=l.route.flatMap{town.metro?.stations[$0.stops[k]]}
                let number=station?.concourse ?? 0
                var penalty=station?.accessTime ?? 0
                if l.mode == .subway && checks.contains(number) {penalty+=14+(1-staffing)*32}
                var portals=[TransitEntrance.Portal]()
                var p=station?.access.first ?? l.stops[k]
                var node:Int?
                var primarySide=0
                if let station {
                    for entrance in station.access {
                        let extra=(distance(entrance,station.center.plane)-distance(station.home,station.center.plane))/1.55
                        let door=TransitEntrance(xy:entrance,sign:1,seconds:max(0,penalty+extra),inbound:false)
                        if let access=door.resolve(graph,host:nil) {portals.append(access)}
                    }
                }else if let calls=l.callsAt,calls.indices.contains(k) {
                    portals=calls[k].platforms(for:l,street:graph)
                }else{
                    node=graph.closest(p,limit:180,frontage:true)
                }
                if let first=portals.first {
                    p=first.xy;node=first.node;primarySide=first.side;penalty=first.seconds
                    for entry in portals.dropFirst() {
                        doors.append(FelPortal(platform:Int32(values.count),run:Int32(entry.run),side:Int32(entry.side),
                                               x:entry.xy.x,z:entry.xy.y,seconds:entry.seconds))
                    }
                }
                let run=portals.first?.run ?? graph.routing.address(node) ?? -1
                let wear=node.map{town.wear[graph.nodes[$0].road] ?? 0} ?? 0
                let revenueRisk=max(0.3,min(1,Float(fleet.maintenance)*0.01))
                values.append(FelStop(line:Int32(l.id),run:Int32(run),stop:Int32(j),kind:Int32(l.mode.model),
                   seats:Int32(l.seatCount),every:Int32(headway),fare:Int32(l.fare),transfers:1,
                   x:p.x,z:p.y,seconds:roster.arrivals[j],wear:wear,phase:Int32(shift),back:Int32(returning),
                   concourse:Int32(number),firstHour:Int32(fleet.first ?? 0),lastHour:Int32(fleet.last ?? 0),
                   access:penalty,reliability:revenueRisk,serviceSeconds:roster.journey,entranceSide:Int32(primarySide)))
            }
        }
        return values
    }
    func perform(_ population:inout Population,graph:StreetGraph,traffic:Traffic,town:Town,prior:[LinkMeter])throws->Meeting {
        try lock.withLock {
            let clock=town.hour
            let atlas=try compile(graph,rules:town.rules)
            var portals=[FelPortal]()
            let entries=Self.doors(town,graph),schedule=Self.services(town,graph,doors:&portals)
            let lanes=graph.lanes
            let hasClosures = !town.incidents.isEmpty || town.lift.values.contains(true)
            let block=hasClosures ? Set(town.incidents.keys).union(town.lift.filter{$0.value}.keys):Set<Int>()
            let access=graph.policies(town)
            var data=[FelStream](repeating:FelStream(),count:lanes.runs.count)
            for (k,r) in lanes.runs.enumerated(){
                data[k].open = (hasClosures && block.contains(r.road)) ? 0:1
                data[k].fuelMask=UInt32(access.law(at:k)&(3 | TrafficLaw.motorcycleMask))
                data[k].friction=town.wear[r.road] ?? 0
                if prior.count==data.count {
                    data[k].queued=prior[k].counts.y;data[k].density=prior[k].performance.y
                }
            }
            access.incidents.apply(lanes,to:&data)
            for hit in town.accidents ?? [] where data.indices.contains(hit.corridor) && !hit.cleared {
                data[hit.corridor].blocked |= UInt64(1) << (hit.lane&63)
            }
            for m in traffic.running {
                if let i=m.currentLane,lanes.lanes.indices.contains(i) {
                    data[lanes.lanes[i].corridor].microVehicles+=1
                }
            }
            for item in town.exchange.incoming where item.status == .loading || item.status == .inMotion {
                if let path=item.journey {
                    for run in path.corridors where run>=0 && run<data.count {data[Int(run)].microVehicles+=2}
                }
            }
            if let fleet=town.publicWorks {
                for op in fleet.operations where op.truck==nil {
                    if let out=op.route {for k in out.corridors where data.indices.contains(Int(k)) {data[Int(k)].microVehicles+=1}}
                    if let back=op.reverse {for k in back.corridors where data.indices.contains(Int(k)) {data[Int(k)].microVehicles+=1}}
                }
            }
            guard fel_atlas_prepare(atlas,entries,Int32(entries.count),schedule,Int32(schedule.count),portals,Int32(portals.count))==1 else{
                fel_atlas_destroy(atlas);cached=nil;size=0
                throw Violation("capacity")
            }
            let priorCalls=(town.calls ?? []).map(\.wire)
            guard fel_seed_calls(atlas,priorCalls,Int32(priorCalls.count))==1 else{throw Violation("capacity")}
            var boards=[FelBoard](repeating:FelBoard(),count:schedule.count)
            var result=FelFlowResult()
            result.hour=Int32(clock);result.price=Int32(town.parkingPrice)
            result.radius=Int32(traffic.preferences.parkSearch)
            result.rain=town.environment.wet;result.ice=town.environment.snow
            let count=Int32(data.count)
            let ok=population.withTransaction(or:Int32(0)){roll in
                fel_atlas_assign(atlas,roll,entries,Int32(entries.count),&data,count,schedule,&boards,Int32(schedule.count),&result)
            }
            guard ok==1 else{throw Violation("mobilityAudit")}
            size=Int(fel_atlas_resident(atlas))
            var out=Meeting()
            var tripCount:Int32=0
            if let trips=fel_radio_trips(atlas,&tripCount),tripCount>0 {
                guard tripCount<=Population.limit else{throw Violation("mobilityAudit")}
                out.phoneTrips=Array(UnsafeBufferPointer(start:trips,count:Int(tripCount)))
            }
            var countCalls:Int32=0
            if let first=fel_read_calls(atlas,&countCalls),countCalls>0 {
                guard countCalls<=1048576 else{throw Violation("capacity")}
                out.calls=UnsafeBufferPointer(start:first,count:Int(countCalls)).map(StationCall.init)
            }
            out.totals=MobilityStats(result,previous:traffic.statistics)
            guard out.totals.err==0 else{throw Violation("mobilityAudit")}
            for (i,v) in boards.enumerated(){out.stops[Int(schedule[i].line),default:[]].append(Ridership(v))}
            var maxRoad=0
            var dense=true
            for r in lanes.runs {
                if r.road<0 || r.road>65536 {dense=false;break}
                if r.road>maxRoad {maxRoad=r.road}
            }
            out.links.reserveCapacity(data.count)
            if dense && maxRoad>=0 {
                var totals=[Int](repeating:0,count:maxRoad+1)
                var samples=[Int](repeating:0,count:maxRoad+1)
                for k in 0..<data.count {
                    let f=data[k],id=lanes.runs[k].road
                    totals[id]+=Int(f.volume);samples[id]+=1
                    out.links.append(LinkMeter(counts:SIMD4(f.volume,f.queued,f.wait,f.passes),performance:V4(f.seconds/60,f.density,f.peak,f.blocked != 0 ? 1:0)))
                }
                for id in 0...maxRoad where samples[id]>0 {
                    out.volumeByRoad[id]=totals[id]/samples[id]
                }
            } else {
                var totals=[Int:Int](),samples=[Int:Int]()
                for k in 0..<data.count {
                    let f=data[k],id=lanes.runs[k].road
                    totals[id,default:0]+=Int(f.volume);samples[id,default:0]+=1
                    out.links.append(LinkMeter(counts:SIMD4(f.volume,f.queued,f.wait,f.passes),performance:V4(f.seconds/60,f.density,f.peak,f.blocked != 0 ? 1:0)))
                }
                for (id,n) in totals {out.volumeByRoad[id]=n/max(1,samples[id] ?? 1)}
            }
            return out
        }
    }
}
extension Traffic {
    mutating func recordDrops(_ state:DriverState,finished:Bool) {
        guard let first=state.deliveryID else{return}
        let moment=simulationTime
        func record(_ order:Int,_ stop:Int) {
            let delivered=state.stopIndex>=stop
            guard finished || state.stopIndex==stop,
                  (handoffs?.count ?? 0)<DeliveryDesk.limit*2,
                  handoffs?.contains(where:{$0.id==order}) != true else{return}
            if handoffs==nil {handoffs=[]}
            handoffs?.append(DeliveryReceipt(id:order,vehicle:state.id,atDoor:delivered,
                                             deliveredAt:delivered ? moment:nil))
        }
        record(first,state.unloading ?? 1)
        for item in state.consignments ?? [] {record(item.order,item.stop)}
    }
    mutating func resolve(_ m:Move,interrupted:Bool) {
        if let journey=m.highway,!interrupted {
            if journey.through {regional?.crossed+=1;return}
            if journey.to>0,let id=m.driver?.passengerID,let car=m.model,regional != nil {
                regional?.departed+=1
                let visit=RegionalFlow.Visit(actor:id,gate:journey.to,home:m.origin,paint:m.livery,car:car,
                                             due:simulationTime+25+Double(hashF(id))*65)
                regional?.visiting.append(visit)
                return
            }
            regional?.returned+=1
        }
        if let state=m.driver,state.deliveryID != nil {recordDrops(state,finished:true)}
        if let job=m.driver?.taskID {
            if reports==nil {reports=[]}
            if (reports?.count ?? 0)<Self.cap {reports?.append(FleetResponse(job:job,interrupted:interrupted))}
        }
        if let driver=m.driver,let order=driver.cargoID {
            if cargoReceipts==nil {cargoReceipts=[]}
            if (cargoReceipts?.count ?? 0)<Self.cap {
                cargoReceipts?.append(CargoReceipt(order:order,vehicle:driver.id,returned:interrupted,rail:driver.wagons==nil ? nil:true))
            }
            for other in driver.wagons?.waybills ?? [] where (cargoReceipts?.count ?? 0)<Self.cap {
                cargoReceipts?.append(CargoReceipt(order:other,vehicle:driver.id,returned:interrupted,rail:true))
            }
        }
        guard let id=m.driver?.passengerID else{return}
        if transfers==nil {transfers=[]}
        if m.highway?.from==0 {
            transfers?.append(TripResolution(actor:id,destination:m.origin,interrupted:true,releaseBay:nil))
            return
        }
        if let party=m.driver?.street,let other=party.companion {
            let dropped=party.journey == .dropOff && (m.driver?.stopIndex ?? 0)>0
            let last=dropped ? party.stop ?? m.destination:m.destination
            transfers?.append(TripResolution(actor:id,destination:last,interrupted:interrupted && !dropped,releaseBay:nil))
            transfers?.append(TripResolution(actor:other.id,destination:m.destination,interrupted:interrupted,releaseBay:nil))
            if let partner=party.partner {transfers?.append(TripResolution(actor:partner.id,destination:m.destination,interrupted:interrupted,releaseBay:nil))}
            return
        }
        if m.driver?.cab != nil || m.driver?.hire != nil || (transfers?.count ?? 0)<Self.cap*4 {
            transfers?.append(TripResolution(actor:id,destination:m.destination,interrupted:interrupted,
                                            releaseBay:interrupted && m.driver?.parking != nil,cab:m.driver?.cab,hire:interrupted && (m.driver?.stopIndex ?? 0)<2 ? m.driver?.hire?.bike:nil))
        }
    }
}
extension City {
    mutating func holdPassengers(since vehicle:Int){
        var dropped=0
        for i in traffic.running.indices {
            let m=traffic.running[i]
            if let d=m.driver,d.id>=vehicle,let id=d.passengerID {
                if let slot=d.parking,!people.reserveForDriver(id,key:slot.key) {
                    traffic.running[i].rate = -1;dropped+=1
                    continue
                }
                let party=d.street
                let goal=m.highway?.from==0 ? m.origin:(party?.journey == .dropOff ? (party?.stop ?? m.destination):m.destination)
                people.arrive(id,at:goal,day:town.day,status:2)
                if let other=party?.companion {people.arrive(other.id,at:m.destination,day:town.day,status:2)}
                if let partner=party?.partner {people.arrive(partner.id,at:m.destination,day:town.day,status:2)}
            }
        }
        if dropped>0 {traffic.running.removeAll{$0.rate<0};traffic.denied+=dropped}
        traffic.separateDepartures()
    }
    mutating func ingestReceipts(){
        traffic.postFreight(&town)
        if let receipts=traffic.transfers {
            for trip in receipts {
                if let key=trip.hire,town.cycling?.claims[key]?.actor==trip.actor {town.cancelRide(key)}
                if let cab=trip.cab {settleCab(cab,interrupted:trip.interrupted);continue}
                if trip.releaseBay==true {
                    people.reserveForDriver(trip.actor,key:0)
                    // Releasing a stationary vehicle's space must not end
                    // an unrelated trip made on foot or by transit.
                    if trip.destination==0 && trip.interrupted {continue}
                }
                people.arrive(trip.actor,at:trip.destination,day:town.day,status:trip.interrupted ? 4:0)
            }
            traffic.transfers=nil
        }
    }
    mutating func allocateMobility(_ graph:StreetGraph)throws {
        town.prepareTransit(graph:graph)
        var state=try graph.mobility.perform(&people,graph:graph,traffic:traffic,town:town,prior:roadFlow)
        try town.boardRegional(&state)
        town.recordWorkTravel(state.phoneTrips,people:people)
        radio.book(state.phoneTrips,at:town.hour,people:people)
        roadFlow=state.links;traffic.roadVolumes=state.volumeByRoad;traffic.strategic=state.totals
        town.roadIncome+=state.totals.charged
        town.calls=state.calls.isEmpty ? nil:state.calls
        let byLine=Dictionary(grouping:state.calls,by:{Int($0.line)})
        for i in town.lines.indices {
            let id=town.lines[i].id
            town.lines[i].post(state.stops[id] ?? [],byLine[id] ?? [],hour:town.hour)
        }
        town.railService()
        if !traffic.parked.isEmpty {
            let lost=traffic.parked.compactMap{key,p in
                if let id=p.owner,people.card(id)?.parked != Int64(key) {return (key,id)}
                return nil
            }
            for (key,actor) in lost {
                traffic.releaseObstruction(key)
                traffic.parked.removeValue(forKey:key)
                traffic.parkingLedger?.owners.removeValue(forKey:actor)
            }
        }
    }
}
