import Testing
import simd
import Foundation
@testable import Felicity

struct RoadContinuityTests {
    private var transit:Section {
        var s=Section();s.customize();s.trees=false
        s.parts?.insert(Strip(.bus,direction:-1),at:1)
        for _ in 0..<3 {let i=s.parts!.count-1;s.parts?.insert(Strip(.bus),at:i)}
        return s
    }
    private func joined(_ n:Junction,_ plan:Plan,_ net:Network)throws {
        #expect(n.continuous)
        var p=[V3](),e=[V3](),f=[V3]()
        for arm in n.arms {
            let r=try #require(plan.roads.first{$0.id==arm.road})
            let path=net.fitted(r),points=path.map(\.plane)
            let frames=net.normals(r,points)
            let end=arm.along>0 ? 0:path.count-1
            let offset=frames[end]*r.section.half*Float(arm.along)
            p.append(path[end]);e.append(path[end]+xyz(offset,0));f.append(path[end]-xyz(offset,0))
            let ribbon=RoadRibbon(r,net,path,[],fine:true)
            for side:Float in [-r.section.half,r.section.half] {
                for j in 1..<ribbon.path.count {
                    let v=ribbon.path[j].plane-ribbon.path[j-1].plane
                    let w=v+(ribbon.normals[j]-ribbon.normals[j-1])*side
                    #expect(dot(v,w)>0,"road \(r.id) section \(j) folded")
                }
            }
        }
        #expect(distance(p[0],p[1])<0.001)
        #expect(distance(e[0],f[1])<0.001)
        #expect(distance(e[1],f[0])<0.001)
        #expect(n.links.count==transit.count)
        #expect(n.links.allSatisfy{n.turn($0) == .through})
    }
    @Test func asymmetricLinkedTurns()throws{
        let s=transit
        #expect(abs(2*s.half-33.8)<0.001)
        for (shift,theta):(V2,Float) in [(.zero,0),([615,-220],0.41),([-2900,1600],1.27)] {
            var plan=Plan()
            let u=V2(cos(theta),sin(theta))
            let controls:[V2]=[[-92,14],[0,0],[-6,47],[45,78],[4,175]]
            let local=controls.map{shift+u*$0.x+perp(u)*$0.y}
            for (a,b) in zip(local,local.dropFirst()) {plan.add(Alignment.line(a,b).map{xyz($0,4)},s)}
            let net=try Network(plan)
            #expect(net.junctions.count==3)
            #expect(net.design.constrained.isEmpty)
            for node in net.junctions {try joined(node,plan,net)}
            let graph=StreetGraph(plan,net)
            var terminalTurns=0,links=0
            for j in graph.lanes.turns {
                let src=graph.lanes.lanes[j.src],dst=graph.lanes.lanes[j.dst]
                let a=graph.lanes.runs[src.corridor],b=graph.lanes.runs[dst.corridor]
                let p=graph.lanePoint(src,at:a.left(src.sign),offset:src.offset)
                let q=graph.lanePoint(dst,at:b.entered(dst.sign),offset:dst.offset)
                let node=graph.lanes.junctions[j.junction].node
                if node.returnPoint == .turningHead {
                    // Opposing kerb lanes meet through a curved return at
                    // the two free ends. Both ends of the curve must match.
                    let turn=node.links[j.local]
                    #expect(src.sign == -dst.sign && src.road==dst.road)
                    #expect(node.turn(turn) == .turnAround)
                    let start=try #require(turn.points.first),finish=try #require(turn.points.last)
                    let surface=V3(0,0.115,0)
                    #expect(distance(p,start+surface)<0.001)
                    #expect(distance(q,finish+surface)<0.001)
                    terminalTurns+=1
                }else{
                    #expect(distance(p,q)<0.001)
                    links+=1
                }
            }
            #expect(terminalTurns==2 && links==3*s.count)
        }
    }
    @Test func returnToAxis()throws {
        var p=Plan()
        let s=transit
        let controls:[V2]=[[-132,0],[0,0],[-18,0],[-27,51],[110,75]]
        for (a,b) in zip(controls,controls.dropFirst()) {p.add(Alignment.line(a,b).map{xyz($0,6)},s)}
        let survey=p,net=try Network(p)
        #expect(net.design.repairs==[1,2])
        #expect(net.junctions.count==3)
        #expect(net.junctions.allSatisfy{$0.continuous})
        #expect(survey==p)
        for node in net.junctions {try joined(node,p,net)}
        var base=Plan()
        try base.make(.straight,[[-160,0],[0,0]],s,flatLab())
        let graph=try Network(base)
        #expect(graph.retraces([0,0],[-20,0],elevation:0))
        #expect(!graph.retraces([0,0],[18,0],elevation:0))
        #expect(!graph.retraces([0,0],[-20,0],elevation:10))
        #expect(throws:(any Error).self){try base.make(.straight,[[0,0],[-20,0]],s,flatLab(),existing:graph)}
        #expect(base.roads.count==1)
    }
    @Test func stationCorrespondenceAndMerges()throws {
        for backwards in [false,true] {
            let a=transit
            for b in [Section.preset(.street),Section(),a] {
                var plan=Plan()
                let p:V2=[130,0]
                plan.add(Alignment.line(-p,.zero).map{xyz($0,5)},a)
                plan.add(Alignment.line(backwards ? p:.zero,backwards ? .zero:p).map{xyz($0,5)},b)
                let net=try Network(plan)
                let node=try #require(net.junctions.first)
                if a==b && !backwards {continue}
                let blend=try #require(BoundaryMap.pair(node))
                #expect(abs(blend.0.target.last!-blend.1.target.last!)<0.001)
                for map in [blend.0,blend.1] {
                    #expect(zip(map.target,map.target.dropFirst()).allSatisfy{$0.0<=$0.1+0.0001})
                    #expect(abs(map.offset(0.25))<=map.target.last!)
                    #expect(zip(map.journeys,map.journeys.dropFirst()).allSatisfy{$0.0.1<=$0.1.1+0.0001})
                }
                let graph=StreetGraph(plan,net)
                #expect(graph.blends.count==2)
                #expect(!graph.lanes.turns.isEmpty)
            }
        }
    }
    @Test func branchOnActualFillet()throws{
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-125,0],[0,0]],transit,land)
        try plan.make(.straight,[[0,0],[0,130]],transit,land)
        let net=try Network(plan)
        let r=plan.roads[0]
        let p=net.fitted(r)[r.path.count-4]
        let camera=Camera(focus:p,pitch:1.45,range:98)
        let projection=Projection(camera:camera,size:[1100,780])
        let q=try #require(projection.point(p))
        var magnet=Magnet()
        let selection=magnet.acquire(q,projection:projection,plan:plan,network:net,start:nil)
        let lock=try #require(selection)
        #expect(distance(lock.point,p)<0.15)
        let initial=plan
        try plan.make(.straight,[lock.point.plane,lock.point.plane+V2(18,-110)],.preset(.street),land,existing:net)
        let grown=try Network(plan)
        #expect(grown.junctions.contains{$0.paved && distance($0.center.plane,p.plane)<0.03})
        #expect(plan.cost(from:initial,network:net)==plan.roads.last!.construction)
        #expect(RoadTerminal(initial.roads[0],net.fitted(initial.roads[0]),last:true,network:net)==nil)
        #expect(RoadTerminal(initial.roads[0],net.fitted(initial.roads[0]),last:false,network:net)?.round==true)
    }
    @Test func skewedJunctionAndExcessCurvature()throws {
        let l=flatLab()
        var p=Plan()
        try p.make(.straight,[[-100,0],[185,0]],transit,l)
        try p.make(.straight,[[-53,-139],[53,139]],.preset(.street),l)
        let graph=try Network(p),node=try #require(graph.junctions.first)
        #expect(node.paved && node.arms.allSatisfy{node.hasCrossing($0)})
        for (k,a) in node.arms.enumerated(){
            let b=node.arms[(k+1)%node.arms.count]
            let corner=KerbReturn(a,b,node:node)
            #expect(!corner.points.isEmpty)
            #expect(corner.startLead>=a.mouth!.lead+3.8)
            #expect(corner.endLead>=b.mouth!.lead+3.8)
            #expect(zip(corner.points,corner.points.dropFirst()).allSatisfy{
                dot($1.edge-$0.edge,$1.back-$0.back)>0
            })
        }
        var t=Plan()
        t.add(Alignment.line([-88,0],.zero).map{xyz($0,0)},transit)
        let before=try Network(t)
        t.add(Alignment.line(.zero,[0,7]).map{xyz($0,0)},transit)
        #expect(try Network(t).newFold(over:before))
    }
}
