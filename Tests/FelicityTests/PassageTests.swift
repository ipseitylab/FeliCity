import Foundation
import Metal
import simd
import Testing
@testable import Felicity

struct PassageTests {
    @Test @MainActor func allInspectorsCarryTheSameDeckIntervalAndLane()async throws {
        let land=flatLab(3)
        var plan=Plan()
        let deck=Section.busRapidTransit(elevated:true)
        try plan.make(.straight,[[-600,0],[600,0]],deck,land)
        try plan.make(.straight,[[80,-330],[80,330]],.preset(.avenue),land)
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land:land,plan:plan,town:Town(sandbox:true)))
        s.paused=true;s.changeTool(.manage);s.page=0
        s.director.level = .raisedRoad
        let lane=try #require(deck.brtBerth(1)?.index)
        let point=V2(80,deck.offset(lane))
        s.townClick(point)
        let picked=try #require(s.rightSection)
        #expect(picked.road.id==1 && s.director.source?.lane==lane)
        #expect(abs(picked.limits.length-240)<0.1)
        s.director.scopeAll=true
        s.showRights()
        #expect(s.choosingRights && !s.director.scopeAll && s.director.level == .raisedRoad)
        #expect(s.rightSection?.limits==picked.limits)
        s.toggleAccess(lane,.rescue)
        try await s.waitForEdits()
        #expect(s.rightSection?.permission(lane).canDispatch==true)
        s.showSection(.segmentPolicy)
        #expect(s.rightSection?.limits==picked.limits && s.director.source?.lane==lane)
        s.director.level = .surfaceRoad
        s.trafficClick(point)
        #expect(s.rightSection?.road.id==2)
        s.changeTool(.workshop)
        s.roadID=1;s.nodeLane=lane;s.focusPoint=point;s.roadLevel = .raisedRoad
        s.showRights()
        #expect(s.director.source?.lane==lane && s.rightSection?.limits==picked.limits)
        #expect(s.choosingRights && s.director.level == .raisedRoad)
        s.trafficClick([330,deck.offset(lane)])
        #expect(s.rightSection?.permission(lane).canDispatch==false)
        s.clearSectionSelection()
        #expect(s.roadID==nil && s.director.source==nil && s.director.cursor==nil)
    }

    @Test(arguments:[false,true])
    func singleClickEditsOnlyOneMagneticSection(_ up:Bool)throws {
        let land=flatLab(3)
        var plan=Plan()
        let style=Section.busRapidTransit(elevated:up)
        try plan.make(.straight,[[-600,0],[600,0]],style,land)
        let lane=try #require(style.brtBerth(1)?.index)
        let network=try Network(plan,land:land)
        let part=AccessSection(plan.roads[0],network:network,point:[80,0])
        let hit=try #require(network.editMark([80,0],plan:plan,land:land,level:up ? .raisedRoad:.surfaceRoad,magnet:0))
        #expect(part.limits==network.workRange(hit,road:plan.roads[0],extent:.nodeSection))
        #expect(abs(part.limits.length-240)<0.2)
        let before=plan.roads[0]
        #expect(!part.permission(lane).canDispatch)
        plan.roads[0]=part.permit(lane,.rescue,true)
        #expect(before.path==plan.roads[0].path)
        let edited=try Network(plan,land:land)
        let graph=StreetGraph(plan,edited)
        let emergency=TravelProfile(user:.rescue,dispatched:true)
        let candidates=graph.lanes.lanes.indices.filter{graph.lanes.lanes[$0].number==lane}
        #expect(candidates.count==3)
        #expect(graph.lanes.runs.count==3)
        for id in candidates {
            let local=graph.lanes.lanes[id]
            let run=graph.lanes.runs[local.corridor]
            #expect(graph.lanes.hasPassage(id,emergency,[:],[]) == (run.midpoint>480 && run.midpoint<720))
            #expect(!local.allowed.allows(.privateCar))
        }
        #expect(edited.junctions.count==network.junctions.count)
        let a=try #require(graph.closest([-320,0])),b=try #require(graph.closest([336,0]))
        let ride=graph.drive(a,b,profile:TravelProfile(user:.brtBus))
        #expect(ride?.guide?.segments.count==3)
        #expect(ride?.guide?.gates.isEmpty==true)
        #expect((ride?.guide?.distance ?? 0)>625)
        let test=AccessSection(plan.roads[0],network:edited,point:[10,0])
        #expect(test.cleared(nil)==before)
    }

    @Test func localProhibitionStopsDispatchedAndCrossingFootTraffic()throws {
        let land=flatLab(4)
        var plan=Plan()
        var style=Section.preset(.street)
        style.ending = .temporaryEnd
        try plan.make(.straight,[[-540,0],[540,0]],style,land)
        let network=try Network(plan,land:land)
        let part=AccessSection(plan.roads[0],network:network,point:[18,0])
        plan.roads[0]=part.permit(1,.rescue,false)
        let foot=AccessSection(plan.roads[0],network:network,point:[18,0])
        plan.roads[0]=foot.pedestrian(1,false)
        let graph=StreetGraph(plan,try Network(plan,land:land))
        let a=try #require(graph.closest([-337,0])),b=try #require(graph.closest([350,0]))
        let response=graph.drive(a,b,profile:TravelProfile(user:.rescue,dispatched:true))
        let car=graph.drive(a,b,profile:TravelProfile(user:.privateCar))
        let walkA=graph.footpath(a,b,startSide:1,endSide:1)
        let walkB=graph.footpath(a,b,startSide:-1,endSide:-1)
        #expect(response==nil)
        #expect(car != nil)
        #expect(walkA==nil && walkB != nil)
        let after=AccessSection(plan.roads[0],network:network,point:[18,0])
        #expect(after.permission(1).canDispatch==false)
        #expect(!after.walking(1) && after.walking(-1))
        let decoded=try JSONDecoder().decode(Road.self,from:JSONEncoder().encode(plan.roads[0]))
        #expect(decoded==plan.roads[0])
    }
    @Test func junctionSplitAndReorderedProfileRetainRights()throws {
        let land=flatLab(5)
        var plan=Plan(),s=Section.busRapidTransit(elevated:false)
        let i=try #require(s.brtBerth(1)?.index)
        s.configure(i,LaneControl(limit:70,permissions:.group(.rescue,.brtBus)))
        s.append(.green,after:0)
        #expect(s.rights(i,direction:1).canDispatch)
        try plan.make(.straight,[[-276,0],[283,0]],s,land)
        try plan.make(.straight,[[-128,-175],[-128,182]],.preset(.street),land)
        try plan.make(.straight,[[109,-185],[109,162]],.preset(.street),land)
        let net=try Network(plan,land:land)
        let part=AccessSection(plan.roads[0],network:net,point:[12,0])
        #expect(abs(part.limits.length-237)<0.02)
        plan.roads[0]=part.permit(i,.rescue,false)
        let graph=StreetGraph(plan,try Network(plan,land:land))
        #expect(graph.lanes.byRoad[1]?.count==3)
        for p:Float in [-205,24,169] {
            let area=AccessSection(plan.roads[0],network:net,point:[p,0])
            #expect(area.permission(i).canDispatch == (p != 24))
        }
        let seg=try plan.roads[0].part(part.limits,part.axis,id:8)
        #expect(seg.orders?.first?.span==ControlSpan(0,1))
    }
}

