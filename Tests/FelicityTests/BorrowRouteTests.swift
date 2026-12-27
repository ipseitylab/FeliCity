import Foundation
import Testing
import simd
@testable import Felicity

struct BorrowRouteTests {
    func approach(_ sign:Int=1,manual:Bool=true,shared:Bool=false)throws->(City,BuiltWorld) {
        var (city,world)=try ApproachControlTests().fixture(loan:false)
        let node=world.net.junctions[0],arm=ArmID(road:1,along:-sign)
        let section=city.plan.roads[0].section
        var settings=node.settings
        if !manual {settings.signal=nil}
        for i in section.medianLanes(sign) {
            settings.modify(arm.end(i)){$0.arrows=ArrowSet(rawValue:Maneuver.through.bit|Maneuver.rightTurn.bit)}
        }
        city.plan.roads[0].openings=nil
        city.plan.set(settings,at:node)
        world=try BuiltWorld(city)
        let axis=Chainage(world.net.fitted(city.plan.roads[0]))
        let bar=try #require(OpeningReference(node,arm,axis:axis))
        let gate=MedianOpening(id:1,station:bar.station(before:46),width:26,
                               direction:sign==1 ? .forward:.reverse,borrow:sign,borrowOnly:shared ? nil:true)
        try city.plan.roads[0].validateOpening(gate,world.net)
        city.plan.roads[0].openings=[gate]
        return (city,try BuiltWorld(city))
    }

    @Test(arguments:[1,-1]) func dedicatedLeftUsesOnlyTheCut(_ sign:Int)throws {
        let (_,world)=try approach(sign,manual:false)
        let g=world.streets,node=world.net.junctions[0]
        let loan=try #require(g.lanes.borrowLanes.values.first)
        let site=loan.site,arm=try #require(node.arms.first{$0.id==site.arm})
        #expect(site.required && site.sign==sign)
        #expect(!node.links.contains{$0.from.arm==site.arm && node.turn($0) == .leftTurn})
        let program=try #require(node.program([:]))
        #expect(program.protectsJunction(node))
        var red=false,green=false
        for t in 0..<program.cycle {
            let lamps=node.lamps(arm,program:program,clock:Double(t),rules:[:])
            let left=try #require(lamps.first{$0.movement == .leftTurn})
            if left.aspect == .red {red=true}
            if left.aspect == .green {
                green=true
                #expect(lamps.first{$0.movement == .through}?.aspect == .red)
            }
        }
        #expect(red && green)
        let u=Float(sign)
        let a=try #require(g.closest([-175*u,0])),b=try #require(g.closest([0,-155*u]))
        let after=try #require(g.closest([-32*u,0])),ahead=try #require(g.closest([160*u,0]))
        let trip=try #require(g.drive(a,b,profile:TravelProfile(originLane:site.lane)))
        let nav=try #require(trip.guide)
        #expect(nav.gates.map(\.turn)==[.through,.leftTurn])
        #expect(nav.gates[0].borrowLead==site.stopLead)
        #expect(nav.segments[1].entry==loan.approach && nav.segments[1].exit==loan.approach)
        #expect(g.drive(after,b,profile:TravelProfile())==nil)
        let straight=try #require(g.drive(a,ahead,profile:TravelProfile(originLane:site.lane)))
        #expect(straight.guide?.gates.allSatisfy{$0.borrowLead==nil && $0.turn == .through}==true)
        let (states,arcs,_)=MobilityIndex.laneKernel(g,rules:[:],user:.privateCar)
        #expect(states[loan.approach].access==2)
        #expect(arcs.contains{$0.to==Int32(loan.approach) && $0.gate==Int32(loan.inlet)})
        #expect(arcs.contains{$0.from==Int32(loan.approach) && $0.gate==Int32(site.junction)})
        #expect(!arcs.contains{$0.from==Int32(loan.feeder) && $0.turn==Int32(nav.gates[1].link)})
    }

