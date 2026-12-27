import Foundation
import Testing
import simd
@testable import Felicity

struct LaneStagingTests {
    let west=ArmID(road:1,along:-1).end(2)
    let east=ArmID(road:1,along:1).end(1)
    let bay=Staging(kind:.turnPocket,length:10)
    func rig(_ s:Section=Section())throws->(City,BuiltWorld) {
        let city=City(land:flatLab(),plan:try DynamicLaneTests().corridor(s).0,town:Town(sandbox:true))
        return (city,try BuiltWorld(city))
    }
    func lights(_ world:BuiltWorld,_ city:City,chinese:Bool=true)->[[V4]] {
        let vp=Camera(focus:[0,3,0],range:290).matrix(aspect:1.6)
        let f=FrameData(vp:vp,previous:vp,light:vp,localLight:vp,eyeTime:.zero,sun:.zero,size:.zero,flags:.zero,season:.zero)
        return TrafficHardware.makeItems(world.geometry.roadside,city:city,f:f,chinese:chinese)
    }

    @Test func bothCarsStageAndLeaveOnProtectedGreen()throws {
        var style=Section()
        style.configure(2,LaneControl(pocket:bay))
        style.configure(1,LaneControl(pocket:bay))
        var (city,world)=try rig(style)
        let g=world.streets,node=world.net.junctions[0]
        #expect(node.staging(west)==bay && node.staging(east)==bay)
        #expect(node.staging(ArmID(road:2,along:-1).end(2))==nil)
        #expect(lights(world,city)[10].count==4)
        let program=try #require(node.program([:]))
        #expect(program.supportsStage(west.arm,turn:.leftTurn))
        for (i,end) in [west,east].enumerated(){
            let dir=Float(end.along)
            let a=try #require(g.closest([44*dir,0])),b=try #require(g.closest([0,136*dir]))
            let trip=try #require(g.drive(a,b,profile:TravelProfile(originLane:end.lane)))
            let gate=try #require(trip.guide?.gates.first)
            #expect(gate.source==end && g.lanes.turns[gate.link].staging != nil)
            let ok=city.traffic.add(trip,origin:i,to:i+3,kind:0,rate:10,model:.cirrus)
            try #require(ok)
        }
        for _ in 0..<(program.phases[0].total*10-2){city.tickTraffic(0.1,g)}
        #expect(city.traffic.running.count==2)
        for m in city.traffic.running {
            #expect(m.driver?.stageStop != nil && m.rate<0.2 && m.driver?.granted==false)
        }
        for _ in 0..<800 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
        #expect(city.traffic.arrivals==2 && city.traffic.meter.removed==0)
    }

    @Test func enableResizeAndClearOnlyTheSelectedLane()throws {
        var (city,world)=try rig()
        let base=world.net.junctions[0]
        var settings=base.settings
        settings.modify(west){$0.pocket=bay}
        settings.modify(east){$0.arrows=ArrowSet(rawValue:Maneuver.through.bit)}
        let outer=east.arm.end(0)
        settings.modify(outer){$0.arrows=ArrowSet(rawValue:Maneuver.leftTurn.bit)}
        city.plan.set(settings,at:base)
        world=try BuiltWorld(city)
        let node=world.net.junctions[0]
        #expect(node.staging(west)==bay && node.staging(east)==nil && node.staging(outer)==nil)
        #expect(lights(world,city)[10].count==2)
        let other=Staging(kind:.turnPocket,length:7)
        settings.modify(outer){$0.pocket=other}
        city.plan.set(settings,at:node)
        let both=try Network(city.plan).junctions[0]
        #expect(both.staging(west)==bay && both.staging(outer)==other)
        settings.modify(west){$0.pocket=Staging(kind:.ordinary)}
        city.plan.set(settings,at:both)
        let cleared=try Network(city.plan).junctions[0]
        #expect(cleared.staging(west)==nil && cleared.staging(outer)==other)
        settings.modify(outer){$0.arrows=ArrowSet(rawValue:Maneuver.through.bit)}
        city.plan.set(settings,at:node)
        let banned=try Network(city.plan).junctions[0]
        #expect(banned.staging(outer)==nil && banned.staging(east)==nil)
    }

