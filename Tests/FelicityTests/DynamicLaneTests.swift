import Testing
import Foundation
import simd
@testable import Felicity

struct DynamicLaneTests {
    let land=flatLab()
    func corridor(_ s:Section,cross:Bool=true)throws->(Plan,Network,StreetGraph) {
        var p=Plan()
        try p.make(.straight,[[-202,0],[202,0]],s,land)
        if cross {try p.make(.straight,[[0,-202],[0,202]],Section(),land)}
        let n=try Network(p)
        return (p,n,StreetGraph(p,n))
    }

    @Test func reversibleMorningBothRoutersAndDrain()throws {
        var s=Section();s.median=false
        s.configure(2,LaneControl(limit:35,tidal:Reversal()))
        let (p,_,g)=try corridor(s)
        var t=Town(),traffic=Traffic()
        t.hour=6
        let a=try #require(g.closest([-135,0])),b=try #require(g.closest([145,0]))
        let lock=TravelProfile(originLane:2,destinationLane:2)
        func available(_ sign:Int,_ town:Town)->Bool{
            g.drive(sign==1 ? a:b,sign==1 ? b:a,profile:lock,control:town.rules) != nil
        }
        #expect(available(1,t) && !available(-1,t))
        let way=try #require(g.drive(a,b,profile:lock,control:t.rules))
        #expect(traffic.add(way,origin:1,to:2,kind:0,rate:8,model:.cirrus)==true)
        t.hour=7
        traffic.updateReversals(g,town:&t)
        #expect(t.rules[1]?.directed?[2]==0)
        #expect(!available(1,t) && !available(-1,t))
        t.rules[1]?.speed=80
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(City(land:land,plan:p,town:t,traffic:traffic),to:file)
        var reopened=try WorldFile.read(file)
        #expect(reopened.town.rules[1]?.directed?[2]==0)
        for _ in 0..<620 where !reopened.traffic.running.isEmpty {reopened.tickTraffic(0.1,g)}
        #expect(reopened.traffic.arrivals==1 && reopened.town.rules[1]?.directed?[2]==0)
        reopened.tickTraffic(0.5,g)
        #expect(!available(-1,reopened.town))
        reopened.tickTraffic(0.3,g)
        #expect(available(-1,reopened.town) && !available(1,reopened.town))
        let (states,_,_)=MobilityIndex.laneKernel(g,rules:reopened.town.rules,user:.privateCar)
        for (k,l) in g.lanes.lanes.enumerated() where l.road==1 && l.number==2 {
            #expect(states[k].access==(l.sign<0 ? 1:0))
            #expect(abs(g.lanes.speed(l,control:reopened.town.rules[1])-35/3.6)<0.001)
        }
    }

    @Test func customStripRetainsRules()throws {
        var section=Section.preset(.street)
        section.customize()
        let shift=Reversal(start:22,end:7,weekdays:true)
        #expect(shift.active(hour:23) && shift.active(hour:4+24))
        #expect(!shift.active(hour:7) && !shift.active(hour:5*24+23))
        let rule=LaneControl(limit:65,tidal:shift,pocket:Staging(kind:.throughPocket))
        section.configure(1,rule)
        section.append(.green,after:0)
        #expect(section.laneControl?[1]==rule)
        section.append(.drive,after:1)
        #expect(section.laneControl?[2]==rule)
        let j=try #require(section.parts?.lastIndex(where:{$0.kind == .drive}))
        section.reorder(j,by:-1)
        #expect(section.laneControl?[1]==rule)
        section.remove(j-1)
        #expect(section.laneControl==nil)
        section.configure(0,LaneControl(tidal:.init(start:12,end:12)))
        #expect(!section.valid)
    }

