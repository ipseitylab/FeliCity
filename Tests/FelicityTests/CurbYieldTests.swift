import Testing
import Foundation
import simd
@testable import Felicity

struct CurbYieldTests {
    private func waiting(_ id:Int=1,_ y:Float=3)->Move {
        let gate:Float=20,half=VehicleModel.rescueRig.long*0.5
        let start=gate-half-3.86
        var m=Move(route:[[0,y,-20],[0,y,-3],[0,y,0],[4,y,0],[135,y,0]],road:1,
                   distance:start,rate:0,kind:1,length:155,destination:3,origin:2,model:.rescueRig,cruise:12,progress:start/17)
        m.driver=DriverState(id:id)
        m.guide=Itinerary(user:.serviceVan,segments:[.init(entry:0,exit:0,start:20,end:155,shiftStart:31,shiftEnd:38)],
                          distance:155,access:[AccessRun(lot:169,start:0,end:20,limit:3.1)])
        return m
    }
    private func through(_ x:Float,speed:Float=0,y:Float=3)->Move {
        var m=Move(route:[[-60,y,0],[150,y,0]],road:1,distance:x+60,rate:speed,kind:0,length:210,destination:2,
                   origin:1,model:.solace,cruise:12,progress:(x+60)/210)
        m.driver=DriverState(id:65)
        m.guide=Itinerary(user:.privateCar,segments:[.init(entry:0,exit:0,start:0,end:210,shiftStart:31,shiftEnd:38)],distance:210)
        return m
    }
    @Test func crossingLaneHasPriorityAndRearTrafficNeedsBrakingRoom(){
        func observe(_ cars:[Move])->[Int:Float] {DrivewayYield(cars,snapshot:StreetOccupancy(cars)).limits}
        let m=waiting()
        #expect((observe([m,through(2)])[1] ?? 5)<0.01)
        #expect((observe([m,through(-4)])[1] ?? 5)<0.01)
        #expect((observe([m,through(-17,speed:10)])[1] ?? 5)<0.01)
        #expect((observe([m,through(-54,speed:14)])[1] ?? 5)<0.01)
        #expect(observe([m,through(-54,speed:4)])[1]==nil)
        #expect(observe([m,through(2,y:11)]).isEmpty)
        #expect(observe([m,through(16)]).isEmpty)
        let accepted=observe([through(-17,speed:2),m])
        #expect(accepted[65] != nil && accepted[1]==nil)
        let other=waiting(2)
        #expect(observe([m,other])==observe([other,m]))
        #expect(observe([m,other])[2] != nil)
    }
    @Test func committedTaxiCannotMonopoliseTheGapWhileItsLeaderWaits()throws {
        // Formerly the longer vehicle just downstream of *its own* line
        // reserved the exit forever. Its shorter leader could never leave.
        var rear=waiting(1),front=waiting(2)
        rear.distance=14.0;rear.progress=14/17;rear.wait=305
        front.model = .deliveryBot
        front.distance=20-3.86-VehicleModel.deliveryBot.long/2
        front.progress=front.distance/17;front.wait=304
        let queue=[rear,front,through(-11)]
        let snapshot=StreetOccupancy(queue)
        #expect(snapshot.leader(0,curve:rear.route,cursor:1).id==2)
        let limit=DrivewayYield(queue,snapshot:snapshot).limits
        #expect(limit[1]==0 && limit[2]==nil && limit[65] != nil)
    }
    @Test func safeExitReleasesAfterQueueMoves()throws {
        let lab=try MotorLab([.fire,.tower,.warehouse])
        var t=lab.city.town
        var traffic=Traffic()
        traffic.running=[waiting(),through(1)]
        traffic.running[1].cruise=0
        for _ in 0..<35 {traffic.advance(0.1,town:&t,net:lab.graph)}
        #expect(traffic.running[0].position.z < -6)
        traffic.running[1].cruise=13.8
        var failures=0
        for _ in 0..<230 {
            traffic.advance(0.1,town:&t,net:lab.graph)
            if traffic.running.count==2 {
                let a=traffic.running[0],b=traffic.running[1]
                if a.position.z > -2.25 && b.position.x-a.position.x < 0.5*(a.dimensions.x+b.dimensions.x) {failures+=1}
            }
        }
        #expect(failures==0 && traffic.running.isEmpty && traffic.meter.removed==0)
    }
}
extension CurbYieldTests {
    @Test func reverseLoadingBayHoldsFollowingTrafficBeforeTheMerge() throws {
        var leaving=waiting()
        leaving.guide?.access?[0].singleGate=true
        var caller=through(-24)
        caller.guide?.access=[AccessRun(lot:169,start:60,end:84,limit:3.1,reverseStart:70,reverseEnd:75,singleGate:true)]
        let cars=[leaving,caller],snapshot=StreetOccupancy(cars)
        let yield=DrivewayYield(cars,snapshot:snapshot).limits
        let left=try #require(yield[65])
        #expect(left>1 && left<24-(leaving.dimensions.x+caller.dimensions.x)/2-3)
        #expect(yield[1]==nil)
        let reverse=[caller,leaving]
        #expect(DrivewayYield(reverse,snapshot:StreetOccupancy(reverse)).limits==yield)
        caller.guide?.access?[0].singleGate=nil
        let pair=[leaving,caller]
        #expect((DrivewayYield(pair,snapshot:StreetOccupancy(pair)).limits[65] ?? 24)>left)
        let town=try MotorLab([.apartment,.retail]).city.town
        #expect(OrderMarket(town,vehicles:cars).doorstepCost(169)>OrderMarket(town,vehicles:[caller]).doorstepCost(169))
    }
    @Test func removingGarageFloorsKeepsValidReservations() throws {
        let lab=try MotorLab([.tower,.garage])
        for active in [false,true] {
            var c=lab.city
            let drivers=c.people.compactMap{(r:Resident)->Int? in (c.people.card(r.number)?.parked ?? 0)>0 ? r.number:nil}
            let one=try #require(drivers.first),two=try #require(drivers.dropFirst().first)
            let id=c.town.lots[1].id,retained=id<<12,removed=retained+19
            #expect(c.town.lots[1].spaces>19)
            let a=c.people.reserveForDriver(one,key:removed)
            let b=c.people.reserveForDriver(two,key:retained)
            #expect(a && b)
            c.town.lots[1].parking=ParkingModule(type:.surfaceLot)
            #expect(c.town.lots[1].spaces==12)
            c.town.hour+=1
            let success=c.reconcilePeople(lab.graph,advance:active)
            #expect(success && c.people.validReservations)
            #expect(c.people.card(one)?.parked != Int64(removed))
            #expect(c.people.card(two)?.parked==Int64(retained))
        }
    }
}
extension CurbYieldTests {
    @Test func drivewayAndSignalAgreeAtTheStopLine()throws {
        let lab=try MotorLab([.tower,.office],step:208)
        let g=lab.graph
        let n=try #require(g.lanes.turns.indices.first)
        let turn=g.lanes.turns[n],link=g.lanes.junctions[turn.junction].node.links[turn.local]
        var leaving=waiting()
        // Occupy the door without also requesting a merge in the street.
        leaving.driver?.dwell=5
        leaving.guide?.access?[0].singleGate=true
        var caller=through(-24)
        caller.guide?.access=[AccessRun(lot:169,start:60,end:84,limit:3.1,singleGate:true)]
        caller.driver?.granted=true
        caller.wait=70
        let bumper=caller.distance+caller.dimensions.x/2
        // A taxi whose front was 5.5 mm inside the junction kept its
        // crossing permit while the single driveway held it upstream.
        for over: Float in [-0.04,0,0.004,0.0055,0.009,0.012,0.25] {
            caller.guide?.gates=[SignalGate(junction:turn.junction,link:n,source:link.from,target:link.to,
                                            turn:turn.turn,line:bumper-over,exit:bumper+18,fee:0)]
            let traffic=[leaving,caller],field=StreetOccupancy(traffic)
            let curb=DrivewayYield(traffic,snapshot:field)
            let signals=IntersectionArbiter(vehicles:traffic,snapshot:field,graph:g.lanes,town:lab.city.town,
                                           time:2,dt:0.1,options:TrafficOptions(),curbs:curb.limits)
            let decision=try #require(signals.verdicts[1])
            #expect(decision.granted == (over > 0.005))
            #expect((curb.limit(for:65) == nil) == decision.granted, "bumper beyond stop line \(over) m")
        }
    }
    @Test func stoppedBeforeJunctionReleasesItsOldPermission()throws {
        let lab=try MotorLab([.tower,.office],step:208)
        let g=lab.graph
        let n=try #require(g.lanes.turns.indices.first)
        let turn=g.lanes.turns[n],node=g.lanes.junctions[turn.junction].node
        let link=node.links[turn.local]
        var vehicle=through(-10)
        let stop=vehicle.distance+vehicle.dimensions.x/2
        vehicle.guide?.gates=[SignalGate(junction:turn.junction,link:n,source:link.from,target:link.to,turn:turn.turn,
                                         line:stop-0.00003,exit:stop+18,fee:0)]
        vehicle.driver?.granted=true
        let traffic=[vehicle],snapshot=StreetOccupancy(traffic)
        let held=IntersectionArbiter(vehicles:traffic,snapshot:snapshot,graph:g.lanes,town:lab.city.town,
                                    time:2,dt:0.1,options:TrafficOptions(),curbs:[65:0])
        #expect(held.verdicts[0]?.granted==false && held.verdicts[0]?.stopDistance==0)
        vehicle.distance+=1
        let inside=[vehicle]
        let exiting=IntersectionArbiter(vehicles:inside,snapshot:StreetOccupancy(inside),graph:g.lanes,town:lab.city.town,
                                       time:2,dt:0.1,options:TrafficOptions(),curbs:[65:0])
        #expect(exiting.verdicts[0]?.granted==true)
    }
    @Test func aDriverWhoAlreadyYieldedDoesNotReclaimTheSlot() {
        var entrant=waiting()
        entrant.wait=34
        var rear=through(-12,speed:6)
        func decision(_ other:Move)->DrivewayYield {
            let vehicles=[entrant,other]
            return DrivewayYield(vehicles,snapshot:StreetOccupancy(vehicles))
        }
        // A moving through driver would need more brake distance to
        // initiate a new yield. An existing reservation must persist.
        #expect(decision(rear).yielding[65]==nil)
        rear.driver?.yieldingAtKerb=1
        #expect(decision(rear).yielding[65]==1)
        rear.driver?.yieldingAtKerb=2
        #expect(decision(rear).yielding[65]==nil)
    }
}
extension CurbYieldTests {
    /// A short delivery vehicle can be turned towards the street and still
    /// have the end of its approach several metres beyond a bicycle.
    private func driveway(_ points:[V3],at index:Int,model:VehicleModel)->Move {
        let stop=Array(points.dropLast()).metres
        let metres=points.metres
        var m=waiting()
        m.route=points;m.cursor=index;m.progress=1
        m.model=model;m.distance=Array(points.prefix(index+1)).metres
        m.length=metres
        m.guide=Itinerary(user:.serviceVan,segments:[.init(entry:0,exit:0,start:stop,end:metres,shiftStart:stop+15,shiftEnd:stop+28)],
                          distance:metres,access:[AccessRun(lot:169,start:0,end:stop,limit:3.1)])
        return m
    }

