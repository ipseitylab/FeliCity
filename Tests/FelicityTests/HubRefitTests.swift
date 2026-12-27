import Foundation
import FelicityContracts
import Testing
import simd
@testable import Felicity

struct HubRefitTests {
    private func junction(_ kind:CrossDesign,_ split:Bool)throws->(Land,Felicity.Plan,Network,InterchangeDraft) {
        let (land,before,net)=try AdaptiveInterchangeTests().gradeJunction(4,size:815,split:split)
        let site=InterchangeSite(at:.zero,plan:before,net:net,land:land)
        var plan=before,work=InterchangeDraft(site)
        work.radius=kind == .crossDiamond ? 440:620
        work.design=kind
        try work.apply(to:&plan,land:land,net:net)
        return (land,plan,try Network(plan,land:land),work)
    }
    @Test(arguments:[CrossDesign.crossDiamond,.crossTurbine]) func upgrade(_ mode:CrossDesign)throws {
        let (land,plan,net,job)=try junction(mode,true)
        let branches=plan.roads.filter(job.shows)
        let count=mode == .crossDiamond ? 4:8
        try #require(branches.count==count)
        let ids=Set(branches.map(\.id))
        let example=try #require(branches.first?.connector)
        for host in [example.lower,example.upper] {
            var changed=plan
            let road=try #require(plan.roads.first{$0.id==host})
            var style=road.section
            style.lanes=6
            let span=RoadRange(host,0,Chainage(road.path).length)
            try changed.edit([span],mode:.replace,style:style,land:land,net:net,town:Town())
            let after=try Network(changed,land:land)
            #expect(Set(changed.roads.filter(job.shows).map(\.id))==ids)
            #expect(after.crossings.allSatisfy{$0.clearance>=$0.required})
            #expect(after.unsupported.isEmpty)
            let access=try HubAccess(job,plan:changed,graph:StreetGraph(changed,after),rules:[:])
            #expect(access.open==12)
            try AdaptiveInterchangeTests().verifyDirections(job.site,changed,after)
        }
    }
    @Test func pairedTerminal()throws {
        let (land,p,net,job)=try junction(.crossDiamond,true)
        let ramp=try #require(p.roads.first{job.shows($0)}),link=try #require(ramp.connector)
        let node=try #require(net.junctions.first{$0.surfaceTerminal && $0.arms.contains{$0.road==ramp.id}})
        let ids=Set(node.arms.map(\.road))
        var plan=p
        let settings=JunctionSettings(anchor:node.center,roads:ids.sorted(),signal:node.streetProgram)
        plan.junctionSettings=[settings]
        let target=link.lowAt+12
        // A 4 m stagger from the opposed nose is inside the 10 m
        // separation requirement. Reject it without splitting the lower pair.
        let original=plan
        #expect(throws:Violation.self) {try plan.moveRamp(ramp.id,low:target,high:link.highAt-4,land:land,net:net)}
        #expect(plan==original)
        try plan.moveRamp(ramp.id,low:target,high:link.highAt-16,land:land,net:net)
        let pair=plan.roads.compactMap{$0.connector}.filter{$0.lower==link.lower && $0.lowAt==target}
        #expect(pair.count==2 && pair.allSatisfy(\.adjusted))
        let result=try Network(plan,land:land)
        let moved=try #require(result.junctions.first{$0.surfaceTerminal && $0.arms.contains{$0.road==ramp.id}})
        #expect(abs(distance(moved.center,node.center)-12)<0.1)
        #expect(Set(moved.arms.map(\.road))==ids && moved.active?.signal==settings.signal)
        try AdaptiveInterchangeTests().verifyDirections(job.site,plan,result)
        let prior=plan
        #expect(throws:Violation.self) {try plan.moveRamp(ramp.id,low:0,high:2,land:land,net:result)}
        #expect(plan==prior)
    }
}

extension HubRefitTests {
    @Test(arguments:[CrossDesign.crossDiamond,.crossTurbine])
    func delimitedRange(_ design:CrossDesign)throws {
        let (land,plan,net,job)=try junction(design,false)
        let ramps=plan.roads.filter(job.shows)
        let link=try #require(ramps.first?.connector)
        for host in [link.lower,link.upper] {
            let street=try #require(plan.roads.first{$0.id==host})
            let axis=Chainage(net.design.alignment(street))
            let mark=RoadMark(road:host,station:axis.length/2,point:axis.point(axis.length/2),snapped:false)
            let envelope=net.workRange(mark,road:street,extent:.hubSection)
            let node=net.workRange(mark,road:street,extent:.nodeSection)
            #expect(envelope.length>node.length && envelope.from>30 && envelope.to<axis.length-30)
            var next=plan,style=street.section
            style.lanes=6
            try next.edit([envelope],mode:.replace,style:style,land:land,net:net,town:Town())
            let after=try Network(next,land:land)
            let wide=try #require(next.roads.first{$0.id==host})
            #expect(wide.section.lanes==6)
            #expect(abs(Chainage(wide.path).length-envelope.length)<0.08)
            let ends=next.roads.filter{$0.id>=plan.nextID}
            #expect(ends.count==2 && ends.allSatisfy{$0.section.lanes==4})
            let retained=Set(next.roads.filter{$0.connector != nil}.map(\.id))
            #expect(retained==Set(ramps.map(\.id)))
            #expect(after.unsupported.isEmpty && after.crossings.allSatisfy{$0.clearance>=$0.required})
            let site=InterchangeSite(at:.zero,plan:next,net:after,land:land)
            #expect(site.legs.count==4 && site.fixed)
            try AdaptiveInterchangeTests().verifyDirections(site,next,after)
            let start=try #require(ends.first{$0.path.first==street.path.first})
            let finish=try #require(ends.first{$0.path.last==street.path.last})
            let graph=StreetGraph(next,after)
            let from=try #require(graph.first[start.id])
            let to=try #require(graph.first[finish.id])
            let path=graph.drive(from+2,to+finish.path.count-3,profile:TravelProfile())
            #expect(path != nil)
        }
    }
}
