import Foundation
import FelicityContracts
import simd
import Testing
@testable import Felicity

struct CivilWorksTests {
    @Test func designFlowsThroughBridgeBoreAndBackToGrade()throws {
        let land=WatershedCheck.ground()
        for kind in [RoadClass.street,.avenue,.rail,.freeway] {
            var plan=Plan()
            let style=Section.preset(kind)
            try plan.make(.straight,WatershedCheck.route,style,land)
            let r=try #require(plan.roads.first)
            #expect(r.works?.map(\.form) == [.bridge,.tunnel])
            #expect(Survey(r.path).grade < 100*style.designSlope+0.01)
            let net=try Network(plan,land:land)
            #expect(!net.piers.isEmpty)
            let table=RockCuts.encode(plan.roads,net)
            let pages=RegionalGrid.mapPages*RegionalGrid.mapPages
            #expect(table.count>pages && table.count<pages+512)
            #expect(table.indices.contains(RegionalGrid.page([99,0])) && table[RegionalGrid.page([99,0])].y>0)
            let field=net.engineered(plan,land)
            #expect(abs(field.height([148,0])-land.h([148,0]))<0.01)
            #expect(abs(field.height([-124,0])-land.h([-124,0]))<0.01)
            let g=StreetGraph(plan,net)
            #expect(g.closest([148,0],limit:20,frontage:true)==nil)
            #expect(g.closest([-125,0],limit:20,frontage:true)==nil)
            #expect(g.closest([18,0],limit:12,frontage:true) != nil)
            var notice=CrossingPreview()
            notice.include(r,r.path,land)
            #expect(notice.waterClearance>4 && notice.waterClearance<6.8)
            #expect(notice.bridgeMeters>80 && notice.tunnelMeters>100)
            var flat=r;flat.works=nil
            #expect(flat.construction<r.construction)
            let base=City(land:land,plan:Plan())
            let preview=try Preview(city:base,next:plan,base:try Network(base.plan),erase:false)
            #expect(preview.obstacle==nil && preview.survey.civil.lines.count==2)
            #expect(preview.price==r.construction)
            #expect(preview.vertices.allSatisfy{$0.x.isFinite && $0.y.isFinite && $0.z.isFinite})
        }
    }

    @Test func worksRemainAfterRecessionAndSaveLoad()throws {
        var land=WatershedCheck.ground(),plan=Plan()
        try plan.make(.straight,WatershedCheck.route,.preset(.street),land)
        let network=try Network(plan,land:land)
        land.water=WaterColumns(repeating:.zero)
        let city=City(land:land,plan:plan)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let copy=try WorldFile.read(url)
        #expect(copy.plan==plan)
        let net=try Network(copy.plan,land:copy.land)
        #expect(net.piers.map(\.top)==network.piers.map(\.top))
        #expect(net.engineered(plan,land).height([148,0])>70)
        var invalid=plan
        invalid.roads[0].works=[CivilSpan(form:.tunnel,start:-1,end:500)]
        #expect(throws:Violation.self){try invalid.validate()}
    }
    @Test func shortAbutmentsAndTerrainOverride()throws{
        let land=WatershedCheck.ground()
        var p=Plan()
        try p.make(.straight,WatershedCheck.route,.preset(.street),land)
        let before=p
        var style=Section.preset(.street);style.profile = .grade
        try p.make(.replace,[[110,0]],style,land)
        #expect(p.roads[0].works == nil)
        #expect(p.roads[0].path.map(\.y).max()!>73)
        #expect(before.roads[0].path.map(\.y).max()!<18)
        let path=Alignment.line([-178,0],[-70,0])
        let low=Alignment.grade(path,.preset(.street),land,from:1.5,to:1.5)
        #expect(low.first?.y==1.5 && low.last?.y==1.5)
        var r=Road(id:1,path:low,section:.preset(.street))
        r.surveyWorks(land)
        var constraints=CrossingPreview()
        constraints.include(r,low,land)
        #expect(!constraints.dryDeck)
    }
    @Test func boreAndCrossingUseLocalHeightsInBothDirections()throws{
        let land=WatershedCheck.ground()
        var plan=Plan()
        try plan.make(.parallel,WatershedCheck.route,.preset(.street),land,gap:22)
        #expect(plan.roads.count==2)
        for r in plan.roads {
            #expect(r.works?.count==2)
            #expect(r.path.first!.x < 0 ? r.works?.first?.form == .bridge:r.works?.first?.form == .tunnel)
        }
        var plain=land
        plain.water=WaterColumns(repeating:.zero)
        plain.bed=[Float](repeating:28,count:Land.count)
        var flat=Plan()
        try flat.make(.straight,WatershedCheck.route,.preset(.rail),plain)
        #expect(flat.roads[0].works?.isEmpty==true)
        var forced=Section.preset(.avenue)
        forced.profile = .tunnel
        try flat.make(.replace,[[110,0]],forced,plain)
        #expect(flat.roads[0].hasTunnel)
    }
}
