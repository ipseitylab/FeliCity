import Foundation
import simd
import Testing
@testable import Felicity

struct FrontageIncidentTests {
    private func example(_ style:Section = .preset(.avenue))throws->(City,StreetGraph,Lot) {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-420,0],[420,0]],style,land)
        try plan.make(.straight,[[0,-250],[0,250]],.preset(.street),land)
        var viaduct=Section.preset(.avenue)
        viaduct.profile = .bridge
        viaduct.elevation=14
        try plan.make(.straight,[[185,-285],[185,285]],viaduct,land)
        let graph=StreetGraph(plan,try Network(plan,land:land))
        var city=City(land:land,plan:plan,town:Town(sandbox:true))
        let i=try #require(graph.closest([210,0],frontage:true))
        let address=graph.nodes[i]
        let site=Lot(id:1,kind:.office,center:[210,24],tangent:[-1,0],road:address.road,
                     index:address.index,district:0,born:0)
        city.town.hour=60
        city.town.lots=[site]
        city.town.nextID=2
        return (city,graph,site)
    }

    @Test func curbRestrictionIsLocalDirectionalAndTimeLimited()throws {
        var (city,g,site)=try example()
        let run=g.corridor(site)
        try #require(g.lanes.runs.indices.contains(run))
        let keys=g.lanes.runs[run].lanes
        let outer=try #require(keys.first{g.lanes.lanes[$0].number==3})
        let inner=try #require(keys.first{g.lanes.lanes[$0].number==2})
        let other=try #require(g.lanes.runs.first{$0.road==site.road && $0.from != g.lanes.runs[run].from})
        let raised=try #require(g.lanes.runs.first{$0.road==3})
        #expect(g.policies(city.town).incidents.blocked.isEmpty)
        city.town.protectFrontage(site,until:63)
        city.town.protectFrontage(site,until:62)
        let policy=g.policies(city.town)
        #expect(city.town.incidents.isEmpty && city.town.incidentCount==1)
        #expect(policy.incidents.blocked==[outer])
        #expect(policy.incidents.slow==[inner,outer])
        #expect(other.lanes.allSatisfy{!policy.incidents.slow.contains($0)})
        #expect(raised.lanes.allSatisfy{!policy.incidents.slow.contains($0)})
        var civilian=TravelProfile(user:.privateCar)
        #expect(policy.restrict(&civilian,mode:.household,power:.fuelDrive))
        #expect(!g.lanes.hasPassage(outer,civilian,[:],[]))
        #expect(g.lanes.hasPassage(inner,civilian,[:],[]))
        var fire=TravelProfile(user:.rescue,dispatched:true)
        #expect(policy.restrict(&fire,mode:nil,power:.fuelDrive))
        #expect(g.lanes.hasPassage(outer,fire,[:],[]))
        let haul=ServiceRoads(g,city.town),rescue=ServiceRoads(g,city.town,rescue:true)
        #expect(haul.flows[run].blocked == UInt64(1) << (outer & 63))
        #expect(haul.flows[run].open==1 && rescue.flows[run].blocked==0)
        #expect(haul.flows.enumerated().allSatisfy{$0.offset==run || $0.element.blocked==0})
        let f=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:f)}
        try WorldFile.write(city,to:f)
        let saved=try WorldFile.read(f)
        #expect(saved.town.frontageIncidents==[site.id:63])
        city.town.expireIncidents(at:62)
        #expect(g.policies(city.town).incidents.blocked==[outer])
        city.town.expireIncidents(at:63)
        #expect(g.policies(city.town).incidents.slow.isEmpty && city.town.frontageIncidents==nil)
    }

    @Test func onlyThroughLaneRemainsOpenAndExistingVehicleDrains()throws {
        for style:Section in [.preset(.street),.preset(.avenue)] {
            var (city,g,site)=try example(style)
            let from=try #require(g.closest([55,0])),to=try #require(g.closest([368,0]))
            let profile=TravelProfile(originLane:style.count-1,destinationLane:style.count-1)
            let journey=try #require(g.drive(from,to,profile:profile))
            let ok=city.traffic.add(journey,origin:1,to:2,kind:0,rate:12,model:.cirrus)
            try #require(ok)
            city.town.protectFrontage(site,until:63)
            let restrictions=g.policies(city.town).incidents
            #expect(restrictions.blocked.isEmpty == (style.count==2))
            for _ in 0..<7 {city.tickTraffic(1,g)}
            let motion=try #require(city.traffic.running.first)
            #expect(motion.rate>0.3)
            #expect(motion.rate <= (style.count==2 ? 5.57:2.79))
            for _ in 0..<125 {city.tickTraffic(1,g)}
            #expect(city.traffic.arrivals==1 && city.traffic.running.isEmpty && city.traffic.meter.removed==0)
            city.town.lots=[]
            city.town.reconcile()
            #expect(city.town.incidentCount==0)
        }
    }

    @Test func damagedBuildingsCannotCloseBothSidesOrTheOnlyFreightLane()throws {
        for sign:Direction in [.forward,.reverse] {
            var one=Section.preset(.street)
            one.way=sign
            var (city,g,site)=try example(one)
            var opposite=site
            opposite.center.y = -24
            opposite.id=2
            city.town.lots.append(opposite)
            city.town.nextID=3
            city.town.emergency(.earthquake,at:[210,0],radius:180)
            #expect(city.town.incidentCount==2)
            let notice=g.policies(city.town).incidents
            #expect(notice.slow.count==2 && notice.blocked.isEmpty)
        }
        var style=Section.preset(.avenue)
        style.laneControl=[2:LaneControl(allowFreight:false)]
        var (city,g,site)=try example(style)
        try #require(city.town.structureFire(at:0,heat:1) != nil)
        let damaged=city.town.advanceFires(on:city.land)
        try #require(damaged)
        #expect(city.town.frontageIncidents?[site.id]==city.town.hour+3)
        let notice=g.policies(city.town).incidents
        #expect(notice.slow.count==2 && notice.blocked.isEmpty)
    }

    @Test func sinkholeHistoryRestoresOnlyItsOwnActiveCordon()throws {
        var (city,g,site)=try example()
        let initial=city.town
        city.town.emergency(.sinkhole,at:site.center,radius:32)
        let edit=FireEdit(initial,city.town)
        let expiry=try #require(city.town.frontageIncidents?[site.id])
        #expect(city.town.lots[0].damaged && city.town.incidents.isEmpty)
        #expect(g.policies(city.town).incidents.blocked.count==1)
        edit.apply(to:&city.town,reverse:true)
        #expect(g.policies(city.town).incidents.blocked.isEmpty)
        edit.apply(to:&city.town,reverse:false)
        #expect(city.town.frontageIncidents?[site.id]==expiry)
        city.town.protectFrontage(site,until:expiry+3)
        edit.apply(to:&city.town,reverse:true)
        #expect(city.town.frontageIncidents?[site.id]==expiry+3)
        city.town.hour=expiry+4
        city.town.expireIncidents(at:city.town.hour)
        edit.apply(to:&city.town,reverse:false)
        #expect(city.town.frontageIncidents==nil)
    }

    @Test func replayExpiresClosuresWithoutAdvancingOtherLedgers()throws {
        var (city,g,site)=try example()
        city.calendar.rate = .balanced
        city.calendar.within=CityCalendar.units-100
        let time=city.calendar
        let money=city.town.balance
        city.town.incidents[site.road]=61
        city.town.protectFrontage(site,until:62)
        var clock=TrafficDiagnosis.ClosureClock(city)
        clock.step(&city,graph:g)
        #expect(city.town.incidents.isEmpty && city.town.incidentCount==1)
        for _ in 0..<119 {clock.step(&city,graph:g)}
        #expect(city.town.incidentCount==1)
        clock.step(&city,graph:g)
        #expect(city.town.incidentCount==0)
        #expect(city.town.balance==money && city.town.hour==60 && city.calendar==time)
    }
}
