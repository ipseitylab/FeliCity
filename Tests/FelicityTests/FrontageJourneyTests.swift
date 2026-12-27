import Foundation
import Testing
import simd
@testable import Felicity

struct FrontageJourneyTests {
    @Test func preciseOpeningsDoNotRemoveCentreOrOppositeKerb()throws {
        let s=Section(kind:.street)
        var style=s
        style.parts=[.init(.sidewalk),.init(.drive,direction:-1),.init(.green),.init(.drive),
                     .init(.green),.init(.nonMotor),.init(.parking),.init(.sidewalk)]
        var p=Plan()
        try p.make(.straight,[[-165,0],[165,0]],style,flatLab())
        let r=p.roads[0],net=try Network(p)
        let lot=BuildingAsset(.apartment,.regional).makeLot(id:9,at:[21.73,style.half+15.9],axis:[-1,0],road:1,index:1,born:-10)
        let drive=lot.drivePlan
        #expect(drive.through)
        var estate=EstateIndex()
        estate.connect(lot,drive)
        var ribbon=RoadRibbon(r,net,net.fitted(r),[],fine:false)
        ribbon.splitCurbs(r,estate)
        var meters:Float=0
        for i in 1..<ribbon.path.count {
            let a=ribbon.path[i-1],b=ribbon.path[i]
            let mask=CurbGaps.mask(estate,1,(a+b).plane/2,ribbon.normals[i],style.half)
            guard mask != 0 else{continue}
            let gaps=CurbGaps(style,mask)
            #expect(gaps.has(1) && !gaps.has(-1))
            #expect(gaps.interrupts(style.layout[4].center) && !gaps.interrupts(style.layout[2].center))
            meters+=distance(a,b)
        }
        let expected=drive.gates.reduce(Float(0)){$0+2*($1.half+0.24)}
        #expect(abs(expected-meters)<0.06)
        var low=Neighborhood()
        let clean=low.strips(style),open=low.strips(style,entrances:2)
        #expect(open.count<clean.count)
    }
    @Test func gatesFeedDistinctStationsInBothDirections()throws {
        var plan=Plan()
        try plan.make(.straight,[[-190,0],[190,0]],.preset(.street),flatLab())
        let g=StreetGraph(plan,try Network(plan))
        for sign:Float in [1,-1] {
            let lot=BuildingAsset(.hotel,.regional).makeLot(id:6,at:[0,22*sign],axis:[-sign,0],road:1,index:0,born:-3)
            let a=try #require(g.closest([0,0]))
            let entry=g.curb(lot,at:a,leaving:false),exit=g.curb(lot,at:a,leaving:true)
            #expect((exit.x-entry.x)*sign>12)
            #expect(abs(entry.y-exit.y)<0.01)
        }
        let lot=BuildingAsset(.cottage,.local).makeLot(id:7,at:[12,20],axis:[-1,0],road:1,index:0,born:-3)
        #expect(!lot.drivePlan.through && abs(lot.drivePlan.skew)>0.33)
    }
    @Test func twoChangesUseIntermediateLaneAndKeepGaps()throws {
        var plan=Plan(),s=Section()
        s.lanes=6
        try plan.make(.straight,[[-190,0],[190,0]],s,flatLab())
        let g=StreetGraph(plan,try Network(plan))
        let a=try #require(g.closest([-145,0])),b=try #require(g.closest([142,0]))
        let travel=TravelProfile(originLane:3,destinationLane:5)
        let trip=g.drive(a,b,profile:travel)
        let guide=try #require(trip?.guide)
        #expect(guide.laneChanges==2)
        let first=try #require(guide.segments.first),last=try #require(guide.segments.last)
        #expect(first.exit==last.entry && g.lanes.lanes[first.exit].number==4)
        #expect(last.shiftStart-first.shiftEnd>2.7)
        try guide.validate()
    }
    @Test func scenicAlternativeBoundedAndRespectsCongestionAndClosures()throws {
        let land=flatLab()
        var plan=Plan(),plain=Section.preset(.street)
        plain.walk=false;plain.trees=false
        try plan.make(.straight,[[-650,0],[-460,0]],plain,land)
        try plan.make(.spline,[[-460,0],[-372,-106],[0,-126],[372,-106],[460,0]],plain,land)
        var green=plain
        green.trees=true;green.walk=true;green.profile = .quay
        try plan.make(.spline,[[-460,0],[-375,125],[0,161],[375,125],[460,0]],green,land)
        try plan.make(.straight,[[460,0],[650,0]],plain,land)
        let g=StreetGraph(plan,try Network(plan))
        let a=try #require(g.closest([-580,0])),b=try #require(g.closest([580,0]))
        let opt=TravelProfile(scenic:1)
        let untimed=[1:Control(darkCorridor:true),3:Control(speed:42),4:Control(darkCorridor:true)]
        let direct=g.drive(a,b,profile:TravelProfile(),control:untimed),scenic=g.drive(a,b,profile:opt,control:untimed)
        let directRoads=direct?.roads ?? [],scenicRoads=scenic?.roads ?? []
        #expect(directRoads.contains(2) && !directRoads.contains(3))
        #expect(scenicRoads.contains(3) && !scenicRoads.contains(2))
        #expect((scenic?.seconds ?? 0) > (direct?.seconds ?? 1))
        let blocked=g.drive(a,b,profile:opt,control:untimed,closures:[3])
        #expect(blocked?.roads==directRoads)
        let jammed=g.drive(a,b,profile:opt,control:untimed,usage:[3:180])
        #expect(jammed?.roads==directRoads)
        let budget=DriveSearch(steps:[],seconds:150,meters:1050)
        #expect(!DriveSearch(steps:[],seconds:181,meters:1540).withinLeisureBudget(budget))
    }
}

