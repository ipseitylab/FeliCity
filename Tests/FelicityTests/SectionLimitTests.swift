import Foundation
import Testing
import Metal
@testable import Felicity

struct SectionLimitTests {
    func avenue()throws->(Plan,Network) {
        let land=flatLab()
        var plan=Plan()
        var s=Section()
        s.configure(2,LaneControl(limit:35))
        try plan.make(.straight,[[-560,0],[560,0]],s,land)
        try plan.make(.straight,[[180,-130],[180,130]],.preset(.street),land)
        return (plan,try Network(plan,land:land))
    }
    @Test func laneCanRiseAboveRoadAndKeepsOtherRules()throws {
        var (plan,net)=try avenue()
        func part()->AccessSection {AccessSection(plan.roads[0],network:net,point:[10,0])}
        plan.roads[0]=part().limit(2,45,scope:.speedFlow)
        plan.roads[0]=part().permit(2,.freightTruck,false)
        plan.roads[0]=part().limit(2,95,scope:.speedLane)
        #expect(part().speed(2)==95 && part().speed(3)==45 && part().speed(1)==50)
        let next=try Network(plan),g=StreetGraph(plan,next)
        let (states,_,_)=MobilityIndex.laneKernel(g,rules:[:],user:.privateCar)
        let k=try #require(g.lanes.lanes.indices.first{g.lanes.lanes[$0].limit==95})
        let l=g.lanes.lanes[k]
        #expect(l.number==2 && !l.allowed.allows(.freightTruck))
        #expect(abs(g.lanes.speed(l,control:nil)*3.6-95)<0.01)
        #expect(abs(states[k].length/states[k].seconds*3.6-95)<0.01)
        var signs=RoadsidePlan()
        signs.register(plan.roads[0],net:next)
        #expect(signs.limits.contains{$0.resolve(nil).map(\.limit)==[95,45]})
        plan.roads[0]=part().limit(2,0,scope:.speedLane)
        #expect(part().speed(2)==45 && !part().permission(2).allowed.allows(.freightTruck))
        plan.roads[0]=part().limit(2,0,scope:.speedFlow)
        #expect(part().speed(2)==35 && part().speed(3)==50)
        #expect(part().cleared(nil).orders==nil)
    }
    @Test func betweenJunctionsPreservesLocalPermissionsAndDoesNotCrossStreet()throws {
        var (plan,net)=try avenue()
        func part(_ x:Float)->AccessSection {AccessSection(plan.roads[0],network:net,point:[x,0])}
        plan.roads[0]=part(-421).permit(3,.rescue,false)
        plan.roads[0]=part(10).limit(1,65,scope:.speedLane)
        let edited=plan.editSections(part(10),lane:2,extended:true,network:net,rules:[:],matching:.any){
            section,i,_ in section.limit(i,75,scope:.speedBoth)
        }
        #expect(edited==[1])
        for x:Float in [-420,-220,15,145] {
            let a=part(x)
            #expect((0..<4).allSatisfy{a.speed($0)==75})
            #expect(a.permission(3).canDispatch == (x != -420))
        }
        #expect(part(250).speed(2)==35 && part(250).speed(3)==50)
        let graph=StreetGraph(plan,try Network(plan))
        #expect(graph.lanes.lanes.filter{$0.limit==75}.allSatisfy{graph.lanes.runs[$0.corridor].end<=740.01})
    }
    @Test func speedTemplateSurvivesFileAndNewRoads()throws {
        var (plan,net)=try avenue()
        plan.defaultLimit(85,for:.avenue)
        let area=AccessSection(plan.roads[0],network:net,point:[15,0])
        plan.roads[0]=area.limit(3,PostedLimit.unlimited,scope:.speedLane)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(City(land:flatLab(),plan:plan),to:url)
        var saved=try WorldFile.read(url)
        #expect(saved.plan==plan)
        try saved.plan.make(.straight,[[-100,320],[100,320]],Section(),saved.land)
        let g=try StreetGraph(saved.plan,Network(saved.plan))
        let lane=try #require(g.lanes.lanes.first{$0.road==3})
        #expect(abs(g.lanes.speed(lane,control:nil)*3.6-85)<0.01)
        #expect(abs(g.lanes.speed(lane,control:Control(speed:60))*3.6-60)<0.01)
        #expect(g.lanes.lanes.contains{$0.limit==Float(PostedLimit.unlimited)})
        #expect(!SectionOrder(station:0.2,sign:1,speed:351).valid)
        #expect(SpeedUnit.imperial.kmh(60)==97 && SpeedUnit.imperial.label(97)=="60")
        saved.plan.defaultLimit(0,for:.avenue)
        #expect(saved.plan.speedDefaults==nil)
    }
    @Test func parkingBanOnlyRemovesOneKerb()throws {
        var plan=Plan(),s=Section.preset(.street)
        s.parts=[Strip(.parking),Strip(.drive,direction:-1),Strip(.drive),Strip(.parking)]
        try plan.make(.straight,[[-300,0],[300,0]],s,flatLab())
        let net=try Network(plan),before=StreetGraph(plan,net)
        func part()->AccessSection {AccessSection(plan.roads[0],network:net,point:[0,0])}
        plan.roads[0]=part().limit(1,30,scope:.speedFlow)
        plan.roads[0]=part().park(1,false)
        let g=StreetGraph(plan,try Network(plan))
        let keys=Set(g.curbs.sites.map(\.base))
        let removed=before.curbs.sites.filter{!keys.contains($0.base)}
        #expect(!removed.isEmpty && removed.allSatisfy{abs($0.p.x)<101 && $0.p.z>0})
        #expect(!part().parking(1) && part().parking(-1))
        plan.roads[0]=part().park(1,true)
        #expect(part().speed(1)==30)
        let restored=StreetGraph(plan,try Network(plan))
        #expect(restored.curbs.sites.count==before.curbs.sites.count)
    }
    @Test @MainActor func mapSelectionTracksSpeedAndPermissions()async throws {
        let (plan,_)=try avenue()
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land:flatLab(),plan:plan,town:Town(sandbox:true)))
        s.paused=true;s.showRights();s.chooseAccess([10,3])
        let initial=try #require(s.rightSection),lane=try #require(s.director.source?.lane)
        s.showSpeeds()
        #expect(s.choosingSpeeds && s.pickingSection && s.rightSection?.limits==initial.limits)
        s.setSpeed(lane,90)
        try await s.waitForEdits()
        #expect(s.canUndo && s.rightSection?.speed(lane)==90)
        s.move(true);try await s.waitForEdits()
        #expect(s.rightSection?.speed(lane)==initial.speed(lane))
        s.move(false);try await s.waitForEdits()
        #expect(s.rightSection?.speed(lane)==90)
        s.showRights();s.toggleAccess(lane,.taxiCab)
        try await s.waitForEdits()
        s.showSpeeds()
        #expect(s.rightSection?.speed(lane)==90 && s.rightSection?.permission(lane).allowed.allows(.taxiCab)==false)
    }
}