    @Test func legacyGatesOnlyKeepOneApproach()throws {
        let decoder=JSONDecoder()
        for sign in [-1,1] {
            let raw=#"{"id":1,"station":88,"width":26,"direction":"both","landing":0,"borrow":\#(sign)}"#
            let cut=try decoder.decode(MedianOpening.self,from:Data(raw.utf8))
            #expect(cut.valid && cut.allows(sign) && !cut.allows(-sign))
            #expect(try decoder.decode(MedianOpening.self,from:JSONEncoder().encode(cut))==cut)
        }
        let old=Data(#"{"id":1,"station":88,"width":26,"direction":"both","landing":0}"#.utf8)
        var cut=try decoder.decode(MedianOpening.self,from:old)
        #expect(cut.direction == .forward && cut.allows(1) && !cut.allows(-1))
        let (original,world)=try rig()
        for sign in [-1,1] {
            var city=original
            cut.face(sign==1 ? .forward:.reverse)
            try city.plan.roads[0].validateOpening(cut,world.net)
            city.plan.roads[0].openings=[cut]
            let next=try BuiltWorld(city)
            let ports=next.streets.lanes.junctions.filter{$0.node.returnPoint == .midBlock}
            let node=try #require(ports.first?.node)
            let returns=node.links.filter{node.turn($0) == .turnAround}
            #expect(returns.count==1 && returns.first?.from.along == -sign)
            #expect(next.geometry.roadside.turnSigns.count==1)
            #expect(node.links.filter{node.turn($0) == .through}.count==4)
        }
    }

    @Test func tidalGantryClearsAndRestoresHardware()throws {
        var (city,world)=try rig()
        let original=world
        let lightsBefore=lights(world,city)
        city.town.hour=8;city.traffic.time=1
        for on in [true,false,true,false] {
            let old=world
            city.plan.roads[0].section.configure(2,LaneControl(tidal:on ? Reversal():nil))
            world=try BuiltWorld(city)
            city.validateTrips(world.streets,previous:old.streets)
            let gear=world.geometry.roadside
            #expect(gear.gantries.isEmpty != on && world.geometry.lamps==original.geometry.lamps)
            if on {
                #expect(city.town.rules[1]?.directed?[2]==0)
                for _ in 0..<10 {city.tickTraffic(0.1,world.streets)}
                #expect(city.town.rules[1]?.directed?[2] == -1)
                #expect(!lights(world,city)[3].isEmpty)
            }else{
                #expect(city.town.rules[1]==nil && city.traffic.clearAfter==nil)
                var baseline=city
                baseline.town.rules=[:]
                #expect(lights(world,city)==lights(original,baseline))
                #expect(lights(world,city).map(\.count)==lightsBefore.map(\.count))
            }
        }
    }
}

extension LaneStagingTests {
    @Test func loanDrainsBeforeOpposingLaneChangesDirection()throws {
        let sample=ApproachControlTests()
        var (city,world)=try sample.fixture()
        let edges=city.plan.roads[0].section.middleEdges
        let signal=city.town.rules
        city.plan.roads[0].section.configure(1,LaneControl(tidal:Reversal()))
        let cut=try #require(city.plan.roads[0].openings?.first)
        try city.plan.roads[0].validateOpening(cut,world.net)
        world=try BuiltWorld(city)
        #expect(city.plan.roads[0].section.middleEdges==edges)
        let g=world.streets,trip=try sample.left(g)
        let guide=try #require(trip.guide),gate=guide.gates[0]
        let lane=try #require(g.lanes.borrowLanes[gate.junction])
        let site=lane.site,node=world.net.junctions[site.junction]
        city.town.hour=6;city.traffic.time=12
        let added=city.traffic.add(trip,origin:1,to:2,kind:0,rate:6,
                                   offset:(gate.exit-site.transition*0.5-2)/guide.distance,model:.swiftback)
        try #require(added)
        city.tickTraffic(0.1,g)
        try #require(city.traffic.running.first?.driver?.borrowed != nil)
        city.town.hour=7
        for _ in 0..<12 {city.tickTraffic(0.1,g)}
        #expect(city.town.rules[1]?.directed?[1]==0)
        #expect(!site.available(node,rules:city.town.rules))
        #expect(site.available(node,rules:signal))
        for _ in 0..<800 where !city.traffic.running.isEmpty {city.tickTraffic(0.1,g)}
        #expect(city.traffic.arrivals==1 && city.town.rules[1]?.directed?[1]==1)
        #expect(site.admission(node,rules:city.town.rules,time:12,clock:nil) == .red)
        city.town.hour=10
        for _ in 0..<10 {city.tickTraffic(0.1,g)}
        #expect(site.admission(node,rules:city.town.rules,time:12,clock:nil) == .green)
    }
}

extension LaneStagingTests {
    @Test func roadDefaultsLeaveTheOppositeLaneUntouched() {
        var section=Section()
        section.configure(1,LaneControl(limit:35,tidal:Reversal()))
        section.configure(2,LaneControl(pocket:bay))
        #expect(section.lanePolicy(1)==LaneControl(limit:35,tidal:Reversal()))
        let resized=Staging(kind:.turnPocket,length:12)
        section.configure(1,LaneControl(limit:35,tidal:Reversal(),pocket:resized))
        #expect(section.lanePolicy(2).pocket==bay)
        section.configure(2,LaneControl())
        #expect(section.lanePolicy(1)==LaneControl(limit:35,tidal:Reversal(),pocket:resized))
        #expect(section.lanePolicy(2)==LaneControl())
    }