    @Test func waitsBeforeCutThenTurnsAndReloads()throws {
        var (city,world)=try approach(shared:true)
        let g=world.streets
        let trip=try ApproachControlTests().left(g)
        let nav=try #require(trip.guide)
        let entry=nav.gates[0],lead=try #require(entry.borrowLead)
        let begin=entry.exit-lead
        var flow=Traffic()
        flow.time=36
        let added=flow.add(trip,origin:1,to:2,kind:0,rate:7,offset:(begin-11)/nav.distance,model:.swiftback)
        try #require(added)
        for _ in 0..<70 {flow.simulateStep(0.1,town:&city.town,net:g)}
        let waiting=try #require(flow.running.first)
        #expect(waiting.driver?.borrowed==nil && waiting.rate<0.1)
        #expect(waiting.distance+waiting.dimensions.x*0.5<=begin)
        #expect(waiting.distance>begin-5)
        let loan=try #require(g.lanes.borrowLanes[entry.junction])
        let front=waiting.position.plane+loan.site.forward*waiting.dimensions.x*0.5
        #expect(dot(front-loan.site.mast.plane,loan.site.forward)<0)
        var shifted=false,cleared=false
        for _ in 0..<1200 where !flow.running.isEmpty {
            let m=flow.running[0]
            if let run=m.driver?.borrowed,m.distance>run.settled,m.distance<run.bar,!shifted {
                #expect(distance(m.position.plane,m.basePosition.plane+run.shift)<0.01)
                let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer{try? FileManager.default.removeItem(at:url)}
                city.traffic=flow
                try WorldFile.write(city,to:url)
                flow=try WorldFile.read(url).traffic
                #expect(flow.running.first?.driver?.borrowed==run)
                #expect(flow.running.first?.guide?.gates[0].borrowLead==lead)
                shifted=true
            }
            if m.distance>nav.gates[1].exit+4 {cleared=true;#expect(m.driver?.borrowed==nil)}
            flow.simulateStep(0.1,town:&city.town,net:g)
        }
        #expect(shifted && cleared && flow.arrivals==1 && flow.meter.removed==0)
    }
}

extension BorrowRouteTests {
    @Test func changingTheProgramOrRemovingTheCutCannotOpenAnIllegalLeft()throws {
        var (city,world)=try approach()
        let node=world.net.junctions[0],arm=ArmID(road:1,along:-1)
        var setup=node.settings
        func canTurn(_ g:StreetGraph)->Bool {
            guard let a=g.closest([-170,0]),let b=g.closest([0,-155]) else{return false}
            return g.drive(a,b,profile:TravelProfile()) != nil
        }
        #expect(canTurn(world.streets))
        setup.signal=SignalProgram.automatic(node.arms)
        city.plan.set(setup,at:node)
        world=try BuiltWorld(city)
        #expect(!canTurn(world.streets))
        let loan=try #require(world.streets.lanes.borrowLanes.values.first)
        let (states,_,_)=MobilityIndex.laneKernel(world.streets,rules:[:],user:.privateCar)
        #expect(states[loan.approach].access==0)
        setup.signal=SignalProgram.protectedTurns(node.arms)
        city.plan.set(setup,at:node)
        world=try BuiltWorld(city)
        #expect(canTurn(world.streets))
        city.plan.roads[0].openings=nil
        world=try BuiltWorld(city)
        #expect(!canTurn(world.streets))
        let removed=world.net.junctions[0]
        let bank=try #require(removed.arms.first{$0.id==arm})
        #expect(removed.borrowSites.isEmpty && !LampLayout(removed,bank).movements.permits(.leftTurn))
    }

    @Test func opposingTrafficBlocksTheCutAndReversalDrainsTheGrantedVehicle()throws {
        var (city,world)=try approach()
        city.plan.roads[0].section.configure(1,LaneControl(tidal:Reversal()))
        world=try BuiltWorld(city)
        let g=world.streets,trip=try ApproachControlTests().left(g)
        let nav=try #require(trip.guide),gate=nav.gates[0]
        let lane=try #require(g.lanes.borrowLanes[gate.junction])
        let site=lane.site
        city.town.hour=6;city.traffic.time=12
        let added=city.traffic.add(trip,origin:1,to:2,kind:0,rate:6,
                                   offset:(gate.exit-site.transition*0.5-3)/nav.distance,model:.swiftback)
        try #require(added)
        let p=site.origin+xyz(site.forward*20+site.shift,0)
        let block=Move(route:[p,p-xyz(site.forward*10,0)],road:site.road,rate:0,kind:0,length:10,
                       destination:0,origin:3,driver:DriverState(id:83))
        city.traffic.running.append(block)
        let locks=city.traffic.admitBorrowers(g.lanes,town:city.town,time:12)
        #expect(locks.isEmpty && city.traffic.running[0].driver?.borrowed==nil)
        city.traffic.running.removeLast()
        city.tickTraffic(0.1,g)
        try #require(city.traffic.running.first?.driver?.borrowed != nil)
        city.town.hour=7
        for _ in 0..<12 {city.tickTraffic(0.1,g)}
        #expect(city.town.rules[1]?.directed?[1]==0)
        #expect(!g.lanes.hasPassage(lane.approach,TravelProfile(),city.town.rules,[]))
        for _ in 0..<820 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
        #expect(city.traffic.arrivals==1 && city.traffic.meter.removed==0)
        #expect(city.town.rules[1]?.directed?[1]==1)
        city.town.hour=10
        for _ in 0..<10 {city.tickTraffic(0.1,g)}
        #expect(g.lanes.hasPassage(lane.approach,TravelProfile(),city.town.rules,[]))
    }

