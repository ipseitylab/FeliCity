import Foundation
import simd
import Testing
@testable import Felicity

struct TrafficFlowTests {
    private func car(_ id:Int,_ x:Float,_ speed:Float,side:Float=0,height:Float=3,kind:Int=0)->Move {
        Move(route:[[x,height,side],[x+800,height,side]],road:1,rate:speed,kind:kind,length:800,
             destination:2,origin:1,cruise:speed,driver:DriverState(id:id))
    }

    private func road() throws -> StreetGraph {
        var plan=Plan()
        try plan.make(.straight,[[-500,0],[500,0]],.preset(.freeway),flatLab())
        return StreetGraph(plan,try Network(plan))
    }

    @Test(arguments:[0,1]) func brakingForStoppedTrafficAtHighSpeed(_ kind:Int)throws {
        let graph=try road()
        var flow=Traffic(),town=Town()
        town.rules[1]=Control(speed:108)
        flow.options=TrafficOptions(laneChoice:false)
        let start=car(1,0,kind==0 ? 30:25,kind:kind)
        let lead=car(2,210,0)
        flow.running=[start,lead]
        var peak:Float=0,brakingAt:Float=0,closest=Float.infinity
        for _ in 0..<220 {
            let previous=flow.running[0].rate
            flow.advance(0.1,town:&town,net:graph)
            let follower=flow.running[0]
            let gap=lead.position.x-follower.position.x-(follower.dimensions.x+lead.dimensions.x)/2
            if brakingAt==0 && previous>follower.rate {brakingAt=gap}
            peak=max(peak,(previous-follower.rate)*10)
            closest=min(closest,gap)
        }
        #expect(brakingAt>105)
        #expect(peak < (kind==0 ? 5.5:3.8))
        #expect(closest >= (kind==0 ? 1.24:1.84) && closest<2.5)
        #expect(flow.running[0].rate<0.02)
        #expect(flow.running[0].driver?.pace?.reason == .paceFollowing)
        flow.running[1].cruise=24
        for _ in 0..<25 {flow.advance(0.1,town:&town,net:graph)}
        #expect(flow.running[0].rate>1)
    }

