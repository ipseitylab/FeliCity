import Testing
import Foundation
import simd
import FelicityContracts
@testable import Felicity

private func signalCity(_ tee:Bool=false,narrow:Bool=false)throws->City {
    let land=flatLab()
    var s=Section()
    if narrow {s.kind = .street;s.lanes=2;s.median=false}
    var plan=Plan()
    try plan.make(.straight,[[-170,0],[170,0]],s,land)
    try plan.make(.straight,[[0,-175],[0,tee ? 0:175]],s,land)
    return City(land:land,plan:plan)
}
private func streetLights(_ plan:RoadsidePlan,_ c:City,range:Float=102)->[[V4]] {
    let vp=Camera(focus:[0,3,0],range:range).matrix(aspect:1.6)
    let f=FrameData(vp:vp,previous:vp,light:vp,localLight:vp,eyeTime:.zero,sun:.zero,size:.zero,flags:.zero,season:.zero)
    return TrafficHardware.makeItems(plan,city:c,f:f)
}

@Test(arguments:[false,true]) func signalPreviewAndConstruction(_ narrow:Bool)throws {
    var c=try signalCity(true,narrow:narrow)
    let built=try BuiltWorld(c)
    let tee=try #require(built.net.junctions.first)
    #expect(tee.arms.count==3)
    let original=try #require(tee.program(c.town.rules))
    #expect(original.valid)
    var updated=c.plan
    try updated.make(.straight,[[0,0],[0,175]],c.plan.roads[0].section,c.land)
    let preview=try Preview(city:c,next:updated,base:built.net,erase:false,cached:built.geometry)
    let before=streetLights(preview.world.roadside,c)
    #expect(!preview.bad)
    c.plan=updated
    let world=try BuiltWorld(c)
    let joint=try #require(world.net.junctions.first)
    #expect(joint.arms.count==4)
    #expect(joint.active==nil)
    let program=try #require(joint.program([:]))
    let actual=streetLights(world.geometry.roadside,c)
    #expect(before[1]==actual[1])
    #expect(actual[1].count==16)
    #expect(actual[16].count==16)
    #expect(actual[2].count==8)
    let overview=streetLights(world.geometry.roadside,c,range:740)
    #expect(overview[15].count==16)
    #expect(overview[16].isEmpty)
    for k in 0..<program.cycle {
        c.traffic.exactClock=Double(k)
        let lights=streetLights(world.geometry.roadside,c)
        for (i,arm) in joint.arms.enumerated(){
            let expected=Indications(program,at:Double(k))
            #expect(lights[1][4*i+1].z==3 && lights[1][4*i+1].y==Float(SignalAspect.green.rawValue))
            #expect(lights[1][4*i+3].y==Float(expected.aspect(arm.id,.through).rawValue))
            #expect(lights[16][4*i+1].y==Float(expected.aspect(arm.id,.through,pedestrian:true).rawValue))
        }
    }
    let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:file)}
    try WorldFile.write(c,to:file)
    let read=try WorldFile.read(file)
    let restored=try BuiltWorld(read)
    #expect(restored.net.junctions.first?.program([:])==program)
    #expect(streetLights(restored.geometry.roadside,read)[1]==streetLights(world.geometry.roadside,c)[1])
}

@Test func signalOptOutAndReactivation()throws {
    var c=try signalCity()
    let joint=try #require(Network(c.plan).junctions.first)
    var control=Control()
    control.speed=30
    #expect(joint.program([1:control]) != nil)
    control.lightMode = .junctionUnlit
    #expect(joint.program([1:control])==nil)
    control.lightMode = .junctionAuto
    #expect(joint.program([1:control])==joint.streetProgram)
    var settings=joint.settings
    settings.modify(joint.arms[0].id){$0.priority = .giveWay}
    c.plan.set(settings,at:joint)
    let yield=try #require(Network(c.plan).junctions.first)
    #expect(yield.program([:])==nil)
    control.lightMode = .junctionForced
    #expect(yield.program([1:control]) != nil)
    settings.signal=joint.program([:])
    settings.signal?.enabled=false
    c.plan.set(settings,at:joint)
    let unlit=try #require(Network(c.plan).junctions.first)
    #expect(unlit.program([1:control])==nil)
    c.plan.set(nil,at:unlit)
    #expect(try Network(c.plan).junctions.first?.program([:])==joint.streetProgram)
    c.plan.roads.removeLast()
    #expect(try Network(c.plan).junctions.isEmpty)
}

