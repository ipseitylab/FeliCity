import Foundation
import Testing
import simd
@testable import Felicity

/// A short final run into a pickup bay. A car on the inner lane has
/// already planned a move right when a second driver occupies the kerb.
struct KerbAvoidanceTests {
    @Test(arguments:[Float(2.9),8.4,17.2])
    func scooterAbandonsPassBeforeParkedCar(_ progress:Float)throws {
        let lab=StreetOrderTests()
        var (city,_,graph)=try lab.road()
        let path=try lab.route(graph,2)
        let lane=try #require(path.guide?.segments.first?.entry)
        let span=try #require(graph.lanes.runs.first{$0.lanes.contains(lane)})
        let outer=try #require(span.lanes.first{graph.lanes.lanes[$0].number==3})
        let shift=graph.lanes.lanes[outer].offset-graph.lanes.lanes[lane].offset
        let launched=city.traffic.add(path,origin:1,to:2,kind:0,rate:8,offset:0.3,model:.courierScooter)
        try #require(launched)
        let start=city.traffic.running[0].distance-progress
        let planned=LaneExcursion(lane:outer,lateral:shift,enter:start,until:start+63,run:17)
        city.traffic.running[0].driver?.weave=planned
        let car=city.traffic.running[0]
        let center=car.basePosition+V3(31,0,shift+0.76)
        let parking=Parking(pose:V4(center,1),attitude:.zero,road:car.road,release:9999)
        let stop=KerbObstruction(parking)
        city.traffic.obstructed=[-75:stop]
        let original=car.position
        city.tickTraffic(0.1,graph)
        let next=try #require(city.traffic.running.first)
        let change=try #require(next.driver?.weave)
        #expect(change.returningEarly==true && change.valid)
        #expect(abs(change.fraction(at:car.distance)-planned.fraction(at:car.distance))<0.0001)
        #expect(distance(original,next.position)<1.15)
        var clearance:Float=100
        for _ in 0..<900 {
            guard let m=city.traffic.running.first else{break}
            if abs(m.position.x-center.x)<stop.half.x+m.dimensions.x*0.5 {
                clearance=min(clearance,abs(m.position.z-center.z)-stop.half.y-m.dimensions.y*0.5)
            }
            city.tickTraffic(0.1,graph)
        }
        #expect(clearance>0.1 && clearance<20)
        #expect(city.traffic.running.isEmpty && city.traffic.arrivals==1 && city.traffic.meter.removed==0)
    }

    @Test(arguments:[Float(12.6),17.5,23,30])
    func delayedMergeRetainsFrontDoorAndClearsBumpers(_ setback:Float)throws {
        var (city,graph)=try StreetOrderTests().avenue()
        city.traffic=Traffic()
        city.traffic.options=TrafficOptions(despawn:false,laneChoice:false)
        let property=city.town.lots[1]
        let drive=try #require(PropertyDrive(property,along:graph,land:city.land))
        let a=try #require(graph.closest([drive.curbPoint.x-58,0]))
        let b=try #require(graph.address(property))
        var trip=try #require(graph.curbTrip(a,b,from:nil,to:drive.curbPoint,
                           profile:TravelProfile(user:.taxiCab,originLane:2),town:city.town,usage:[:],closed:[]))
        let trace=try #require(trip.guide?.segments.last)
        try #require(trace.entry != trace.exit)
        let gate=try #require(trip.points.last)
        let axis=V2(1,0)
        let pos=gate.plane-axis*setback+perp(axis)*0.81
        let stopped=Parking(pose:V4(xyz(pos,gate.y),axis.x),attitude:V4(axis.y,0,0,0),
                            road:property.road,release:9999)
        var obstacle=KerbObstruction(stopped)
        obstacle.half=V2(2.66,1.01)
        city.traffic.obstructed=[-19:obstacle]
        trip.enter(drive,slot:0)
        let added=city.traffic.add(trip,origin:1,to:property.id,kind:0,rate:11,model:.cirrus)
        try #require(added)
        let parked=Plot(center:pos,axis:axis,half:obstacle.half)
        var expectedDoor=false,postponed=false
        var nearest:Float=100,longest:Float=0,maxStep:Float=0
        var previous=try #require(city.traffic.running.first?.position)
        for _ in 0..<450 {
            guard let m=city.traffic.running.first else{break}
            if let shift=m.driver?.weave,!postponed {
                #expect(shift.lane==trace.entry && shift.valid)
                let saved=try JSONEncoder().encode(shift)
                #expect(try JSONDecoder().decode(LaneExcursion.self,from:saved)==shift)
                postponed=shift.overlap?.outward==true
            }
            if m.onSite?.lot==property.id {expectedDoor=true}
            maxStep=max(maxStep,distance(previous,m.position))
            previous=m.position
            longest=max(longest,m.wait)
            let car=Plot(center:m.position.plane,axis:m.dir,half:m.dimensions*0.5)
            let clearance=[parked.x,parked.z,car.x,car.z].map{v in
                abs(dot(car.center-parked.center,v))-car.extent(v)-parked.extent(v)
            }.max()!
            nearest=min(nearest,clearance)
            city.tickTraffic(0.1,graph)
        }
        // At 30 m the unmodified taper passes on the inside with room to
        // spare. Do not swerve merely because the tangent hits the blocker.
        #expect(postponed == (setback<30))
        #expect(expectedDoor)
        #expect(maxStep<2 && longest<2)
        #expect(nearest>0.08)
        #expect(city.traffic.running.isEmpty && city.traffic.arrivals==1)
        #expect(city.traffic.obstructed?[-19]==obstacle && city.traffic.meter.removed==0)
    }
}