    @Test func freightApproachesRedWithoutLastMomentBraking()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-650,0],[650,0]],Section(),land)
        try plan.make(.straight,[[0,-220],[0,220]],Section(),land)
        let intersection=try #require(Network(plan).junctions.first)
        var settings=intersection.settings
        let north=ArmID(road:2,along:-1),south=ArmID(road:2,along:1)
        let west=ArmID(road:1,along:-1),east=ArmID(road:1,along:1)
        settings.signal=SignalProgram(phases:[
            SignalPhase(duration:40,amber:2,clearance:2,heads:[SignalHead(arm:north),SignalHead(arm:south)]),
            SignalPhase(duration:25,amber:3,clearance:1,heads:[SignalHead(arm:west),SignalHead(arm:east)])
        ])
        plan.set(settings,at:intersection)
        let graph=StreetGraph(plan,try Network(plan))
        let a=try #require(graph.closest([-435,0])),b=try #require(graph.closest([420,0]))
        let path=try #require(graph.drive(a,b,profile:TravelProfile(user:.freightTruck,stock:.boxTruck)))
        let bar=try #require(path.guide?.gates.first?.line)
        var town=Town(),flow=Traffic()
        town.rules[1]=Control(speed:100)
        let added=flow.add(path,origin:1,to:2,kind:1,rate:25,model:.boxTruck)
        try #require(added)
        var peak:Float=0,start:Float=0
        for _ in 0..<360 {
            let previous=flow.running[0].rate
            flow.advance(0.1,town:&town,net:graph)
            let m=try #require(flow.running.first)
            if start==0 && m.rate<previous {start=bar-m.distance-m.dimensions.x*0.5}
            peak=max(peak,(previous-m.rate)*10)
        }
        let truck=flow.running[0]
        let remaining=bar-truck.distance-truck.dimensions.x*0.5
        #expect(start>142 && start<180)
        #expect(peak<3.8)
        #expect(remaining >= -0.01 && remaining<0.12)
        #expect(truck.rate<0.01 && truck.driver?.pace?.reason == .signalQueue)
        for _ in 0..<6 {flow.advance(2,town:&town,net:graph)}
        #expect(flow.running[0].distance>bar)
    }

    @Test func aConflictCanBeSeenBeforeARequestCanBeGranted()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-250,0],[250,0]],Section(),land)
        try plan.make(.straight,[[0,-250],[0,250]],Section(),land)
        let graph=StreetGraph(plan,try Network(plan))
        func driver(_ id:Int,from:V2,to:V2,gap:Float)throws->Move {
            let a=try #require(graph.closest(from)),b=try #require(graph.closest(to))
            let trip=try #require(graph.route(a,b))
            let gate=try #require(trip.guide?.gates.first)
            var flow=Traffic()
            let offset=(gate.line-gap-VehicleModel.solace.long/2)/trip.points.metres
            let ok=flow.add(trip,origin:1,to:2,kind:0,rate:14,offset:offset,model:.solace)
            try #require(ok)
            var car=flow.running[0]
            car.driver?.id=id
            return car
        }
        let approach=try driver(1,from:[-200,0],to:[200,0],gap:28)
        let crossing=try driver(2,from:[0,-200],to:[0,200],gap:-7)
        let parallel=try driver(3,from:[200,0],to:[-200,0],gap:-7)
        for cars in [[approach,crossing],[crossing,approach],[approach,parallel]] {
            let arbiter=IntersectionArbiter(vehicles:cars,snapshot:StreetOccupancy(cars),graph:graph.lanes,
                                           town:Town(),time:3,dt:0.1,options:TrafficOptions())
            let me=cars[0].driver?.id==1 ? 0:1
            let early=try #require(arbiter.verdicts[me])
            #expect(!early.granted && arbiter.verdicts[1-me]?.granted==true)
            if cars[1-me].driver?.id==2 {#expect(abs(early.stopDistance-28)<0.1)}
            else {#expect(!early.stopDistance.isFinite)}
        }
        var unsignalled=Town(),control=Control()
        control.darkCorridor=true
        unsignalled.rules[1]=control
        let onTime=try driver(4,from:[0,-200],to:[0,200],gap:25)
        let later=try driver(5,from:[0,-200],to:[0,200],gap:56)
        for cars in [[approach,onTime],[onTime,approach],[approach,later]] {
            let arbiter=IntersectionArbiter(vehicles:cars,snapshot:StreetOccupancy(cars),graph:graph.lanes,
                                           town:unsignalled,time:3,dt:0.1,options:TrafficOptions())
            let me=cars[0].driver?.id==1 ? 0:1
            let forecast=try #require(arbiter.verdicts[me])
            #expect(!forecast.red && arbiter.verdicts[1-me]?.red==false)
            #expect(!forecast.granted && arbiter.verdicts[1-me]?.granted != true)
            #expect(forecast.stopDistance.isFinite == (cars[1-me].driver?.id==4))
            #expect(arbiter.verdicts[1-me]?.stopDistance.isFinite != true)
        }
    }

    @Test(arguments:[true,false]) func aTruckAcceleratingTowardANearbyTurnOrStop(_ turns:Bool)throws {
        let graph=try road()
        var town=Town(),flow=Traffic()
        town.rules[1]=Control(speed:50)
        var m=car(1,0,0,kind:1)
        m.model = .boxTruck;m.cruise=25
        m.route=[[0,3,0],[50,3,0],[54,3,2],[55,3,6],[55,3,140]]
        m.length=m.route.metres
        m.guide=Itinerary(user:.freightTruck,distance:m.length)
        if turns {
            m.guide?.turns=[TurnMotion(start:1,end:3,changes:[],station:50,speed:3.33)]
        }else{
            m.stops=[1];m.driver?.cargoID=12
        }
        flow.running=[m]
        var peak:Float=0
        for _ in 0..<180 {
            let v=flow.running[0].rate
            flow.advance(0.1,town:&town,net:graph)
            let truck=flow.running[0]
            peak=max(peak,(v-truck.rate)*10)
            if truck.distance>=50 || (truck.driver?.dwell ?? 0)>0 {break}
        }
        let truck=flow.running[0]
        #expect(peak<4.3)
        if turns {#expect(truck.distance>=50 && truck.rate<=3.34)}
        else {#expect(truck.rate==0 && truck.driver?.pace?.reason == .paceDwell)}
    }

    @Test func sightFollowsTheBendAndTheCorrectDeck() {
        var follower=car(1,0,26)
        let curve:[V3]=(0...32).map { k in
            let angle=Float(k)/32
            return [120*sin(angle),3+Float(k)*0.2,120*(1-cos(angle))]
        }
        follower.route=curve
        follower.length=curve.metres
        var lead=car(2,0,0)
        lead.route=Array(curve[22...])
        let parallel=car(3,26,0)
        var bridge=lead
        bridge.route=lead.route.map{$0+[0,6,0]};bridge.driver?.id=4
        let traffic=StreetOccupancy([follower,lead,parallel,bridge])
        let front=traffic.drivingLeader(0,for:follower)
        #expect(front.id==2)
        #expect(abs(front.gap-(Array(curve[0...22]).metres-4.64))<0.7)
        #expect(StreetOccupancy([follower,parallel,bridge]).drivingLeader(0,for:follower).id==nil)
    }

    @Test func changingLaneChecksClosingSpeedBeyondTheAdjacentCell() {
        let subject=car(1,0,12),fast=car(2,-39,32,side:3.75)
        let steady=car(3,-39,12,side:3.75)
        let upper=car(4,-16,32,side:3.75,height:9)
        #expect(!StreetOccupancy([subject,fast]).available(0,lateral:3.75,reservations:[]))
        #expect(StreetOccupancy([subject,steady,upper]).available(0,lateral:3.75,reservations:[]))
    }

    @Test(arguments:[false,true]) func motorwayDriverSeesASlowerRampBeyondTwoCells(_ reversed:Bool)throws {
        var through=car(1,18,28),ramp=car(2,65,12,side:7)
        through.guide=Itinerary(user:.privateCar,segments:[
            LaneTrace(entry:0,exit:0,start:0,end:800,shiftStart:0,shiftEnd:0)
        ],distance:800)
        ramp.route=[[65,3,7],[80,3,7],[115,3,0],[865,3,0]]
        ramp.length=ramp.route.metres
        ramp.guide=Itinerary(user:.privateCar,segments:[
            LaneTrace(entry:1,exit:0,start:0,end:ramp.length,shiftStart:15,shiftEnd:51)
        ],distance:ramp.length)
        let cars=reversed ? [ramp,through]:[through,ramp]
        let caps=StreetOccupancy(cars).mergeTargets(cars)
        try #require(caps.count==2)
        #expect(caps[reversed ? 1:0]<through.rate)
        #expect(!caps[reversed ? 0:1].isFinite)
    }

    @Test(arguments:[false,true]) func sideBySideTrafficSeparatesBeforeTheLaneEnds(_ reversed:Bool)throws {
        let graph=try road()
        var through=car(1,0,20),merging=car(2,1,20,side:3.75)
        through.guide=Itinerary(user:.privateCar,segments:[
            LaneTrace(entry:0,exit:0,start:0,end:800,shiftStart:0,shiftEnd:0)
        ],distance:800)
        merging.route=[[1,3,3.75],[36,3,3.75],[106,3,0],[801,3,0]]
        merging.length=merging.route.metres
        merging.guide=Itinerary(user:.privateCar,segments:[
            LaneTrace(entry:1,exit:0,start:0,end:merging.length,shiftStart:35,shiftEnd:105)
        ],distance:merging.length)
        var bridge=merging,parallel=merging
        bridge.route=merging.route.map{$0+[0,6,0]}
        parallel.route=[[1,3,3.75],[801,3,3.75]]
        for unrelated in [bridge,parallel] {
            let pair=[through,unrelated]
            #expect(StreetOccupancy(pair).mergeTargets(pair).isEmpty)
        }
        var town=Town(),flow=Traffic()
        town.rules[1]=Control(speed:100)
        flow.options=TrafficOptions(laneChoice:false)
        flow.running=reversed ? [merging,through]:[through,merging]
        let a=reversed ? 1:0,b=1-a
        var minimum=Float.infinity,peak:Float=0,anticipated=false
        for _ in 0..<95 {
            let old=flow.running[b].rate
            flow.advance(0.1,town:&town,net:graph)
            let first=flow.running[a],second=flow.running[b]
            if second.distance<35 && second.driver?.pace?.reason == .paceMerge {anticipated=true}
            peak=max(peak,(old-second.rate)*10)
            if abs(first.position.z-second.position.z)<2.1 {
                minimum=min(minimum,first.position.x-second.position.x-(first.dimensions.x+second.dimensions.x)*0.5)
            }
        }
        #expect(anticipated)
        #expect(peak<6.5)
        #expect(minimum.isFinite && minimum>1.2)
        #expect(flow.running[b].distance>120 && flow.running[b].rate>12)
    }

    @Test func vehiclesSeeASlowQueueThroughoutAnOvertake() {
        var me=car(1,0,12)
        me.driver?.weave=LaneExcursion(lane:1,lateral:3.7,enter:0,until:96,run:20)
        let stopped=car(2,32,0,side:3.7)
        for x:Float in [0,4,8,12,16,20] {
            me.distance=x;me.progress=x/me.length
            let field=StreetOccupancy([me,stopped])
            let lead=field.drivingLeader(0,for:me)
            #expect(lead.id==2 && lead.gap>0)
        }
    }

    @Test func aMovingLeaderAtTheEdgeOfTheQueueDoesNotForceAFullStop()throws {
        let graph=try road()
        var town=Town()
        for speed:Float in [0,5] {
            let me=car(1,0,2.3)
            var lead=car(2,0,speed)
            let start=(me.dimensions.x+lead.dimensions.x)*0.5+1.15
            lead.route=[[start,3,0],[start+800,3,0]]
            var flow=Traffic()
            flow.running=[me,lead]
            flow.options=TrafficOptions(laneChoice:false)
            flow.advance(0.1,town:&town,net:graph)
            let after=flow.running[0]
            if speed==0 {#expect(after.rate==0 && after.distance==0)}
            else {
                #expect(after.rate>2 && after.rate<2.4)
                #expect(1.15-after.distance>0.62)
                #expect(flow.running[1].distance>=after.distance)
            }
        }
    }

    @Test func brakingDoesNotUndershootALiveSpeedEdit()throws {
        let graph=try road()
        var town=Town(),flow=Traffic()
        town.rules[1]=Control(speed:90)
        flow.options=TrafficOptions(speedBiasPercent:0)
        flow.running=[car(1,0,25)]
        flow.advance(0.1,town:&town,net:graph)
        town.rules[1]=Control(speed:40)
        var lowest=Float.infinity,peak:Float=0
        for _ in 0..<85 {
            let before=flow.running[0].rate
            flow.advance(0.1,town:&town,net:graph)
            let current=flow.running[0].rate
            lowest=min(lowest,current)
            peak=max(peak,(before-current)*10)
        }
        #expect(abs(lowest*3.6-40)<0.05 && peak<8)
    }

    @Test func aSlowTurnKeepsTrackingTheLeader() {
        var me=car(1,0,4.1),ahead=car(2,5,3)
        me.route=[[0,3,0],[3,3,0],[5,3,2],[5,3,20]]
        me.length=me.route.metres
        me.driver?.granted=true
        ahead.route=[[5,3,5],[5,3,120]]
        ahead.length=ahead.route.metres
        for speed:Float in [4.1,4,3.9,2] {
            me.rate=speed
            let field=StreetOccupancy([me,ahead])
            let front=field.drivingLeader(0,for:me)
            #expect(front.id==2 && front.gap>3 && front.gap<5)
        }
    }

    @Test func aTruckCanStopBeforeAClosedReturnGap()throws {
        var m=car(1,0,13.4,kind:1)
        m.model = .boxTruck;m.cruise=25
        m.distance=22;m.progress=m.distance/m.length
        m.guide=Itinerary(user:.freightTruck,segments:[
            LaneTrace(entry:0,exit:0,start:0,end:96,shiftStart:0,shiftEnd:0)
        ],distance:m.length)
        let pass=LaneExcursion(lane:1,lateral:3.4,enter:0,until:90,run:21)
        m.driver?.weave=pass
        m.driver?.acceleration=1.4
        let blocker=car(2,pass.rejoin,0)
        let graph=try road()
        var town=Town(),flow=Traffic()
        town.rules[1]=Control(speed:80)
        flow.running=[m,blocker]
        var peak:Float=0
        for _ in 0..<125 {
            let prior=flow.running[0].rate
            flow.advance(0.1,town:&town,net:graph)
            peak=max(peak,(prior-flow.running[0].rate)*10)
        }
        let truck=flow.running[0]
        #expect(peak<5)
        #expect(truck.distance<=pass.rejoin+0.01 && truck.distance>pass.rejoin-0.2)
        #expect(truck.rate<0.05 && truck.driver?.pace?.reason == .paceMerge)
        #expect(truck.driver?.weave==pass)
        flow.running.removeLast()
        for _ in 0..<70 {flow.advance(0.1,town:&town,net:graph)}
        #expect(flow.running[0].distance>pass.until && flow.running[0].driver?.weave==nil)
    }

    @Test func aPassCanDelayItsReturnButNeverAcrossTheJunction()throws {
        let shift=LaneExcursion(lane:1,lateral:3.4,enter:10,until:80,run:20)
        func subject(end:Float)->Move {
            var m=car(1,0,12)
            m.distance=52;m.progress=m.distance/m.length
            m.guide=Itinerary(user:.privateCar,segments:[
                LaneTrace(entry:0,exit:0,start:0,end:end,shiftStart:0,shiftEnd:0)
            ],distance:m.length)
            m.driver?.weave=shift
            return m
        }
        var open=subject(end:200),short=subject(end:86)
        let rear=car(2,10,34)
        let before=open.position
        let field=StreetOccupancy([open,rear])
        let delayed=open.planReturn(0,field)
        #expect(delayed==nil && open.position==before)
        #expect(try #require(open.driver?.weave).rejoin>shift.rejoin)
        let stopped=short.planReturn(0,StreetOccupancy([short,rear]))
        #expect(stopped==8 && short.driver?.weave==shift)
        let upper=car(2,10,34,height:12)
        let free=short.planReturn(0,StreetOccupancy([short,upper]))
        #expect(free==nil && short.driver?.weave==shift)
    }

    @Test func queueOnATaperDoesNotTrapTheVehicleAhead()throws {
        let pass=LaneExcursion(lane:1,lateral:3.3,enter:10,until:80,run:20)
        var van=car(1,0,0,kind:1)
        van.model = .cargoVan
        van.distance=pass.rejoin;van.progress=van.distance/van.length
        van.driver?.weave=pass
        van.guide=Itinerary(user:.serviceVan,segments:[
            LaneTrace(entry:0,exit:0,start:0,end:86,shiftStart:0,shiftEnd:0)
        ],distance:van.length)
        func gap(_ space:Float,_ speed:Float)->Float? {
            var rear=car(2,0,speed)
            let x=van.distance-(van.dimensions.x+rear.dimensions.x)*0.5-space
            rear.route=[[x,3,1.65],[x+17,3,3.3]]
            rear.length=rear.route.metres
            return van.returnGap(0,StreetOccupancy([van,rear]),pass)
        }
        #expect(gap(1.25,0)==nil)
        #expect(gap(0.55,0)==0)
        #expect(gap(1.25,4)==0)
        #expect(gap(38,27)==0)
    }

    @Test func staggeredMergeClearsOnlyWhenTheNewPositionFits()throws {
        let pass=LaneExcursion(lane:1,lateral:3.3,enter:0,until:70,run:17)
        var driver=car(1,0,0)
        driver.distance=pass.rejoin;driver.progress=driver.distance/driver.length
        driver.guide=Itinerary(user:.privateCar,segments:[
            LaneTrace(entry:0,exit:0,start:0,end:76,shiftStart:0,shiftEnd:0)
        ],distance:driver.length)
        driver.driver?.weave=pass
        driver.wait=4
        let alongside=car(2,driver.distance-3,0)
        let ahead=car(3,driver.distance+9,0)
        let before=driver.position
        let full=StreetOccupancy([driver,alongside,ahead])
        let held=driver.planReturn(0,full)
        #expect(held==0 && driver.driver?.weave==pass)
        let gap=StreetOccupancy([driver,alongside])
        let release=driver.planReturn(0,gap)
        let path=try #require(driver.driver?.weave)
        #expect(release==nil && path.valid)
        #expect(path.rejoin>pass.rejoin && path.until==pass.until)
        #expect(driver.position==before)
    }

    @Test(arguments:[false,true],[false,true]) func twoStoppedPassesReturnInSequence(_ reversed:Bool,_ trucks:Bool)throws {
        func returning(_ id:Int,_ side:Float,_ dx:Float,_ length:Float,_ model:VehicleModel)->Move {
            let lane=side>0 ? 1:0
            var m=car(id,dx,0,side:side)
            m.model=model;m.cruise=6;m.wait=3
            m.distance=52;m.progress=m.distance/m.length
            m.guide=Itinerary(user:m.roadUser,segments:[
                LaneTrace(entry:lane,exit:lane,start:0,end:length,shiftStart:0,shiftEnd:0)
            ],distance:m.length)
            m.driver?.weave=LaneExcursion(lane:1-lane,lateral:side>0 ? -3.3:3.3,
                                           enter:0,until:trucks ? 69:63,run:17,returnRun:trucks ? nil:11)
            return m
        }
        let end:Float=trucks ? 75.72:70.5
        let van=returning(1,3.3,0.32,end,trucks ? .boxTruck:.emergencyVan)
        let other=returning(2,0,0,end+0.32,trucks ? .boxTruck:.courierScooter)
        var flow=Traffic(),town=Town()
        let graph=try road()
        flow.options=TrafficOptions(laneChoice:false)
        flow.running=reversed ? [other,van]:[van,other]
        let i=reversed ? 1:0
        let field=StreetOccupancy(flow.running)
        #expect(field.returnOrder(i) == .first && field.returnOrder(1-i) == .second)
        var first=van,second=other
        let firstHold=first.planReturn(i,field)
        let secondHold=second.planReturn(1-i,field)
        let path=try #require(first.driver?.weave)
        #expect(firstHold==nil && secondHold==0)
        #expect(first.position==van.position && second.position==other.position)
        #expect(path.valid && path.until+first.dimensions.x/2<end)
        #expect(second.driver?.weave==other.driver?.weave)
        for _ in 0..<200 {
            flow.advance(0.1,town:&town,net:graph)
            let a=flow.running[i],b=flow.running[1-i]
            let delta=a.position-b.position
            if abs(delta.z)<(a.dimensions.y+b.dimensions.y)*0.5 {
                #expect(delta.x>(a.dimensions.x+b.dimensions.x)*0.5)
            }
        }
        #expect(flow.running.allSatisfy{$0.driver?.weave==nil && $0.distance>end+0.32})
    }

    @Test func aDriverDoesNotPassIntoACrashLane()throws {
        var plan=Plan()
        try plan.make(.straight,[[-450,0],[450,0]],Section(),flatLab())
        let graph=StreetGraph(plan,try Network(plan))
        let a=try #require(graph.closest([-400,0])),b=try #require(graph.closest([400,0]))
        let path=try #require(graph.drive(a,b,profile:.init(originLane:2)))
        var flow=Traffic(),town=Town()
        flow.add(path,origin:1,to:2,kind:1,rate:2,offset:0.025)
        flow.add(path,origin:2,to:1,kind:0,rate:14)
        let field=StreetOccupancy(flow.running)
        func choice(_ town:inout Town)->LaneExcursion? {
            var m=flow.running[1],claims=[V3]()
            withUnsafePointer(to:&town) {ptr in
                m.passSlowQueue(index:1,graph:graph,town:ptr,near:field,leader:field.leader(1),time:3,claims:&claims)
            }
            return m.driver?.weave
        }
        let lane=try #require(choice(&town)).lane
        town.accidents=[RoadIncident(id:1,road:1,corridor:graph.lanes.lanes[lane].corridor,lane:lane,
                                    point:flow.running[0].position,tangent:[1,0],hour:1,cause:.rearEnd,severity:0.4,stopping:10)]
        let rejected=choice(&town)
        #expect(rejected==nil)
    }

    @Test func cruiseVariationIsStableAcrossFramesAndSaves()throws {
        var subject=car(1,0,12)
        subject.model = .solace
        subject.cruise=try #require(subject.roadCruise)
        let defaults=TrafficOptions()
        let drivers=1...10_000
        let selected=drivers.filter{subject.postedSpeedFactor(driverID:$0,share:defaults.speedBiasShare)>1}
        #expect((1850...2150).contains(selected.count))
        let id=try #require(selected.first)
        subject.driver?.id=id
        let graph=try road()
        var flow=Traffic(),town=Town()
        town.rules[1]=Control(speed:50)
        flow.running=[subject]
        for _ in 0..<30 {flow.advance(0.1,town:&town,net:graph)}
        let before=try #require(flow.running.first)
        #expect(abs(before.rate*3.6-51)<0.01)
        let data=try PropertyListEncoder().encode(flow)
        var restored=try PropertyListDecoder().decode(Traffic.self,from:data)
        restored.advance(2,town:&town,net:graph)
        for _ in 0..<20 {flow.advance(0.1,town:&town,net:graph)}
        #expect(restored.running[0].position==flow.running[0].position)
        #expect(restored.running[0].rate==before.rate)
        restored.options=defaults
        restored.options?.speedBiasShare=0
        restored.advance(2,town:&town,net:graph)
        #expect(abs(restored.running[0].rate*3.6-50)<0.01)
        #expect(restored.running[0].driver?.pace?.reason == .pacePosted)
        for model in [VehicleModel.ambulance,.courierScooter,.courierMoto,.city12,.cabrioletPod,.boxTruck] {
            subject.model=model
            subject.kind=model.vehicleIndex
            #expect(subject.postedSpeedFactor(driverID:id,share:100)==1.02)
        }
        subject.driver?.taskID=1
        subject.driver?.assignment = .paramedic
        subject.model = .ambulance
        #expect(subject.postedSpeedFactor(driverID:id,share:100)==1)
        subject.driver?.taskID=nil
        for model in [VehicleModel.deliveryBot,.freightLoco,.patrolQuad] {
            subject.model=model
            subject.kind=model.vehicleIndex
            #expect(subject.postedSpeedFactor(driverID:id,share:100)==1)
        }
    }

    @Test func cruiseShareRoundTripsAndValidatesLegacyOptions()throws {
        let defaults=try JSONEncoder().encode(TrafficOptions())
        #expect(!String(decoding:defaults,as:UTF8.self).contains("speedBiasPercent"))
        var options=try JSONDecoder().decode(TrafficOptions.self,from:defaults)
        #expect(options.speedBiasShare==20)
        for value in [-10,0,35,100,110] {
            options.speedBiasShare=value
            let data=try PropertyListEncoder().encode(options)
            let saved=try PropertyListDecoder().decode(TrafficOptions.self,from:data)
            #expect(saved.speedBiasShare==max(0,min(100,value)))
            var flow=Traffic()
            flow.options=TrafficOptions(speedBiasPercent:value)
            #expect(flow.validArchiveCounters == (0...100).contains(value))
        }
    }
}
