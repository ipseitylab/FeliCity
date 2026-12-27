import Testing
import Foundation
import simd
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct FixedSpanTests {
    @Test func tallShipsUseFixedDeckWithoutRoadClosures()throws {
        let input=try BridgeInspection.approach()
        for form in [WaterStructure.tiedArch,.fanStayed,.wireSuspension,.surveySpan] {
            var c=try BridgeInspection.span(input,form)
            let road=try #require(c.plan.roads.last)
            let main=try #require(road.navigation?.first)
            let h=c.town.waterfront
            let route=try #require(h.services.first?.course)
            let net=try Network(c.plan,land:c.land)
            #expect(net.piers.filter(\.mainTower).count==4)
            #expect(!net.piers.contains{abs($0.top.z)<main.clearWidth/2-0.34})
            #expect(main.served==1 && main.designGap>SeaHull.oceanCarrier.mast+0.72)
            #expect(route.passages.isEmpty && route.fixed?.count==1)
            #expect(route.clearance>=main.designGap-0.1)
            #expect(throws:Violation.self){try c.bridgeWork(at:[1540,0],design:.verticalLift,radius:44,net:net)}
            let st=StreetGraph(c.plan,net)
            let base=try #require(st.first[road.id])
            let end=base+road.path.count-1
            let trip=try #require(st.drive(base,end,profile:TravelProfile(user:.freightTruck)))
            #expect(trip.roads==[road.id] && trip.points.count>200)
            for _ in 0..<360 {c.town.sail(0.2,land:c.land,traffic:[])}
            #expect(c.town.lift.isEmpty && c.town.waterfront.bridges.isEmpty)
            #expect(c.town.waterfront.services[0].position.x>1670)
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer{try? FileManager.default.removeItem(at:url)}
            try WorldFile.write(c,to:url,mode:.compact)
            let copy=try WorldFile.read(url)
            #expect(copy.plan==c.plan && copy.town.harbor==c.town.harbor)
        }
    }
    @Test func highWaterHoldsVesselUntilAvailable()throws {
        var c=try BridgeInspection.span(BridgeInspection.approach(),.fanStayed)
        var s=c.town.waterfront.services[0]
        s.distance=145
        let actual=try #require(s.course.fixed?.first)
        let r=try #require(actual.roof)
        // Simulate a surveyed temporary overhead restriction, before the
        // bow would enter. Restoring clearance should release the hold.
        s.course.fixed?[0].roof=r-11
        for _ in 0..<290{s.navigate(0.16,[],land:c.land,weather:c.town.environment)}
        let stopped=s.distance
        #expect(s.hold == .channelBridge && s.speed<0.01)
        #expect(stopped+0.5*s.hull.length<actual.start)
        s.course.fixed?[0].roof=r
        for _ in 0..<490{s.navigate(0.16,[],land:c.land,weather:c.town.environment)}
        c.town.harbor?.services[0]=s
        #expect(s.distance>actual.finish+0.5*s.hull.length && c.town.lift.isEmpty)
    }
    @Test func badHeightSpanOrApproachCannotReplaceWorkingCrossing()throws {
        let c=try BridgeInspection.approach()
        var p=c.plan
        var style=Section.preset(.avenue);style.water=WaterDesign(.fanStayed,clearHeight:22)
        #expect(throws:Violation.self){try p.make(.straight,[[1540,-1098],[1540,1098]],style,c.land,waterTraffic:c.town.waterTraffic)}
        p=c.plan
        style.water=WaterDesign(.wireSuspension,clearHeight:65,mainLength:1800)
        #expect(throws:Violation.self){try p.make(.straight,[[1540,-530],[1540,530]],style,c.land,waterTraffic:c.town.waterTraffic)}
        var other=try BridgeInspection.span(c,.fanStayed).plan
        let index=other.roads.count-1
        other.roads[index].navigation=[FairwaySpan(form:.fanStayed,from:2,to:Int.max,stage:0,width:436,designGap:43,served:1)]
        #expect(throws:Violation.self){try other.validate()}
    }
}
