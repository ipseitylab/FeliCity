import Foundation
import Testing
import simd
@testable import Felicity

struct QueueTests {
    func car(_ id:Int,_ x:Float,_ delay:Float,kind:Int=0,y:Float=0,z:Float=0,dwell:Float=0)->Move{
        Move(route:[[x,y,z],[x+76,y,z]],road:1,rate:0,kind:kind,length:76,
             destination:3,origin:1,wait:delay,driver:DriverState(id:id,dwell:dwell))
    }
    func report(_ cars:[Move],_ t:Town,_ g:LaneTopology)->TrafficQueues{
        let field=StreetOccupancy(cars)
        let arbitration=IntersectionArbiter(vehicles:cars,snapshot:field,graph:g,town:t,time:5,dt:0.1,options:TrafficOptions())
        return TrafficQueues(cars,field:field,decisions:arbitration,graph:g,town:t)
    }
    @Test func oneQueuePerHeadWithoutDoubleCounting()throws{
        let lab=try MotorLab([.retail,.apartment])
        var t=lab.city.town
        t.lift[1]=true
        let cars=[car(200,0,109),car(400,-7,36),car(3,-14,2),car(2,-21,12),
                  car(34,15,19,dwell:3),car(45,8,7,kind:4),car(46,-2,8,z:6),car(47,0,0,z:18)]
        for input in [cars,Array(cars.reversed())] {
            let q=report(input,t,lab.graph.lanes)
            #expect(q.stops==5 && q.over30==2 && q.over90==1 && q.longest==109)
            #expect(q.lines.count==2)
            let first=try #require(q.lines.first)
            #expect(first.id==200 && first.cause == .spanQueue && first.count==4)
            #expect(first.length>22 && first.length<32)
            #expect(q.lines.last?.id==46)
        }
    }
    @Test func movementUsesPositionNotWaitOrRouteOdometer(){
        var audit=MovementAudit()
        var driver=car(20,0,0)
        let stop=car(2,10,10,dwell:3)
        audit.sample([driver,stop],at:0)
        #expect(audit.tracked==1)
        driver.distance=503
        driver.rate=0.31
        driver.progress=0.009
        audit.sample([driver],at:190)
        #expect(audit.episodes180==1 && audit.episodes600==0)
        driver.distance=0
        #expect(audit.sample([driver],at:605).first?.id==20)
        #expect(audit.sample([driver],at:610).isEmpty && audit.episodes600==1)
        driver.progress=0.0145
        audit.sample([driver],at:675)
        #expect(audit.now600==0)
        audit.sample([],at:744)
        audit.sample([driver],at:3200)
        #expect(audit.episodes600==1 && audit.tracked==1)
    }
}
@Test func residualTailClearsParallelLanesButProtectsRealConflicts(){
    let through:[V3]=[[-20,1,0],[-9,1,0],[0,1,0],[8,1,0]]
    let turning:[V3]=[[-7,1,-9],[-9,1,0],[-11,1,3.3],[-15,1,3.3]]
    #expect(TailClearance.overlap(through,turning,remaining:12,radius:2.65))
    #expect(!TailClearance.overlap(through,turning,remaining:3,radius:2.65))
    #expect(TailClearance.overlap(through,turning,remaining:3,radius:3.6))
    #expect(TailClearance.overlap([-8,0],[3,0],[0,6],[0,-8],radius:0.48))
}
