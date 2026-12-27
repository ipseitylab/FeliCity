import Foundation
import simd
import Testing
@testable import Felicity

struct RightLaneTests {
    func crossing(_ s:Section,tee:Bool=false)throws->Plan {
        var plan=Plan()
        let land=flatLab()
        try plan.make(.straight,[[-215,0],[215,0]],s,land)
        try plan.make(.straight,[[0,-210],[0,tee ? 0:210]],.preset(.avenue),land)
        return plan
    }
    @Test func automaticHonorsManualArrowsAndMissingExits()throws {
        var s=Section.preset(.avenue);s.lanes=6
        var p=try crossing(s)
        let n=try Network(p,land:flatLab())
        let node=try #require(n.junctions.first)
        let arm=try #require(node.arms.first{$0.id==ArmID(road:1,along:-1)})
        #expect(node.rightLaneIndex(arm)==5)
        let outer=arm.id.end(5)
        #expect(node.links.contains{$0.from==outer && node.turn($0) == .rightTurn})
        #expect(!node.links.contains{$0.from==outer && node.turn($0) == .through})
        let all=node.links.filter{$0.from.arm==arm.id && node.turn($0) == .through}
        #expect(Set(all.map(\.to.lane))==[3,4,5])
        var config=node.settings
        config.modify(outer){$0.arrows = .standard}
        p.set(config,at:node)
        let manual=try Network(p).junctions[0]
        #expect(manual.links.contains{$0.from==outer && manual.turn($0) == .through})
        let tee=try Network(crossing(s,tee:true)).junctions[0]
        #expect(tee.links.contains{$0.from==outer && tee.turn($0) == .through})
    }
    @Test func noExclusiveWhenRemainingThroughLaneIsClosedOrReversible()throws {
        var s=Section.preset(.avenue)
        s.rightLane = .rightDedicated
        s.configure(2,LaneControl(tidal:Reversal()))
        let n=try Network(crossing(s)).junctions[0]
        let arm=try #require(n.arms.first{$0.id==ArmID(road:1,along:-1)})
        #expect(n.rightLaneIndex(arm)==nil)
        s.configure(2,LaneControl())
        var p=try crossing(s)
        p.roads[0].orders=[SectionOrder(station:0.25,sign:1,lane:2,span:ControlSpan(0,0.5),closed:true)]
        let joint=try Network(p).junctions[0]
        #expect(joint.links.contains{$0.from==arm.id.end(3) && joint.turn($0) == .through})
    }
    @Test(arguments:[-1,1])
    func wideningRetainsTravelAndSignalPolicy(_ along:Int)throws {
        let land=flatLab()
        var plan=try crossing(.preset(.street))
        let n=try Network(plan,land:land),id=ArmID(road:1,along:along)
        let node=n.junctions[0]
        let side=try #require(node.arms.first{$0.id==id})
        let old=try #require(side.passengerLanes(incoming:true).last)
        let turn=try RightBay(side,node,n,plan.roads[0])
        var config=node.settings
        config.signal = .automatic(node.arms)
        config.modify(id){$0.priority = .priority}
        config.modify(id.end(old)){$0.allowed.remove(.group(.motorcycle))}
        plan.set(config,at:node)
        plan.roads[0].orders=[.init(station:0.5,sign:-along,lane:old,speed:33,span:ControlSpan(0,1))]
        let n2=try Network(plan,land:land)
        try turn.configure(&plan,n2)
        let amendment=try plan.edit([turn.range],mode:.replace,style:turn.style,land:land,net:n2,town:Town())
        #expect(amendment.cost>0)
        let net=try Network(plan,land:land)
        let junction=try #require(net.junctions.first{$0.arms.count==4})
        let expanded=try #require(junction.arms.first{$0.style.count==3})
        #expect(expanded.along==along)
        let dedicated=try #require(junction.rightLaneIndex(expanded))
        #expect(dedicated==(along>0 ? 0:2))
        let track=try #require(plan.roads.first{$0.id==expanded.road})
        #expect(track.orders?.first?.lane==1)
        #expect(junction.active?.signal != nil)
        #expect(junction.entry(expanded.id).priority == .priority)
        #expect(junction.active?.movement(expanded.id.end(1))?.allowed.allows(.motorcycle)==false)
        #expect(junction.links.contains{$0.from==expanded.id.end(dedicated) && junction.turn($0) == .rightTurn})
        #expect(!junction.links.contains{$0.from==expanded.id.end(dedicated) && junction.turn($0) != .rightTurn})
        let graph=StreetGraph(plan,net),x=Float(along)*175
        let a=try #require(graph.closest([x,0]))
        for point:V2 in [[-x,0],[0,-x]] {
            let b=try #require(graph.closest(point))
            let trip=graph.drive(a,b,profile:TravelProfile())
            #expect(trip != nil)
        }
    }
}


extension RightLaneTests {
    @Test func gateAndDecalVanishTogetherWhileDraining()throws {
        var s=Section.preset(.avenue)
        s.configure(2,LaneControl(tidal:Reversal(),pocket:Staging(kind:.turnPocket)))
        let lab=LaneStagingTests()
        var (city,w)=try lab.rig(s)
        let open=lab.lights(w,city)
        #expect(!open[10].isEmpty && !open[RapidStation.lift+1].isEmpty)
        city.town.rules[1]=Control(directed:[2:0])
        let closed=lab.lights(w,city)
        #expect(closed[10].isEmpty && closed[RapidStation.lift+1].isEmpty)
        city.town.rules[1]=nil
        #expect(lab.lights(w,city)==open)
    }
    @Test func localClosuresDoNotPaintEntireRoad()throws {
        var p=Plan()
        let land=flatLab()
        var road=Section.preset(.street)
        road.openStrips()
        for k in road.parts!.indices where road.parts![k].kind == .drive {road.parts![k].paint=0xf7f8fa}
        try p.make(.straight,[[-240,0],[240,0]],road,land)
        p.roads[0].orders=[SectionOrder(station:0.5,sign:1,lane:1,span:ControlSpan(0.25,0.75),permissions:[])]
        let net=try Network(p),r=p.roads[0],physical=net.fitted(r)
        let ribbon=RoadRibbon(r,net,physical,[],fine:true)
        let paint=PavementPlan(r,nodes:[],ribbon:ribbon,physical:physical,sparse:false)
        let crosses=paint.signs.filter{$0.kind == .closed}
        #expect(crosses.count==1 && crosses[0].station>120 && crosses[0].station<360)
        #expect(road.markingInk(1)==0x27323c)
    }
    @Test func reversibleFreewayMatchesPostedLimit()throws {
        let slot=LaneGantry.Slot(lane:1,offset:0,base:1,positive:0,negative:0,category:.freeway)
        #expect(slot.limit(-1,nil)==100)
        #expect(slot.limit(1,Control(speed:90))==90)
    }
}
