import Foundation
import Metal
import Testing
@testable import Felicity

struct JunctionToolTests {
    let west=ArmID(road:1,along:-1)
    func setup()throws->(Plan,Junction) {
        var plan=Plan()
        let land=flatLab()
        try plan.make(.straight,[[-195,0],[195,0]],Section(),land)
        try plan.make(.straight,[[0,-185],[0,185]],Section(),land)
        let net=try Network(plan)
        return (plan,try #require(net.junctions.first))
    }

    @Test func straightAndTurnPresetsCanBeClearedWithoutDeletingOtherEdits()throws {
        var (plan,node)=try setup()
        var settings=node.settings
        settings.modify(west.end(2)){$0.allowed = .group(.publicBus)}
        settings.straight(node)
        plan.set(settings,at:node)
        let net=try Network(plan)
        #expect(net.junctions[0].links.count==node.inputs.count)
        #expect(net.junctions[0].links.allSatisfy{net.junctions[0].turn($0) == .through})
        settings.dedicate(node,only:west)
        #expect(settings.movement(west.end(2))?.arrows?.permits(.leftTurn)==true)
        #expect(settings.movement(west.end(3))?.arrows?.permits(.through)==true)
        settings.clearLinks()
        #expect(settings.movements.count==1 && settings.movements.first?.allowed == .group(.publicBus))
        settings.prioritize(node,road:1,preset:.priorityStop)
        #expect(settings.approach(west).priority == .priority)
        #expect(settings.approach(ArmID(road:2,along:1)).priority == .fullStop)
        node.active=settings
        #expect(node.program([:])==nil)
    }
    @Test func holdingAControllerUsesLaneHeadsAndKeepsTheTimedPlan()throws {
        var (plan,node)=try setup()
        let head=SignalHead(arm:west,green:[],laneGreens:[2:.standard])
        var timing=SignalProgram(phases:[.init(heads:[head]),.init(heads:[.init(arm:west)])],
                                 actuation:DetectorSettings(),heldPhase:0,timedRightArms:[west])
        var settings=node.settings;settings.signal=timing;node.active=settings
        #expect(timing.valid && SignalDetector(node)==nil)
        #expect(timing.aspect(west,.through,at:1028,lane:2) == .green)
        #expect(timing.aspect(west,.through,at:1028,lane:3) == .red)
        #expect(timing.remaining(west,.through,at:4)==nil)
        #expect(timing.expectedWait(west,.through,lane:2)! < timing.expectedWait(west,.through,lane:3)!)
        let arm=try #require(node.arms.first{$0.id==west})
        let lamps=node.lamps(arm,program:timing,clock:1028,rules:[:])
        #expect(lamps.contains{$0.lane==2 && $0.movement == .through && $0.aspect == .green})
        plan.set(settings,at:node)
        let copied=try JSONDecoder().decode(Plan.self,from:JSONEncoder().encode(plan))
        #expect(copied==plan)
        let n=try Network(copied),graph=StreetGraph(copied,n)
        let crossing=graph.lanes.junctions[0]
        let link=crossing.node.links.firstIndex{$0.from==west.end(2) && crossing.node.turn($0) == .through}
        let westLink=try #require(link)
        #expect(crossing.turnMeta[westLink].defaultGreenPhases==3)
        timing.heldPhase=nil
        #expect(timing.aspect(west,.through,at:26,lane:3) == .green)
        timing.heldPhase=3
        #expect(!timing.valid)
    }
    @Test func rotateAndPasteRebindsArmsAndLanes()throws {
        let (_,node)=try setup()
        let program=SignalProgram(phases:[.init(heads:[SignalHead(arm:west,green:[],laneGreens:[2:.standard])])],
                                  timedRightArms:[west])
        let rotated=try #require(SignalCopy(node,program).mapped(to:node,rotate:1))
        let first=try #require(rotated.phases.first?.heads.first)
        #expect(first.arm != west && rotated.rightTimings==[first.arm])
        #expect(SignalCopy(node,rotated).mapped(to:node,rotate:-1)==program)
        var three=node;three.arms.removeLast()
        #expect(SignalCopy(node,program).mapped(to:three)==nil)
    }
    @Test func demandHonorsFloorCeilingAndAllRed()throws {
        var (_,node)=try setup()
        var setup=node.settings
        let rule=PhaseDemand(minimum:4,maximum:9,test:.queuePresent,sensitivity:10)
        let green=SignalPhase(duration:6,amber:2,clearance:1,heads:[SignalHead(arm:west)],demand:rule)
        setup.signal=SignalProgram(phases:[green,green],actuation:DetectorSettings())
        node.active=setup
        let d=try #require(SignalDetector(node))
        var clock=DetectorClock(d,at:0)
        for _ in 1...39 {clock.advance(d,DetectorCalls(waiting:2))}
        #expect(clock.view(d.program)?.color == .green)
        clock.advance(d,DetectorCalls(waiting:2))
        #expect(clock.view(d.program)?.color == .amber)
        for _ in 1...20 {clock.advance(d,DetectorCalls())}
        #expect(clock.view(d.program)?.color == .red)
        for _ in 1...10 {clock.advance(d,DetectorCalls())}
        #expect(clock.phase==1 && clock.green==90)
        for _ in 1...90 {clock.advance(d,DetectorCalls())}
        #expect(clock.view(d.program)?.color == .amber && clock.valid)
    }
}

extension JunctionToolTests {
    @Test @MainActor func linkedTimingAndSingleArmStraightShortcut()async throws {
        var (plan,_)=try setup()
        let land=flatLab()
        try plan.make(.straight,[[110,-185],[110,185]],.preset(.street),land)
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land:land,plan:plan,town:Town(sandbox:true)))
        s.paused=true;s.changeTool(.traffic)
        let junctions=s.built.net.junctions
        let first=try #require(junctions.firstIndex{$0.center.x<10})
        let second=try #require(junctions.firstIndex{$0.center.x>100})
        s.selectJunction(first);s.director.page = .phasing
        s.director.signalGroup.insert(junctions[first].detectorKey)
        s.selectJunction(second)
        s.signalEdit{$0.offset=27}
        s.linkSignals()
        let paired=s.built.net.junctions.compactMap{$0.active?.signal}
        try #require(paired.count==2)
        #expect(paired[0].cycle==paired[1].cycle && paired[0].group>0)
        #expect(paired[0].group==paired[1].group && paired.allSatisfy{$0.offset==27})
        s.holdSignal(1);s.selectJunction(first);s.selectJunction(second)
        #expect(s.director.phase==1)
        #expect(s.built.streets.lanes.junctions[second].defaultProgram?.heldPhase==1)
        s.holdSignal(nil)
        s.selectJunction(first);s.director.page = .turns
        let other=ArmID(road:2,along:-1).end(2)
        s.changeIntersection{$0.modify(other){$0.arrows=ArrowSet(rawValue:Maneuver.leftTurn.bit)}}
        try await s.waitForEdits()
        s.portClick(west.end(2));s.straightConnections()
        try await s.waitForEdits()
        #expect(s.signalNode?.settings.movement(other)?.arrows?.permits(.through)==true)
        s.straightConnections();try await s.waitForEdits()
        let settings=try #require(s.signalNode?.settings)
        #expect(settings.movement(other)?.arrows?.permits(.leftTurn)==true)
        #expect(settings.movement(west.end(2))?.arrows?.permits(.through)==true)
        s.director.page = .prioritySigns
        s.trafficClick([55,0])
        let section=try #require(s.rightSection)
        let targets=s.sectionPriorityTargets(section)
        #expect(Set(targets.map(\.junction))==[first,second])
        s.applyPriority(.priorityStop,targets:targets)
        try await s.waitForEdits()
        for i in [first,second] {
            let node=s.built.net.junctions[i]
            #expect(node.program([:])==nil && node.entry(west).priority == .priority)
            #expect(node.arms.filter{$0.road != 1}.allSatisfy{node.entry($0.id).priority == .fullStop})
        }
    }
}