extension SectionLimitTests {
    @Test func roundaboutArcAndWholeRingAreDistinct()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-190,-190],[190,190]],.preset(.street),land)
        try plan.make(.straight,[[-190,190],[190,-190]],.preset(.street),land)
        try plan.make(.roundabout,[[0,0]],.preset(.street),land,radius:46)
        let net=try Network(plan)
        let index=try #require(plan.roads.firstIndex(where:{$0.ring}))
        let road=plan.roads[index]
        let part=AccessSection(road,network:net,point:road.path[1].plane)
        #expect(part.span.start==0 && part.span.end<0.25)
        plan.roads[index]=part.limit(0,25,scope:.speedLane)
        let g=StreetGraph(plan,try Network(plan))
        let slow=g.lanes.lanes.filter{$0.road==road.id && $0.limit==25}
        #expect(slow.count==1)
        let arc=try #require(slow.first)
        #expect(abs(g.lanes.runs[arc.corridor].end-part.limits.to)<0.2)
        let area=AccessSection(plan.roads[index],network:net,point:road.path[1].plane)
        let changed=plan.editSections(area,lane:0,extended:true,network:net,rules:[:]){
            section,i,_ in section.limit(i,35,scope:.speedBoth)
        }
        #expect(changed==[road.id])
        let next=StreetGraph(plan,try Network(plan))
        #expect(next.lanes.lanes.allSatisfy{$0.road==road.id ? $0.limit==35:$0.limit==0})
    }
    @Test func shiftFollowsReversedSeamButStopsAtCrossStreet()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-300,0],[0,0]],Section(),land)
        try plan.make(.straight,[[400,0],[0,0]],Section(),land)
        try plan.make(.straight,[[160,-120],[160,120]],.preset(.street),land)
        let net=try Network(plan)
        let here=AccessSection(plan.roads[0],network:net,point:[-110,0])
        let affected=plan.editSections(here,lane:2,extended:true,network:net,rules:[:]){
            section,i,_ in section.limit(i,70,scope:.speedLane)
        }
        #expect(affected==[1,2])
        let next=AccessSection(plan.roads[1],network:net,point:[87,0])
        #expect(next.speed(1)==70 && next.speed(0)==50 && next.speed(2)==50)
        #expect(AccessSection(plan.roads[1],network:net,point:[264,0]).speed(1)==50)
    }

    @Test func railAndReversibleLimitsRespectTheSelectedDirection()throws {
        var plan=Plan(),style=Section()
        style.configure(2,LaneControl(tidal:Reversal()))
        try plan.make(.straight,[[-180,0],[180,0]],style,flatLab())
        try plan.make(.straight,[[-180,100],[180,100]],.preset(.rail),flatLab())
        let net=try Network(plan)
        let peak=Control(directed:[2:-1])
        let west=AccessSection(plan.roads[0],network:net,point:nil,policy:peak)
        plan.roads[0]=west.limit(2,40,scope:.speedLane)
        let track=AccessSection(plan.roads[1],network:net,point:nil)
        plan.roads[1]=track.limit(1,200,scope:.speedLane)
        let g=StreetGraph(plan,try Network(plan))
        for lane in g.lanes.lanes {
            let expected:Float=lane.road==2 ? (lane.number==1 ? 200:350):(lane.number==2 && lane.sign<0 ? 40:50)
            #expect(abs(g.lanes.speed(lane,control:nil)*3.6-expected)<0.01)
        }
    }
}

