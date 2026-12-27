import AppKit
import Metal
import Testing
import simd
@testable import Felicity

@Suite(.serialized)
struct RoadElevationTests {
    private func build(_ mode:DrawMode,_ points:[V2],_ heights:[Float],profile:Profile = .automatic)throws->Plan {
        var style=Section.preset(.street),plan=Plan()
        style.profile=profile;style.elevation=heights.last!
        try plan.make(mode,points,style,flatLab(8),levels:heights.map{RoadLevel(offset:$0)})
        return plan
    }

    @Test func approachesEaseInAndOutAndWorkInEitherDirection()throws {
        for rise:Float in [6,-9] {
            let points:[V2]=[[-120,0],[120,0]]
            let r=try build(.straight,points,[0,rise]).roads[0]
            let reverse=try build(.straight,points.reversed(),[rise,0]).roads[0]
            #expect(r.section.profile == .automatic)
            #expect(r.works?.map(\.form)==[rise>0 ? .bridge:.tunnel])
            #expect(r.span(at:0)==nil && r.span(at:r.path.count-2) != nil)
            #expect(abs(r.path.first!.y-8.32)<0.001 && abs(r.path.last!.y-8.32-rise)<0.001)
            #expect(zip(r.path,reverse.path.reversed()).allSatisfy{distance($0,$1)<0.0001})
            #expect(Survey(r.path).grade<=r.section.designSlope*100+0.01)
            let delta=zip(r.path,r.path.dropFirst()).map{($1.y-$0.y)/distance($1.plane,$0.plane)}
            #expect(delta.allSatisfy{$0*rise>=0})
            #expect(abs(delta.first!)<0.003 && abs(delta.last!)<0.003)
            #expect(zip(delta,delta.dropFirst()).allSatisfy{abs($0-$1)<0.004})
        }
        #expect(throws:(any Error).self){try build(.straight,[[0,0],[36,0]],[0,9])}
    }

    @Test func splineRetainsEveryLevelAndArcIgnoresItsHandleHeight()throws {
        let controls:[V2]=[[-460,0],[-230,65],[12,105],[242,33],[472,24]]
        let heights:[Float]=[0,9,0,-12,0]
        let road=try build(.spline,controls,heights).roads[0]
        #expect(road.works?.map(\.form)==[.bridge,.tunnel])
        for (p,h) in zip(controls,heights) {
            #expect(road.path.contains{distance($0,xyz(p,8.32+h))<0.001})
        }
        let arc=try build(.arc,Array(controls.prefix(3)),[0,30,9]).roads[0]
        #expect(arc.path.allSatisfy{(8.31...17.33).contains($0.y)})
        let pair=try build(.parallel,[[-126,0],[126,0]],[0,9]).roads
        #expect(zip(pair[0].path,pair[1].path.reversed()).allSatisfy{abs($0.y-$1.y)<0.001})
        #expect(pair[0].span(at:0)==nil && pair[1].span(at:0) == .bridge)
    }

    @Test func manualChoicesOverrideRelativeHeight()throws {
        let points:[V2]=[[-220,0],[220,0]]
        let bank=try build(.straight,points,[9,-12],profile:.grade).roads[0]
        #expect(bank.section.profile == .grade && bank.works==nil)
        let deck=try build(.straight,points,[0,3],profile:.bridge).roads[0]
        #expect(deck.works==[CivilSpan(form:.bridge,start:0,end:deck.path.count-1)])
        let tunnel=try build(.straight,points,[0,0],profile:.tunnel).roads[0]
        #expect(tunnel.section.profile == .tunnel && tunnel.hasTunnel)
        #expect(tunnel.works?.allSatisfy{$0.form == .tunnel}==true)
        let buried=try build(.straight,points,[-12,-12],profile:.tunnel).roads[0]
        #expect(buried.hasTunnel && buried.path.allSatisfy{abs($0.y+3.68)<0.001})
    }

