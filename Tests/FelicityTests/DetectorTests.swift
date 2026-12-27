import Foundation
import Testing
import simd
@testable import Felicity

struct DetectorTests {
    let west=ArmID(road:1,along:-1),north=ArmID(road:2,along:-1)
    func crossing()throws->(City,StreetGraph,SignalDetector) {
        var c=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-175,0],[175,0]],Section(),c.land)
        try c.plan.make(.straight,[[0,-165],[0,165]],Section(),c.land)
        let j=try #require(Network(c.plan).junctions.first)
        var data=j.settings
        data.signal=SignalProgram(phases:[
            SignalPhase(duration:18,amber:3,clearance:2,heads:[SignalHead(arm:north)]),
            SignalPhase(duration:12,amber:2,clearance:1,heads:[SignalHead(arm:west)])],
            actuation:DetectorSettings(minimum:5,extensionLimit:4,gap:2,reach:88))
        c.plan.set(data,at:j)
        let graph=try StreetGraph(c.plan,Network(c.plan,land:c.land))
        let signal=try #require(graph.lanes.detectors[0])
        return (c,graph,signal)
    }
    @Test func minimumExtensionAndClearance()throws {
        let (_,_,sensor)=try crossing()
        var c=DetectorClock(sensor,at:0)
        let call=DetectorCalls(other:1,opposingUrgent:1)
        for step in 1...100 {
            c.advance(sensor,call)
            let p=try #require(c.view(sensor.program))
            if step<50 {#expect(p.phase==0 && p.color == .green)}
            else if step<80 {#expect(p.phase==0 && p.color == .amber)}
            else if step<100 {#expect(p.phase==0 && p.color == .red)}
            else{#expect(p.phase==1 && p.color == .green)}
        }
        #expect(c.released==1)
        let current=DetectorCalls(active:7,urgent:2,strongest:56)
        for _ in 0..<160 {c.advance(sensor,current)}
        let p=try #require(c.view(sensor.program))
        #expect(c.extended==1 && c.green==160 && p.color == .amber)
        for _ in 0..<30 {c.advance(sensor,current)}
        #expect(c.phase==0 && c.valid)
    }
    @Test func streamAndResumeWhileAtRed()throws {
        var (city,g,detector)=try crossing()
        let route=try #require(g.drive(g.closest([-52,0])!,g.closest([146,0])!,profile:TravelProfile()))
        let ok=city.traffic.add(route,origin:0,to:0,kind:0,rate:9)
        #expect(ok)
        for _ in 0..<78 {city.tickTraffic(0.1,g)}
        let before=try #require(city.traffic.clocks?[detector.key])
        #expect(before.green==50 && before.released==1 && before.queued==1)
        let waiting=try #require(city.traffic.running.first)
        #expect(waiting.rate<0.1 && waiting.driver?.granted==false)
        let node=g.lanes.junctions[0].node
        #expect(node.signalState(route.guide!.gates[0].source,clock:7.8,rules:[:],sensed:before) == .red)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        var loaded=try WorldFile.read(url)
        #expect(loaded.traffic.clocks==city.traffic.clocks)
        for _ in 0..<300 {
            city.tickTraffic(0.1,g);loaded.tickTraffic(0.1,g)
        }
        #expect(loaded.traffic.clocks==city.traffic.clocks)
        #expect(loaded.traffic.arrivals==1 && loaded.traffic.meter.removed==0)
        var replacement=g.lanes
        replacement.junctions[0].node.active?.signal?.offset=3
        replacement.refreshDetectors()
        loaded.traffic.reconcileClocks(replacement)
        #expect(loaded.traffic.clocks==nil)
        var bad=before;bad.ticks=Int.max
        loaded.traffic.clocks=[bad.key:bad]
        #expect(throws:(any Error).self){try WorldFile.write(loaded,to:url)}
    }

    @Test func weightingOnlyCountsUnblockedMovements()throws {
        let (_,graph,sensor)=try crossing()
        let trip=try #require(graph.drive(graph.closest([-122,0])!,graph.closest([111,0])!,profile:TravelProfile()))
        let gate=try #require(trip.guide?.gates.first)
        var m=Move(route:trip.points,road:1,rate:0,kind:2,length:200,destination:2,origin:1)
        m.guide=trip.guide
        m.guide?.user = .publicBus
        var count=DetectorCalls()
        count.add(m,gate:gate,served:true,clear:false,settings:sensor.options)
        #expect(count.blocked==1 && count.strongest==0 && count.queued==1)
        count.add(m,gate:gate,served:true,clear:true,settings:sensor.options)
        #expect(count.buses==2 && count.strongest>5)
        m.guide?.user = .rescue
        count.add(m,gate:gate,served:false,clear:true,settings:sensor.options)
        #expect(count.opposingUrgent==1 && count.competing>count.strongest)
    }
    @Test func waveUsesTravelTimeAndPreservesLocalPhaseOrder()throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-395,0],[395,0]],Section(),land)
        for x:Float in [-210,0,210] {try plan.make(.straight,[[x,-175],[x,175]],Section(),land)}
        plan.roads[0].orders=[SectionOrder(station:0.37,sign:1,lane:nil,speed:36),
                              SectionOrder(station:0.62,sign:1,lane:nil,speed:72)]
        let before=try Network(plan,land:land)
        let j=before.junctions.sorted{$0.center.x<$1.center.x}
        let middle=j[1]
        var base=middle.settings
        var template=SignalProgram.automatic(middle.arms,duration:72,offset:4)
        template.group=7
        base.signal=template;plan.set(base,at:middle)
        var target=j[2].settings
        let local=SignalProgram.protectedTurns(j[2].arms)
        target.signal=local;plan.set(target,at:j[2])
        let network=try Network(plan,land:land)
        let origin=try #require(network.junctions.firstIndex{$0.center==middle.center})
        let graph=StreetGraph(plan,network)
        let schedule=GreenWave(graph.lanes,from:origin,source:west.end(2),control:[:])
        #expect(schedule.stops.count==2)
        let a=try #require(schedule.stops.first),b=try #require(schedule.stops.last)
        #expect(abs(a.seconds+21)<0.05 && abs(b.seconds-10.5)<0.05)
        #expect(b.schedule.cycle==template.cycle && b.schedule.group==7)
        #expect(b.schedule.phases.map(\.heads)==local.phases.map(\.heads))
        #expect(b.schedule.phases.map(\.amber)==local.phases.map(\.amber))
        #expect(b.schedule.phases.map(\.clearance)==local.phases.map(\.clearance))
        let release=try #require(template.opens(west))-template.offset
        for item in schedule.stops {
            let at=Double(release+Int(item.seconds.rounded()))
            #expect(item.schedule.aspect(west,.through,at:at+0.2) == .green)
            #expect(item.schedule.aspect(west,.through,at:at-0.2) == .red)
        }
        #expect(local.fitCycle(11)==nil)
    }
}