@Test func signalExpansionKeepsIntentionalClosure()throws {
    var c=try signalCity(true)
    let tee=try #require(Network(c.plan).junctions.first)
    var settings=tee.settings
    let west=ArmID(road:1,along:-1)
    var custom=try #require(tee.program([:]))
    for i in custom.phases.indices {custom.phases[i].heads.removeAll{$0.arm==west}}
    custom.offset=9
    settings.signal=custom
    c.plan.set(settings,at:tee)
    try c.plan.make(.straight,[[0,0],[0,175]],Section(),c.land)
    let cross=try #require(Network(c.plan).junctions.first)
    let p=try #require(cross.program([:]))
    #expect(p.offset==9)
    #expect(p.expectedWait(west,.through)==nil)
    #expect(p.expectedWait(ArmID(road:3,along:1),.through) != nil)
    #expect(p.valid)
}

@Test func ordinaryCrossingHonoursRedWithoutEditor()throws {
    var c=try signalCity()
    let w=try BuiltWorld(c),g=w.streets
    let node=try #require(w.net.junctions.first)
    let p=try #require(node.program([:]))
    let from=try #require(g.closest([-75,0])),to=try #require(g.closest([117,0]))
    let path=try #require(g.drive(from,to,profile:TravelProfile()))
    let gate=try #require(path.guide?.gates.first)
    let red=try #require((0..<p.cycle).first{k in
        (0...12).allSatisfy{Indications(p,at:Double(k+$0)).inbound(gate) == .red}
    })
    c.traffic.exactClock=Double(red);c.traffic.time=Float(red)
    let started=c.traffic.add(path,origin:0,to:0,kind:0,rate:10)
    #expect(started)
    for _ in 0..<115 {c.tickTraffic(0.1,g)}
    let waiting=try #require(c.traffic.running.first)
    #expect(waiting.distance<gate.line+0.5)
    #expect(waiting.rate<0.15)
    for _ in 0..<p.cycle*10 {c.tickTraffic(0.1,g)}
    #expect(c.traffic.running.first.map{$0.distance>gate.line+1} ?? true)
}
@Test func wideAndDedicatedLeftReceiveTheirOwnLenses()throws {
    for wide in [false,true] {
        var c=try signalCity()
        if wide {
            c.plan.roads[0].section.lanes=6
        }else{
            let x=try #require(Network(c.plan).junctions.first)
            var settings=x.settings
            settings.modify(ArmID(road:1,along:-1).end(2)){$0.arrows=ArrowSet(rawValue:Maneuver.leftTurn.bit)}
            c.plan.set(settings,at:x)
        }
        let w=try BuiltWorld(c)
        let node=try #require(w.net.junctions.first)
        let west=try #require(node.arms.first{$0.id==ArmID(road:1,along:-1)})
        let north=try #require(node.arms.first{$0.id==ArmID(road:2,along:-1)})
        let program=try #require(node.program([:]))
        #expect(program.phases.count==4)
        let sideLamps=node.lamps(north,program:program,clock:0,rules:[:])
        #expect(sideLamps.contains{$0.movement == .through} && sideLamps.contains{$0.movement == .leftTurn})
        for arm in node.arms {
            for t in 0..<program.cycle where program.aspect(arm.id,.leftTurn,at:Double(t)) == .green {
                #expect(program.aspect(arm.id,.through,at:Double(t)) == .red)
            }
        }
        let layout=try #require(west.lampLayout)
        #expect(layout.split)
        var through=false,left=false
        let span=west.style.half-west.style.sidewalk(-west.along)
        for t in 0..<program.cycle {
            let h=node.lamps(west,program:program,clock:Double(t),rules:[:])
            let mounts=layout.mounts(h,span:span,occupied:[])
            let i=try #require(h.firstIndex{$0.movement == .leftTurn})
            let j=try #require(h.firstIndex{$0.movement == .through})
            #expect(mounts[i]>mounts[j]+0.8)
            #expect(abs(mounts[i]-(span+0.46-west.style.offset(wide ? 3:2)))<0.01)
            #expect(h[i].aspect != .green || h[j].aspect == .red)
            if h[j].aspect == .green {through=true;#expect(h[i].aspect == .red)}
            if h[i].aspect == .green {left=true}
        }
        #expect(through && left)
        let lights=streetLights(w.geometry.roadside,c)
        #expect(lights[1].count>=12)
    }
}
@Test func protectedCountdownMatchesActualTransitions()throws {
    var city=try signalCity()
    for i in city.plan.roads.indices {city.plan.roads[i].section.lanes=6}
    let world=try BuiltWorld(city)
    let node=try #require(world.net.junctions.first)
    var p=try #require(node.program([:]))
    let arm=node.arms[0].id
    for k in 0..<p.cycle {
        let time=Double(k)+0.375
        for turn in [Maneuver.through,.leftTurn,.rightTurn] {
            let state=p.aspect(arm,turn,at:time)
            let expected=(1...p.cycle).first{p.aspect(arm,turn,at:time+Double($0)) != state}
            #expect(p.remaining(arm,turn,at:time)==expected)
        }
    }
    let all=streetLights(world.geometry.roadside,city)
    #expect(all[17].count==all[1].count-2*node.arms.count && !all[17].isEmpty)
    p.actuation=DetectorSettings()
    #expect(p.remaining(arm,.leftTurn,at:0)==nil)
}
@Test func coordinatedControllersKeepSeparateLenses()throws {
    var c=try signalCity()
    for i in c.plan.roads.indices {c.plan.roads[i].section.lanes=6}
    let intersection=try #require(Network(c.plan).junctions.first)
    let rules=[1:Control(signal:true,cycle:56,phaseOffset:4)]
    let p=try #require(intersection.program(rules))
    #expect(p.cycle==56 && p.phases.count==4 && p.valid)
    for arm in intersection.arms {
        let lamps=intersection.lamps(arm,program:p,clock:0,rules:rules)
        #expect(lamps.contains{$0.movement == .leftTurn} && lamps.contains{$0.movement == .through})
    }
}

@Test func independentRightTimingAndTimer()throws {
    var city=try signalCity()
    let node=try #require(Network(city.plan).junctions.first)
    let west=ArmID(road:1,along:-1),east=ArmID(road:1,along:1)
    var program=SignalProgram.protectedTurns(node.arms)
    let first=program.phases[0]
    for k in 0..<program.cycle {
        let t=Double(k)+0.25
        #expect(program.aspect(west,.rightTurn,at:t) == .green)
        #expect(program.remaining(west,.rightTurn,at:t)==nil)
    }
    #expect(program.expectedWait(west,.rightTurn)==0)
    let before=program
    program.timeRight(west,true)
    #expect(program.aspect(west,.rightTurn,at:Double(first.duration)) == .amber)
    #expect(program.aspect(west,.rightTurn,at:Double(first.total)) == .red)
    #expect(program.aspect(east,.rightTurn,at:Double(first.total)) == .green)
    #expect(program.remaining(west,.rightTurn,at:0)==first.duration)
    #expect(program.remaining(east,.rightTurn,at:0)==nil)
    #expect(try #require(program.expectedWait(west,.rightTurn))>0)
    var config=node.settings
    config.signal=program
    city.plan.set(config,at:node)
    let world=try BuiltWorld(city)
    let lights=streetLights(world.geometry.roadside,city)
    #expect(lights[17].count==lights[1].count-6)
    let decoded=try JSONDecoder().decode(SignalProgram.self,from:JSONEncoder().encode(program))
    #expect(decoded==program && !decoded.freeRight(west) && decoded.freeRight(east))
    program.timeRight(west,false)
    #expect(program==before)
    program.enabled=false
    #expect(program.aspect(west,.rightTurn,at:0) == .off)
}

@Test(arguments:[false,true]) func rightTurnOnThroughRedObeysItsOwnControl(_ timed:Bool)throws {
    var city=try signalCity()
    let node=try #require(Network(city.plan).junctions.first)
    let west=ArmID(road:1,along:-1)
    var settings=node.settings
    var program=SignalProgram.protectedTurns(node.arms)
    program.timeRight(west,timed)
    settings.signal=program
    city.plan.set(settings,at:node)
    let g=StreetGraph(city.plan,try Network(city.plan))
    let path=try #require(g.drive(g.closest([-49,0])!,g.closest([0,134])!,profile:TravelProfile(originLane:3)))
    let gate=try #require(path.guide?.gates.first)
    let turn=g.lanes.turns[gate.link],crossing=g.lanes.junctions[gate.junction]
    let meta=crossing.turnMeta[turn.local]
    #expect(gate.turn == .rightTurn)
    #expect((meta.defaultOpenRatio==1) != timed)
    #expect((meta.defaultWait==0) != timed)
    city.traffic.time=Float(program.phases[0].total)
    try #require(city.traffic.add(path,origin:0,to:2,kind:0,rate:10,model:.cirrus)==true)
    for _ in 0..<100 {city.tickTraffic(0.1,g)}
    let car=try #require(city.traffic.running.first)
    if timed {
        #expect(car.rate<0.1 && abs(car.distance+car.dimensions.x*0.5-gate.line)<0.08)
    }else{
        #expect(car.distance>gate.line+5)
    }
    for _ in 0..<780 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
    #expect(city.traffic.arrivals==1)
}
