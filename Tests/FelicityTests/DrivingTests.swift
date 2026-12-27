import Testing
import FelicityContracts
import Foundation
import simd
@testable import Felicity

func flatLab(_ y:Float=3)->Land {
  Land(bed:Array(repeating:y,count:Land.count),water:Array(repeating:.zero,count:Land.count))
}
private struct TrafficLab {
    var land=flatLab()
    var plan=Plan()
    var intersection:Junction
    var settings:JunctionSettings
    var west=ArmID(road:1,along:-1),south=ArmID(road:2,along:1)
    var east=ArmID(road:1,along:1),north=ArmID(road:2,along:-1)
    init()throws{
        try plan.make(.straight,[[-165,0],[165,0]],Section(),land)
        try plan.make(.straight,[[0,-165],[0,165]],Section(),land)
        intersection=try #require(Network(plan).junctions.first)
        settings=intersection.settings
    }
    func graph()throws->StreetGraph {
        var p=plan;p.set(settings,at:intersection)
        return StreetGraph(p,try Network(p))
    }
    mutating func alternating() {
        settings.signal=SignalProgram(phases:[
            SignalPhase(duration:16,amber:2,clearance:2,heads:[SignalHead(arm:north),SignalHead(arm:south)]),
            SignalPhase(duration:12,amber:3,clearance:1,heads:[SignalHead(arm:west),SignalHead(arm:east)])
        ])
    }
}