    @Test func stoppedTrailerPastExitCanFollowItsOwnDrivewayLeader() {
        // The tractor has cleared the junction but the trailer still owns
        // its permit. The car leaving the kerb is already its leader.
        let start=V3(-5.55,3,2.1),end=V3(0,3,0)
        let prefix=start+(start-end)*(0.15/0.85)
        var car=driveway([prefix,start,end,[135,3,0]],at:1,model:.cirrus)
        car.wait=14
        var truck=through(-17.8)
        truck.model = .tractorTrailer
        truck.kind=1
        truck.wait=12
        truck.driver?.granted=true
        let lane=LaneEnd(road:1,lane:0,along:1)
        truck.guide?.gates=[SignalGate(junction:0,link:0,source:lane,target:lane,turn:.through,
                                        line:8,exit:truck.distance-5.85,fee:0)]
        func held(_ rear:Move,_ exit:Move,reverse:Bool=false)->Bool {
            let cars=reverse ? [exit,rear]:[rear,exit]
            let field=StreetOccupancy(cars)
            let limit=DrivewayYield(cars,snapshot:field).limit(for:1)
            return (limit ?? 1)<0.01
        }
        let snapshot=StreetOccupancy([truck,car])
        #expect(snapshot.drivingLeader(0,for:truck).id==1)
        #expect(!held(truck,car))
        #expect(!held(truck,car,reverse:true))
        var approaching=truck
        approaching.rate=2
        #expect(held(approaching,car))
        var inside=truck
        inside.guide?.gates[0].exit=truck.distance+1
        #expect(held(inside,car))
        var close=truck
        close.distance+=1
        close.progress=close.distance/close.length
        #expect(held(close,car))
        car.wait=0
        #expect(held(truck,car))
    }

