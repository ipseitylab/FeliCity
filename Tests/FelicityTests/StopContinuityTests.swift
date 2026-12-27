import Foundation
import simd
import Testing
@testable import Felicity

struct StopContinuityTests {
    func bus()throws->City {
        var c=City(land:flatLab(5),plan:Plan(),town:Town(sandbox:true))
        for y:Float in [0,33] {
            try c.plan.make(.straight,[[-400,y],[400,y]],.preset(.street),c.land)
        }
        let network=try Network(c.plan,land:c.land)
        var line=Line(id:1,mode:.bus,stops:[[-293,0],[-62,0],[45,0],[258,0]])
        try line.attachPosts(on:c.plan,network:network)
        c.town.lines=[line];c.town.lineID=2
        let graph=StreetGraph(c.plan,network)
        c.town.prepareTransit(graph:graph)
        c.dispatch(graph)
        return c
    }
    @Test func demolitionRetainsTheOtherBindingsAndUndoRestoresService()throws {
        var c=try bus()
        #expect(c.traffic.running.contains{$0.line==1})
        let original=c.town.lines[0].callsAt
        let n=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,n)
        var next=c.plan
        let work=try next.edit([RoadRange(1,295,500)],mode:.erase,style:.preset(.street),land:c.land,net:n,town:c.town)
        var edit=Edit(c.plan,next);edit.amendment=work
        #expect(edit.apply(&c,reverse:false))
        let n2=try Network(c.plan,land:c.land),g2=StreetGraph(c.plan,n2)
        c.validateTrips(g2,previous:g,network:n2)
        let l=c.town.lines[0]
        #expect(l.callsAt?.map(\.problem)==[nil,.postRemoved,.postRemoved,nil])
        #expect(l.enabled && !l.intact && l.dispatches==nil)
        #expect(!c.traffic.running.contains{$0.line==1})
        var signs=RoadsidePlan()
        signs.refreshBus([l],c.plan,n2)
        #expect(signs.stops.count==4)
        #expect(!signs.stops.contains{$0.road==2})
        #expect(edit.apply(&c,reverse:true))
        c.validateTrips(g,previous:g2,network:n)
        let restored=c.town.lines[0]
        #expect(restored.intact && restored.dispatches != nil)
        #expect(restored.callsAt==original)
        #expect(restored.legMetres?.count==3)
        #expect(restored.legMetres?.allSatisfy{$0>100}==true)
    }

    @Test func skipOrRepairOneAtATime()throws {
        let c=try bus(),n=try Network(c.plan,land:c.land)
        let g=StreetGraph(c.plan,n)
        var table=BusPlatforms(c.plan.roads)
        var l=c.town.lines[0]
        l.callsAt?[1].problem = .postRemoved
        l.callsAt?[2].problem = .postRemoved
        l.express=true
        l.checkCalls(&table,g,c.town,c.land,network:n)
        #expect(l.intact && l.through==[0,3])
        #expect(abs((l.legMetres?.reduce(0,+) ?? 0)-551)<2)
        l.express=false
        try l.relocate(1,to:[-88,1],plan:c.plan,network:n,graph:g,town:c.town,land:c.land)
        #expect(!l.intact && l.firstProblem==2)
        #expect(l.callsAt?[2].problem == .postRemoved)
        #expect(abs(l.stops[1].x+88)<0.01)
        try l.relocate(2,to:[51,-2],plan:c.plan,network:n,graph:g,town:c.town,land:c.land)
        #expect(l.intact && l.legMetres?.count==3)
        l.enabled=false
        l.checkCalls(&table,g,c.town,c.land,network:n)
        #expect(l.intact && !l.operating(0))
    }

    @Test func landingBlockedByLowerStreets()throws {
        let land=flatLab(4)
        var p=Plan()
        try p.make(.straight,[[-505,0],[510,0]],.busRapidTransit(elevated:true),land)
        let open=try Network(p,land:land)
        var l=Line(id:1,mode:.brt,stops:[[-321,0],[0,0],[285,0]])
        try l.attachPosts(on:p,network:open)
        for z:Float in [-45,-22.5,0,22.5,45] {
            try p.make(.straight,[[-128,z],[130,z]],.preset(.avenue),land)
        }
        let roads=try Network(p,land:land),g=StreetGraph(p,roads)
        var table=BusPlatforms(p.roads)
        let snapped=table.snap([0,0],travel:[1,0],net:roads,mode:.brt)
        #expect(snapped==nil)
        l.checkCalls(&table,g,Town(),land,network:roads)
        #expect(l.callsAt?[1].problem == .postNoAccess)
        #expect(l.firstProblem==1 && !l.intact && l.valid)
        l.express=true
        l.checkCalls(&table,g,Town(),land,network:roads)
        #expect(l.intact && l.firstProblem==nil)
        l.express=false
        try l.relocate(1,to:[-198,0],plan:p,network:roads,graph:g,town:Town(),land:land)
        #expect(l.intact && l.callsAt?.allSatisfy{$0.road==1}==true)
    }
}

