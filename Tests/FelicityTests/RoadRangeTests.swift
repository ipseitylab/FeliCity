import Foundation
import simd
import Testing
@testable import Felicity

struct RoadRangeTests {
    func sample()throws->(Land,Plan,Network){
        let land=flatLab(6)
        var plan=Plan()
        try plan.make(.straight,[[-300,0],[300,0]],.preset(.street),land)
        for x:Float in [-135,112] {
            try plan.make(.straight,[[x,-124],[x,107]],.preset(.street),land)
        }
        return (land,plan,try Network(plan,land:land))
    }
    @Test func upgradeBetweenNodes()throws {
        let (land,p,n)=try sample()
        let hover=try #require(n.editMark([3,1],plan:p,land:land,level:.visibleRoad,magnet:9))
        let range=n.workRange(hover,road:p.roads[0],extent:.nodeSection)
        #expect(abs(range.length-247)<0.02)
        let snapped=try #require(n.editMark([105,0.1],plan:p,land:land,level:.visibleRoad,magnet:9))
        #expect(snapped.snapped && abs(snapped.station-412)<0.02)
        var next=p
        let s=Section.preset(.avenue)
        let change=try next.edit([range],mode:.replace,style:s,land:land,net:n,town:Town())
        #expect(next.roads.count==p.roads.count+2)
        let work=try #require(next.roads.first{$0.section.kind == .avenue})
        #expect(work.path.first?.x == -135)
        #expect(abs(work.path.last!.x-112)<0.02)
        #expect(Set([work.id])==change.installed)
        #expect(change.cost < next.cost(from:p) && change.cost>0)
        let image=try Preview(city:City(land:land,plan:p),next:next,base:n,erase:false,amendment:change)
        #expect(image.paths.count==1 && abs(image.survey.meters-247)<0.1)
        #expect(image.net.junctions.count==2)
        #expect(image.net.junctions.allSatisfy{$0.arms.count==4})
    }
    @Test func stationsSignalsAndUndo()throws {
        let (land,p,n)=try sample()
        var city=City(land:land,plan:p)
        var settings=n.junctions.max(by:{$0.center.x<$1.center.x})!.settings
        let arm=ArmID(road:1,along:1)
        settings.modify(arm){$0.uTurns=true}
        settings.modify(arm.end(0)){$0.explicit=[ArmID(road:3,along:1).end(1)]}
        settings.signal=SignalProgram(phases:[SignalPhase(heads:[SignalHead(arm:arm)])])
        city.plan.junctionSettings=[settings]
        city.town.lines=[Line(id:8,mode:.bus,stops:[[-250,0],[250,0]],callsAt:[
            BusCall(road:1,station:50,forward:1),BusCall(road:1,station:550,forward:1)])]
        city.town.rules[1]=Control(speed:42)
        city.town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:1,far:true)]
        let old=city
        var next=city.plan
        let change=try next.edit([RoadRange(1,240,360)],mode:.erase,style:.preset(.street),land:land,net:n,town:city.town)
        let end=try #require(next.roads.first{$0.path.last?.x==300})
        let updated=try #require(next.junctionSettings?.first)
        #expect(updated.approaches.first?.id.road==end.id)
        #expect(updated.signal?.phases[0].heads.first?.arm.road==end.id)
        #expect(updated.movements.first?.source.road==end.id)
        var edit=Edit(city.plan,next);edit.amendment=change
        #expect(edit.apply(&city,reverse:false))
        #expect(city.town.lines[0].callsAt?.last==BusCall(road:end.id,station:190,forward:1))
        #expect(city.town.rules[end.id]?.speed==42)
        #expect(city.town.gateways?.first?.road==end.id)
        #expect(change.cost==0)
        let preview=try Preview(city:old,next:next,base:n,erase:true,amendment:change)
        #expect(abs(preview.survey.meters-120)<0.1)
        #expect(edit.apply(&city,reverse:true))
        #expect(city.plan==old.plan && city.town.rules==old.town.rules)
        #expect(city.town.lines[0].callsAt==old.town.lines[0].callsAt && city.town.gateways==old.town.gateways)
    }
    @Test func crossesDrawingEndsAndProtectsEntrance()throws {
        let land=flatLab(3)
        var p=Plan()
        for x:Float in [-200,0,200] {try p.make(.straight,[[x,0],[x+200,0]],.preset(.street),land)}
        p.roads[0].border=BorderReserve(head:64)
        let net=try Network(p,land:land)
        let a=try #require(net.editMark([-120,0],plan:p,land:land,level:.visibleRoad,magnet:5))
        let b=try #require(net.editMark([320,0],plan:p,land:land,level:.visibleRoad,magnet:5))
        let ranges=try net.between(a,b,plan:p)
        #expect(ranges.count==3)
        let original=p
        #expect(throws:(any Error).self){try p.edit([RoadRange(2,20,50),RoadRange(1,15,60)],mode:.erase,style:Section(),land:land,net:net,town:Town())}
        #expect(p==original)
        try p.edit(ranges,mode:.erase,style:.preset(.street),land:land,net:net,town:Town())
        #expect(p.roads.count==2 && p.roads.first?.border?.head==64)
        #expect(throws:(any Error).self){try p.make(.erase,[[-170,0]],Section(),land)}
        try p.make(.replace,[[-170,0]],.preset(.avenue),land)
        #expect(p.roads.first?.section.kind == .avenue)
    }
    @Test func levelsAndCurvedWorks()throws {
        let land=flatLab(3)
        var p=Plan()
        for rise:Float in [0,12,-12] {
            var s=Section.preset(.street)
            s.stacking = .independent;s.elevation=rise;s.profile=rise==0 ? .grade:(rise>0 ? .bridge:.tunnel)
            try p.make(.spline,[[-380,-80],[0,0],[420,-50]],s,land)
        }
        let n=try Network(p,land:land)
        for (level,id) in [(PickLevel.surfaceRoad,1),(.raisedRoad,2),(.buriedRoad,3)] {
            let pick=try #require(n.editMark(.zero,plan:p,land:land,level:level,magnet:2))
            #expect(pick.road==id)
        }
        let top=p.roads[1],axis=Chainage(top.path)
        let change=try p.edit([.init(2,107,521)],mode:.replace,style:.preset(.avenue),land:land,net:n,town:Town())
        let span=try #require(p.roads.first{change.installed.contains($0.id)})
        #expect(span.span(at:0) == .bridge && span.path.first==axis.point(107))
        #expect(span.path.last==axis.point(521))
        #expect(p.roads.filter{$0.section.profile == .bridge}.count==3)
        try p.validate()
    }
}
