import Testing
import Foundation
import simd
@testable import Felicity

struct RoadTurnTests {
    @Test func signedArcsKeepOrientationOnEitherSideOfTheMap()throws {
        for width:Float in [2.5,3.3,3.7,4.0,5.5,7.9,8.31,12.1] {
            for side:Float in [-1,1] {
                let a=V3(14001,3,-11050),forward=V2(0.8,0.6)
                let b=a+xyz(perp(forward)*side*width,0)
                let turn=try #require(RoadTurnPath(separation:width,user:.privateCar,terminal:true))
                let arc=turn.sample(from:a,to:b,entering:forward)
                #expect(arc.points.first==a && arc.points.last==b)
                #expect(arc.changes.count==2*turn.reversals && turn.reversals<=2)
                var tangent=forward,gear:Float=1
                for i in 1..<arc.points.count {
                    if arc.changes.contains(i-1) {gear = -gear}
                    let next=unit((arc.points[i]-arc.points[i-1]).plane)*gear
                    #expect(dot(tangent,next)>0.99)
                    tangent=next
                }
                #expect(dot(tangent,-forward)>0.99)
            }
        }
        for user in [RoadUser.pedestrian,.train,.cargoRail,.electricCycle,.motorcycle] {
            #expect(RoadTurnPath(separation:3.3,user:user,terminal:true)==nil)
        }
    }

    func route(_ cross:Section,user:RoadUser = .privateCar)throws->(StreetGraph,Journey) {
        var plan=Plan(),style=cross
        style.ending = .turningHead
        try plan.make(.straight,[[-90,0],[90,0]],style,flatLab())
        let g=StreetGraph(plan,try Network(plan))
        let a=try #require(g.closest([0,0])),b=try #require(g.closest([35,0]))
        let p=TravelProfile(user:user,originLane:style.driveSide(1).last,destinationLane:style.driveSide(-1).last,frontageTrip:true)
        let route=try #require(g.drive(a,b,profile:p))
        return (g,route)
    }

    @Test func stopsBeforeEveryShiftAndFinishesInTheCorrectLane()throws {
        var median=Section.preset(.street)
        median.median=true
        let street=Section.preset(.street)
        for (style,user,expected) in [(street,RoadUser.serviceVan,2),(street,.privateCar,1),(median,.privateCar,1),(Section.preset(.avenue),.privateCar,0)] {
            let (g,path)=try route(style,user:user)
            let nav=try #require(path.guide),turn=try #require(nav.turns?.first)
            try nav.validate(points:path.points.count)
            #expect(turn.changes.count==2*expected)
            #expect(nav.gates.count==1 && nav.gates[0].turn == .turnAround)
            var traffic=Traffic(),town=Town(sandbox:true)
            let added=traffic.add(path,origin:1,to:2,kind:0,rate:12,model:user == .serviceVan ? .cargoVan:.swiftback)
            try #require(added)
            var shifts=0,reverseSteps=0,held=0,peak:Float=0,worst:Float=1
            var checkpoint=false
            for _ in 0..<800 {
                guard let old=traffic.running.first else {break}
                traffic.simulateStep(0.1,town:&town,net:g)
                guard let m=traffic.running.first else {break}
                let cosine=dot(old.heading,m.heading)
                worst=min(cosine,worst)
                if old.reversing != m.reversing {
                    shifts+=1
                    #expect(turn.changes.contains(m.cursor-1) && m.progress==0)
                    #expect(m.rate==0 && m.driver?.braking==true)
                    #expect(cosine>0.9998)
                    #expect(m.driver?.stopIndex==0 && m.stops.isEmpty)
                    #expect(m.driver?.granted==true)
                    held=4
                    if !checkpoint {
                        let restored=try JSONDecoder().decode(Move.self,from:JSONEncoder().encode(m))
                        #expect(restored.reversing && restored.heading==m.heading && restored.guide==nav)
                        traffic.running[0]=restored
                        checkpoint=true
                    }
                }else if held>0 {
                    #expect(m.rate==0 && m.position==old.position)
                    held-=1
                }
                if m.reversing && m.rate>0 {
                    reverseSteps+=1
                    #expect(m.rate<=1.4 && dot((m.position-old.position).plane,m.heading)<0)
                }
                if m.cursor>turn.start && m.cursor<=turn.end {
                    peak=max(peak,m.rate)
                    #expect(length(m.renderedPose(0.5).direction)>0.99)
                    #expect(dot(m.renderedPose(0).direction,old.heading)>0.999)
                }
            }
            print("Turn test",style.lanes,style.median,"reverse",shifts/2,"ticks",reverseSteps,"peak",peak,"worst dot",worst)
            #expect(shifts==2*expected && (expected==0 || reverseSteps>10))
            #expect(worst>0.99 && peak<=turn.speed+0.05)
            #expect(traffic.arrivals==1 && traffic.meter.removed==0 && traffic.meter.passed==1)
        }
    }

    @Test func joinedAndDetouredTurnsKeepTheirVertices()throws {
        let (_,path)=try route(.preset(.street))
        let first=try #require(path.guide?.turns?.first)
        var prefix=Journey(points:[path.points[0]-V3(4,0,0),path.points[0]],roads:[1],seconds:1,segments:[1,1],
                           guide:Itinerary(user:.privateCar,distance:4))
        prefix.join(path)
        let guide=try #require(prefix.guide)
        try guide.validate(points:prefix.points.count)
        #expect(guide.turns?.first==first.shifted(by:1,metres:4))
        let offset=first.end+1
        let suffix=guide.suffix(after:0,cut:offset)
        #expect(suffix.turns?.isEmpty==true)
        var bad=guide
        bad.turns![0].changes.append(contentsOf:[first.end,first.end+1])
        #expect(throws:(any Error).self){try bad.validate(points:prefix.points.count)}
    }
}

