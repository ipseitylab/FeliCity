import Foundation
import Testing
import simd
@testable import Felicity

/// Shared axes and separately drawn approaches, two footprints and three
/// terrain amplitudes. Exercise both the editor badge and materialized
/// driving journeys. A path outside the proposed junction doesn't count.
@Suite(.serialized)
struct HubTerrainTests {
    private func terrain(_ kind:Int)->Land {
        var land=flatLab(25)
        if kind>0 {
            for i in 0..<Land.count {
                let pos=Land.point(i)
                let waves=sin(pos.x/297+0.3)*cos(pos.y/309+0.14)
                let grade=sin(pos.y/901)*cos(pos.x/1408)
                land.bed[i]+=Float(kind)*(waves*4+grade*5.5)
            }
        }
        return land
    }
    /// Independently project every column into nearby lower carriageways.
    /// An empty list of unsupported spans alone cannot detect a pier that
    /// was placed successfully but happens to obstruct a turning lane.
    private func drivingClearance(_ net:Network,_ plan:Plan)->Float {
        let styles=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0.section)})
        var smallest=Float.infinity
        for pier in net.piers {
            let center=pier.top
            net.around(center.plane){ segment in
                guard segment.road != pier.road,!segment.covered,let section=styles[segment.road] else{return}
                let delta=(segment.b-segment.a).plane
                let t=clamp(dot(center.plane-segment.a.plane,delta)/max(0.0001,length_squared(delta)),0,1)
                let q=lerp(segment.a,segment.b,t)
                guard q.y<center.y-1.5 else{return}
                let normal=perp(unit(delta))
                for lane in 0..<section.count {
                    let laneCenter=q.plane+normal*section.offset(lane)
                    let space=distance(laneCenter,center.plane)-section.widthOfLane(lane)*0.5-pier.radius
                    smallest=min(space,smallest)
                }
            }
        }
        return smallest
    }
    private func survey(_ trial:Int,_ n:Int,_ land:Land)throws {
        var plan=Plan()
        let split=trial%2 != 0
        let turn=Float(Double(trial)*0.07)
        let size=Float(853+trial*2)
        for i in 0..<(split ? n:(n+1)/2) {
            let sides=split || n%2==0 ? n:n+1
            let angle=turn+Float(i)*Float.pi*2/Float(sides)+(i==0 ? 0:sin(Float(i+trial)*53)*0.095)
            let p=V2(cos(angle),sin(angle))*size
            var line=split || i==n/2 ? [V2.zero,p]:[-p,p]
            if (trial+i)%3==1 {line.reverse()}
            try plan.make(.straight,line,.preset(.avenue),land)
        }
        let net=try Network(plan,land:land)
        let site=InterchangeSite(at:.zero,plan:plan,net:net,land:land)
        try #require(site.legs.count==n)
        for radius:Float in [620,440] {
            var draft=InterchangeDraft(site)
            draft.radius=radius
            var next=plan
            try draft.apply(to:&next,land:land,net:net)
            let final=try Network(next,land:land)
            let graph=StreetGraph(next,final)
            let coverage=try HubAccess(draft,plan:next,graph:graph,rules:[:])
            let legs=n*(n-1)
            #expect(coverage.possible==legs && coverage.open==legs,"\(n) at \(radius) m • \(coverage.unavailable)")
            #expect(final.crossings.allSatisfy{$0.clearance>=$0.required})
            #expect(final.unsupported.isEmpty,"\(n) at \(radius) m • foundations")
            let clearance=drivingClearance(final,next)
            #expect(clearance>0)
            #expect(!final.newFold(over:net))
            if n==3 && radius==440 {
                let node=try #require(final.junctions.first{$0.surfaceTerminal})
                #expect(node.paved && node.arms.count==5 && node.streetProgram != nil)
                #expect(next.roads.filter({$0.connector?.singlePoint==true}).count==4)
            }
            try AdaptiveInterchangeTests().verifyDirections(site,next,final)
        }
    }
    @Test(arguments:0..<6) func fullAccess(_ trial:Int)throws {
        let land=terrain(trial/2)
        for n in 3...8 {try survey(trial,n,land)}
    }
}
