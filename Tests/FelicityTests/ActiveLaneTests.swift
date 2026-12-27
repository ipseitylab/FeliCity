import Foundation
import Testing
import CivicCore
import simd
@testable import Felicity

struct ActiveLaneTests {
    @Test func excludedMotorcyclesRouteAroundAWardAndScootersStayOnTracks()throws{
        let land=flatLab()
        var p=Plan()
        let section=BoulevardKit.cadMobility.section
        for z:Float in [0,166] {try p.make(.straight,[[-326,z],[351,z]],section,land)}
        for x:Float in [-177,178]{try p.make(.straight,[[x,-180],[x,340]],section,land)}
        let g=StreetGraph(p,try Network(p))
        var town=Town()
        _=try town.adjustDistrict(1,at:[0,0],radius:62,territory:land.territory)
        var law=TrafficLaw()
        law.motorcyclesBanned=true
        town.districts[1].traffic=law
        let a=try #require(g.closest([-282,0])),b=try #require(g.closest([323,0]))
        var electric=TravelProfile(user:.electricCycle),motor=TravelProfile(user:.motorcycle)
        let policy=g.policies(town)
        let acceptsMotor=policy.restrict(&motor,mode:.lastMile,power:.fuelDrive)
        let acceptsElectric=policy.restrict(&electric,mode:.lastMile,power:.batteryDrive)
        #expect(acceptsMotor && acceptsElectric && electric.avoidRuns.isEmpty && !motor.avoidRuns.isEmpty)
        let fast=try #require(g.drive(a,b,profile:electric))
        let cyclist=try #require(g.drive(a,b,profile:TravelProfile(user:.cyclist)))
        let bikeTrip=try #require(g.drive(a,b,profile:motor))
        #expect(fast.roads==[1] && cyclist.roads==[1] && bikeTrip.roads.contains(2))
        for route in [fast,cyclist] {
            let trace=try #require(route.guide)
            #expect(trace.gates.count==2)
            #expect(trace.segments.allSatisfy{g.lanes.lanes[$0.entry].role == .nonMotor && g.lanes.lanes[$0.exit].role == .nonMotor})
            #expect(trace.gates.allSatisfy{g.lanes.turns[$0.link].allowed.allows(.cyclist) && !g.lanes.turns[$0.link].allowed.allows(.motorcycle)})
        }
        let left=try #require(g.drive(a,g.closest([-177,-145])!,profile:electric))
        #expect(left.guide?.segments.allSatisfy{g.lanes.lanes[$0.entry].role == .nonMotor}==true)
        #expect(bikeTrip.guide?.segments.allSatisfy{g.lanes.lanes[$0.entry].role == .drive}==true)
        #expect(VehicleModel.courierScooter.roadMode == .electricCycle && VehicleModel.courierMoto.roadMode == .motorcycle)
        let unrestrictedCar=try #require(g.drive(a,b,profile:TravelProfile(user:.privateCar)))
        #expect(unrestrictedCar.roads==[1])
        town.council=CouncilPolicy(law:law)
        var banned=TravelProfile(user:.motorcycle)
        let ok=g.policies(town).restrict(&banned,mode:.household,power:.fuelDrive)
        #expect(!ok && banned.prohibited && town.law(0).motorcyclesBanned)
        #expect(!town.law(0).denies(.household,power:.fuelDrive))
        #expect(g.drive(a,b,profile:banned)==nil)
        var setting=town.cityPolicy.law
        setting[.taxi] = .electricOnly
        #expect(setting.motorcyclesBanned && setting.valid)
        let bytes=try JSONEncoder().encode(setting)
        #expect(try JSONDecoder().decode(TrafficLaw.self,from:bytes)==setting)
    }
    @Test func continuousTransitionBetweenUnprotectedAndProtectedLanes()throws {
        var p=Plan()
        let land=flatLab()
        try p.make(.straight,[[-311,0],[0,0]],Section.preset(.street),land)
        try p.make(.straight,[[0,0],[305,0]],BoulevardKit.cadMobility.section,land)
        let g=StreetGraph(p,try Network(p))
        let a=try #require(g.closest([-250,0])),b=try #require(g.closest([251,0]))
        for endpoints in [(a,b),(b,a)] {
            let path=try #require(g.drive(endpoints.0,endpoints.1,profile:TravelProfile(user:.electricCycle)))
            let trace=try #require(path.guide)
            #expect(Set(trace.segments.map{g.lanes.lanes[$0.entry].role})==[.drive,.nonMotor])
            #expect(trace.gates.count==1)
            let driver=try #require(g.drive(endpoints.0,endpoints.1,profile:TravelProfile(user:.privateCar)))
            #expect(driver.guide?.segments.allSatisfy{g.lanes.lanes[$0.entry].role == .drive}==true)
        }
    }
}
