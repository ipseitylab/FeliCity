import Testing
import Foundation
import simd
@testable import Felicity

struct BoardingCrossingTests {
    @Test func pavementFollowsOnlyTheCrossedStrips()throws {
        for sign in [-1,1] {
            let main=Section.busRapidTransit(elevated:false)
            let brt=main.crossings(sign,rapid:true)
            #expect(brt.count==2 && brt.allSatisfy{$0.strip.strip.kind == .drive})
            let bicycle=BoulevardKit.cadTransit.section.crossings(sign,rapid:false)
            #expect(bicycle.count==1 && bicycle.first?.strip.strip.kind == .nonMotor)
            for crossing in brt+bicycle {
                #expect(Float(sign)*crossing.delta<0)
                #expect(Float(sign)*crossing.line<Float(sign)*crossing.delta)
                var area:Float=0
                for m in stride(from:Float(0),to:50,by:2.5) {
                    crossing.paint(from:m,to:m+2.5,at:25){x,y,t,u in
                        #expect(x>=crossing.strip.left && y<=crossing.strip.right && x<y)
                        #expect(t>=0 && u<=1 && t<u)
                        area+=(y-x)*(u-t)*2.5
                    }
                }
                #expect(area>crossing.strip.strip.width)
            }
            #expect(Section.busRapidTransit(elevated:true).crossings(sign,rapid:true).isEmpty)
            #expect(Section.preset(.street).crossings(sign,rapid:false).isEmpty)
        }
    }

    private func actor(_ g:StreetGraph,role:StripKind,x:Float,y:Float=2.32,id:Int)throws->Move {
        let i=try #require(g.lanes.lanes.firstIndex{$0.sign==1 && $0.role==role})
        let lane=g.lanes.lanes[i]
        let cycle=role == .nonMotor
        var m=Move(route:[[-100,y,lane.offset],[100,y,lane.offset]],road:1,distance:x+100,
                   rate:role.busway ? 0:4.6,kind:role.busway ? 2:cycle ? 9:0,length:200,destination:2,origin:1,
                   model:role.busway ? .city12:cycle ? nil:.cirrus,line:role.busway ? 9:0,
                   cruise:cycle ? 5.5:10,progress:(x+100)/200)
        m.driver=DriverState(id:id)
        m.guide=Itinerary(user:role.busway ? .publicBus:cycle ? .cyclist:.privateCar,
                    segments:[.init(entry:i,exit:i,start:0,end:200,shiftStart:0,shiftEnd:0)],distance:200)
        if role.busway {m.driver?.dwell=3.7}
        return m
    }
    @Test(arguments:[false,true]) func waitForOpenDoors(_ brt:Bool)throws {
        let land=flatLab(2)
        var p=Plan()
        let s=brt ? Section.busRapidTransit(elevated:false):BoulevardKit.cadTransit.section
        try p.make(.straight,[[-120,0],[120,0]],s,land)
        let g=StreetGraph(p,try Network(p,land:land))
        let bay=try #require(s.crossings(1,rapid:brt).first)
        let bus=try actor(g,role:brt ? .brtLane:.bus,x:0,id:1)
        let other:StripKind=brt ? .drive:.nonMotor
        let rider=try actor(g,role:other,x:bay.line-7,id:2)
        let past=try actor(g,role:other,x:bay.line+3,id:3)
        let high=try actor(g,role:other,x:bay.line-7,y:14,id:4)
        var t=Town(sandbox:true)
        let all=[bus,rider,past,high]
        let held=DrivewayYield(all,snapshot:StreetOccupancy(all)){a,b,c in g.watchPlatform(a,near:b,hold:c)}
        #expect(held.limit(for:2) != nil)
        #expect(held.limit(for:3)==nil && held.limit(for:4)==nil)
        var traffic=Traffic()
        traffic.running=[bus,rider]
        for _ in 0..<32 {traffic.simulateStep(0.1,town:&t,net:g)}
        #expect(traffic.running[1].rate<0.45 && traffic.running[1].position.x<=bay.line)
        for _ in 0..<52 {traffic.simulateStep(0.1,town:&t,net:g)}
        #expect(traffic.running[1].position.x>bay.delta)
    }
}