    @Test func riderInFrontOfCommittedExitCannotBeAskedToYield(){
        let car=driveway([[-1,3,-22],[-1,3,-2.2],[0,3,-1.2],[1,3,-0.2],[4.8,3,0],[135,3,0]],at:2,model:.deliveryBot)
        var rider=through(0.53)
        rider.model = .courierScooter
        let cars=[car,rider]
        let snapshot=StreetOccupancy(cars)
        #expect(snapshot.leader(0,curve:car.route,cursor:car.cursor).id==65)
        let rules=DrivewayYield(cars,snapshot:snapshot)
        #expect(rules.limits[65]==nil && rules.yielding[65]==nil)
        let reversed=[rider,car]
        #expect(DrivewayYield(reversed,snapshot:StreetOccupancy(reversed)).limits==rules.limits)
    }

    @Test func shallowExitHoldsBeforeItsBumperWouldOverlapFreightLane()throws {
        let points:[V3]=[[0,3,-35],[0,3,-9],[1,3,-6],[3,3,-3],[6,3,-1.5],[12,3,0],[135,3,0]]
        let car=driveway(points,at:3,model:.vector)
        let street=try #require(car.onSite)
        let remaining=street.end-car.distance,half=car.dimensions/2
        let footprint=DrivewayYield.mergeSpace(car,remaining:remaining,point:[12,3,0],axis:[1,0],half:half,available:30)
        #expect(footprint.setback>half.x+3.86 && footprint.tail>half.x)
        let held=car.sampleVehicle(remaining-footprint.setback)
        #expect(held.z < -3.65)
        var truck=through(1.2)
        truck.model = .tractorTrailer
        let approaching=driveway(points,at:2,model:.vector)
        let cars=[truck,approaching]
        let policy=DrivewayYield(cars,snapshot:StreetOccupancy(cars))
        let limit=try #require(policy.limits[1])
        #expect(limit>=0 && approaching.sampleVehicle(limit).z < -3.65)
        #expect(policy.limits[65]==nil)
    }
    @Test func singleGateCanDrainPastAStoppedCallerOnTheOppositeCarriageway()throws {
        var net=LaneTopology()
        net.runs=[Corridor(road:1,start:0,end:210,length:210,lo:0,hi:210,from:0,to:1,lanes:0..<2)]
        for (i,z) in [Float(0),-3.3].enumerated() {
            net.lanes.append(.init(corridor:0,road:1,number:i,sign:i==0 ? 1:-1,offset:z,
                                   limit:15,allowed:.all,change:true,role:.drive))
        }
        var exit=driveway([[-11,3,-40],[-11,3,-9.8],[-11,3,-4],[-9,3,-1.5],[-6,3,-0.5],
                           [0,3,0],[135,3,0]],at:1,model:.solace)
        exit.guide?.access?[0].singleGate=true
        exit.wait=12
        func observe(_ x:Float,speed:Float=0,withQueue:Bool=false)->DrivewayYield {
            var caller=through(-x,speed:speed)
            caller.route=caller.route.map{V3(-$0.x,$0.y,-3.3)}
            let start=caller.distance+(caller.dimensions.x+exit.dimensions.x)/2+3.25
            caller.guide?.access=[AccessRun(lot:169,start:start,end:start+32,limit:3.1,singleGate:true)]
            var cars=[exit,caller]
            if withQueue {
                var behind=through(-2.9)
                behind.driver?.id=66
                behind.route=caller.route
                cars.append(behind)
            }
            return DrivewayYield(cars,snapshot:StreetOccupancy(cars),lanes:net)
        }
        // The end of the exit spline reaches the far lane downstream of
        // the crossing. The stationary caller is clear of the whole curve.
        let clear=observe(1.2)
        #expect((clear.limit(for:65) ?? 1)<0.01)
        #expect(clear.limit(for:1)==nil)
        #expect(observe(-11).limit(for:1) != nil)
        #expect(observe(1.2,speed:4).limit(for:1) != nil)
        let upstream=observe(-4.8,withQueue:true)
        let left=try #require(upstream.limit(for:1))
        #expect(left>0 && upstream.limit(for:66)==nil)
        exit.rate=left
        _=exit.advance(1)
        exit.rate=0
        let queue=observe(-3.6,withQueue:true)
        #expect(queue.limit(for:1)==nil)
        #expect(queue.limit(for:66)==0 && queue.yieldingTo(for:66)==1)
    }