    @Test func throughOnlyAndExplicitExitsWorkInEitherEditOrder()throws {
        var (city,world)=try ApproachControlTests().fixture(only:true)
        let node=world.net.junctions[0],arm=ArmID(road:1,along:-1)
        var settings=node.settings
        let before=try ApproachControlTests().left(world.streets)
        #expect(before.guide?.gates.first?.borrowLead==nil)
        for i in city.plan.roads[0].section.medianLanes(1) {
            let source=arm.end(i)
            let outlets=node.links.filter{$0.from==source && node.turn($0) == .through}.map(\.to)
            settings.modify(source){$0.explicit=outlets}
        }
        city.plan.set(settings,at:node)
        world=try BuiltWorld(city)
        let g=world.streets,trip=try ApproachControlTests().left(g)
        let nav=try #require(trip.guide)
        #expect(nav.gates[0].borrowLead != nil)
        let a=try #require(g.closest([-175,0])),b=try #require(g.closest([0,-155]))
        var ban=Control(speed:50)
        ban.blockedTurns=[2]
        #expect(g.drive(a,b,profile:TravelProfile(),control:[1:ban])==nil)
        let coach=try ApproachControlTests().left(g,stock:.city12,role:.publicBus)
        let bus=try #require(coach.guide)
        city.traffic.time=37
        let ok=city.traffic.add(coach,origin:1,to:2,kind:2,rate:7,offset:bus.gates[0].exit/bus.distance,model:.city12)
        try #require(ok)
        for _ in 0..<55 {city.tickTraffic(0.1,g)}
        let waiting=try #require(city.traffic.running.first)
        #expect(waiting.distance+waiting.dimensions.x*0.5<=bus.gates[0].exit-(bus.gates[0].borrowLead ?? 0))
        var crossed=false
        for _ in 0..<1400 where !city.traffic.running.isEmpty {
            if city.traffic.running[0].driver?.borrowed != nil {crossed=true}
            city.tickTraffic(0.1,g)
        }
        #expect(crossed && city.traffic.arrivals==1 && city.traffic.meter.removed==0)
    }
}

extension BorrowRouteTests {
    @Test func freightAssignmentCanEnterOnlyFromUpstream()throws {
        var (city,world)=try approach()
        for i in city.plan.roads.indices {city.plan.roads[i].section.ending = .temporaryEnd}
        world=try BuiltWorld(city)
        let g=world.streets,trip=try ApproachControlTests().left(g,stock:.boxTruck,role:.freightTruck)
        let guide=try #require(trip.guide)
        let runs=guide.segments.map{g.lanes.lanes[$0.entry].corridor}
        try #require(runs.count==3)
        let flows=ServiceRoads(g,city.town)
        for warm in [false,true] {
            let columns=try #require(CarrierIndex.Table(g,rules:[:],user:.freightTruck,
                                                      targets:warm ? [Int32(runs[2])]:[],limit:6))
            let route=try #require(columns.route(runs[0],runs[2],flows))
            #expect(route.corridors==runs.map{Int32($0)})
            #expect(columns.route(runs[1],runs[2],flows)==nil)
        }
    }
}

extension BorrowRouteTests {
    @Test func aQueueCanUseTheSameProtectedPhaseWithoutBlockingTheNextLane()throws {
        var (city,world)=try approach()
        let g=world.streets
        let loan=try #require(g.lanes.borrowLanes.values.first)
        for (x,left) in [(Float(-94),true),(-110,true),(-128,true),(-107,false),(-135,false)] {
            let a=try #require(g.closest([x,0])),b=try #require(g.closest(left ? [0,-136]:[136,0]))
            let trip=try #require(g.drive(a,b,profile:TravelProfile(originLane:left ? 2:3)))
            let added=city.traffic.add(trip,origin:left ? 1:2,to:left ? 3:4,kind:0,rate:9,model:.cirrus)
            try #require(added)
        }
        var admitted=Set<Int>(),through=Set<Int>()
        for _ in 0..<560 where !city.traffic.running.isEmpty {
            city.tickTraffic(0.1,g)
            for m in city.traffic.running {
                guard let d=m.driver else{continue}
                if let run=d.borrowed {
                    #expect(m.origin==1 && loan.site.matches(run))
                    if admitted.insert(d.id).inserted {#expect(city.traffic.time<22)}
                }
                if m.origin==2 && m.position.x>0 {through.insert(d.id)}
            }
        }
        #expect(admitted.count==3 && through.count==2)
        #expect(city.traffic.arrivals==5 && city.traffic.meter.removed==0)
    }

    @Test func noLeftExitCannotBeCreatedAtAThreeArmJunction()throws {
        var plan=Plan()
        let land=flatLab()
        try plan.make(.straight,[[-210,0],[210,0]],.preset(.avenue),land)
        try plan.make(.straight,[[0,0],[0,200]],.preset(.avenue),land)
        let net=try Network(plan,land:land)
        let node=try #require(net.junctions.first)
        let road=plan.roads[0],axis=Chainage(net.fitted(road))
        let ref=try #require(OpeningReference(node,ArmID(road:1,along:-1),axis:axis))
        let cut=MedianOpening(id:1,station:ref.station(before:46),width:26,borrow:1,borrowOnly:true)
        #expect(road.borrowSite(cut,net:net,axis:axis)==nil)
        #expect(throws:(any Error).self){try road.validateOpening(cut,net)}
    }
}