extension SectionLimitTests {
    @Test func directionContinuesWhenTheSelectedLaneEnds()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-340,0],[0,0]],.preset(.avenue),land)
        try plan.make(.straight,[[0,0],[340,0]],.preset(.street),land)
        let net=try Network(plan)
        let wide=AccessSection(plan.roads[0],network:net,point:[-180,0])
        let changed=plan.editSections(wide,lane:3,extended:true,network:net,rules:[:],matching:.direction){
            part,i,_ in part.limit(i,65,scope:.speedFlow)
        }
        let narrow=AccessSection(plan.roads[1],network:net,point:[180,0])
        #expect(changed==[1,2])
        #expect(narrow.speed(0)==50 && narrow.speed(1)==65)
    }

    @Test func slowCycleLaneIsEnforcedOnTheStreet()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-300,0],[300,0]],BoulevardKit.cadMobility.section,land)
        let part=AccessSection(plan.roads[0],network:try Network(plan),point:nil)
        let lanes=(0..<part.section.count).filter{part.section.role($0) == .nonMotor && part.direction($0)==1}
        let i=try #require(lanes.first)
        plan.roads[0]=part.limit(i,10,scope:.speedLane)
        let graph=StreetGraph(plan,try Network(plan))
        let a=try #require(graph.closest([-82,0])),b=try #require(graph.closest([82,0]))
        let trip=try #require(graph.drive(a,b,profile:TravelProfile(user:.cyclist)))
        var traffic=Traffic(),town=Town()
        let ok=traffic.add(trip,origin:1,to:2,kind:9,rate:6.4)
        try #require(ok)
        for _ in 0..<60 {traffic.advance(0.1,town:&town,net:graph)}
        let rider=try #require(traffic.running.first)
        #expect(abs(rider.rate*3.6-10)<0.1)
    }
}
