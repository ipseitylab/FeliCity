import Testing
import Foundation
import simd
@testable import Felicity

@Test func rotatedGridReusesArterialAndChargesOnlyNewPavement()throws {
    let land=flatLab()
    for degrees:Float in [0,19,-58,120,240] {
        var plan=Plan()
        let theta=degrees*Float.pi/180
        let u=V2(cos(theta),sin(theta)),v=perp(u)
        let anchor=V2(-135,-95)
        func p(_ x:Float,_ z:Float)->V2{anchor+u*x+v*z}
        try plan.make(.straight,[p(103,-15),p(103,220)],Section(),land)
        let old=plan,base=try Network(plan)
        try plan.make(.grid,[anchor,p(210,210)],.preset(.street),land,grid:2,gridAngle:theta,existing:base)
        let network=try Network(plan)
        #expect(plan.roads.count==6)
        #expect(plan.roads[0]==old.roads[0])
        #expect(network.junctions.count==9)
        #expect(network.junctions.contains{distance($0.center.plane,p(103,105))<0.02 && $0.arms.count==4})
        let expected=plan.roads.dropFirst().reduce(Int64(0)){$0+$1.construction}
        #expect(plan.cost(from:old,network:base)==expected)
        let prior=plan
        #expect(throws:(any Error).self) {
            try plan.make(.grid,[anchor,p(210,210)],.preset(.street),land,grid:2,gridAngle:theta,existing:network)
        }
        #expect(plan==prior)
    }
}
@Test func adjacentGridsAndSeparatedLevelsRetainTheirEdges()throws {
    let land=flatLab()
    var plan=Plan()
    let style=Section.preset(.street)
    try plan.make(.grid,[[-234,-120],[0,114]],style,land,grid:2)
    try plan.make(.grid,[[0,-120],[234,114]],style,land,grid:2)
    #expect(plan.roads.count==11)
    let total=try Network(plan)
    #expect(total.junctions.count==15)
    var overpass=Plan(),s=Section()
    s.elevation=14;s.profile = .bridge
    try overpass.make(.straight,[[-200,0],[200,0]],s,land)
    try overpass.make(.grid,[[-180,-140],[180,140]],style,land,grid:2)
    #expect(overpass.roads.count==7)
    var extensionPlan=Plan()
    try extensionPlan.make(.straight,[[-60,0],[40,0]],style,land)
    let prior=extensionPlan
    try extensionPlan.make(.grid,[[-180,-150],[180,150]],style,land,grid:2)
    #expect(extensionPlan.roads.count==8)
    #expect(extensionPlan.roads[0]==prior.roads[0])
    let parts=extensionPlan.roads.filter{$0.path.allSatisfy{abs($0.z)<0.05}}
    #expect(parts.count==3)
    let metres=parts.reduce(Float(0)){$0+distance($1.path[0],$1.path.last!)}
    #expect(abs(metres-360)<0.02)
}
@Test func junctionReservationReleasesTailAndRetainsExit()throws {
    var plan=Plan()
    let land=flatLab()
    try plan.make(.straight,[[-180,0],[180,0]],Section(),land)
    try plan.make(.straight,[[0,-180],[0,180]],Section(),land)
    let graph=StreetGraph(plan,try Network(plan))
    let junction=try #require(graph.lanes.junctions.first)
    let turns=graph.lanes.turns
    var found=false
    for i in junction.turns {
        let link=turns[i]
        let top=junction.occupied(link,metresLeft:link.length+6)
        let rear=junction.occupied(link,metresLeft:2.6)
        #expect(top==link.mask)
        #expect(rear != .zero && rear != top)
        #expect((rear & top)==rear)
        for j in junction.turns where i != j {
            if (turns[j].mask & top) != .zero && (turns[j].mask & rear) == .zero {found=true}
        }
    }
    #expect(found)
}
