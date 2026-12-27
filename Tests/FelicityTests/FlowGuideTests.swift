import Testing
import Foundation
import FelicityContracts
@testable import Felicity

struct FlowGuideTests {
    @Test func reversalsAndStoppedFlowsRespectShore()throws{
        var land=WatershedCheck.ground()
        let a=V2(-124,0)
        let flow=FlowGuide(land:land,site:a,role:.riverOutfall,fitting:a)
        #expect(flow.current.source == .localDischarge)
        #expect(flow.current.axis.y>0.93)
        #expect(flow.upper.last!.z < -245 && flow.lower.last!.z>245)
        #expect(flow.lower.allSatisfy{land.depth($0.plane)>0.09})
        for k in land.water.indices {
            land.water[k].y *= -1;land.water[k].z *= -1
            if abs(Land.point(k).y-80)<8 {land.water[k] = .zero}
        }
        let reverse=FlowGuide(land:land,site:a,role:.riverOutfall,fitting:a)
        #expect(reverse.current.axis.y < -0.93)
        // A point as far as 73.99 m remains in the last wet cell centred at 72.
        let last=try #require(reverse.upper.last)
        #expect(Land.point(Land.index(last.plane)).y<=72)
        #expect(last.z>60 && reverse.lower.last!.z < -240)
        for k in land.water.indices {land.water[k].y=0;land.water[k].z=0}
        let slack=FlowGuide(land:land,site:a,role:.flowStudy,fitting:a)
        #expect(slack.current.source == .slackWater)
        #expect(slack.upper.isEmpty && slack.lower.isEmpty)
    }
    @Test func hazardRequiresConnectedDownstreamIntake()throws{
        let land=WatershedCheck.ground()
        var lot=BuildingAsset(.waterworks,.regional).makeLot(at:[-31,85])
        lot.attachWater(land)
        let location=try #require(lot.engineer.tap)
        #expect(lot.engineer.automaticWater && location.x < -50)
        let u=FlowGuide(land:land,site:[-31,0],role:.riverOutfall,lots:[lot],utilities:[0])
        let d=FlowGuide(land:land,site:[-31,212],role:.riverOutfall,lots:[lot],utilities:[0])
        #expect(u.danger && !d.danger)
        var fluid=land
        for k in fluid.water.indices where (35...57).contains(Land.point(k).y){fluid.water[k] = .zero}
        let divided=FlowGuide(land:fluid,site:[-31,0],role:.riverOutfall,lots:[lot],utilities:[0])
        #expect(!divided.danger)
        let store=lot.engineer
        lot.plant?.autoTap=false
        lot.center=V2(-247,-79);lot.attachWater(land)
        #expect(lot.engineer.tap==store.tap)
        lot.plant?.autoTap=true;lot.attachWater(land)
        #expect(lot.engineer.tap != store.tap)
    }
    @Test func closeOutfallsCannotCrossADryStrip() {
        var land=WatershedCheck.ground()
        var lot=BuildingAsset(.waterworks,.regional).makeLot(at:[-38,17])
        lot.plant?.tap=[-124,16]
        func path(_ l:Land)->FlowGuide {
            FlowGuide(land:l,site:[-124,0],role:.riverOutfall,fitting:[-124,0],lots:[lot],utilities:[0])
        }
        #expect(path(land).danger)
        for k in land.water.indices where Land.point(k).y==8 {land.water[k] = .zero}
        #expect(!path(land).danger)
        land.water[Land.index([-124,8])]=V4(2,0,1,0)
        #expect(path(land).danger)
        land.water[Land.index([-124,4])] = .zero
        #expect(!FlowGuide.wet(land,from:[-128,4],to:[-124,8]))
    }
    @Test func surveyIsIndependentOfTerrainTemplate()throws {
        let course=ChannelSurvey([[100,105],[30,0],[-110,-70]],width:190)
        var manifest=MapManifest("qa.watershed",names:["en":"Watershed"],form:.heightfield,heights:16,
                                 minimum:-8,maximum:28,channels:[course])
        let decoded=try MapManifest.decode(manifest.json())
        let image=try SurveySheet(decoded,raw:Array(repeating:0,count:256))
        var land=image.ground()
        let p=V2(36,0)
        #expect(land.waterHeading(p).source == .riverSurvey)
        #expect(land.waterHeading(p).axis.x < -0.4)
        #expect(land.waterHeading([1270,723]).source == .slackWater)
        let k=Land.index(p)
        land.water[k].y=18
        #expect(land.waterHeading(p).source == .localDischarge)
        #expect(land.waterHeading(p).axis.x>0.99)
        manifest.channels=[.init([[0,0],[0,0]],width:6)]
        #expect(throws:Violation.self){try manifest.validate()}
    }
    @Test func placementAndWaterMeterUseSameGridColumn()throws {
        let land=WatershedCheck.ground()
        var plan=Plan(),town=Town()
        try plan.make(.straight,[[-9,-272],[-9,335]],.preset(.street),land)
        let net=try Network(plan,land:land),g=StreetGraph(plan,net)
        let p=V2(-35,0)
        let preview=town.proposal(p,asset:BuildingAsset(.waterworks,.regional),district:0,net:net,streets:g,land:land)
        try town.zone(p,as:.waterworks,in:0,net:net,streets:g,land:land,edition:.regional)
        let intake=try #require(town.lots.first?.engineer.tap)
        #expect(preview.lot.engineer.tap==intake)
        #expect(ServiceDispatch.source(intake,land:land).available>0)
        var outage=land
        outage.water[Land.index(intake)] = .zero
        town.hour=town.lots[0].id%24
        town.maintainIntakes(outage)
        #expect(town.lots[0].engineer.tap != nil && town.lots[0].engineer.tap != intake)
    }
}
