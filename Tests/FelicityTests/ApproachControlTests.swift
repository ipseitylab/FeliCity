import Foundation
import Testing
import simd
@testable import Felicity

struct ApproachControlTests {
    let west=ArmID(road:1,along:-1)
    func fixture(loan:Bool=true,only:Bool=false,protected:Bool=true) throws -> (City,BuiltWorld) {
        var plan=Plan()
        let land=flatLab()
        try plan.make(.straight,[[-210,0],[210,0]],.preset(.avenue),land)
        try plan.make(.straight,[[0,-200],[0,200]],.preset(.avenue),land)
        let net=try Network(plan,land:land)
        let node=try #require(net.junctions.first)
        let rail=Chainage(net.fitted(plan.roads[0]))
        let anchor=try #require(OpeningReference(node,west,axis:rail))
        let gate=MedianOpening(id:1,station:anchor.station(before:46),width:26,direction:.forward,
                              borrow:loan ? 1:nil,borrowOnly:only ? true:nil)
        try plan.roads[0].validateOpening(gate,net)
        plan.roads[0].openings=[gate]
        var settings=node.settings
        settings.signal=protected ? .protectedTurns(node.arms):.automatic(node.arms)
        plan.set(settings,at:node)
        let city=City(land:land,plan:plan,town:Town(sandbox:true))
        return (city,try BuiltWorld(city))
    }
    func left(_ g:StreetGraph,stock:VehicleModel?=nil,role:RoadUser = .privateCar)throws->Journey {
        let a=try #require(g.closest([-175,0])),b=try #require(g.closest([0,-155]))
        return try #require(g.drive(a,b,profile:TravelProfile(user:role,stock:stock,originLane:2,destinationLane:1)))
    }
    @Test func openingMakesAShorterLegalTurnBeforeTheJunction()throws{
        let (city,world)=try fixture()
        let graph=world.streets
        let a=try #require(graph.closest([-170,0])),b=try #require(graph.closest([-138,0]))
        let journey=try #require(graph.drive(a,b,profile:TravelProfile(originLane:2,destinationLane:1)))
        let gate=try #require(journey.guide?.gates.first)
        #expect(gate.turn == .turnAround && graph.lanes.junctions[gate.junction].node.returnPoint == .midBlock)
        #expect(journey.points.allSatisfy{$0.x < -32})
        let cut=try #require(city.plan.roads[0].openings?.first)
        let anchor=try #require(OpeningReference(world.net.junctions[0],west,axis:Chainage(world.net.fitted(city.plan.roads[0]))))
        #expect(abs(anchor.distance(to:cut.station)-46)<0.01)
        let site=try #require(graph.lanes.borrowLanes[gate.junction])
        #expect(site.conflicts.contains(gate.link))
        #expect(world.geometry.roadside.borrowPosts.count==1)
        let (_,exclusive)=try fixture(only:true)
        #expect(exclusive.streets.lanes.borrowLanes.count==1)
        #expect(exclusive.streets.drive(a,b,profile:TravelProfile(originLane:2,destinationLane:1))==nil)
    }
    @Test func bodyAxlesDelayTheCornerAndUTurn()throws {
        let (_,world)=try fixture(loan:false)
        let g=world.streets
        let profiles:[(RoadUser,VehicleModel)]=[(.publicBus,.shuttle8),(.publicBus,.city12),(.publicBus,.link16),(.freightTruck,.boxTruck),(.freightTruck,.tractorTrailer)]
        var leads=[Float]()
        for (role,model) in profiles {
            let rig=try #require(SteeringGeometry(role,stock:model))
            let p=try left(g,stock:model,role:role)
            let turn=try #require(p.guide?.turns?.last)
            #expect(turn.changes.isEmpty)
            let k=turn.start
            let first=try #require(p.points[(k+1)...].firstIndex{abs($0.z-p.points[k].z)>0.001})
            let lead=distance(p.points[first-1],p.points[k])
            leads.append(lead)
            let u=try #require(RoadTurnPath(separation:5.5,user:role,terminal:false,depth:16,stock:model))
            #expect(u.lead>0 && u.reversals<=2)
            #expect(rig.wheelbase>2.5 && lead>1.7)
            try p.guide?.validate(points:p.points.count)
        }
        #expect(leads[1]>leads[0] && leads[4]>leads[3])
    }
    @Test func sharedOpeningLoadsReleasesAndPersists()throws {
        var (city,world)=try fixture()
        let g=world.streets
        let path=try left(g)
        let guide=try #require(path.guide),entry=try #require(guide.gates.first)
        let lane=try #require(g.lanes.borrowLanes[entry.junction])
        let site=lane.site,node=world.net.junctions[site.junction]
        #expect(guide.gates.map(\.turn)==[.through,.leftTurn])
        #expect(site.admission(node,rules:[:],time:12,clock:nil) == .green)
        #expect(site.admission(node,rules:[:],time:19,clock:nil) == .red)
        var flow=Traffic(),town=city.town
        flow.time=12
        let added=flow.add(path,origin:1,to:2,kind:0,rate:6,offset:(entry.exit-site.transition*0.5-2)/guide.distance,model:.swiftback)
        try #require(added)
        flow.simulateStep(0.1,town:&town,net:g)
        let course=try #require(flow.running.first?.driver?.borrowed)
        var shifted=false,stopped=false,used=false
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:url)}
        for _ in 0..<1200 where !flow.running.isEmpty {
            let m=flow.running[0]
            if m.distance>course.settled && m.distance<course.bar-1 {
                #expect(distance(m.position.plane,m.basePosition.plane+course.shift)<0.01)
                #expect(distance(m.poseSnapshot().pos,m.position)<0.01)
                if !shifted {
                    city.traffic=flow
                    try WorldFile.write(city,to:url)
                    let read=try WorldFile.read(url)
                    let saved=try #require(read.traffic.running.first)
                    #expect(saved.driver?.borrowed==course && saved.position==m.position)
                    flow=read.traffic
                }
                shifted=true
                if m.rate<0.3 {stopped=true}
            }
            if m.distance>course.exit+4 {used=true;#expect(m.driver?.borrowed==nil)}
            flow.simulateStep(0.1,town:&town,net:g)
        }
        #expect(shifted && stopped && used && flow.arrivals==1 && flow.meter.removed==0)
    }
    @Test func opposingTrafficAndGroupedProgramKeepTheNormalRoute()throws {
        for protected in [true,false] {
            let (c,w)=try fixture(protected:protected)
            let g=w.streets,trip=try left(g)
            let guide=try #require(trip.guide),gate=guide.gates[0]
            let lane=try #require(g.lanes.borrowLanes[gate.junction]),site=lane.site
            var flow=Traffic()
            let added=flow.add(trip,origin:1,to:2,kind:0,rate:7,offset:(gate.exit-site.transition*0.5-2)/guide.distance,model:.estuary)
            try #require(added)
            if protected {
                let p=site.origin+xyz(site.forward*23+site.shift,0)
                let obstacle=Move(route:[p,p-xyz(site.forward*10,0)],road:site.road,rate:0,kind:0,length:10,destination:0,origin:1,driver:DriverState(id:99))
                flow.running.append(obstacle)
            }
            let locked=flow.admitBorrowers(g.lanes,town:c.town,time:12)
            #expect(locked.isEmpty && flow.running[0].driver?.borrowed==nil)
            #expect(lane.light(flow,node:w.net.junctions[site.junction],town:c.town,time:12) == .red)
        }
    }
    @Test func onlyOneSideCanReserveTheSharedOpening()throws {
        let (city,world)=try fixture()
        let graph=world.streets
        let trip=try left(graph)
        let guide=try #require(trip.guide),gate=guide.gates[0]
        let lane=try #require(graph.lanes.borrowLanes[gate.junction]),site=lane.site
        let node=graph.lanes.junctions[site.junction].node
        let a=try #require(graph.closest([-170,0])),b=try #require(graph.closest([-138,0]))
        let back=try #require(graph.drive(a,b,profile:TravelProfile(originLane:2,destinationLane:1)))
        let u=try #require(back.guide)
        var turning=Traffic()
        let turningAdded=turning.add(back,origin:3,to:4,kind:0,rate:3,offset:(u.gates[0].line-5)/u.distance,model:.estuary)
        try #require(turningAdded)
        func verdict(_ held:Set<Int>) -> IntersectionArbiter.RequestState? {
            let m=turning.running
            let arbiter=IntersectionArbiter(vehicles:m,snapshot:StreetOccupancy(m),graph:graph.lanes,rules:[:],
                                           time:12,dt:0.1,options:TrafficOptions(),borrowed:held)
            return arbiter.verdicts[0]
        }
        var loan=Traffic()
        let loanAdded=loan.add(trip,origin:1,to:2,kind:0,rate:6,offset:(gate.exit-site.transition*0.5-2)/guide.distance,model:.swiftback)
        try #require(loanAdded)
        let locked=loan.admitBorrowers(graph.lanes,town:city.town,time:12)
        #expect(locked.contains(u.gates[0].link))
        #expect(verdict(locked)?.red==true && verdict(locked)?.granted==false)
        #expect(verdict([])?.granted==true)
        #expect(loan.admitBorrowers(graph.lanes,town:city.town,time:19)==locked)
        turning.running[0].driver?.granted=true
        #expect(lane.light(turning,node:node,town:city.town,time:12) == .red)
        turning.running[0].driver?.granted=false
        #expect(lane.light(turning,node:node,town:city.town,time:12) == .green)
    }
    @Test func reverseApproachUsesItsOwnStopLineAndRejectsOverlappingCuts()throws {
        var (city,world)=try fixture(loan:false)
        let node=world.net.junctions[0],east=ArmID(road:1,along:1)
        let axis=Chainage(world.net.fitted(city.plan.roads[0]))
        let ref=try #require(OpeningReference(node,east,axis:axis))
        let cut=MedianOpening(id:2,station:ref.station(before:78),width:26,direction:.reverse,borrow:-1)
        try city.plan.roads[0].validateOpening(cut,world.net)
        city.plan.roads[0].openings?.append(cut)
        world=try BuiltWorld(city)
        let g=world.streets
        let a=try #require(g.closest([175,0])),b=try #require(g.closest([0,155]))
        let journey=try #require(g.drive(a,b,profile:TravelProfile(originLane:1,destinationLane:2)))
        let guide=try #require(journey.guide)
        let gate=guide.gates[0]
        let loan=try #require(g.lanes.borrowLanes[gate.junction])
        #expect(loan.site.sign == -1 && loan.site.shift.y>0)
        #expect(abs(loan.site.length-78)<0.01)
        #expect(abs(dot((loan.site.mast-loan.site.origin).plane,loan.site.forward))>cut.width*0.5)
        var flow=Traffic()
        let ok=flow.add(journey,origin:1,to:2,kind:0,rate:6,offset:(gate.exit-loan.site.transition*0.5-2)/guide.distance,model:.swiftback)
        try #require(ok)
        let locks=flow.admitBorrowers(g.lanes,town:city.town,time:12)
        #expect(!locks.isEmpty && flow.running.first?.driver?.borrowed?.cut==2)
        let between=MedianOpening(id:3,station:ref.station(before:35),width:18)
        #expect(throws:(any Error).self){try city.plan.roads[0].validateOpening(between,world.net)}
        var invalid=cut;invalid.width=14
        #expect(throws:(any Error).self){try city.plan.roads[0].validateOpening(invalid,world.net)}
    }
    @Test func longServiceLayoverRetainsItsStockAndStops()throws {
        let span=LaneTrace(entry:0,exit:0,start:0,end:40,shiftStart:0,shiftEnd:0)
        let nav=Itinerary(user:.publicBus,segments:[span],distance:40)
        var path=Journey(points:[[0,3,0],[40,3,0]],roads:[1],seconds:7,segments:[1,1],stops:[1],guide:nav,stock:.city12)
        path.join(Journey(points:[[40,3,-8],[0,3,-8]],roads:[1],seconds:7,segments:[1,1],stops:[1],guide:nav))
        let turn=try #require(path.guide?.turns?.first)
        let rig=try #require(SteeringGeometry(.publicBus,stock:.city12))
        #expect(abs(path.points[turn.start+1].x-40-rig.forwardRun)<0.001)
        #expect(path.stops == [1,path.points.count-1] && turn.changes.count<=4)
        try path.guide?.validate(points:path.points.count)
    }
}
