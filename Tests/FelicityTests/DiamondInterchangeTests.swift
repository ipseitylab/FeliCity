import Foundation
import CivicCore
import Testing
import FelicityContracts
import simd
@testable import Felicity

struct DiamondInterchangeTests {
    @Test(arguments:[false,true]) func surfaceLightsAndReopen(_ split:Bool)throws {
        let old=AdaptiveInterchangeTests()
        let (land,base,net)=try old.gradeJunction(4,size:670,split:split,skew:0.13)
        var plan=base
        let site=InterchangeSite(at:.zero,plan:plan,net:net,land:land)
        var draft=InterchangeDraft(site)
        draft.radius=440;draft.design = split ? .crossSurvey:.crossDiamond
        try draft.apply(to:&plan,land:land,net:net)
        let ramps=plan.roads.filter(draft.shows)
        #expect(CrossDesign.layout(ramps) == .crossDiamond)
        #expect(ramps.count==4)
        let result=try Network(plan,land:land)
        let signals=result.junctions.filter(\.surfaceTerminal)
        #expect(signals.count==2)
        #expect(signals.allSatisfy{$0.arms.count==4 && $0.paved && $0.streetProgram != nil})
        #expect(result.junctions.compactMap(\.rampTies).flatMap{$0}.count==4)
        #expect(result.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(result.unsupported.isEmpty)
        #expect(!result.newFold(over:net))
        let access=try HubAccess(draft,plan:plan,graph:StreetGraph(plan,result),rules:[:])
        #expect(access.open==12 && access.possible==12)
        try old.verifyDirections(site,plan,result)
        let graph=StreetGraph(plan,result)
        let lower=site.legs.filter{draft.main?.contains($0.id)==false}
        try #require(lower.count==2)
        func endpoint(_ arm:ArmID)->Int {
            graph.first[arm.road]!+(arm.along<0 ? 2:graph.size[arm.road]!-3)
        }
        let branches=Set(ramps.map(\.id))
        let islands=graph.walkways.points.filter{$0.key.crossingOnly}
        #expect(islands.count==8)
        for point in islands {
            let key=point.key
            try #require(graph.lanes.runs.indices.contains(key.run))
            #expect(graph.lanes.runs[key.run].road==point.road)
            #expect(branches.contains(point.road))
            #expect(graph.walkways.indices[key]==nil)
        }
        let start=try #require(graph.routing.address(endpoint(lower[0].id)))
        let end=try #require(graph.routing.address(endpoint(lower[1].id)))
        try checkPedestrianAtlas(graph,start,end,ramps:branches)
        for side in [-1,1] {
            let from=lower[0].id,to=lower[1].id
            let path=graph.footpath(endpoint(from),endpoint(to),startSide:-from.along*side,endSide:to.along*side)
            let trip=try #require(path)
            let gates=trip.guide?.gates.filter{branches.contains($0.source.road)} ?? []
            #expect(gates.count==2)
            #expect(trip.points.allSatisfy{$0.y<6})
        }
        for r in ramps {
            let climb=graph.footpath(endpoint(lower[0].id),graph.first[r.id]!+r.path.count/2)
            #expect(climb==nil)
        }
        let revisit=InterchangeSite(at:.zero,plan:plan,net:result,land:land)
        #expect(revisit.fixed && revisit.legs.count==4)
        #expect(revisit.legs.allSatisfy{$0.space>440})
        var again=InterchangeDraft(revisit)
        again.radius=440;again.design = .crossDiamond
        try again.apply(to:&plan,land:land,net:result)
        #expect(plan.roads.filter(again.shows).map(\.id).sorted()==ramps.map(\.id).sorted())
        let refreshed=try Network(plan,land:land)
        try old.verifyDirections(site,plan,refreshed)
        again.design = .crossStraight
        try again.apply(to:&plan,land:land,net:refreshed)
        let clean=try Network(plan,land:land)
        #expect(clean.junctions.allSatisfy{!$0.surfaceTerminal})
        #expect(!plan.roads.contains{ $0.connector != nil })
    }

    private func checkPedestrianAtlas(_ graph:StreetGraph,_ a:Int,_ b:Int,ramps:Set<Int>)throws {
        var (states,arcs,lights)=MobilityIndex.laneKernel(graph,rules:[:],user:.privateCar)
        let offset=states.count
        MobilityIndex.appendWalkways(graph.walkways,signals:lights,states:&states,arcs:&arcs)
        let terminals=states.dropFirst(offset).filter{ramps.contains(Int($0.road))}
        #expect(terminals.count==8 && terminals.allSatisfy{$0.access==2})
        let runs=Int32(graph.lanes.runs.count)
        let atlas=try #require(fel_atlas_create(states,Int32(states.count),arcs,Int32(arcs.count),runs,4<<20))
        defer {fel_atlas_destroy(atlas)}
        try #require(fel_atlas_prepare(atlas,nil,0,nil,0,nil,0)==1)
        let x=Int32(a),y=Int32(b)
        #expect(x != y)
        #expect(fel_atlas_cost(atlas,1,x,y)>0)
        #expect(fel_atlas_cost(atlas,1,y,x)>0)
        for p in terminals {
            #expect(fel_atlas_cost(atlas,1,x,p.run)==(-1))
            #expect(fel_atlas_cost(atlas,1,p.run,y)==(-1))
        }
    }

    @Test func controlledAccessCrossing()throws {
        let (land,plan,net)=try CrossInterchangeTests().crossing(.crossStraight)
        var next=plan
        var job=InterchangeDraft(InterchangeSite(at:.zero,plan:plan,net:net,land:land))
        job.design = .crossDiamond
        #expect(throws:Violation.self){try job.apply(to:&next,land:land,net:net)}
        #expect(next==plan)
    }
}