    @Test func aCarCanJoinAStandingQueueOnlyWhenBothEndsFit()throws {
        var exit=waiting()
        exit.model = .solace
        exit.distance=20-exit.dimensions.x*0.5-3.86
        exit.progress=exit.distance/17
        exit.wait=12
        func allowance(_ front:Move,rear:Move?=nil)->Float? {
            var cars=[exit,front]
            if let rear {cars.append(rear)}
            return DrivewayYield(cars,snapshot:StreetOccupancy(cars)).limit(for:1)
        }
        let lead=through(5.5)
        let room=try #require(allowance(lead))
        #expect(room>4 && room<5)
        #expect((allowance(through(4.8)) ?? 1)<0.01)
        #expect((allowance(through(5.5,speed:2)) ?? 1)<0.01)
        var rear=through(-12,speed:12)
        rear.driver?.id=66
        #expect((allowance(lead,rear:rear) ?? 1)<0.01)
        exit.rate=room
        _=exit.advance(1)
        exit.rate=0;exit.wait=0
        #expect((allowance(lead) ?? 1)<0.01)
        #expect(allowance(through(15))==nil)
    }

    @Test func aStationaryCallerAtAnotherDoorDoesNotTrapACrossingCar()throws {
        var net=LaneTopology()
        net.runs=[Corridor(road:1,start:0,end:210,length:210,lo:0,hi:210,from:0,to:1,lanes:0..<4)]
        for (i,z) in [Float(0),-3.4,-8.7,-12.1].enumerated() {
            net.lanes.append(.init(corridor:0,road:1,number:i,sign:i<2 ? 1:-1,offset:z,
                                   limit:15,allowed:.all,change:true,role:.drive))
        }
        var exit=driveway([[-6,3,-36],[-5.8,3,-8.6],[-5.6,3,-7.5],[-5.1,3,-5.5],[-4.4,3,-3.6],
                           [-3.4,3,-2],[-2,3,-0.6],[0,3,0],[135,3,0]],at:2,model:.solace)
        exit.guide?.access?[0].singleGate=true
        exit.wait=10
        var owner=waiting(2)
        owner.guide?.access=[AccessRun(lot:200,start:0,end:owner.length,limit:3,singleGate:true)]
        owner.route=owner.route.map{$0+V3(0,0,25)}
        func rules(_ x:Float,speed:Float=0,reverse:Bool=false)->DrivewayYield {
            var caller=through(x,speed:speed)
            caller.model = .citrine
            let start=caller.distance+(caller.dimensions.x+owner.dimensions.x)/2+3.25
            caller.guide?.access=[AccessRun(lot:200,start:start,end:start+32,limit:3.1,singleGate:true)]
            let cars=reverse ? [caller,owner,exit]:[exit,owner,caller]
            return DrivewayYield(cars,snapshot:StreetOccupancy(cars),lanes:net)
        }
        // The first vehicle has already crossed the opposing lanes. The
        // caller waits on the receiving side, outside the remaining spline.
        let clear=rules(-8.3)
        #expect((clear.limit(for:65) ?? 1)<0.01)
        #expect(clear.limit(for:1)==nil)
        #expect(rules(-8.3,reverse:true).limits==clear.limits)
        #expect(rules(-8.3,speed:4).limit(for:1)==0)
        #expect(rules(-3.1).limit(for:1)==0)
    }