    @Test func joinedBoresKeepOnlyTheOutsidePortals()throws {
        let land=flatLab(8)
        var plan=try build(.straight,[[-190,0],[0,0]],[0,-12])
        let first=try Network(plan,land:land)
        try plan.make(.straight,[[0,0],[190,0]],.preset(.street),land,existing:first,
                      levels:[RoadLevel(offset:-12),RoadLevel(offset:0)])
        let net=try Network(plan,land:land,appendingTo:first,retaining:1)
        #expect(net.junctions.count==1 && net.junctions[0].throughBore)
        let world=try Geometry(City(land:land,plan:plan),net:net)
        let markers=world.verts.filter{$0.w==Float(0xe2b449)}
        #expect(markers.contains{$0.x < -20} && markers.contains{$0.x>20})
        #expect(!markers.contains{abs($0.x)<4})
        #expect(world.wallLength>10 && world.verts.allSatisfy{$0.y.isFinite})
    }

    @Test func wetApproachKeepsItsConnectionAndClearance()throws {
        let land=WatershedCheck.ground(),points:[V2]=[[-320,0],[0,0]]
        var plan=Plan(),style=Section.preset(.street)
        style.elevation=6
        let start=land.h(points[0])+0.71
        try plan.make(.straight,points,style,land,levels:[RoadLevel(offset:0,tie:start),RoadLevel(offset:6)])
        let r=plan.roads[0]
        var preview=CrossingPreview()
        preview.include(r,r.path,land)
        #expect(r.path.first?.y==start)
        #expect(preview.waterClearance>4 && preview.bridgeMeters>80)
        #expect(Survey(r.path).grade<=style.designSlope*100+0.01)
    }

    @Test func mixedProfileSurvivesSaving()throws {
        let plan=try build(.spline,[[-440,0],[-220,15],[0,0],[220,-15],[440,0]],[0,9,0,-12,0])
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(City(land:flatLab(8),plan:plan),to:url)
        let saved=try WorldFile.read(url)
        #expect(saved.plan==plan)
        #expect(saved.plan.roads[0].works?.map(\.form)==[.bridge,.tunnel])
    }

    @Test func smallReliefChangesDoNotBreakStructuresOrCreateOneAlone() {
        let land=flatLab(8)
        for sign:Float in [-1,1] {
            let near:Float=sign>0 ? 5.2:-7.6
            var road=Road(id:1,path:(0...60).map{V3(Float($0)*3,8+near,0)},section:.preset(.street))
            road.surveyWorks(land)
            #expect(road.works?.isEmpty==true)
            for i in 0...60 where i<25 || i>35 {road.path[i].y+=sign}
            road.surveyWorks(land)
            #expect(road.works==[CivilSpan(form:sign>0 ? .bridge:.tunnel,start:0,end:60)])
            for i in 24...36 {road.path[i].y=8.32}
            road.surveyWorks(land)
            #expect(road.works?.count==2)
        }
    }

