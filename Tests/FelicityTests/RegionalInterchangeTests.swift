import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct RegionalInterchangeTests {
    static func verifyInterchange(_ scene:CityGenerator.Prepared,tag:String)throws {
        let roads=scene.city.plan.roads,graph=scene.graph
        let loops=Set(roads.filter{$0.connector?.bend?.form == .loopRamp}.map(\.id))
        let slips=roads.filter{$0.connector?.bend?.form == .rightSlip}
        let ports=graph.highwayPorts(scene.city.town)
        let label=Comment(rawValue:tag)
        try #require(ports.count==2 && loops.count==4 && slips.count==4,label)
        let regional=roads.filter{$0.regionMaintained && $0.connector==nil && $0.section.kind != .rail}
        #expect(regional.count==4 && regional.allSatisfy{$0.section.kind == .freeway},label)
        #expect(ports.allSatisfy{graph.styles[$0.link.road]?.kind == .freeway},label)
        let deck=try #require(slips.first?.connector?.upper)
        #expect(scene.network.crossings.contains{$0.top==deck && $0.clearance>=$0.required},label)
        #expect(scene.network.crossings.allSatisfy{$0.clearance>=$0.required},label)
        #expect(scene.network.unsupported.isEmpty,label)
        #expect(roads.filter{$0.connector != nil}.allSatisfy{Survey($0.path).grade<=9.75},label)
        let hall=try #require(scene.city.town.lots.first{$0.kind == .cityHall},label)
        let city=try #require(graph.address(hall),label)
        for port in ports {
            for truck in [false,true] {
                #expect(graph.route(port.node,city,truck:truck) != nil,label)
                #expect(graph.route(city,port.node,truck:truck) != nil,label)
            }
            let back=try #require(graph.drive(port.node,port.node,profile:TravelProfile(originLane:5,destinationLane:0)),label)
            let usedLoop = !loops.isDisjoint(with:back.segments)
            #expect(usedLoop,label)
            let gate=graph.nodes[port.node].xyz
            #expect(distance(back.points[0],gate)<14 && distance(back.points.last!,gate)<14,label)
            #expect(back.guide?.turns?.isEmpty != false,label)
        }
    }

    @Test func onlyRingRoadsWrapAtStationZero()throws {
        let land=flatLab()
        var plan=Felicity.Plan()
        try plan.make(.straight,[[-600,0],[600,0]],.preset(.avenue),land)
        try plan.make(.straight,[[0,-120],[0,120]],.preset(.street),land)
        let graph=StreetGraph(plan,try Network(plan,land:land))
        let head=try #require(graph.first[1]),runs=try #require(graph.lanes.byRoad[1])
        try #require(runs.count==2)
        #expect(graph.lanes.corridors(head,road:1)==[runs.lowerBound])
        let tail=head+(graph.size[1] ?? 1)-1
        let trip=try #require(graph.drive(head,tail,profile:TravelProfile()))
        #expect(trip.points[0].x < -590 && trip.points.last!.x>590)
    }

    private func erase(_ id:Int,city:inout City,graph:StreetGraph)throws->StreetGraph {
        let net=try Network(city.plan,land:city.land)
        let drawing=try #require(city.plan.roads.first{$0.id==id})
        let axis=Chainage(net.design.alignment(drawing))
        let update=try city.plan.edit([RoadRange(id,0,axis.length)],mode:.erase,style:Section(),
                                      land:city.land,net:net,town:city.town)
        update.apply(to:&city.town)
        let network=try Network(city.plan,land:city.land)
        let streets=StreetGraph(city.plan,network)
        try city.renew(streets,previous:graph,network:network)
        return streets
    }

    @Test func driversTakePlayerBypassAndKeepTheirGateIdentities()throws {
        var c=try City.playable(sample:false)
        try takeBypass(&c)
        try reload(&c)
    }

    private func takeBypass(_ c:inout City)throws {
        let graph=try c.prepareHighways().graph
        let upper=try #require(c.plan.roads.first{$0.crossOrders != nil})
        let a=upper.path.first!,b=upper.path.last!
        let side=perp(unit((b-a).plane))*1100
        let style=Section.preset(.avenue)
        let id=c.plan.nextID
        let points=[a.plane,a.plane+side,b.plane+side,b.plane]
        let path=Alignment.grade(RegionalApproach.survey(points),style,c.land,from:a.y,to:b.y)
        c.plan.add(path,style)
        let network=try Network(c.plan,land:c.land)
        let withBypass=StreetGraph(c.plan,network)
        try c.renew(withBypass,previous:graph,network:network)
        let vehicles=c.traffic.running
        try #require(!vehicles.isEmpty && vehicles.contains{$0.alignment.contains(upper.id)})
        let timer=c.traffic.regional
        let next=try erase(upper.id,city:&c,graph:withBypass)
        #expect(c.traffic.regional==timer)
        #expect(c.traffic.running.map{$0.driver?.id}==vehicles.map{$0.driver?.id})
        #expect(c.traffic.running.map(\.highway)==vehicles.map(\.highway))
        #expect(c.traffic.running.allSatisfy{!$0.alignment.contains(upper.id)})
        #expect(c.traffic.running.contains{$0.alignment.contains(id)})
        let center=(a+b)/2
        let atBridge=zip(vehicles,c.traffic.running).filter{distance($0.0.position,center)<540}
        #expect(!atBridge.isEmpty)
        #expect(atBridge.allSatisfy{distance($0.1.position,center)<1500 && $0.1.alignment.contains(id)})
        let ids=Set(vehicles.compactMap{$0.driver?.id})
        for _ in 0..<24 {c.tickTraffic(1,next)}
        let extra=try #require(c.traffic.running.first{!ids.contains($0.driver?.id ?? 0)})
        #expect(extra.alignment.contains(id) && extra.highway?.through==true)
    }

    private func reload(_ city:inout City)throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(city,to:file)
        let (restored,_,_)=try WorldFile.recoverForPlay(file)
        #expect(restored.plan==city.plan)
        #expect(restored.town.gateways==city.town.gateways)
        #expect(restored.traffic.regional==city.traffic.regional)
        #expect(restored.traffic.running.map{$0.driver?.id}==city.traffic.running.map{$0.driver?.id})
        city=restored
    }

    @Test func unfinishedRebuildDoesNotGrowRoadsOnLoad()throws {
        var c=try City.playable(sample:false)
        let (a,b)=try detach(&c)
        try reload(&c)
        try reconnect(&c,from:a,to:b)
    }

    private func detach(_ c:inout City)throws->(V3,V3) {
        let graph=try c.prepareHighways().graph
        let port=try #require(graph.highwayPorts(c.town).first)
        let anchor=try #require(c.plan.roads.first{$0.id==port.link.road}?.path.last)
        let next=try erase(port.link.road,city:&c,graph:graph)
        #expect(next.highwayPorts(c.town).map{$0.link.id}==graph.highwayPorts(c.town).map{$0.link.id})
        let end=try #require(c.plan.roads.first{$0.id==port.link.road})
        #expect(abs(Chainage(end.path).length-96)<0.01)
        let count=c.traffic.running.count
        c.traffic.admitHighwayTraffic(next,town:c.town)
        #expect(c.traffic.running.count==count)
        return (end.path.last!,anchor)
    }

    private func reconnect(_ c:inout City,from a:V3,to b:V3)throws {
        let previous=try c.prepareHighways().graph
        let style=Section.preset(.avenue),id=c.plan.nextID
        let bend=(a.plane+b.plane)/2+perp(unit((b-a).plane))*275
        let path=RegionalApproach.survey([a.plane,bend,b.plane])
        c.plan.add(Alignment.grade(path,style,c.land,from:a.y,to:b.y),style)
        let network=try Network(c.plan,land:c.land)
        let graph=StreetGraph(c.plan,network)
        try c.renew(graph,previous:previous,network:network)
        for _ in 0..<2 {c.traffic.admitHighwayTraffic(graph,town:c.town)}
        let resumed=c.traffic.running.filter{$0.highway?.through==true && $0.alignment.contains(id)}
        #expect(Set(resumed.compactMap{$0.highway?.from}).count==2)
    }
}
