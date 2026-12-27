import Foundation
import simd
import FelicityContracts
import Testing
@testable import Felicity

struct RouteRefitTests {
    private func pair(_ graph:StreetGraph,city:inout City)throws {
        let a=try #require(graph.closest([-259,0])),b=try #require(graph.closest([259,0]))
        let walk=graph.footpath(a,b,startSide:1,endSide:1)
        let car=graph.drive(a,b,profile:TravelProfile(user:.privateCar))
        guard let walk,let car else{throw Violation("failed route")}
        guard city.traffic.add(car,origin:0,to:0,kind:0,rate:12,offset:0.22),
              city.traffic.add(walk,origin:0,to:0,kind:4,rate:1.4,offset:0.31) else{throw Violation("spawn")}
    }
    @Test(arguments:[true,false])
    func movesBothWalkersAndDriversEvenWithSameIDs(_ part:Bool)throws {
        let land=flatLab(6)
        var p=Plan()
        try p.make(.straight,[[-310,0],[310,0]],.preset(.street),land)
        let before=try Network(p,land:land)
        let g=StreetGraph(p,before)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        try pair(g,city:&c)
        let initial=c.traffic.running
        var new=Section.preset(.street)
        new.parts=[Strip(.sidewalk,width:3.5),Strip(.drive,direction:-1),Strip(.green,width:6.8),
                   Strip(.drive),Strip(.sidewalk,width:3.5)]
        let cut=part ? RoadRange(1,80,537):RoadRange(1,0,620)
        _=try p.edit([cut],mode:.replace,style:new,land:land,net:before,town:c.town)
        let updated=StreetGraph(p,try Network(p,land:land))
        c.plan=p
        c.validateTrips(updated,previous:g)
        try #require(c.traffic.running.count==2)
        for (old,fresh) in zip(initial,c.traffic.running) {
            #expect(old.driver?.id==fresh.driver?.id)
            #expect(abs(old.position.x-fresh.position.x)<6.25)
            #expect(fresh.position.z>old.position.z+2)
            #expect(fresh.route.last!.x>247)
            #expect(fresh.route.allSatisfy{$0.z>0})
            #expect(fresh.alignment.allSatisfy{updated.first[$0] != nil})
            #expect(fresh.driver?.weave==nil)
        }
        #expect(c.traffic.running[0].position.z<new.half-3)
        #expect(c.traffic.running[1].position.z>new.half-3)
        c.validateTrips(g,previous:updated)
        try #require(c.traffic.running.count==2)
        for (old,fresh) in zip(initial,c.traffic.running) {
            #expect(abs(fresh.position.z-old.position.z)<0.15)
        }
    }
    @Test func repositionsServiceAndKeepsUnservedCalls()throws {
        let land=flatLab()
        var p=Plan()
        try p.make(.straight,[[-340,0],[340,0]],.preset(.avenue),land)
        let before=try Network(p,land:land),graph=StreetGraph(p,before)
        var line=Line(id:30,mode:.bus,stops:[[-269,0],[-50,0],[210,0],[279,0]])
        try line.attachPosts(on:p,network:before)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        c.town.lines=[line]
        let path=line.journey(graph,c.town,land,reverse:false)
        guard let path,c.traffic.add(path,origin:0,to:0,kind:2,rate:11,line:30,offset:0.52,model:.city12)
            else{throw Violation("bus")}
        let k=try #require(c.traffic.running[0].stops.min())
        c.traffic.running[0].stops.remove(k)
        c.traffic.running[0].driver?.stopIndex=1
        let old=c.traffic.running[0]
        p.roads[0].section.lanes=6;c.plan=p
        let updated=StreetGraph(p,try Network(p,land:land))
        c.validateTrips(updated,previous:graph)
        let bus=try #require(c.traffic.running.first)
        #expect(bus.driver?.id==old.driver?.id && bus.driver?.stopIndex==1)
        #expect(bus.stops.count==old.stops.count)
        #expect(abs(bus.position.x-old.position.x)<1)
        #expect(bus.position.z>old.position.z+3)
        #expect(bus.stops.min() ?? 0 > bus.cursor)
    }
}