    @Test @MainActor func keysPreviewCommitAndContinuation()async throws {
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land:flatLab(8),plan:Plan()))
        s.changeTool(.road);s.changeMode(.straight);s.section = .preset(.street)
        func key(_ code:UInt16,_ modifiers:NSEvent.ModifierFlags=[],repeated:Bool=false)throws {
            let event=try #require(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,
                timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:repeated,keyCode:code))
            #expect(s.dispatchKey(event))
        }
        s.draft=Draft(cursor:[-270,0]);s.click()
        try key(116);try key(116,repeated:true)
        #expect(s.section.elevation==3 && s.anchorLevels.first?.offset==0)
        let deadline=try #require(s.elevationHold?.next)
        s.repeatElevation(at:deadline-0.01)
        #expect(s.section.elevation==3)
        s.repeatElevation(at:deadline)
        #expect(s.releaseKey(116))
        s.repeatElevation(at:deadline+1)
        #expect(s.section.elevation==6)
        try key(121,.option);s.stopMoving()
        #expect(s.section.elevation==5.5 && s.elevationHold==nil)
        try key(47,.option);_ = s.releaseKey(47)
        let points:[V2]=[[-270,0],[-45,0]]
        s.queuePreview(points,Draft(cursor:points.last))
        try key(47);_ = s.releaseKey(47)
        s.queuePreview(points,Draft(cursor:points.last))
        try await s.waitForEdits()
        let preview=try #require(s.draft.preview)
        #expect(preview.candidate.roads.last?.section.elevation==9)
        s.commitLarge(points);try await s.waitForEdits()
        #expect(s.city.plan==preview.candidate && s.anchors==[points.last!])
        let end=try #require(s.city.plan.roads.last?.path.last)
        #expect(abs(end.y-17.32)<0.001 && s.anchorLevels.first?.tie==end.y)
        try key(44)
        s.draft=Draft(cursor:[180,0]);s.click();try await s.waitForEdits()
        let down=try #require(s.city.plan.roads.last)
        #expect(s.city.plan.roads.count==2 && down.path.first==end)
        #expect(abs(down.path.last!.y-8.32)<0.001 && down.span(at:0) == .bridge)
        #expect(s.built.net.junctions.count==1 && s.built.net.crossings.isEmpty)
        s.cancel()
        #expect(s.anchorLevels.isEmpty && s.anchors.isEmpty)
        s.changeMode(.spline)
        s.draft=Draft(cursor:[275,40]);s.click()
        try key(43);_ = s.releaseKey(43)
        s.draft=Draft(cursor:[400,40]);s.click()
        s.takeBackAnchor()
        #expect(s.anchorLevels.map(\.offset)==[0])
        s.step=0.1
        for _ in 0..<30 {s.runKey(.higher)}
        #expect(s.section.elevation==0)
        s.changeMode(.engineered);s.runKey(.higher)
        #expect(s.gradeInput.height==0.1 && s.section.elevation==0)
    }

    @Test func compactKeysYieldToCustomAssignments() {
        var keys=KeyBindings()
        #expect(keys.roadAction(KeyStroke(116,shift:true)) == .higher)
        #expect(keys.roadAction(KeyStroke(43)) == .lower)
        #expect(keys.roadAction(KeyStroke(47)) == .higher)
        keys.assign(KeyStroke(43),to:.faster)
        keys.assign(KeyStroke(47,shift:true),to:.slower)
        #expect(keys.roadAction(KeyStroke(43)) == .faster)
        #expect(keys.roadAction(KeyStroke(47,shift:true)) == .slower)
        keys.assign(nil,to:.higher)
        #expect(keys.roadAction(KeyStroke(47))==nil && keys.roadAction(KeyStroke(116))==nil)
    }

    @Test @MainActor func snappingRetainsTheDeckAndManualProfile()throws {
        let plan=try build(.straight,[[-240,0],[0,0]],[0,9])
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land:flatLab(8),plan:plan))
        s.changeTool(.road);s.changeMode(.straight);s.section = .preset(.avenue)
        let p=try #require(plan.roads[0].path.last)
        let lock=Lock(target:.end(1,1),point:p,distance:0,direction:[1,0])
        s.draft=Draft(lock:lock,cursor:p.plane);s.click()
        #expect(s.section.elevation==9 && s.anchorLevels.first?.tie==p.y)
        s.cancel()
        s.followProfile=true;s.section.profile = .grade
        s.draft=Draft(lock:lock,cursor:p.plane);s.click()
        s.runKey(.groundLevel)
        let intent=s.intent([p.plane,[200,0]],guide:Draft(cursor:[200,0]))
        let next=try intent.proposed(s.city,s.built.net)
        let r=try #require(next.roads.last)
        #expect(r.path.first==p && r.section.profile == .grade)
        #expect(r.section.kind == .street && r.works==nil)
        s.changeMode(.parallel)
        #expect(s.section.profile == .grade)
    }
}
