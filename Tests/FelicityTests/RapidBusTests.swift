import simd
import Testing
import Foundation
@testable import Felicity

struct RapidBusTests {
    @Test(arguments:[false,true])
    func medianAndViaduct(_ up:Bool)throws {
        let land=flatLab(4)
        var p=Plan()
        if up {try p.make(.straight,[[-580,0],[620,0]],.preset(.avenue),land)}
        let end=p.nextID
        let style=Section.busRapidTransit(elevated:up)
        try p.make(.straight,[[-546,0],[546,0]],style,land)
        try p.make(.straight,[[0,-350],[0,340]],.preset(.street),land)
        let network=try Network(p,land:land)
        let graph=StreetGraph(p,network)
        var line=Line(id:52,mode:.brt,stops:[[-380,2],[-85,3],[321,-1]])
        var timing=LineFleet()
        line.applyRapidDefaults(&timing);line.fleet=timing
        try line.attachPosts(on:p,network:network)
        #expect(line.callsAt?.allSatisfy{$0.road==end}==true)
        var c=City(land:land,plan:p,town:Town(sandbox:true))
        c.town.lines=[line];c.town.lineID=53
        #expect(line.valid && line.body == .brtExpress)
        #expect(line.body.seats==142 && line.body.rollingStock == .rapidBus)
        for reverse in [false,true] {
            let trip=try #require(line.journey(graph,c.town,land,reverse:reverse))
            let guide=try #require(trip.guide)
            #expect(guide.user == .brtBus)
            #expect(guide.segments.allSatisfy{graph.lanes.lanes[$0.exit].role == .brtLane})
            #expect(trip.points.allSatisfy{abs($0.y-(up ? 14.82:4.32))<0.5})
        }
        let restricted=graph.lanes.lanes.filter{$0.role == .brtLane}
        #expect(!restricted.isEmpty && restricted.allSatisfy{!$0.allowed.allows(.privateCar) && !$0.allowed.allows(.publicBus)})
        let mesh=try Geometry(c,net:network)
        #expect(mesh.roadside.stops.count==6)
        #expect(mesh.roadside.stops.allSatisfy{$0.rapid?.raised==up})
        c.dispatch(graph)
        #expect(c.traffic.running.contains{$0.line==52 && $0.model == .rapidBus && $0.roadUser == .brtBus})
        if up {
            var bus=Line(id:53,mode:.bus,stops:line.stops)
            try bus.attachPosts(on:p,network:network)
            #expect(bus.callsAt?.allSatisfy{$0.road != end}==true)
        }else {
            var car=Line(id:53,mode:.bus,stops:line.stops)
            try car.attachPosts(on:p,network:network)
            let journey=try #require(car.journey(graph,c.town,land,reverse:false))
            #expect(journey.guide?.segments.allSatisfy{graph.lanes.lanes[$0.exit].role == .drive}==true)
        }
    }
    @Test func dualDoorsAndChecks()throws {
        let land=flatLab(2)
        var p=Plan(),s=Section.preset(.street)
        s.parts=[Strip(.brtLane,direction:-1),Strip(.brtPlatform,width:5.7),Strip(.brtLane)]
        try p.make(.straight,[[-215,0],[220,0]],s,land)
        let net=try Network(p,land:land)
        var b=Line(id:1,mode:.brt,stops:[[-114,2],[120,3]])
        try b.attachPosts(on:p,network:net)
        #expect(s.brtBerth(1)?.left==true && s.brtBerth(-1)?.left==true)
        b.fleet=LineFleet(vehicle:.articulated16)
        #expect(throws:(any Error).self){try b.attachPosts(on:p,network:net)}
        b.fleet=nil;b.stops=[[-150,0],[-92,0]]
        #expect(throws:(any Error).self){try b.attachPosts(on:p,network:net)}
        p.roads[0].section = .preset(.street)
        #expect(throws:(any Error).self){try b.attachPosts(on:p,network:Network(p))}
    }
    @Test func rampToSkyway()throws {
        let land=flatLab(2)
        var p=Plan()
        try p.make(.straight,[[-710,0],[-185,0]],.busRapidTransit(elevated:false),land)
        let ramp=EngineeredRoute(stakes:[.init(point:[-185,2.32,0],host:1),
            .init(point:[165,12.82,0],incoming:.manualDeck)])
        try ramp.apply(to:&p,net:Network(p,land:land),land:land,style:.busRapidTransit(elevated:true),protecting:nil)
        try p.make(.straight,[[165,0],[712,0]],.busRapidTransit(elevated:true),land)
        let network=try Network(p,land:land)
        let graph=StreetGraph(p,network)
        var line=Line(id:22,mode:.brt,stops:[[-510,0],[365,2],[615,0]])
        try line.attachPosts(on:p,network:network)
        for reverse in [true,false] {
            let trip=try #require(line.journey(graph,Town(),land,reverse:reverse))
            #expect(Set(trip.segments)==Set([1,2,3]))
        }
    }
    @Test func insertReorderColorAndPolicies()throws {
        var s=Section.preset(.avenue)
        s.openStrips()
        let first=try #require(s.parts?.firstIndex{$0.kind == .drive})
        s.parts?[first].paint=0x3a354e
        s.configure(0,LaneControl(limit:65))
        let n=s.parts!.count
        #expect(s.dropStrip("felicity-strip/move/\(first)",before:n)==n-1)
        #expect(s.parts?.last?.paint==0x3a354e && s.lanePolicy(s.count-1).limit==65)
        #expect(s.dropStrip("felicity-strip/add/brtLane",before:0)==0)
        #expect(s.lanePolicy(s.count-1).limit==65)
        #expect(s.dropStrip("felicity-strip/add/railTrack",before:2)==nil)
        #expect(s.dropStrip("felicity-strip/add/brtPlatform",before:1)==1)
        #expect(s.brtBerth(s.sign(0)) != nil)
        #expect(try JSONDecoder().decode(Section.self,from:JSONEncoder().encode(s))==s)
        let land=flatLab(2)
        var p=Plan()
        try p.make(.straight,[[-125,0],[180,0]],s,land)
        let mesh=try Geometry(City(land:land,plan:p),net:Network(p,land:land))
        #expect(mesh.verts.contains{PavementFinish.swatch($0.w)==0x3a354e})
        s.parts?[first].paint=0x1000000
        #expect(!s.valid)
    }
}