    @Test func oppositeRoadNeverInheritsADefault()throws {
        var plan=Plan(),main=Section()
        main.configure(2,LaneControl(pocket:bay))
        let land=flatLab()
        try plan.make(.straight,[[-180,0],[0,0]],main,land)
        try plan.make(.straight,[[0,0],[180,0]],Section(),land)
        try plan.make(.straight,[[0,-180],[0,180]],Section(),land)
        let net=try Network(plan,land:land)
        let node=try #require(net.junctions.first(where:{$0.arms.count==4}))
        let across=ArmID(road:2,along:1).end(1)
        #expect(node.staging(west)==bay && node.staging(across)==nil)
        #expect(!node.links.contains{$0.from==across && StagingBox(node,$0,scale:1) != nil})
    }

    @Test func unrelatedTidalStripKeepsGateAvailableAndLeavesLightPolesInPlace()throws {
        var style=Section()
        style.lanes=6
        style.customize()
        let (before,world)=try rig(style)
        style.configure(5,LaneControl(tidal:Reversal()))
        let (city,shifted)=try rig(style)
        #expect(before.plan.roads[0].section.lampFooting.offset==style.lampFooting.offset)
        #expect(shifted.geometry.lamps==world.geometry.lamps)
        let road=city.plan.roads[0]
        let n=shifted.net.junctions[0]
        let rule=Chainage(shifted.net.fitted(road))
        let ref=try #require(OpeningReference(n,west.arm,axis:rule))
        let cut=MedianOpening(id:1,station:ref.station(before:42),width:26,borrow:1)
        let site=try #require(road.borrowSite(cut,net:shifted.net,axis:rule))
        #expect(site.available(n,rules:[1:Control(directed:[5:-1])]))
        #expect(site.available(n,rules:[1:Control(directed:[5:0])]))
        for mast in shifted.geometry.roadside.gantries {
            #expect(!shifted.geometry.lamps.contains{distance(mast.origin.plane,$0.plane)<2.7})
        }
    }
}

extension LaneStagingTests {
    func checkBody(_ car:Move,in lane:StagingLane) {
        let pose=car.poseSnapshot()
        #expect(car.rate<0.1 && car.driver?.stageStop != nil && car.driver?.granted==false)
        #expect(dot(pose.dir,lane.axis)>0.999)
        for end:Float in [-0.5,0.5] {
            for side:Float in [-0.5,0.5] {
                let p=pose.pos.plane+pose.dir*(car.dimensions.x*end)+perp(pose.dir)*(car.dimensions.y*side)
                let relative=p-lane.origin.plane
                #expect(abs(cross2(relative,lane.axis))<lane.halfWidth-0.06)
                #expect(dot(relative,lane.axis)>lane.begin+0.08)
                #expect(dot(relative,lane.axis)<lane.finish-0.2)
                if end>0 {#expect(abs(dot(relative,lane.axis)-lane.finish+StagingBox.setback)<0.05)}
            }
        }
    }

    @Test(arguments:[Float(-2),0,6])
    func bothStageTypesFitOneApproachWithShiftedStop(_ offset:Float)throws {
        var (city,world)=try rig()
        let base=world.net.junctions[0],straight=west.arm.end(3)
        var settings=base.settings
        settings.modify(west.arm){$0.stopOffset=offset;$0.changeInside=true}
        settings.modify(west){$0.pocket=bay}
        settings.modify(straight){$0.pocket=Staging(kind:.throughPocket,length:7)}
        city.plan.set(settings,at:base)
        world=try BuiltWorld(city)
        let node=world.net.junctions[0],g=world.streets
        let control=try #require(node.program([:]))
        #expect(control.protectsJunction(node) && control.valid)
        #expect(control.phases.count==5 && lights(world,city)[10].count==4)
        for (end,goal) in [(west,V2(0,-145)),(straight,V2(145,0))] {
            let lane=try #require(node.resolvedPockets?[end])
            let first=end==west ? 0:control.phases[0].total
            #expect(control.offersStage(end.arm,turn:lane.policy.turn,at:Double(first)))
            var traffic=city
            traffic.traffic.time=Float(first)
            let a=try #require(g.closest([-42,0])),b=try #require(g.closest(goal))
            let trip=try #require(g.drive(a,b,profile:TravelProfile(originLane:end.lane)))
            #expect(trip.guide?.gates.first?.source==end)
            try #require(traffic.traffic.add(trip,origin:0,to:3,kind:0,rate:10,model:.cirrus)==true)
            for _ in 0..<122 {traffic.tickTraffic(0.1,g)}
            let car=try #require(traffic.traffic.running.first)
            checkBody(car,in:lane)
            for _ in 0..<330 where !traffic.traffic.running.isEmpty {traffic.tickTraffic(0.1,g)}
            #expect(traffic.traffic.arrivals==1)
        }
        let paths=node.links.filter{$0.from==straight && node.turn($0) == .through}
        #expect(paths.count==2)
        #expect(paths.first?.points.prefix(13)==paths.last?.points.prefix(13))
    }

    @Test func enablingBayWhileCarApproachesReplacesOnlyTheConnector()throws {
        var (city,world)=try rig()
        let old=world.streets,base=world.net.junctions[0]
        let a=try #require(old.closest([-56,0])),b=try #require(old.closest([0,-140]))
        let trip=try #require(old.drive(a,b,profile:TravelProfile(originLane:west.lane)))
        try #require(city.traffic.add(trip,origin:0,to:2,kind:0,rate:10,model:.cirrus)==true)
        for _ in 0..<8 {city.tickTraffic(0.1,old)}
        let before=try #require(city.traffic.running.first)
        var settings=base.settings
        settings.modify(west){$0.pocket=Staging(kind:.turnPocket,length:6)}
        city.plan.set(settings,at:base)
        world=try BuiltWorld(city)
        city.validateTrips(world.streets,previous:old)
        let changed=try #require(city.traffic.running.first)
        #expect(changed.driver?.id==before.driver?.id && changed.position==before.position)
        #expect(changed.route != before.route && changed.route.last==before.route.last)
        for _ in 0..<102 {city.tickTraffic(0.1,world.streets)}
        let stopped=try #require(city.traffic.running.first)
        checkBody(stopped,in:try #require(world.net.junctions[0].resolvedPockets?[west]))
        let prior=world.streets
        settings.modify(west){$0.pocket=bay}
        city.plan.set(settings,at:base)
        world=try BuiltWorld(city)
        city.validateTrips(world.streets,previous:prior)
        let updated=try #require(city.traffic.running.first)
        #expect(distance(stopped.position,updated.position)<0.002)
        for _ in 0..<75 {city.tickTraffic(0.1,world.streets)}
        checkBody(try #require(city.traffic.running.first),in:try #require(world.net.junctions[0].resolvedPockets?[west]))
        for _ in 0..<290 {city.tickTraffic(0.1,world.streets)}
        #expect(city.traffic.arrivals==1 && city.traffic.meter.removed==0)
    }

    @Test func openingWidthsKeepTheirFractionAndSingleDirection()throws {
        let (city,world)=try rig()
        let road=city.plan.roads[0]
        var gate=MedianOpening(id:1,station:88,width:20.7,direction:.reverse)
        try road.validateOpening(gate,world.net)
        #expect(gate.widthBounds==9...54 && gate.covers(98.34) && !gate.covers(98.36))
        #expect(gate.allows(-1) && !gate.allows(1))
        gate.borrow = -1
        #expect(gate.widthBounds==18...54)
        #expect(try JSONDecoder().decode(MedianOpening.self,from:JSONEncoder().encode(gate))==gate)
        gate.borrow=nil;gate.width=32.3
        #expect(gate.covers(104.14) && !gate.covers(104.16))
        try road.validateOpening(gate,world.net)
    }
}

extension LaneStagingTests {
    @Test func pairedBoardsLeaveEnoughRoomForAllLenses() {
        let boards:[Float]=[5.71,2.21]
        var taken=[Float]()
        for goal:Float in [3.96,5.71,2.21] {
            let x=LampLayout.freeMount(goal,right:goal==2.21,boards:boards,taken:taken)
            #expect(x>=0.6 && boards.allSatisfy{abs($0-x)>=1.34})
            #expect(taken.allSatisfy{abs($0-x)>=0.805})
            taken.append(x)
        }
        #expect(taken.last!<boards[1])
    }

    @Test func manualPlanAdaptsToBothWindowsOnOneAxis()throws {
        let (_,net,_)=try DynamicLaneTests().corridor(Section())
        var node=net.junctions[0],config=node.settings
        var manual=SignalProgram.protectedTurns(node.arms)
        manual.offset=7;manual.group=3
        config.signal=manual
        config.modify(west){$0.pocket=bay}
        config.modify(west.arm.end(3)){$0.pocket=Staging(kind:.throughPocket)}
        node.active=config;node.connect();node.adaptStagingSignal()
        let updated=try #require(node.active?.signal)
        #expect(updated.supportsStage(west.arm,turn:.leftTurn) && updated.supportsStage(west.arm,turn:.through))
        #expect(updated.offset==7 && updated.group==3 && updated.protectsJunction(node))
        node.active?.signal?.phases[0].duration=16
        node.adaptStagingSignal()
        #expect(node.active?.signal?.phases[0].duration==16)
    }
}

extension LaneStagingTests {
    @Test func skewedJunctionKeepsTheCarStraightUntilRelease()throws {
        var main=Section(),plan=Plan()
        main.configure(west.lane,LaneControl(pocket:bay))
        let land=flatLab()
        try plan.make(.straight,[[-220,0],[220,0]],main,land)
        try plan.make(.straight,[[-58,-210],[58,210]],Section(),land)
        let network=try Network(plan,land:land),graph=StreetGraph(plan,network)
        let node=network.junctions[0]
        let lane=try #require(node.resolvedPockets?[west])
        var city=City(land:land,plan:plan)
        let start=try #require(graph.closest([-52,0])),end=try #require(graph.closest([-43.5,-157.5]))
        let trip=try #require(graph.drive(start,end,profile:TravelProfile(originLane:west.lane)))
        try #require(city.traffic.add(trip,origin:0,to:2,kind:0,rate:10,model:.cirrus)==true)
        for _ in 0..<153 {city.tickTraffic(0.1,graph)}
        checkBody(try #require(city.traffic.running.first),in:lane)
        for _ in 0..<320 {city.tickTraffic(0.1,graph)}
        #expect(city.traffic.arrivals==1)
    }

    @Test func oversizedBusStaysBehindCrosswalk()throws {
        var style=Section()
        style.configure(west.lane,LaneControl(pocket:Staging(kind:.turnPocket,length:6)))
        let (plan,_,g)=try DynamicLaneTests().corridor(style)
        let a=try #require(g.closest([-65,0])),b=try #require(g.closest([0,-140]))
        let path=try #require(g.drive(a,b,profile:TravelProfile(user:.publicBus,stock:.city12,originLane:west.lane)))
        let gate=try #require(path.guide?.gates.first)
        var city=City(land:flatLab(),plan:plan)
        try #require(city.traffic.add(path,origin:0,to:2,kind:2,rate:10,model:.city12)==true)
        for _ in 0..<155 {city.tickTraffic(0.1,g)}
        let bus=try #require(city.traffic.running.first)
        #expect(bus.driver?.stageStop==nil && bus.rate<0.1)
        #expect(abs(bus.distance+bus.dimensions.x*0.5-gate.line)<0.12)
        for _ in 0..<510 {city.tickTraffic(0.1,g)}
        #expect(city.traffic.arrivals==1)
    }
}

extension LaneStagingTests {
    @Test func boardLanguageAndColorsFollowPhaseWithoutChangingMainLights()throws {
        var style=Section()
        style.configure(west.lane,LaneControl(pocket:bay))
        var (city,world)=try rig(style)
        let program=try #require(world.net.junctions[0].program([:]))
        let words=try Words()
        #expect(words.text("stageHelp",false).contains("Yellow ENTER"))
        #expect(words.text("stageHelp",false).contains("Red WAIT"))
        #expect(words.text("stageHelp",true).contains("黄色「进区」"))
        #expect(words.text("stageHelp",true).contains("红色「等候」"))
        for (at,expected) in [(0,SignalAspect.amber),(program.phases[0].duration,.red),(program.phases[0].total,.off)] {
            city.traffic.exactClock=Double(at)
            let zh=lights(world,city),en=lights(world,city,chinese:false)
            #expect(zh[1]==en[1])
            let board=try #require(zh[10].last),english=try #require(en[10].last)
            #expect(board.y==Float(expected.rawValue) && board.y==english.y)
            #expect(board.z==0 && english.z==1)
        }
    }
}
