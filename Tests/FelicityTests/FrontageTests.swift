import Testing
import simd
import Foundation
import FelicityContracts
@testable import Felicity

struct FrontageTests {
    @Test func dividedFrontageRequiresTwoRealReversals()throws {
        let lab=try MotorLab([.warehouse,.apartment,.office,.apartment],step:126)
        let g=lab.graph,sites=lab.city.town.lots
        let from=try #require(g.address(sites[2])),to=try #require(g.address(sites[0]))
        for mode in [RoadUser.privateCar,.serviceVan,.taxiCab,.rescue,.freightTruck,.motorcycle] {
            let trip=try #require(g.curbTrip(from,to,from:sites[2].center,to:sites[0].center,
                            profile:TravelProfile(user:mode),town:lab.city.town,usage:[:],closed:[]))
            let guide=try #require(trip.guide)
            #expect(guide.gates.filter{$0.turn == .turnAround}.count==2)
            #expect(guide.distance>1750)
            #expect(trip.points.first!.z>5 && trip.points.last!.z>5)
            for (a,b) in zip(trip.points,trip.points.dropFirst()) where max(abs(a.x),abs(b.x))<=509.9 {
                #expect(a.z*b.z>0 && (b.x-a.x)*a.z>0)
            }
        }
    }
    @Test func midblockCrossingAndOneWayReturn()throws {
        let lab=try MotorLab([.retail,.apartment,.apartment])
        var c=lab.city
        var road=c.plan.roads[0]
        road.section.ending = .temporaryEnd
        let a=lab.graph.address(c.town.lots[0])!,b=lab.graph.address(c.town.lots[1])!
        let here=c.town.lots[0].center,far=V2(c.town.lots[1].center.x,-33)
        func from(_ g:StreetGraph,reverse:Bool=false)->Journey? {
            g.curbTrip(reverse ? b:a,reverse ? a:b,from:reverse ? far:here,to:reverse ? here:far,
                profile:TravelProfile(),town:c.town,usage:[:],closed:[])
        }
        c.plan.roads[0]=road
        let base=try Network(c.plan,land:c.land)
        #expect(from(StreetGraph(c.plan,base))==nil)
        let cut=MedianOpening(id:1,station:340,width:19,direction:.forward,landing:2)
        try road.validateOpening(cut,base)
        road.openings=[cut];c.plan.roads[0]=road
        let net=try Network(c.plan,land:c.land)
        let g=StreetGraph(c.plan,net)
        let trip=try #require(from(g))
        let gate=try #require(trip.guide?.gates.first(where:{$0.turn == .turnAround}))
        #expect(gate.source.lane==2 && gate.target.lane==0 && gate.exit-gate.line>11)
        #expect(from(g,reverse:true)==nil)
        #expect(trip.points.allSatisfy{abs($0.z)>1.1 || abs($0.x+170)<9.5})
        let image=try Geometry(c,net:net)
        #expect(!image.verts.contains{abs($0.x+170)<6.9 && abs($0.z)<1 && Int($0.w)==0x6c8144})
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(c,to:file)
        let copy=try WorldFile.read(file)
        #expect(copy.plan.roads.first?.openings==[cut])
        var traffic=Traffic(),town=c.town
        let added=traffic.add(trip,origin:1,to:2,kind:0,model:.swiftback)
        #expect(added)
        for _ in 0..<1270 where !traffic.running.isEmpty {traffic.simulateStep(0.1,town:&town,net:g)}
        #expect(traffic.arrivals==1 && traffic.meter.removed==0)
    }
    @Test func garageTrafficDoesNotUseOpposingLaneWhenKerbIsClosed()throws {
        var lab=try MotorLab([.retail,.garage])
        let road=lab.city.plan.roads[0]
        let from=lab.graph.address(lab.city.town.lots[0])!,to=lab.graph.address(lab.city.town.lots[1])!
        let blocked=SectionOrder(station:0.5,sign:1,closed:true)
        lab.city.plan.roads[0].orders=[blocked]
        let streets=StreetGraph(lab.city.plan,try Network(lab.city.plan))
        let trip=streets.curbTrip(from,to,from:lab.city.town.lots[0].center,to:lab.city.town.lots[1].center,
                                profile:TravelProfile(),town:lab.city.town,usage:[:],closed:[])
        #expect(trip==nil && road.section.divide>0)
    }
    @Test func legacyPedalStripMigratesWithoutMovingTheNeighbour()throws {
        let old=Data(#"{"kind":"bike","width":1.25,"direction":-1}"#.utf8)
        let item=try JSONDecoder().decode(Strip.self,from:old)
        #expect(item.kind == .nonMotor && item.width==1.25 && item.direction == -1)
        #expect(!String(decoding:try JSONEncoder().encode(item),as:UTF8.self).contains("bike"))
    }
}
extension FrontageTests {
    @Test func surveyedTurnInAndPullOutStraddleTheDoor()throws {
        let lab=try MotorLab([.office,.police,.warehouse],step:96)
        for lot in lab.city.town.lots {
            let g=lab.graph,i=try #require(g.address(lot)),gate=lot.curbPoint
            let lane=try #require(g.frontage(i,near:gate,for:.init(),rules:[:],closed:[]))
            let arrival=try #require(g.gateStation(i,number:lane,near:gate,leaving:false))
            let departure=try #require(g.gateStation(i,number:lane,near:gate,leaving:true))
            let l=g.lanes.lanes[arrival.lane]
            let a=g.lanePoint(l,at:arrival.station,offset:l.offset)
            let b=g.lanePoint(l,at:departure.station,offset:l.offset)
            #expect(a.x<gate.x-1.4 && b.x>gate.x+1.4)
            #expect(a.z>0 && b.z>0)
            #expect(abs((a.x+b.x)/2-gate.x)<0.01)
        }
    }
}
