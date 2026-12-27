import Testing
import Foundation
import simd
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct RegionalApproachTests {
    func check(_ city:City)throws {
        let gateway=try #require(city.town.gateways?.first(where:{$0.mode == .highwayGate && $0.enabled && $0.limit>0}))
        let road=try #require(city.plan.roads.first{$0.id==gateway.road})
        let a=gateway.far ? road.path.last!:road.path.first!
        #expect(RegionalApproach.toEdge(a.plane))
        #expect(road.border?.valid(road)==true)
        var next=city
        try next.provideRegionalRoad()
        #expect(next.plan==city.plan && next.town.gateways==city.town.gateways)
        let n=try Network(city.plan,land:city.land)
        let g=StreetGraph(city.plan,n)
        #expect(gateway.node(g) != nil)
        let axis=Chainage(road.path),reach=gateway.far ? axis.length:0
        let cut=RoadRange(road.id,reach,abs(reach-74))
        var plan=city.plan
        #expect(throws:(any Error).self){try plan.edit([cut],mode:.erase,style:Section(),land:city.land,net:n,town:city.town)}
        #expect(plan==city.plan)
        let result=try plan.edit([cut],mode:.replace,style:Section.preset(.freeway),land:city.land,net:n,town:city.town)
        var town=city.town
        result.apply(to:&town)
        let newGate=try #require(town.gateways?.first{$0.id==gateway.id})
        let edge=try #require(plan.roads.first{$0.id==newGate.road})
        #expect(edge.section.kind == .freeway && edge.border != nil)
        #expect(RegionalApproach.toEdge((newGate.far ? edge.path.last!:edge.path.first!).plane))
        try plan.validate()
        let restored=plan.gatesWithBoundary(town.gateways ?? [])
        #expect(restored==town.gateways)
        let external=try plan.ensureApproach(land:city.land,start:city.rig.camera.focus.plane)
        #expect(plan.roads.contains{$0.id==external && $0.gateEnd != nil})
        let protected=plan.roads.filter{$0.border != nil && $0.gateEnd==nil}
        #expect(!protected.isEmpty)
        #expect(!restored.contains{link in link.mode == .highwayGate && protected.contains{$0.id==link.road}})
    }
    @Test func blankAndSandbox()throws {
        try check(City.playable(sample:false))
        try check(City.playable(sample:true,sandbox:true))
    }
    @Test func saveRepairAndReopen()throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{for file in Archive.generations(url) {try? FileManager.default.removeItem(at:file)}}
        var raw=try City.start(sample:false)
        try raw.plan.make(.straight,[[-152,-140],[169,-140]],.preset(.street),raw.land)
        try raw.plan.make(.straight,[[-152,-290],[169,-290]],.preset(.rail),raw.land)
        raw.town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:999,far:false),
                           OutsideLink(id:2,mode:.highwayGate,road:2,far:false),
                           OutsideLink(id:3,mode:.passengerRail,road:2,far:true),
                           OutsideLink(id:4,mode:.highwayGate,road:raw.plan.nextID,far:false,enabled:false)]
        try WorldFile.write(raw,to:url)
        let (plan,links)=try repairedPlan(url,original:raw.plan)
        for corrupt in [false,true] {
            if corrupt {try Data([0,1]).write(to:url,options:.atomic)}
            let (next,fromBackup,_)=try WorldFile.recoverForPlay(url)
            #expect(fromBackup==corrupt && next.plan==plan && next.town.gateways==links)
            #expect(next.town.lots.isEmpty)
        }
    }

    // Release the repaired world before loading its primary and backup copies.
    private func repairedPlan(_ url:URL,original:Felicity.Plan)throws->(Felicity.Plan,[OutsideLink]) {
        let (city,backup,world)=try WorldFile.recoverForPlay(url)
        #expect(!backup)
        #expect(city.town.lots.isEmpty)
        #expect(try WorldFile.read(url).plan==original)
        let links=try #require(city.town.gateways)
        #expect(links.count==3 && links.contains{$0.mode == .passengerRail && $0.id==3})
        let gate=try #require(links.first{$0.mode == .highwayGate})
        #expect(gate.enabled && gate.limit>0 && gate.id != 4)
        let edge=try #require(gate.node(world.streets))
        let local=try #require(world.streets.first[1])+5
        #expect(world.streets.route(edge,local) != nil)
        #expect(world.streets.route(local,edge,truck:true) != nil)
        try WorldFile.write(city,to:url)
        return (city.plan,links)
    }
    @Test func fullTradeRosterRetainsAllLinksWhenRecovering()throws {
        var city=try City.start(sample:false)
        let routes=(1...128).map{OutsideLink(id:$0,mode:.powerTie,road:0,far:false,corridor:[[-100,100],[75,100]])}
        city.town.gateways=routes
        try city.provideRegionalRoad()
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let (restored,_,_)=try WorldFile.recoverForPlay(url)
        let all=try #require(restored.town.gateways)
        #expect(all.filter{$0.mode != .highwayGate}==routes)
        #expect(all.filter{$0.mode == .highwayGate && $0.limit>0}.count==2)
        #expect(!OutsideLink.withinCapacity(routes+[routes[0]]))
    }
    @Test func customBRTAccess()throws {
        var city=try City.start(sample:false)
        let end=RegionalApproach.edge
        for raised in [true,false] {
            let section=Section.busRapidTransit(elevated:raised)
            let z:Float=raised ? 190:300
            let line=RegionalApproach.survey([V2(-end,z),V2(-end+245,z)])
            city.plan.add(Alignment.grade(line,section,city.land),section)
        }
        let original=city.plan.roads.map(\.section)
        let _=try city.provideRegionalRoad()
        #expect(city.plan.roads.prefix(original.count).map(\.section)==original)
        #expect(city.plan.roads[0].border==nil && city.plan.roads[1].border != nil)
        #expect(city.town.gateways?.first?.road==2)
        #expect((city.town.gateways?.count ?? 0)>=2)
    }
    @Test func importedDisconnectedStub()throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".felmap")
        defer{try? FileManager.default.removeItem(at:url)}
        var raw=try City.start(sample:false)
        let edge=RegionalApproach.edge
        let line=RegionalApproach.survey([V2(edge-240,-130),V2(edge,-130)])
        let avenue=Section.preset(.avenue)
        raw.plan.add(Alignment.grade(line,avenue,raw.land),avenue)
        try raw.plan.make(.straight,[[-170,-130],[250,-130]],avenue,raw.land)
        raw.town.gateways=[OutsideLink(id:11,mode:.highwayGate,road:1,far:false,capacity:68,export:false),
                           OutsideLink(id:12,mode:.highwayGate,road:1,far:true)]
        try MapProject(mapFrom:raw,title:"Disconnected").write(url)
        let prepared=try CityGenerator.layout(MapProject.read(url))
        let city=prepared.city
        let links=try #require(city.town.gateways)
        #expect(links.count==2)
        let gate=try #require(links.first)
        #expect(gate.id==11 && gate.capacity==68 && !gate.export && gate.far)
        let source=try #require(gate.node(prepared.graph))
        let destination=try #require(prepared.graph.first[2])+5
        #expect(prepared.graph.route(source,destination) != nil)
        #expect(city.plan.roads.count==4)
        var next=city
        try next.provideRegionalRoad()
        #expect(next.plan==city.plan && next.town.gateways==links)
    }
    @Test func continuousMotorwayGetsConnectedCivicStreet()throws {
        var raw=try City.start(sample:false)
        let edge=RegionalApproach.edge,section=Section.preset(.freeway)
        let line=RegionalApproach.survey([V2(-edge,-160),V2(edge,-160)])
        raw.plan.add(Alignment.grade(line,section,raw.land),section)
        let prepared=try CityGenerator.layout(MapProject(mapFrom:raw,title:"Motorway"))
        let city=prepared.city,g=prepared.graph
        #expect(city.town.lots.map(\.kind)==[.cityHall,.financeBureau])
        #expect(city.plan.roads[0].section.kind == .freeway)
        #expect(city.town.lots.allSatisfy{[.street,.avenue].contains(g.styles[$0.road]?.kind) && g.component[$0.road]==g.component[1]})
        #expect(g.hasThroughRoad(in:g.component[1]))
    }
    @Test func settlement()throws {
        var spec=try MapCatalogue.standard(5)
        spec.layout.degrees=28
        let scene=try CityGenerator.layout(MapProject(spec))
        try check(scene.city)
        let edge=try #require(scene.city.plan.roads.first{$0.border != nil})
        #expect(!scene.network.byRoad[edge.id,default:[]].isEmpty)
        let network=scene.graph
        #expect(scene.city.town.lots.contains{network.component[$0.road]==network.component[edge.id]})
    }
    @Test func everyExample()throws {
        for sample in PlayableCity.allCases {
            let city=try sample.read()
            for kind in [Use.cityHall,.financeBureau] {
                let founded=city.town.lots.filter{$0.kind==kind}
                #expect(founded.count==1 && founded[0].born+3<=city.town.hour,"\(sample.rawValue)")
            }
            let streets=StreetGraph(city.plan,try Network(city.plan,land:city.land))
            #expect(streets.roadGates.count>=2)
            #expect(city.traffic.running.contains{$0.highway?.through==true},"\(sample.rawValue)")
            #expect(city.plan.roads.contains{$0.border != nil})
            try city.plan.validate()
            #expect(city.plan.roads.contains{road in road.border != nil &&
                city.town.gateways?.contains{$0.mode == .highwayGate && $0.road==road.id}==true})
        }
    }
}