extension RoadTurnTests {
    @Test func entryDependsOnSpaceAndVehicleClass()throws {
        let constrained=try #require(RoadTurnPath(separation:3.3,user:.privateCar,terminal:true,cap:3.8))
        let roomy=try #require(RoadTurnPath(separation:3.3,user:.privateCar,terminal:true,cap:7.2))
        let van=try #require(RoadTurnPath(separation:3.3,user:.serviceVan,terminal:true,cap:3.8))
        let pocket=try #require(RoadTurnPath(separation:3.3,user:.privateCar,terminal:false))
        let open=try #require(RoadTurnPath(separation:3.3,user:.privateCar,terminal:false,depth:13))
        #expect(roomy.setback<constrained.setback && constrained.setback>0)
        #expect(van.reversals==2 && constrained.reversals==1)
        #expect(pocket.lead==0 && pocket.setback==0)
        #expect(open.lead>1 && open.lead<4)
        let arc=open.sample(from:[0,0,0],to:[0,0,-3.3],entering:[1,0])
        #expect(arc.points[1]==V3(open.lead,0,0))
        #expect(arc.points[arc.points.count-2]==V3(open.lead,0,-3.3))
    }

    @Test func legalJunctionAdvancesWithoutChangingTheStopLine()throws {
        var plan=Plan()
        let land=flatLab()
        try plan.make(.straight,[[-165,0],[165,0]],Section(),land)
        try plan.make(.straight,[[0,-165],[0,165]],Section(),land)
        let junction=try #require(Network(plan).junctions.first)
        var edit=junction.settings
        edit.modify(ArmID(road:1,along:-1)){$0.uTurns=true}
        plan.set(edit,at:junction)
        let g=StreetGraph(plan,try Network(plan))
        let a=try #require(g.closest([-140,0])),b=try #require(g.closest([-120,0]))
        let p=try #require(g.drive(a,b,profile:TravelProfile(originLane:2,destinationLane:1)))
        let turn=try #require(p.guide?.turns?.first)
        let gate=try #require(p.guide?.gates.first)
        #expect(gate.line<turn.station && turn.changes.count==2)
        let entrance=p.points[turn.start+1]-p.points[turn.start]
        #expect(entrance.x>0.2 && abs(entrance.z)<0.01)
        var flow=Traffic(),town=Town(sandbox:true)
        let accepted=flow.add(p,origin:1,to:2,kind:0,model:.swiftback)
        try #require(accepted)
        for _ in 0..<1200 where !flow.running.isEmpty {
            flow.simulateStep(0.1,town:&town,net:g)
        }
        #expect(flow.arrivals==1 && flow.meter.passed==1 && flow.meter.removed==0)
    }

    @Test func joinedOppositeLegsPreserveStopAndHeading()throws {
        let span=LaneTrace(entry:0,exit:0,start:0,end:10,shiftStart:0,shiftEnd:0)
        let nav=Itinerary(user:.taxiCab,segments:[span],distance:10)
        var path=Journey(points:[[0,3,0],[10,3,0]],roads:[1],seconds:1,segments:[1,1],stops:[1],guide:nav)
        path.join(Journey(points:[[10,3,-3.3],[0,3,-3.3]],roads:[1],seconds:1,segments:[1,1],stops:[1],guide:nav))
        let turn=try #require(path.guide?.turns?.first)
        #expect(turn.start==1 && turn.end==path.points.count-2)
        #expect(path.stops==[1,path.points.count-1])
        #expect(turn.changes.count==2 && path.segments.count==path.points.count)
        let distance=zip(path.points,path.points.dropFirst()).reduce(Float.zero){$0+simd_distance($1.0,$1.1)}
        #expect(abs(distance-path.guide!.distance)<0.001)
        var facing=V2(1,0)
        for _ in 0..<32 {
            let n=Move.steeredAxis(from:facing,toward:[-1,0],dt:0.1,heavy:false) ?? [-1,0]
            #expect(dot(facing,n)>0.99)
            facing=n
        }
        #expect(facing==V2(-1,0))
    }

    @Test func queuedCarsLeaveRoomForTheReversingDriver()throws {
        let (g,trip)=try route(.preset(.street))
        var flow=Traffic(),town=Town(sandbox:true)
        let first=flow.add(trip,origin:1,to:2,kind:0,rate:9,offset:0.23,model:.swiftback)
        let second=flow.add(trip,origin:3,to:4,kind:0,rate:9,model:.estuary)
        try #require(first && second)
        var waiting=false
        for _ in 0..<1400 where !flow.running.isEmpty {
            flow.simulateStep(0.1,town:&town,net:g)
            if flow.running.count==2,flow.running[0].reversing {
                let follower=flow.running[1]
                if follower.rate<0.2 {waiting=true}
                #expect(follower.cursor<=trip.guide!.turns![0].start)
            }
        }
        #expect(waiting && flow.arrivals==2 && flow.meter.removed==0)
    }
}
