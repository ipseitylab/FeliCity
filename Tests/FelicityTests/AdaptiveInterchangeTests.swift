import Foundation
import Testing
import simd
@testable import Felicity

struct AdaptiveInterchangeTests {
    @Test func elevatedTurbine()throws {
        let check=CrossInterchangeTests()
        let (land,p,n)=try check.crossing(.crossStraight)
        let survey=try #require(CrossSurvey(p.roads[0],p.roads[1],near:.zero))
        for radius:Float in [630,580,520,460,400] {
            let solver=HubRamps([survey],radius:radius)
            let build=solver.design(.crossTurbine,n,land:land,others:p.roads,starting:3)
            #expect(build.count==8,"radius \(radius)")
            var candidate=p
            candidate.roads+=build;candidate.nextID+=build.count
            let network=try Network(candidate,land:land)
            #expect(network.crossings.allSatisfy{$0.clearance>=$0.required})
            #expect(network.junctions.allSatisfy{$0.rampTies != nil})
        }
    }
}
extension AdaptiveInterchangeTests {
    func gradeJunction(_ count:Int=4,kind:RoadClass = .avenue,size:Float=790,split:Bool=false,skew:Float=0)throws->(Land,Plan,Network) {
        let land=flatLab(5)
        var plan=Plan()
        for i in 0..<(split ? count:(count+1)/2) {
            let angle=Float(i)*Float.pi*2/Float(count%2==0 ? count:count+1)+(i==0 ? 0:skew)
            let p=V2(cos(angle),sin(angle))*size
            let line=split || i==count/2 ? [V2.zero,p]:[-p,p]
            try plan.make(.straight,line,.preset(kind),land)
        }
        return (land,plan,try Network(plan,land:land))
    }
    func verifyDirections(_ site:InterchangeSite,_ plan:Plan,_ net:Network)throws {
        let g=StreetGraph(plan,net)
        func source(_ arm:InterchangeSite.Leg)throws->Int {
            let i=try #require(g.first[arm.id.road]),count=try #require(g.size[arm.id.road])
            return i+(arm.id.along<0 ? 4:count-5)
        }
        for a in site.legs where a.enters {
            let from=try source(a)
            for b in site.legs where b.id != a.id && b.leaves {
                let to=try source(b)
                let trip=g.drive(from,to,profile:TravelProfile())
                #expect((trip?.points.count ?? 0)>1,"\(site.legs.count) arms • \(a.id) → \(b.id)")
            }
        }
    }
    @Test(arguments:[3,4,5,6,7,8])
    func surface(_ count:Int)throws {
        let (land,p,n)=try gradeJunction(count)
        var next=p
        let site=InterchangeSite(at:.zero,plan:p,net:n,land:land)
        #expect(site.legs.count==count)
        var draft=InterchangeDraft(site)
        draft.design = .crossTurbine
        try draft.apply(to:&next,land:land,net:n)
        let result=try Network(next,land:land)
        let branches=next.roads.filter(draft.shows)
        #expect(result.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(branches.count==(count==3 ? 4:8))
        #expect(result.unsupported.isEmpty)
        #expect(next.roads.filter(draft.collector).count==max(0,count-4))
        let coverage=try HubAccess(draft,plan:next,graph:StreetGraph(next,result),rules:[:])
        #expect(coverage.possible==count*(count-1))
        #expect(coverage.unavailable.isEmpty,"\(count) directions \(coverage.unavailable)")
        try verifyDirections(site,next,result)
    }
}
extension AdaptiveInterchangeTests {
    @Test func skewedArmsAndRevisit()throws {
        let land=flatLab(3),start=Plan()
        let n=try Network(start)
        var draft=InterchangeDraft(InterchangeSite(at:.zero,plan:start,net:n,land:land))
        for point:V2 in [[-740,0],[790,0],[145,-800],[-145,800]] {
            try draft.append(to:point,section:.preset(.avenue),plan:start,net:n,land:land)
        }
        let main=try #require(draft.main)
        draft.design = .crossTurbine
        var after=start
        try draft.apply(to:&after,land:land,net:n)
        let net=try Network(after,land:land)
        let links=after.roads.filter(draft.shows)
        #expect(links.count==8)
        #expect(net.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(net.junctions.allSatisfy{$0.rampTies != nil || $0.continuous})
        #expect(net.unsupported.isEmpty)
        let g=StreetGraph(after,net)
        for a in draft.site.legs {
            for b in draft.site.legs where a.id != b.id {
                let i=try #require(g.first[a.id.road])
                let j=try #require(g.first[b.id.road])
                let trip=g.drive(i+g.size[a.id.road]!-3,j+g.size[b.id.road]!-3,profile:TravelProfile())
                #expect(trip != nil,"arm \(a.id) to \(b.id)")
            }
        }
        var redo=InterchangeDraft(InterchangeSite(at:.zero,plan:after,net:net,land:land))
        #expect(redo.site.fixed && redo.main==main)
        redo.design = .crossStraight
        try redo.apply(to:&after,land:land,net:net)
        #expect(after.roads.count==4)
        #expect(after.roads.filter{main.hosts($0.id)}.allSatisfy{$0.works?.isEmpty==false})
    }
    @Test func installedParallelLinksRemainIntact()throws {
        let land=flatLab(5)
        var p=Plan()
        try p.make(.straight,[[-930,0],[930,0]],BoulevardKit.cadFeeder.section,land)
        try p.elevate(1,style:BoulevardKit.cadViaduct.section,land:land,net:try Network(p))
        let old=p.roads.filter{$0.connector != nil}
        #expect(old.count>=2)
        var road=Section.preset(.avenue);road.crossDesign = .crossStraight
        try p.make(.straight,[[0,-810],[0,810]],road,land)
        let net=try Network(p,land:land),base=p
        var draft=InterchangeDraft(InterchangeSite(at:.zero,plan:p,net:net,land:land))
        #expect(draft.site.fixed && draft.site.legs.count==6)
        #expect(draft.main?.first.road==2)
        draft.design = .crossTurbine
        try draft.apply(to:&p,land:land,net:net)
        #expect(old.allSatisfy{p.roads.contains($0)})
        #expect(!p.roads.contains(where:draft.collector))
        #expect(p.roads[0]==base.roads[0] && p.roads[1].path==base.roads[1].path)
        #expect(p.roads.filter(draft.shows).count>=4)
        let final=try Network(p,land:land)
        #expect(final.crossings.allSatisfy{$0.clearance>=$0.required})
        #expect(final.unsupported.count<=net.unsupported.count)
    }
    @Test func shortOrInvalidRequestsLeaveRoadsUntouched()throws {
        let (land,p,n)=try gradeJunction(size:100)
        var next=p
        let draft=InterchangeDraft(InterchangeSite(at:.zero,plan:p,net:n,land:land))
        #expect(throws:(any Error).self){try draft.apply(to:&next,land:land,net:n)}
        #expect(next==p)
    }
}

