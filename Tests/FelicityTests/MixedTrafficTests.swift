import Foundation
import FelicityContracts
import simd
import Testing
@testable import Felicity

struct MixedTrafficTests {
    struct Example:Sendable {
        let model:VehicleModel,user:RoadUser
        let departure:Float,sign:Int,free:Float
        var body:TransitBody?
        init(_ model:VehicleModel,_ user:RoadUser,_ departure:Float,_ sign:Int,_ free:Float,_ body:TransitBody?=nil) {
            self.model=model;self.user=user;self.departure=departure;self.sign=sign;self.free=free;self.body=body
        }
    }
    private static let examples:[Example]=[
        .init(.solace,.privateCar,13,110,110),
        .init(.cabrioletPod,.taxiCab,15.3,110,110),
        .init(.vector,.rideHail,15.3,100,100),
        .init(.courierMoto,.motorcycle,12,60,60),
        .init(.courierScooter,.electricCycle,6.9,20,20),
        .init(.compactVan,.serviceVan,10.5,80,80),
        .init(.tractorTrailer,.freightTruck,10,80,80),
        .init(.city12,.publicBus,12.2,30,30,.cityBus),
        .init(.rapidBus,.brtBus,19.4,50,50,.brtExpress),
        .init(.patrolSUV,.rescue,17,80,80),
        .init(.ambulance,.rescue,17,100,100),
        .init(.deliveryBot,.serviceVan,7.5,20,20)
    ]

    private func straight()throws->StreetGraph {
        var plan=Plan()
        try plan.make(.straight,[[-1200,0],[1200,0]],.preset(.avenue),flatLab())
        return StreetGraph(plan,try Network(plan))
    }
    private func dispatch(_ example:Example,_ graph:StreetGraph,share:Int)throws->Traffic {
        let candidate=graph.lanes.lanes.firstIndex{$0.road==1 && $0.role == .drive && $0.sign>0}
        let lane=try #require(candidate)
        let segment=LaneTrace(entry:lane,exit:lane,start:0,end:2200,shiftStart:0,shiftEnd:0)
        let plan=Itinerary(user:example.user,segments:[segment],distance:2200)
        let route=Journey(points:[[-1100,3,0],[1100,3,0]],roads:[1],seconds:0,segments:[1],guide:plan)
        var flow=Traffic()
        flow.options=TrafficOptions(speedBiasPercent:share)
        let added=flow.add(route,origin:1,to:2,kind:example.model.vehicleIndex,rate:example.departure,
                           line:example.body==nil ? 0:1,model:example.model,body:example.body)
        try #require(added)
        return flow
    }

    @Test(arguments:examples) func everyRoadModeUsesTheLiveSign(_ example:Example)throws {
        let graph=try straight()
        var town=Town()
        town.rules[1]=Control(speed:example.sign)
        var flow=try dispatch(example,graph,share:0)
        for _ in 0..<16 {flow.advance(2,town:&town,net:graph)}
        let strict=try #require(flow.running.first)
        #expect(abs(strict.rate*3.6-example.free)<0.05)
        #expect(strict.driver?.pace?.reason == .pacePosted)
        flow.options?.speedBiasShare=100
        flow.advance(2,town:&town,net:graph)
        let varied=try #require(flow.running.first)
        let multiplier:Float=example.model == .deliveryBot ? 1:1.02
        #expect(abs(varied.rate*3.6-example.free*multiplier)<0.05)
        #expect(abs((varied.driver?.pace?.posted ?? 0)*3.6-Float(example.sign))<0.05)
        #expect(varied.rate*3.6<=example.model.topSpeed+0.01)
        town.environment.wet=1
        flow.advance(2,town:&town,net:graph)
        let reduced=try #require(flow.running.first?.driver?.pace)
        #expect(reduced.reason == .paceConditions)
        #expect(abs(reduced.target*3.6-example.free*0.82)<0.05)
    }

    @Test func emergencyPriorityDoesNotDependOnCruiseError()throws {
        let graph=try straight()
        var town=Town()
        town.rules[1]=Control(speed:60)
        var flow=try dispatch(.init(.ambulance,.rescue,17,60,60),graph,share:100)
        flow.running[0].driver?.assignment = .paramedic
        flow.running[0].driver?.taskID=7
        flow.running[0].guide?.user = .rescue
        flow.advance(2,town:&town,net:graph)
        #expect(flow.running[0].priorityResponse)
        #expect(flow.running[0].driver?.pace?.reason == .pacePosted)
        #expect(abs(flow.running[0].rate*3.6-60)<0.1)
    }

