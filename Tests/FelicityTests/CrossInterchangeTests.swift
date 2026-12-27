import Foundation
import Testing
import simd
@testable import Felicity

struct CrossInterchangeTests {
    func crossing(_ mode:CrossDesign,under:Bool=false,reversed:Bool=false,theta:Float=0,
                  size:Float=814,city:Bool=false)throws->(Land,Plan,Network){
        let land=flatLab(5)
        var p=Plan()
        let a=V2(size,0)
        let b=V2(sin(theta),cos(theta))*size*(reversed ? -1:1)
        var upper=Section.preset(.freeway)
        upper.elevation=11;upper.profile = .bridge;upper.crossDesign=mode
        let low=city ? BoulevardKit.cadFeeder.section:Section.preset(.freeway)
        if under {try p.make(.straight,[-b,b],upper,land)}
        else {try p.make(.straight,[-a,a],low,land)}
        let n=try Network(p,land:land)
        if under {try p.make(.straight,[-a,a],low,land,existing:n)}
        else{try p.make(.straight,[-b,b],upper,land,existing:n)}
        return (land,p,try Network(p,land:land))
    }
    func audit(_ p:Plan,_ n:Network,expected:Int)throws {
        let g=StreetGraph(p,n)
        try p.validate()
        let ramps=p.roads.filter{$0.connector?.bend != nil}
        print("Ramps \(ramps.count) • ties \(n.junctions.count) • spans \(n.crossings.count) • unsupported \(n.unsupported.count)")
        if !n.unsupported.isEmpty {print("Unsupported",n.unsupported.prefix(18))}
        #expect(n.unsupported.isEmpty)
        #expect(ramps.count==expected)
        #expect(n.junctions.allSatisfy{$0.rampTies != nil && $0.program([:])==nil})
        #expect(n.crossings.allSatisfy{$0.clearance>=$0.required})
        for r in ramps {
            let link=try #require(r.connector),s=Survey(r.path)
            #expect(s.grade<=9.75 && s.radius>22)
            let k=try #require(g.lanes.byRoad[r.id]?.first)
            let lane=try #require(g.lanes.runs[k].lanes.first)
            let from=g.lanes.turns.filter{$0.dst==lane},to=g.lanes.turns.filter{$0.src==lane}
            try #require(from.count==1 && to.count==1)
            let a=g.lanes.lanes[from[0].src],b=g.lanes.lanes[to[0].dst]
            #expect(a.road==link.start && b.road==link.end)
            #expect(a.sign==(link.climbing ? link.sign:link.upperSign))
            #expect(b.sign==(link.climbing ? link.upperSign:link.sign))
            let entry=g.first[a.road]!+(a.sign>0 ? 1:g.size[a.road]!-2)
            let exit=g.first[b.road]!+(b.sign>0 ? g.size[b.road]!-2:1)
            let trip=try #require(g.drive(entry,exit,profile:TravelProfile()))
            #expect(trip.segments.contains(r.id))
            let gap=zip(trip.points,trip.points.dropFirst()).map{distance($0,$1)}.max() ?? 0
            #expect(gap<5.3)
        }
    }
    @Test(arguments:[CrossDesign.crossOuter,.crossLeaf,.crossFly,.crossSurvey,.crossStraight,.crossTurbine])
    func straightAndGradeSeparated(_ type:CrossDesign)throws{
        let (_,p,n)=try crossing(type)
        print(type,p.roads.compactMap{$0.connector?.bend?.form.rawValue})
        try audit(p,n,expected:type == .crossStraight ? 0:type == .crossOuter ? 4:8)
    }
    @Test func skewAndReverse()throws{
        let (_,p,n)=try crossing(.crossSurvey,under:true,reversed:true,theta:0.26)
        try audit(p,n,expected:8)
    }
    @Test func protectedFrontageHasFourRightTurns()throws{
        let (_,p,n)=try crossing(.crossOuter,city:true)
        try audit(p,n,expected:4)
        #expect(p.roads[0].section==BoulevardKit.cadFeeder.section)
    }
    @Test func disabledBridgeCanReceiveAndRepositionBranches()throws {
        let (land,base,n)=try crossing(.crossStraight)
        var p=base
        let x=try #require(n.crossings.first)
        try p.changeCrossing(x,design:.crossLeaf,land:land)
        let ramp=try #require(p.roads.first{$0.connector?.bend?.form == .rightSlip})
        let link=try #require(ramp.connector)
        let built=try Network(p,land:land)
        try p.moveRamp(ramp.id,low:link.lowAt+18,high:link.highAt+12,land:land,net:built)
        let moved=try #require(p.roads.first{$0.id==ramp.id})
        #expect(moved.path != ramp.path && moved.connector?.adjusted==true)
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(City(land:land,plan:p),to:file)
        let save=try WorldFile.read(file)
        #expect(save.plan==p)
        let valid=p
        #expect(throws:(any Error).self){try p.moveRamp(ramp.id,low:8,high:12,land:land,net:built)}
        #expect(valid==p)
        try p.changeCrossing(x,design:.crossStraight,land:land)
        #expect(p.roads==base.roads)
    }
    @Test func shortTransferDoesNotInventConnections()throws{
        let (_,p,n)=try crossing(.crossLeaf,size:108)
        #expect(p.roads.count==2 && n.crossings.count==1 && n.junctions.isEmpty)
    }
}
extension CrossInterchangeTests {
    @Test func reserveBuiltSitesDuringAlignment()throws{
        let (land,p,n)=try crossing(.crossStraight)
        let survey=try #require(CrossSurvey(p.roads[0],p.roads[1],near:.zero))
        let before=survey.design(.crossOuter,n,land:land,others:p.roads,starting:3)
        let lead=try #require(before.first)
        let center=lead.path[lead.path.count/2].plane
        let sites=TransferSites([Plot(center:center,axis:unit([0.6,0.8]),half:[12,12])])
        #expect(!sites.clears(lead))
        let after=survey.design(.crossOuter,n,land:land,others:p.roads,starting:3,sites:sites)
        #expect(after.allSatisfy(sites.clears))
        #expect(after.count==4 && before != after)
    }
    @Test func overridesSurviveHostChanges()throws{
        let (land,base,n)=try crossing(.crossSurvey)
        let x=try #require(n.crossings.first{$0.top==2 && $0.bottom==1})
        var p=base
        try p.changeCrossing(x,design:.crossStraight,land:land)
        #expect(p.roads.count==2)
        var style=p.roads[1].section
        style.lanes=8
        try p.make(.replace,[[0,680]],style,land)
        #expect(p.roads.count==2 && p.roads[1].section.lanes==8)
        try p.changeCrossing(x,design:.crossOuter,land:land)
        try p.rebuildStack(1,land,nil)
        #expect(p.roads.count==6 && p.roads[1].crossOrders?.count==1)
        #expect(p.roads[1].transferOverride(x) == .crossOuter)
        p.eraseMember(1)
        try p.validate()
        #expect(p.roads.count==1 && p.roads[0].crossOrders==nil)
    }
    @Test func previewFitsRealClearance()throws {
        let (land,initial,n)=try crossing(.crossStraight)
        let x=try #require(n.crossings.first)
        let city=City(land:land,plan:initial)
        var next=initial
        try StackChange(host:x.top,separation:x,transfer:.crossFly).apply(to:&next,land,n)
        let visual=try Preview(city:city,next:next,base:n,erase:false)
        #expect(!visual.bad && visual.price>0)
        #expect(visual.net.crossings.count>5)
        #expect(visual.net.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(visual.net.unsupported.isEmpty)
        #expect(visual.net.piers.contains{$0.portal != nil})
        try audit(next,visual.net,expected:8)
    }
}