@Test func movementPerArm()throws {
    var lab=try TrafficLab()
    let graph=try lab.graph()
    let a=try #require(graph.closest([-130,0])),b=try #require(graph.closest([0,130]))
    let path=try #require(graph.route(a,b))
    let gate=try #require(path.guide?.gates.first)
    #expect(gate.source.arm==lab.west)
    #expect(gate.source.lane==3)
    #expect(gate.target.arm==lab.south)
    #expect(gate.turn == .rightTurn)
    #expect(path.guide?.gates.count==1)
    let only=lab.west.end(2),target=lab.south.end(2)
    lab.settings.modify(only){$0.explicit=[target]}
    lab.settings.modify(lab.west.end(3)){$0.arrows=ArrowSet(rawValue:Maneuver.through.bit)}
    var g=try lab.graph()
    let redirected=try #require(g.route(a,b))
    let actual=try #require(redirected.guide?.gates.first)
    #expect(actual.source==only && actual.target==target)
    let active=g.lanes.junctions[0].node
    let exactLink=try #require(active.links.first{$0.from==only && $0.to==target})
    #expect(redirected.points.contains{distance($0.plane,exactLink.points[16].plane)<0.05})
    lab.settings.modify(only){$0.allowed.remove(.group(.freightTruck))}
    g=try lab.graph()
    #expect(g.route(a,b,truck:true)==nil)
    #expect(g.route(a,b,truck:false) != nil)
    let fromEast=try #require(g.closest([130,0]))
    #expect(g.route(fromEast,b,truck:true) != nil)
    lab.settings.modify(only){$0.explicit=[]}
    g=try lab.graph()
    #expect(g.route(a,b)==nil)
}
@Test func enoughRoomToWeave()throws {
    var lab=try TrafficLab()
    var graph=try lab.graph()
    let far=try #require(graph.closest([-145,0]))
    let near=try #require(graph.closest([-23,0]))
    let dest=try #require(graph.closest([0,145]))
    let profile=TravelProfile(originLane:2)
    let valid=try #require(graph.drive(far,dest,profile:profile))
    #expect(valid.guide?.laneChanges==1)
    #expect(graph.drive(near,dest,profile:profile)==nil)
    lab.plan.roads[0].orders=[SectionOrder(station:0.2,sign:1,lane:2,change:false)]
    graph=try lab.graph()
    #expect(graph.drive(far,dest,profile:profile)==nil)
    let other=try #require(graph.drive(far,dest,profile:TravelProfile(originLane:3)))
    #expect(other.guide?.laneChanges==0)
}
@Test func uTurnsAndArrowEdits()throws {
    var lab=try TrafficLab()
    let g=try lab.graph()
    let a=try #require(g.closest([-140,0])),b=try #require(g.closest([-120,0]))
    let profile=TravelProfile(originLane:2,destinationLane:1)
    #expect(g.drive(a,b,profile:profile)==nil)
    lab.settings.modify(lab.west){$0.uTurns=true}
    let u=try lab.graph()
    let route=try #require(u.drive(a,b,profile:profile))
    #expect(route.guide?.gates.first?.turn == .turnAround)
    #expect(route.points.count>25)
}
@Test func timedSignalsAndPhysicalStops()throws{
    var lab=try TrafficLab();lab.alternating()
    let g=try lab.graph(),program=try #require(lab.settings.signal)
    #expect(program.cycle==36)
    #expect(program.aspect(lab.north,.through,at:15.99) == .green)
    #expect(program.aspect(lab.north,.through,at:16.01) == .amber)
    #expect(program.aspect(lab.north,.through,at:18.5) == .red)
    #expect(program.aspect(lab.east,.through,at:19.99) == .red)
    #expect(program.aspect(lab.east,.through,at:20) == .green)
    #expect(program.expectedWait(lab.west,.through)==8)
    let a=try #require(g.closest([-80,0])),b=try #require(g.closest([138,0]))
    let path=try #require(g.route(a,b))
    let stop=try #require(path.guide?.gates.first?.line)
    var t=Town(),traffic=Traffic()
    #expect(traffic.add(path,origin:1,to:2,kind:0)==true)
    for _ in 0..<190 {traffic.advance(0.1,town:&t,net:g)}
    let waiting=try #require(traffic.running.first)
    #expect(waiting.rate<0.01)
    #expect(waiting.distance+2.32<=stop+0.01)
    #expect(stop-waiting.distance-2.32<0.08)
    for _ in 0..<240 {traffic.advance(0.1,town:&t,net:g)}
    #expect(traffic.arrivals==1 && traffic.meter.redWait>0)
}
@Test func occupancyPriorityAndStability()throws{
    var lab=try TrafficLab()
    lab.settings.modify(lab.west){$0.priority = .priority}
    lab.settings.modify(lab.north){$0.priority = .giveWay}
    let g=try lab.graph()
    let west=try #require(g.route(g.closest([-145,0])!,g.closest([145,0])!))
    let north=try #require(g.route(g.closest([0,-145])!,g.closest([0,145])!))
    var t=Town(),traffic=Traffic()
    #expect(traffic.add(north,origin:3,to:4,kind:0)==true)
    #expect(traffic.add(west,origin:1,to:2,kind:0)==true)
    var order=[Int]()
    for _ in 0..<420 {
        traffic.advance(0.1,town:&t,net:g)
        if traffic.running.count==2 {
            let m=traffic.running
            #expect(distance(m[0].position,m[1].position)>3.3)
            for v in m where v.driver?.granted==true && !order.contains(v.origin) {order.append(v.origin)}
        }
    }
    #expect(order.first==1)
    #expect(traffic.arrivals==2)
}
@Test func segmentPoliciesAndSignalRestore()throws {
    var lab=try TrafficLab()
    lab.alternating()
    lab.settings.signal?.offset=8
    lab.settings.signal?.group=3
    lab.plan.set(lab.settings,at:lab.intersection)
    lab.plan.roads[0].orders=[SectionOrder(station:0.2,sign:1,lane:nil,speed:25,access:.group(.publicBus))]
    let g=try lab.graph()
    let a=g.closest([-80,0])!,b=g.closest([80,0])!
    #expect(g.route(a,b)==nil)
    #expect(g.route(b,a) != nil)
    let bus=try #require(g.route(a,b,transit:true))
    var c=City(land:lab.land,plan:lab.plan)
    c.traffic.add(bus,origin:1,to:2,kind:2);c.tickTraffic(0.2,g)
    let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:file)}
    try WorldFile.write(c,to:file)
    let read=try WorldFile.read(file)
    #expect(read.plan==c.plan)
    #expect(read.traffic.running.first?.guide==bus.guide)
    #expect(read.traffic.running.first?.driver?.id==1)
    #expect((try BuiltWorld(read)).net.junctions.first?.active==lab.settings)
}
@Test func accessibleCrossings()throws{
    var lab=try TrafficLab()
    let g=try lab.graph()
    let a=try #require(g.closest([-113,0])),b=try #require(g.closest([-79,0]))
    let crossing=try #require(g.footpath(a,b,startSide:1,endSide:-1))
    #expect(crossing.guide?.gates.count==1)
    #expect(crossing.guide?.gates.first?.source.arm==lab.west)
    lab.settings.modify(lab.west){$0.crosswalk=false}
    let reroute=try #require(try lab.graph().footpath(a,b,startSide:1,endSide:-1))
    #expect(reroute.seconds>crossing.seconds)
    #expect(reroute.guide?.gates.contains{$0.source.arm==lab.west}==false)
    for arm in lab.intersection.arms {lab.settings.modify(arm.id){$0.crosswalk=false}}
    let blocked=try lab.graph()
    #expect(blocked.footpath(a,b,startSide:1,endSide:-1)==nil)
}
@Test func speedAndFrameInvariance()throws{
    var lab=try TrafficLab()
    lab.plan.roads[0].orders=[SectionOrder(station:0.25,sign:1,lane:nil,speed:20)]
    let g=try lab.graph()
    let trip=try #require(g.route(g.closest([-135,0])!,g.closest([125,0])!))
    var t=Town(),flow=Traffic()
    flow.add(trip,origin:0,to:1,kind:0,rate:13)
    var other=flow
    for _ in 0..<100 {flow.advance(0.1,town:&t,net:g)}
    for _ in 0..<600 {other.advance(1/60,town:&t,net:g)}
    let a=try #require(flow.running.first),b=try #require(other.running.first)
    #expect(a.rate<=5.57)
    #expect(abs(a.distance-b.distance)<0.0001)
    #expect(abs(flow.simulationTime-10)<0.001)
}
@Test func laneChangeOpportunity()throws {
    let land=flatLab()
    var plan=Plan()
    try plan.make(.straight,[[-450,0],[450,0]],Section(),land)
    let net=try Network(plan),g=StreetGraph(plan,net)
    let start=g.closest([-400,0])!,end=g.closest([400,0])!
    let route=try #require(g.drive(start,end,profile:.init(originLane:2)))
    var flow=Traffic(),town=Town()
    flow.add(route,origin:1,to:2,kind:1,rate:2,offset:0.025)
    flow.add(route,origin:2,to:1,kind:0,rate:14)
    for _ in 0..<125 {flow.advance(0.1,town:&town,net:g)}
    #expect(flow.meter.laneChanges>0)
    #expect(flow.running.count==2)
}
@Test func queuePassWaitsForTheBackOfTheTrailerToClearTheJunction()throws {
    let land=flatLab()
    var plan=Plan()
    try plan.make(.straight,[[-450,0],[450,0]],Section(),land)
    let graph=StreetGraph(plan,try Network(plan))
    let route=try #require(graph.drive(graph.closest([-400,0])!,graph.closest([400,0])!,
                                      profile:.init(originLane:2)))
    var stream=Traffic(),town=Town()
    _=stream.add(route,origin:1,to:2,kind:1,rate:2,offset:0.025)
    _=stream.add(route,origin:2,to:1,kind:0,rate:14)
    var trailer=try #require(stream.running.last)
    trailer.model = .tractorTrailer
    trailer.rate=4
    for inside in [true,false] {
        var car=trailer
        car.driver?.granted=inside
        let field=StreetOccupancy([stream.running[0],car])
        var claims=[V3]()
        withUnsafePointer(to:&town) { pointer in
            car.passSlowQueue(index:1,graph:graph,town:pointer,near:field,leader:field.leader(1),time:3,claims:&claims)
        }
        #expect((car.driver?.weave==nil)==inside)
        #expect(claims.isEmpty==inside)
    }
}
@Test func garageRoundTripAndMeter()throws{
    let land=flatLab()
    var plan=Plan(),profile=Section.preset(.street)
    profile.customize()
    profile.parts?.insert(.init(.parking),at:1)
    try plan.make(.straight,[[-220,0],[220,0]],profile,land)
    let g=StreetGraph(plan,try Network(plan))
    var town=Town()
    let a=Lot(id:1,kind:.cottage,center:[-132,18],tangent:[1,0],road:1,index:g.closest([-132,0])!,district:0,born:0)
    let b=Lot(id:2,kind:.park,center:[115,18],tangent:[1,0],road:1,index:g.closest([115,0])!,district:0,born:0)
    var facility=Lot(id:3,kind:.garage,center:[94,18],tangent:[1,0],road:1,index:g.closest([94,0])!,district:0,born:0)
    facility.parking=ParkingModule(type:.surfaceLot,fee:50)
    town.lots=[a,b,facility];town.nextID=4
    let index=ParkingIndex(graph:g,town:town)
    #expect(!g.curbs.sites.isEmpty && index.total>12)
    let person=Resident(4,1,2,27*365,70000,3,90,0)
    var traffic=Traffic()
    var bays=BayInventory(traffic)
    let trip=traffic.commute(person,origin:a,destination:b,town:town,streets:g,index:index,bookings:&bays)
    #expect(trip)
    let booking=try #require(traffic.running.first?.driver?.parking)
    #expect(bays.busy.contains(booking.key))
    for _ in 0..<410 {traffic.advance(0.1,town:&town,net:g)}
    #expect(traffic.parked[booking.key]?.owner==4)
    #expect(traffic.garages.tickets==1 && traffic.garages.earned==booking.price)
    var city=City(land:land,plan:plan,town:town,traffic:traffic)
    city.town.lots[0].residents=1;city.town.reconcile()
    city.census.serial=4;city.census.arrivals=1;city.people=[person]
    let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:file)}
    try WorldFile.write(city,to:file)
    let read=try WorldFile.read(file)
    #expect(read.traffic.garages.owners[4]==booking.key)
    #expect(read.traffic.parked[booking.key]?.owner==4)
    city.postTravelExpenses()
    #expect(city.people.first?.savings==person.savings-Int64(booking.price))
    var occupancy=BayInventory(traffic)
    let back=traffic.commute(person,origin:b,destination:a,town:town,streets:g,index:index,bookings:&occupancy)
    #expect(back)
    #expect(traffic.parked.isEmpty && traffic.garages.returned==1)
    #expect(traffic.running.first?.position==booking.position)
}
@Test func backpressureOnParking()throws{
    let land=flatLab()
    var plan=Plan()
    try plan.make(.straight,[[-200,0],[200,0]],Section(),land)
    let g=StreetGraph(plan,try Network(plan))
    var town=Town()
    let home=Lot(id:1,kind:.cottage,center:[-100,24],tangent:[1,0],road:1,index:g.closest([-100,0])!,district:0,born:0)
    let target=Lot(id:2,kind:.park,center:[150,24],tangent:[1,0],road:1,index:g.closest([150,0])!,district:0,born:0)
    town.lots=[home,target]
    let index=ParkingIndex(graph:g,town:town)
    let person=Resident(7,1,2,29*365,15000,3,87,0)
    var traffic=Traffic(),taken=BayInventory(Traffic())
    let ok=traffic.commute(person,origin:home,destination:target,town:town,streets:g,index:index,bookings:&taken)
    #expect(!ok && traffic.running.isEmpty && traffic.garages.missed==1)
}
@Test func queuedDriverCannotReserveAheadOfItsLeader()throws {
    let lab=try TrafficLab()
    let g=try lab.graph()
    let route=try #require(g.route(g.closest([-145,0])!,g.closest([145,0])!))
    let stop=try #require(route.guide?.gates.first?.line)
    var town=Town(),flow=Traffic()
    #expect(flow.add(route,origin:1,to:2,kind:0)==true)
    var leader=flow.running[0]
    _=leader.advance((stop-2.32)/leader.rate);leader.rate=0;leader.wait=5
    var follower=flow.running[0]
    _=follower.advance((stop-8.76)/follower.rate)
    follower.rate=0;follower.wait=3;follower.driver?.id=2;follower.driver?.granted=true
    flow.running=[leader,follower]
    flow.options=TrafficOptions(despawn:false)
    flow.advance(0.1,town:&town,net:g)
    #expect(flow.running[0].driver?.granted==true)
    #expect(flow.running[1].driver?.granted==false)
    for _ in 0..<60 {flow.advance(1,town:&town,net:g)}
    #expect(flow.arrivals==2 && flow.meter.removed==0)
}
@Test func mergingDriversHaveOneLeaderOnly(){
    var a=Move(route:[[0,0,-60],[0,0,-65]],road:1,rate:0,kind:2,length:5,destination:0,origin:0)
    var b=Move(route:[[-2.6,0,-60.23],[-1.3,0,-65]],road:1,rate:0,kind:2,length:5,destination:0,origin:0)
    a.driver=DriverState(id:1);b.driver=DriverState(id:2)
    let snapshot=StreetOccupancy([a,b])
    let seen=[snapshot.leader(0).id,snapshot.leader(1).id].compactMap{$0}
    #expect(seen.count==1)
}
@Test func curvedDepartureDoesNotLockAdjacentExit() {
    // Reconstructed from the westport #432 wait chain. The test uses local
    // stations to keep it independent of the map, estate or signal phase.
    let track:[V3]=[[-1.22,0,-0.99],[0.38,0,0.31],[2.08,0,1.41],[3.98,0,2.31],
                    [5.98,0,3.01],[8.18,0,3.61],[10.48,0,3.91],[12.88,0,4.01],
                    [22.48,0,4.11],[26.38,0,4.21]]
    var car=Move(route:track,road:24,rate:0,kind:0,length:42,destination:18,origin:6)
    car.progress=0.766;car.model = .solace
    car.driver=DriverState(id:1);car.driver?.granted=true
    var trailer=Move(route:[[6.28,0,8.11],[7.88,0,7.81],[9.48,0,7.51],[11.08,0,7.41],
                            [12.78,0,7.31],[22.48,0,7.41]],road:24,
                     rate:0,kind:1,length:46,destination:13,origin:19)
    trailer.cursor=2;trailer.progress=0.66;trailer.model = .tractorTrailer;trailer.driver=DriverState(id:2)
    trailer.driver?.granted=true
    let field=StreetOccupancy([car,trailer])
    #expect(field.leader(0).id==2)
    #expect(field.leader(0,curve:car.route,cursor:car.cursor).id==nil)
    trailer.route=trailer.route.map{$0-[0,0,1.7]}
    let merge=StreetOccupancy([car,trailer])
    #expect(StreetOccupancy.sweptConflict(track,cursor:1,start:car.position.plane,
             other:merge.members[1],radius:2.45,horizon:24))
    let forward:[V3]=[[0,0,0],[30,0,0]]
    var rear=car
    rear.route=forward;rear.progress=0
    var ahead=trailer
    ahead.route=forward;ahead.cursor=1;ahead.progress=0.44
    let stopped=StreetOccupancy([rear,ahead])
    #expect(stopped.leader(0,curve:forward,cursor:1).id==2)
}
@Test func preEntryGrantCannotOutliveTheDisplayedIndication()throws {
    var lab=try TrafficLab();lab.alternating()
    let g=try lab.graph()
    let node=try #require(g.lanes.junctions.first?.node)
    let program=try #require(node.active?.signal)
    let arm=try #require(node.arms.first{$0.id==lab.west})
    let start=try #require(g.closest([-116,0])),goal=try #require(g.closest([136,0]))
    for user in [RoadUser.privateCar,.freightTruck,.rescue,.taxiCab] {
        let path=try #require(g.drive(start,goal,profile:TravelProfile(user:user)))
        let gate=try #require(path.guide?.gates.first)
        let stripe=gate.line-2.32
        func check(_ at:Double,_ ahead:Float,_ speed:Float)throws->IntersectionArbiter.RequestState {
            var traffic=Traffic()
            guard traffic.add(path,origin:1,to:2,kind:0,rate:5) else{throw Violation("spawn")}
            var m=traffic.running[0]
            _=m.advance((stripe-ahead)/m.rate)
            m.rate=speed;m.driver?.granted=true
            #expect(abs(gate.line-m.distance-m.dimensions.x/2-ahead)<0.03)
            let snapshot=StreetOccupancy([m])
            let rules=IntersectionArbiter(vehicles:[m],snapshot:snapshot,graph:g.lanes,town:Town(),
                            time:at,dt:0.1,options:traffic.preferences)
            return try #require(rules.verdicts[0])
        }
        for tick in [0,1,156,180,199,200,201,318,319,320,321,348,350,356,359,360] {
            let time=Double(tick)/10
            let lamp=try #require(node.lamps(arm,program:program,clock:time,rules:[:]).first{$0.movement==nil || $0.movement==gate.turn})
            let verdict=try check(time,0.91,0.41)
            #expect(verdict.granted==(lamp.aspect == .green))
            if lamp.aspect != .green {#expect(verdict.red && verdict.stopDistance<1)}
            let committed=try check(time,-0.24,4.1)
            #expect(committed.granted && !committed.red)
        }
        #expect(try check(32.3,0.4,6.67).granted)
    }
}
@Test func laneSpeedsAndPortalFacingUseTheSameRules()throws {
    var p=Plan()
    var s=Section.preset(.avenue)
    s.configure(2,LaneControl(limit:70))
    s.configure(3,LaneControl(limit:45))
    try p.make(.straight,[[-115,0],[115,0]],s,flatLab())
    p.roads[0].orders=[SectionOrder(station:0.5,sign:1,lane:2,speed:55)]
    let n=try Network(p)
    let g=StreetGraph(p,n)
    var plan=RoadsidePlan()
    plan.register(p.roads[0],net:n)
    for speed in [30,45,80,120] {
        let rule=Control(speed:speed)
        for post in plan.limits {
            let display=post.resolve(rule)
            let lanes=g.lanes.lanes.filter{$0.sign==post.sign}
            #expect(lanes.count==display.count)
            for (lane,item) in zip(lanes,display){
                #expect(Int((g.lanes.speed(lane,control:rule)*3.6).rounded())==item.limit)
                #expect(abs(lane.offset*Float(post.sign)-item.offset)<0.01)
            }
        }
    }
    for state in [-1,0,1] {
        let a=LaneGantry.indication(flow:state,observer:1)
        let b=LaneGantry.indication(flow:state,observer:-1)
        #expect((a == .green)==(state == -1))
        #expect((b == .green)==(state == 1))
    }
}

@Test func dispatchedGroundRespondersMayCrossRedButCannotOverlap()throws {
    var lab=try TrafficLab();lab.alternating()
    let g=try lab.graph()
    let west=try #require(g.closest([-120,0])),east=try #require(g.closest([120,0]))
    let north=try #require(g.closest([0,-120])),south=try #require(g.closest([0,120]))
    func incident(_ a:Int,_ b:Int,_ id:Int,_ task:CallKind)throws->Move {
        let route=try #require(g.drive(a,b,profile:TravelProfile(user:.rescue,dispatched:true)))
        let gate=try #require(route.guide?.gates.first)
        var t=Traffic()
        let model:VehicleModel=task == .fireEngine ? .ladderTruck:.ambulance
        guard t.add(route,origin:1,to:2,kind:task.fleetKind,rate:7,service:id,model:model) else{throw Violation("spawn")}
        var m=t.running[0]
        m.driver?.id=id;m.driver?.assignment=task
        _=m.advance((gate.line-m.dimensions.x/2-0.64)/m.rate)
        return m
    }
    func decisions(_ list:[Move])->IntersectionArbiter {
        IntersectionArbiter(vehicles:list,snapshot:StreetOccupancy(list),graph:g.lanes,town:Town(),
                            time:4,dt:0.1,options:Traffic().preferences)
    }
    for kind in [CallKind.fireEngine,.paramedic] {
        var unit=try incident(west,east,1,kind)
        let permitted=try #require(decisions([unit]).verdicts[0])
        #expect(permitted.granted && !permitted.red && permitted.turnSpeed<7)
        let opposing=try incident(north,south,2,.paramedic)
        let result=decisions([unit,opposing])
        #expect([result.verdicts[0],result.verdicts[1]].compactMap{$0}.filter{$0.granted}.count==1)
        unit.driver?.stopIndex=1
        #expect(decisions([unit]).verdicts[0]?.granted==(kind == .paramedic))
        unit.driver?.taskID=nil
        #expect(decisions([unit]).verdicts[0]?.red==true)
    }
}
@Test func dedicatedRoadPermissionRetainsClosures()throws {
    var lab=try TrafficLab()
    let onlyTransit=SectionOrder(station:0,sign:1,access:.group(.publicBus))
    lab.plan.roads[0].orders=[onlyTransit]
    let g=try lab.graph()
    let i=try #require(g.lanes.lanes.firstIndex{$0.road==1 && $0.sign==1})
    let first=TravelProfile(user:.rescue,dispatched:true)
    #expect(g.lanes.hasPassage(i,first,[:],[]))
    #expect(!g.lanes.hasPassage(i,TravelProfile(user:.privateCar),[:],[]))
    #expect(!g.lanes.hasPassage(i,first,[:],[1]))
    lab.plan.roads[0].orders?[0].closed=true
    let after=try lab.graph()
    #expect(!after.lanes.hasPassage(i,first,[:],[]))
}

@Test func crossingEntryEndsBeforeParallelGreenAndClearsOnFoot() throws {
    var lab=try TrafficLab()
    let plan=SignalProgram.automatic(lab.intersection.arms,duration:64)
    lab.settings.signal=plan
    let graph=try lab.graph()
    let west=try #require(graph.closest([-113,0]))
    let close=try #require(graph.closest([-79,0]))
    let crossing=try #require(graph.footpath(west,close,startSide:1,endSide:-1))
    let bar=try #require(crossing.guide?.gates.first)
    let phaseIndex=try #require(plan.phases.firstIndex{$0.heads.contains{$0.arm==lab.west && $0.walk}})
    let phase=plan.phases[phaseIndex]
    let head=try #require(phase.heads.first{$0.arm==lab.west})
    let interval=head.walkSeconds(phase.duration)
    try #require(interval>=6 && interval<phase.duration)
    let start=plan.phases.prefix(phaseIndex).reduce(0){$0+$1.total}
    let cutoff=Double(start+interval)
    #expect(plan.aspect(lab.west,.through,at:cutoff-0.01,pedestrian:true) == .green)
    #expect(plan.aspect(lab.west,.through,at:cutoff,pedestrian:true) == .red)
    #expect(plan.position(at:cutoff).color == .green)
    #expect(phase.serves(bar,at:10*interval-1) && !phase.serves(bar,at:10*interval))
    let blocked=Float(plan.cycle-interval)
    #expect(plan.expectedWait(lab.west,.through,pedestrian:true)==blocked*blocked/(2*Float(plan.cycle)))

    let approaches=try [-121,121].map{y in try #require(graph.closest([0,Float(y)]))}
    let options=approaches.compactMap{graph.drive($0,west,profile:TravelProfile())}
    let turn=try #require(options.first{$0.guide?.gates.first?.turn == .rightTurn})
    let corner=try #require(turn.guide?.gates.first)
    #expect(corner.target.arm==lab.west)
    var cars=Traffic(),walking=Traffic()
    let driven=cars.add(turn,origin:3,to:2,kind:0,rate:6,model:.estuary)
    let departed=walking.add(crossing,origin:1,to:2,kind:4,rate:1.12)
    try #require(driven && departed)
    var car=cars.running[0],person=walking.running[0]
    car.driver?.id=401;person.driver?.id=409
    _=car.advance((corner.line-0.5*car.dimensions.x-0.42)/car.rate)
    car.rate=0;car.wait=92
    _=person.advance((bar.line-0.5*person.dimensions.x-0.32)/person.rate)
    func decision(_ actors:[Move],_ time:Double)->IntersectionArbiter {
        IntersectionArbiter(vehicles:actors,snapshot:StreetOccupancy(actors),graph:graph.lanes,
                            town:Town(),time:time,dt:0.1,options:Traffic().preferences)
    }
    #expect(decision([person],cutoff-0.01).verdicts[0]?.granted==true)
    #expect(decision([person],cutoff).verdicts[0]?.red==true)
    #expect(decision([car],cutoff+1).verdicts[0]?.granted==true)
    let newArrival=person
    _=person.advance(2)
    person.driver?.granted=true
    let shared=decision([car,person],cutoff+2)
    #expect(shared.verdicts[1]?.granted==true)
    #expect(shared.verdicts[0]?.granted==false)
    #expect(decision([person,car],cutoff+2).verdicts[1]?.granted==false)
    // A slow walker on the incoming arm is still clearing the previous
    // phase. Starting another wave on the receiving arm would make the
    // waiting turn miss the entire next green, even with a free exit.
    var clearing=person
    clearing.driver?.id=410
    clearing.guide?.gates[0].source=corner.source
    clearing.guide?.gates[0].target=corner.source
    let green=Double(start)+0.25
    let waiting=decision([newArrival,car,clearing],green)
    #expect(waiting.verdicts[2]?.granted==true)
    #expect(waiting.verdicts[0]?.granted==false && waiting.verdicts[1]?.granted==false)
    let first=decision([newArrival,car],green)
    #expect(first.verdicts[0]?.granted==false && first.verdicts[1]?.granted==true)
    var fresh=car
    fresh.wait=0
    #expect(decision([fresh,clearing,newArrival],green).verdicts[2]?.granted==true)
    var short=Section();short.lanes=2;short.median=false
    var wide=short;wide.lanes=8
    #expect(SignalHead.clearance(wide)>SignalHead.clearance(short))
    var manual=head
    manual.walkClearance=nil
    #expect(manual.walkSeconds(phase.duration)==phase.duration)
    #expect(head.walkSeconds(3)==3)
}

@Test func occupiedFootCrossingSurvivesAHeadwayStopAtTheKerb() throws {
    var lab=try TrafficLab()
    let plan=SignalProgram.automatic(lab.intersection.arms,duration:64)
    lab.settings.signal=plan
    let graph=try lab.graph()
    let a=try #require(graph.closest([-113,0])),b=try #require(graph.closest([-79,0]))
    let crossing=try #require(graph.footpath(a,b,startSide:1,endSide:-1))
    let bar=try #require(crossing.guide?.gates.first)
    let red=try #require((0..<plan.cycle).first { plan.aspect(lab.west,.through,at:Double($0),pedestrian:true) == .red })
    for kind in [4,9] {
        var flow=Traffic()
        let started=flow.add(crossing,origin:1,to:2,kind:kind,rate:1.2)
        try #require(started)
        func traveller(_ id:Int,front:Float)->Move {
            var move=flow.running[0]
            _=move.advance((bar.line-0.5*move.dimensions.x+front)/move.rate)
            move.driver?.id=id;move.driver?.granted=true
            move.wait=2;move.rate=0
            return move
        }
        let waiting=traveller(1,front:-0.26)
        let inside=traveller(2,front:0.1)
        let leader=traveller(3,front:0.2)
        let users=[waiting,inside,leader]
        let field=StreetOccupancy(users)
        try #require(field.leader(1).gap<3 && field.members[1].pedestrian)
        let result=IntersectionArbiter(vehicles:users,snapshot:field,graph:graph.lanes,
            town:Town(),time:Double(red),dt:0.1,options:flow.preferences)
        #expect(result.verdicts[0]?.granted==false && result.verdicts[0]?.red==true)
        #expect(result.verdicts[1]?.granted==true && result.verdicts[1]?.red==false)
        #expect(result.verdicts[2]?.granted==true)
    }
}