    @Test func boundaryAdmissionStartsAtTheLiveSpeed()throws {
        let graph=try straight()
        var town=Town()
        town.rules[1]=Control(speed:80)
        town.environment.wet=1
        var flow=try dispatch(.init(.solace,.privateCar,25,80,80),graph,share:100)
        flow.advance(0.1,town:&town,net:graph)
        let car=try #require(flow.running.first)
        #expect(abs(car.rate*3.6-65.6)<0.05)
        #expect(abs(car.distance-car.rate*0.1)<0.01)
        #expect(car.driver?.pace?.reason == .paceConditions)
    }

    @Test func movingSpeedsAndQueuesUseSeparateDenominators()throws {
        let graph=try straight()
        var cars=[Move]()
        for example in Self.examples {
            let car=try dispatch(example,graph,share:0).running[0]
            cars.append(car)
        }
        var waiting=cars[0]
        waiting.rate=0
        cars.append(waiting)
        var bus=cars[7]
        bus.driver?.dwell=4
        cars.append(bus)
        var walk=waiting
        walk.kind=4;walk.model=nil;walk.rate=1.3
        var cycle=walk
        cycle.kind=9;cycle.rate=4.8
        var train=bus
        train.kind=3;train.model = .rapid300;train.rate=80;train.driver?.dwell=0
        let report=StreetSpeeds(cars+[walk,cycle,train])
        #expect(report.motors.count==Self.examples.count+1)
        #expect(report.modes[.privateCar]?.count==2 && report.modes[.privateCar]?.waiting==1)
        #expect(report.modes[.privateCar]?.mean==13)
        #expect(report.modes[.publicBus]?.count==1 && report.modes[.publicBus]?.mean==nil)
        #expect(report.modes[.pedestrian]?.mean==1.3 && report.modes[.cyclist]?.mean==4.8)
        #expect(report.modes[.train]==nil)
        #expect(SpeedUnit.metric.reading(51/3.6)=="51.0")
        #expect(SpeedUnit.imperial.reading(51/3.6)=="31.7")
        let words=try Words()
        for key in ["streetSpeeds","motorMean","paceCount","paceStopped","paceMode","paceBreakdown",
                    "paceSampleHint","paceRising"]+report.modes.keys.map({$0.rawValue}) {
            #expect(words.text(key,false) != words.text(key,true))
        }
        #expect(words.missing.isEmpty)
    }

    @Test func unlimitedRoadRetainsVehicleAndServiceCeilings()throws {
        let graph=try straight()
        var town=Town()
        town.rules[1]=Control(speed:PostedLimit.unlimited)
        for example in Self.examples {
            var flow=try dispatch(example,graph,share:100)
            for _ in 0..<16 {flow.advance(2,town:&town,net:graph)}
            let driver=try #require(flow.running.first)
            let expected=example.body?.speed ?? TravelProfile(user:example.user,stock:example.model).speed
            #expect(abs(driver.rate-expected)<0.02)
            #expect(driver.driver?.pace?.posted==nil)
            #expect(driver.driver?.pace?.reason == .paceCruise)
        }
    }

    @Test func legacyCarsKeepTheirLocationAndLineServicesKeepTheirSchedule()throws {
        let graph=try straight()
        for example in Self.examples {
            var car=try dispatch(example,graph,share:0).running[0]
            car.cruise=example.departure
            car.rate=min(car.cruise,7)
            _=car.advance(3)
            let encoded=try PropertyListEncoder().encode(TripPage(car))
            let saved=try TripPage.read(.init("TRIP",version:TripPage.version,payload:encoded),with:PropertyListDecoder())
            #expect(saved.position==car.position && saved.rate==car.rate && saved.driver?.id==car.driver?.id)
            #expect(saved.line==car.line)
            let expected=example.body?.speed ?? TravelProfile(user:example.user,stock:example.model).speed
            #expect(abs(saved.cruise-expected)<0.01)
        }
    }
}