    @Test(arguments:[PocketKind.turnPocket,.throughPocket])
    func protectedStages(_ kind:PocketKind)throws {
        let left=kind == .turnPocket,slot=left ? 2:3
        var s=Section()
        s.configure(slot,LaneControl(pocket:Staging(kind:kind,length:10)))
        let (p,n,g)=try corridor(s)
        let west=ArmID(road:1,along:-1)
        let start=try #require(g.closest([-44,0]))
        let end=try #require(g.closest(left ? [0,-136]:[123,0]))
        let path=try #require(g.drive(start,end,profile:TravelProfile(originLane:slot)))
        let gate=try #require(path.guide?.gates.first)
        #expect(gate.turn==(left ? .leftTurn:.through))
        let zone=try #require(g.lanes.turns[gate.link].staging)
        let program=try #require(n.junctions.first?.program([:]))
        #expect(program.offersStage(west,turn:gate.turn,at:0))
        var c=City(land:land,plan:p)
        #expect(c.traffic.add(path,origin:0,to:0,kind:0,rate:10,model:.cirrus)==true)
        let release=program.phases[0].total
        for _ in 0..<(release*10-2) {c.tickTraffic(0.1,g)}
        let car=try #require(c.traffic.running.first)
        let stage=try #require(car.driver?.stageStop)
        let nose=car.distance+car.dimensions.x/2
        #expect(nose>gate.line+6 && abs(nose-stage)<0.12 && car.rate<0.1)
        #expect(stage<gate.exit && car.driver?.granted==false)
        #expect(car.distance-car.dimensions.x/2>=gate.line+zone.begin+zone.entry)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        var restored=try WorldFile.read(url)
        #expect(restored.traffic.running.first?.driver?.stageStop==stage)
        for _ in 0..<270 {restored.tickTraffic(0.1,g)}
        #expect(restored.traffic.arrivals==1 && restored.traffic.meter.passed==1)
    }
}
extension DynamicLaneTests {
    @Test func editingAnotherArmPreservesEnRouteService()throws{
        var s=Section();s.median=false
        let (p,_,a)=try corridor(s)
        let x=try #require(a.closest([0,-120])),y=try #require(a.closest([0,115]))
        let path=try #require(a.drive(x,y,profile:TravelProfile(user:.rescue)))
        var city=City(land:land,plan:p)
        #expect(city.traffic.add(path,origin:9,to:10,kind:0,service:415,model:.ambulance)==true)
        for _ in 0..<32{city.tickTraffic(0.1,a)}
        let previous=try #require(city.traffic.running.first)
        let former=try #require(previous.currentLane)
        city.plan.roads[0].section.configure(2,LaneControl(tidal:Reversal()))
        let graph=StreetGraph(city.plan,try Network(city.plan))
        city.validateTrips(graph,previous:a)
        let after=try #require(city.traffic.running.first)
        let current=try #require(after.currentLane)
        #expect(current != former)
        #expect(after.position==previous.position && after.distance==previous.distance && after.route==previous.route)
        #expect(graph.lanes.lanes[current].number==a.lanes.lanes[former].number)
        #expect(after.driver?.taskID==415)
        try after.guide?.validate()
        // The edited tidal approach can introduce a protected turn phase.
        // Check that the existing service clears on its first eligible green
        // and still reports its original dispatch exactly once.
        let gate=try #require(after.approach())
        let junction=graph.lanes.junctions[gate.junction].node
        let controller=try #require(junction.program(city.town.rules))
        let start=city.traffic.simulationTime
        var entry:Double?,firstGreen:Double?
        for _ in 0..<(380+controller.cycle*10) {
            guard let car=city.traffic.running.first else{break}
            let now=city.traffic.simulationTime
            let open=controller.aspect(gate.source.arm,gate.turn,at:now)==SignalAspect.green
            let near=gate.line-car.distance-car.dimensions.x*0.5<1
            if near && open && firstGreen==nil {firstGreen=now}
            city.tickTraffic(0.1,graph)
            if entry==nil,let m=city.traffic.running.first,m.distance+m.dimensions.x*0.5>gate.line+0.01 {
                entry=now
                #expect(open)
            }
        }
        let crossed=try #require(entry),green=try #require(firstGreen)
        #expect(crossed<=green+1.0 && crossed<=start+Double(controller.cycle)+10)
        print("En-route dispatch 415 • cycle",controller.cycle,"green",green,"entry",crossed,"arrival",city.traffic.simulationTime)
        #expect(city.traffic.arrivals==1 && city.traffic.reports?.count==1 && city.traffic.reports?.first?.interrupted==false)
    }
    @Test func independentSignalsAndNoFalseGeneralGreen()throws{
        let (_,net,_)=try corridor(Section())
        let node=try #require(net.junctions.first)
        let west=try #require(node.arms.first{$0.road==1 && $0.along<0})
        let control=SignalProgram.protectedTurns(node.arms)
        let heads=node.lamps(west,program:control,clock:0,rules:[:])
        #expect(heads.count==3 && heads.first{$0.movement == .leftTurn}?.aspect == .red)
        #expect(heads.first{$0.movement == .through}?.aspect == .green)
        let after=node.lamps(west,program:control,clock:Double(control.phases[0].total)+0.5,rules:[:])
        #expect(after.first{$0.movement == .leftTurn}?.aspect == .green)
        #expect(after.first{$0.movement == .through}?.aspect == .red)
        let grouped=node.lamps(west,program:.automatic(node.arms),clock:1,rules:[:])
        #expect(grouped.count==2 && grouped.contains{$0.movement==nil})
        #expect(grouped.contains{$0.movement == .rightTurn && $0.aspect == .green})
    }
    @Test func stencilsRespectLaneDirectionAndExclusions()throws{
        var section=BoulevardKit.cadTransit.section
        section.configure(2,LaneControl(limit:35,tidal:Reversal()))
        section.configure(5,LaneControl(limit:45))
        let (p,net,_)=try corridor(section)
        let r=p.roads[0],physical=net.fitted(p.roads[0])
        let hidden=net.junctions[0].hiddenSegments(r.id,last:physical.count-1)
        let ribbon=RoadRibbon(r,net,physical,hidden,fine:true)
        let paint=PavementPlan(r,nodes:net.junctions,ribbon:ribbon,physical:physical,sparse:false)
        #expect(!paint.signs.isEmpty)
        #expect(paint.signs.contains{$0.kind == .bus} && paint.signs.contains{$0.kind == .bicycle})
        #expect(!paint.signs.contains{$0.lane==2})
        #expect(paint.signs.contains{$0.lane==5 && $0.kind == .speed(45)})
        for sign in paint.signs {
            let k=paint.line.index(sign.station)
            #expect(!ribbon.hidden.contains(k+1))
            let others=paint.signs.filter{$0.lane==sign.lane && $0.station != sign.station}
            #expect(!others.contains{abs($0.station-sign.station)<6.4})
        }
    }
}