extension AdaptiveInterchangeTests {
    @Test(arguments:[5,6,7,8])
    func adjustAndRemoveArcs(_ count:Int)throws {
        let (land,p,n)=try gradeJunction(count)
        var next=p
        var job=InterchangeDraft(InterchangeSite(at:.zero,plan:p,net:n,land:land))
        job.design = .crossTurbine
        try job.apply(to:&next,land:land,net:n)
        let net=try Network(next,land:land),initial=next
        let ids=Set(initial.roads.filter(job.collector).map(\.id))
        let revisit=InterchangeSite(at:.zero,plan:initial,net:net,land:land)
        #expect(revisit.fixed && revisit.recommended(job.main)==job.radius)
        var resize=InterchangeDraft(revisit)
        resize.radius-=40
        resize.design = .crossTurbine
        try resize.apply(to:&next,land:land,net:net)
        let final=try Network(next,land:land)
        let revised=next.roads.filter(resize.collector)
        #expect(Set(revised.map(\.id))==ids)
        #expect(revised.allSatisfy{abs(length($0.path[0].plane)-(resize.radius-8))<1})
        #expect(final.unsupported.isEmpty)
        try verifyDirections(revisit,next,final)
        var remove=InterchangeDraft(InterchangeSite(at:.zero,plan:next,net:final,land:land))
        remove.design = .crossStraight
        try remove.apply(to:&next,land:land,net:final)
        #expect(!next.roads.contains{$0.connector != nil || $0.collector != nil})
        #expect(next.roads.count==p.roads.count)
    }
    @Test func collectorsWithBusesOrTrafficControlsAreProtected()throws {
        let (land,p,n)=try gradeJunction(6)
        var next=p
        let job=InterchangeDraft(InterchangeSite(at:.zero,plan:p,net:n,land:land))
        try job.apply(to:&next,land:land,net:n)
        let arcs=next.roads.indices.filter{job.collector(next.roads[$0])}
        try #require(arcs.count==2)
        next.roads[arcs[0]].orders=[SectionOrder(station:0.5,sign:1,speed:30)]
        let street=next.roads[arcs[1]]
        let saved=next.roads.filter(job.collector)
        var town=Town(sandbox:true)
        town.lines=[Line(id:1,mode:.bus,stops:[street.path[0].plane,street.path.last!.plane],
                         callsAt:[BusCall(road:street.id,station:60,forward:1)])]
        let net=try Network(next,land:land)
        var remove=InterchangeDraft(InterchangeSite(at:.zero,plan:next,net:net,land:land))
        remove.design = .crossStraight
        try remove.apply(to:&next,land:land,net:net,protecting:town)
        #expect(saved.allSatisfy{next.roads.contains($0)})
        #expect(!next.roads.contains{$0.connector != nil})
    }
    @Test func restrictedTripsAreNotReportedAsOpen()throws {
        let (land,p,n)=try gradeJunction(6)
        var next=p
        let job=InterchangeDraft(InterchangeSite(at:.zero,plan:p,net:n,land:land))
        try job.apply(to:&next,land:land,net:n)
        let net=try Network(next,land:land),graph=StreetGraph(next,net)
        let rules=Dictionary(uniqueKeysWithValues:next.roads.filter(job.shows).map{($0.id,Control(allowCars:false))})
        let limited=try HubAccess(job,plan:next,graph:graph,rules:rules)
        #expect(limited.possible==30 && limited.open==14)
        #expect(limited.unavailable.count==16)
        let noMain=[job.main!.first.road:Control(allowCars:false)]
        let eligible=try HubAccess(job,plan:next,graph:graph,rules:noMain)
        #expect(eligible.possible==12 && eligible.open==12)
    }
}