    @Test func aBlockedExitDoesNotLockAnotherClearExit() {
        var first=waiting(1),second=waiting(2)
        first.wait=95
        second.wait=50
        second.route=second.route.map{$0+V3(4.5,0,0)}
        second.guide?.access?[0].lot=200
        let street=through(-4)
        for cars in [[first,second,street],[second,street,first]] {
            let policy=DrivewayYield(cars,snapshot:StreetOccupancy(cars))
            #expect(policy.limit(for:1) != nil)
            #expect(policy.limit(for:2)==nil)
        }
    }

    @Test func drivewayCrossingAnotherLaneHoldsOutsideTheFirstLiveLane()throws {
        for sign in [-1,1] {
            for side:Float in [-1,1] {
                var net=LaneTopology()
                net.runs=[Corridor(road:1,start:0,end:210,length:210,lo:0,hi:210,from:0,to:1,lanes:0..<3)]
                for (i,z) in [Float(0),3.5*side,-6.5*side].enumerated() {
                    net.lanes.append(.init(corridor:0,road:1,number:i,sign:sign,offset:z*Float(sign),
                                           limit:15,allowed:.all,change:true,role:i==1 ? .bus:.drive))
                }
                let exit=driveway([[0,3,28*side],[0,3,9.1*side],[0,3,3*side],[0,3,0],[135,3,0]],at:1,model:.solace)
                var bus=through(0)
                bus.route=bus.route.map{$0+V3(0,0,3.5*side)}
                let cars=[exit,bus],field=StreetOccupancy(cars)
                let policy=DrivewayYield(cars,snapshot:field,lanes:net)
                let stop=try #require(policy.limit(for:1))
                #expect(stop>0 && policy.limit(for:65)==nil)
                #expect(exit.sampleVehicle(stop).z*side >= 3.5+exit.dimensions.x/2+1.65)
                let flipped=[bus,exit]
                #expect(DrivewayYield(flipped,snapshot:StreetOccupancy(flipped),lanes:net).limits==policy.limits)
                // Leave the other carriageway free. An inactive strip on
                // the service side is not an additional live traffic lane.
                net.lanes[1].role = .parking
                #expect(DrivewayYield(cars,snapshot:field,lanes:net).limits.isEmpty)
            }
        }
    }
}
extension CurbYieldTests {
    @Test func drivewayYieldsToTheWholeWeavingGroupBeforeReservingTheNextGap(){
        var van=waiting()
        van.wait=26
        var trailer=through(-12.42)
        trailer.kind=1;trailer.model = .tractorTrailer
        var bot=through(-7.35)
        bot.driver?.id=66;bot.model = .deliveryBot
        bot.route=bot.route.map{$0+V3(0,0,1.42)}
        var following=through(-24.7)
        following.driver?.id=67
        let cars=[trailer,bot,following,van]
        let field=StreetOccupancy(cars)
        #expect(field.leader(0).id==66)
        let control=DrivewayYield(cars,snapshot:field)
        // The short vehicle could brake in isolation, but would trap the
        // trailer already occupying the exit. Only the next car should stop.
        #expect(control.limits[1]==0)
        #expect(control.limits[66]==nil && control.limits[65]==nil)
        #expect(control.yielding[67]==1)
        let shuffled=[van,following,trailer,bot]
        #expect(DrivewayYield(shuffled,snapshot:StreetOccupancy(shuffled)).limits==control.limits)
        // Moving the same vehicles across hash cell boundaries must not
        // silently hide the next driver, including at negative coordinates.
        for dx:Float in [-60.05,-39.95,-21,0,5.4,12,19.97,79.9] {
            let moved=shuffled.map{car -> Move in
                var m=car
                m.route=m.route.map{$0+V3(dx,0,20.1)}
                return m
            }
            let other=DrivewayYield(moved,snapshot:StreetOccupancy(moved))
            #expect(other.yielding==control.yielding && other.limits[1]==0)
        }
        let next=[following,van]
        #expect(DrivewayYield(next,snapshot:StreetOccupancy(next)).limits[1]==nil)
    }
}
