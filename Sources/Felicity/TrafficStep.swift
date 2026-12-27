import Foundation
import simd

extension Move {
    struct StepFlags {
        let wet:Float
        let hasRules:Bool
        let hasWear:Bool
        let hasSnow:Bool
        let hasHarbor:Bool
        let hasAccidents:Bool
        let hasLift:Bool
        let hasIncidents:Bool
        let frontage:FrontageHazards?
    }
    struct StepOutcome {
        static let observeShoulder:UInt8 = 1 << 0
        static let fireDischarge:UInt8   = 1 << 1
        static let hireTransition:UInt8  = 1 << 2
        static let dropoffCab:UInt8      = 1 << 3
        static let dockCargo:UInt8       = 1 << 4
        static let tollPaid:UInt8        = 1 << 5
        static let reached:UInt8         = 1 << 6
        static let checkDespawn:UInt8    = 1 << 7

        var events:UInt8 = 0
        var deliveryStop=false
        var countOnRoad=false
        var road=0
        var rate:Float=0
        var driverID=0
        var priorFee=0
        var wasDwell:Float=0
    }
    @inline(__always) mutating func prepareStep(serial:inout Int) {
        if driver==nil {driver=DriverState(id:serial);serial+=1}
        let idx=cursor-1
        if idx>=0 && idx<alignment.count {road=alignment[idx]}
    }
    /// MOBIL-style benefit score. Front and rear gaps are checked on a simultaneous
    /// snapshot. An excursion must fit before the next compulsory turn.
    mutating func passSlowQueue(index:Int,graph:borrowing StreetGraph,town tPtr:UnsafePointer<Town>,near:borrowing StreetOccupancy,
                                leader:StreetOccupancy.Leader,time:Float,claims:inout [V3]) {
        // A trailer can already be on the receiving segment while its
        // rear still owns the box. Starting a discretionary pass now can
        // strand the trailer across every approach behind a stopped queue.
        guard let state=driver?.read({($0.pointee.weave==nil && !$0.pointee.granted,$0.pointee.nextChoice,$0.pointee.leg,$0.pointee.id)}),
              state.0,state.1<=time,
              let segCount=guide?.segments.count,state.2>=0 && state.2<segCount,
              let old=currentLane,
              graph.lanes.lanes.indices.contains(old),!roadUser.isRail,kind<3 else{return}
        let segment=guide!.segments[state.2]
        guard segment.entry==segment.exit || distance>segment.shiftEnd+5 else{return}
        // Let the tail clear the junction and settle on its receiving
        // lane before looking for another lane on a short city block.
        guard state.2==0 || distance-segment.start>=max(8,dimensions.x) else{return}
        driver!.nextChoice=time+0.65+hashF(state.3)
        let a=graph.lanes.lanes[old],run=graph.lanes.runs[a.corridor]
        let normal=min(cruise,graph.lanes.speed(a,control:tPtr.pointee.rules[a.road]))
        guard leader.speed+1<normal,leader.gap<29,!leader.driveway else{return}
        let remaining=segment.end-distance
        guard remaining>68 else{return}
        var profile=TravelProfile(user:roadUser,stock:model)
        if tPtr.pointee.hasAccidents {profile.avoidLanes=tPtr.pointee.blockedLanes}
        let oldDensity=near.laneDensity(old)
        var choice:LaneExcursion?,gain:Float=1.85
        for candidate in run.lanes {
            let b=graph.lanes.lanes[candidate]
            guard abs(b.number-a.number)==1,b.sign==a.sign else{continue}
            if tPtr.pointee.frontageIncidents != nil,
               graph.policies(tPtr.pointee).incidents.slow.contains(candidate) {continue}
            guard graph.lanes.canChange(from:old,to:candidate,meters:remaining*0.5,
                      profile:profile,rules:tPtr.pointee.rules,closed:[]) else{continue}
            let lateral=(b.offset-a.offset)*Float(a.sign)
            guard abs(lateral)<4.4 && near.available(index,lateral:lateral,reservations:claims) else{continue}
            if near.kerb != nil,near.blockedPassage(self,lateral:lateral,ahead:remaining) != nil {continue}
            let front=near.leader(index,lateral:lateral)
            let target=min(cruise,graph.lanes.speed(b,control:tPtr.pointee.rules[b.road]))
            let benefit=min(target,front.speed+front.gap/2)-min(normal,leader.speed+leader.gap/2)
            let score=benefit+Float(oldDensity-near.laneDensity(candidate))*0.3
            if score>gain {
                let span=min(remaining/3.5,clamp(rate*2.1,17,32))
                // If the original lane fills up while we are moving out,
                // we must still be able to stop before the return taper.
                let stop=followingModel().horizon(rate)-20
                // Leave a vehicle length and a standing gap to stagger
                // the return. Two vehicles leaving the same short block
                // must not both exhaust their room beside one another.
                let needed=max(span*3.7,2*span+stop)
                guard needed+dimensions.x+2+6<=remaining else{continue}
                gain=score
                choice=LaneExcursion(lane:candidate,lateral:lateral,enter:distance,until:distance+needed,run:span)
            }
        }
        if let choice {
            claims.append(position+xyz(perp(dir)*choice.lateral,0))
            driver!.modify { d in d.weave=choice;d.changes+=1 }
        }
    }

    mutating func stepTick(
        _ dt:Float,index i:Int,graph g:borrowing StreetGraph,town tPtr:UnsafePointer<Town>,
        field:borrowing StreetOccupancy,flags:StepFlags,
        verdict:IntersectionArbiter.RequestState?,mergeTarget:Float,
        curb:borrowing DrivewayYield,hasCurbYielding:Bool,hasCurbLimits:Bool,
        control:TrafficOptions,time:Float,
        wearTable:UnsafeBufferPointer<Float>,
        reservations:inout [V3],counters c:inout FlowCounters
    )->StepOutcome {
        let (driverID,hasWeave,hasRoadHabits,priorChanges,priorFee,wasDwell,oldStopIndex)=driver!.read { d in
            (d.pointee.id,d.pointee.weave != nil,d.pointee.roadHabits != nil,d.pointee.changes,d.pointee.feePaid,d.pointee.dwell,d.pointee.stopIndex)
        }
        let onRoad=travelsOnRoad
        if field.kerb != nil,hasWeave,onRoad {abandonBlockedPass(i,field,claims:&reservations)}
        let returnHold=hasWeave && onRoad ? planReturn(i,field):nil
        let newYielding:Int?=hasCurbYielding ? curb.yieldingTo(for:driverID):nil
        let curbLimit:Float?=hasCurbLimits ? curb.limit(for:driverID):nil

        let nonGround = !onRoad
        let human=kind==4
        let user=roadUser
        let heavy=heavyOnRoad
        let desiredCruise=user.isRail ? cruise*1.65:cruise
        var speedLimit:Float
        var posted:Float?
        var constraint:RoadPace.Reason = .paceCruise
        if nonGround || human || (kind==9 && currentLane==nil) {speedLimit=cruise}
        else if let key=currentLane,g.lanes.lanes.indices.contains(key) {
            let l=g.lanes.lanes[key]
            road=l.road
            let sign=g.lanes.speed(l,control:flags.hasRules ? tPtr.pointee.rules[road]:nil)
            posted=sign==Float(PostedLimit.unlimited)/3.6 ? nil:sign
            if sign<=desiredCruise {constraint = .pacePosted}
            let legal=min(desiredCruise,sign)
            // Vehicles committed before the cordon was installed must be
            // allowed to clear it. New trips avoid the affected kerb lane.
            if let notice=flags.frontage,notice.slow.contains(key) {
                speedLimit=min(legal,user == .rescue ? 8.33:notice.blocked.contains(key) ? 2.78:5.56)
                if speedLimit<legal {constraint = .incidentQueue}
            }else{speedLimit=legal}
        }else {
            let category=g.styles[road]?.kind
            let sign=Float(PostedLimit.value(0,category:category,control:flags.hasRules ? tPtr.pointee.rules[road]:nil,
                                           template:category.flatMap{g.lanes.speedDefaults?[$0]}))/3.6
            if activeAccess()==nil {
                posted=sign==Float(PostedLimit.unlimited)/3.6 ? nil:sign
                if sign<=desiredCruise {constraint = .pacePosted}
            }
            speedLimit=min(desiredCruise,sign)
        }
        let wear:Float
        if !wearTable.isEmpty {
            wear=(road>=0 && road<wearTable.count) ? wearTable[road]:0
        } else {
            wear=flags.hasWear ? tPtr.pointee.wear[road,default:0]:0
        }
        let ice:Float=flags.hasSnow ? tPtr.pointee.roadIce(road):0
        let condition:Float = nonGround ? 1:RoadPace.condition(wear:wear,wet:flags.wet,ice:ice)
        // Only the posted sign is subject to driver error. Physical,
        // weather, vehicle and right-of-way constraints remain independent.
        var factor:Float=1
        if kind != 9,posted != nil,condition>0.98,ice==0,flags.wet<0.1,constraint != .incidentQueue {
            factor=postedSpeedFactor(driverID:driverID,share:control.speedBiasShare)
            if let posted,factor>1,posted<desiredCruise {
                speedLimit=min(desiredCruise,posted*factor)
                constraint = .paceBias
            }
        }
        let motion=followingModel(condition:condition)
        let brake=motion.brake
        let following=kind<=2 && !user.isRail && driver?.borrowed==nil ? motion:nil
        var front=onRoad ? field.drivingLeader(i,for:self,weaving:hasWeave,following:following):StreetOccupancy.Leader()
        var obstacle:StreetOccupancy.Leader?
        if field.kerb != nil,onRoad,!hasWeave,driver?.borrowed==nil,kind<3 {
            obstacle=field.kerbOnTaper(self,i,front:&front)
        }
        if front.gap<29 && !hasWeave && driver?.borrowed==nil {
            if obstacle != nil || (front.id ?? 0)<0 {
                let blocker=obstacle ?? front
                if blocker.gap<26 && blocker.gap > -1.4 && kind != 4 {
                    clearKerb(index:i,graph:g,town:tPtr.pointee,near:field,front:blocker,reservations:&reservations)
                }
            } else if control.laneChoice {
                if hasRoadHabits && front.gap>=14 && front.speed<9.5 && rate<=17 && kind==0 && roadUser == .privateCar {
                    takeShoulder(index:i,graph:g,town:tPtr.pointee,near:field,front:front,reservations:&reservations)
                }
                passSlowQueue(index:i,graph:g,town:tPtr,near:field,leader:front,time:time,claims:&reservations)
            }
            let newChanges=driver!.changes
            if newChanges != priorChanges {c.laneChanges+=newChanges-priorChanges}
        }
        if condition<0.99 && constraint != .incidentQueue && constraint != .paceBias {constraint = .paceConditions}
        var pace=RoadPace(posted:posted,target:speedLimit*condition,reason:constraint)
        if let model {pace.limit(model.topSpeed/3.6,.paceCruise)}
        if let following {
            let bound=speedForUpcomingLimit(following,lanes:g.lanes,rules:tPtr.pointee.rules,condition:condition,factor:factor,desired:pace.target)
            pace.limit(bound,.paceAhead)
        }
        if let operation {pace.limit(operation.maximum(cursor,progress),.paceBend)}
        pace.limit(mergeTarget,.paceMerge)
        if let loan=driver?.borrowed {
            pace.limit(distance<loan.settled ? 5.4:distance<loan.bar ? 7.5:4.6,.paceMerge)
        }
        let hasAccess=guide?.access != nil
        let (hasParking,weave,jointYaw,prevGranted,isStreetGroup,prevFootOffset)=driver!.read { d in
            (d.pointee.parking != nil,d.pointee.weave,d.pointee.joint?.yaw,d.pointee.granted,d.pointee.street?.isGroup==true,d.pointee.footOffset)
        }
        if hasAccess {
            var limit=pace.target
            regulateDriveway(&limit,braking:condition*(heavy ? 2.14:2.72))
            pace.limit(limit,.paceAccess)
        }
        else if hasParking {
            pace.limit(sqrt(2.25+4*max(0,length-distance-12)),.paceAccess)
            if let merge=guide?.segments.first?.start,merge>distance {pace.limit(3.6,.paceAccess)}
        }
        var maxStep=Float.infinity
        let acceleration:Float=operation?.acceleration ?? (human ? 1.3:heavy ? 1.4:2.6)
        let gap:Float=human ? 0.38:heavy ? 1.85:1.25
        let headway:Float=human ? 0.5:heavy ? 1.55:1.11
        let oldRate=rate
        let coupling=RoadCoupling(model)
        let chassis=coupling?.rig(self)
        let turn=upcomingTurn
        if let turn,let following,turn.station>distance {
            let room=max(0,turn.station-distance-0.6*turn.speed)
            pace.limit(following.approachSpeed(room:room,target:turn.speed),.paceBend)
        }
        var turnLimit=pace.target
        let cusp=turn.flatMap{regulateTurn($0,speed:&turnLimit,brake:brake)}
        pace.limit(turnLimit,.paceBend)
        let shiftAt=hasAccess ? kerbShift:nil
        if let shiftAt {maxStep=min(maxStep,max(0,shiftAt-distance))}
        let isRev=(hasAccess || turn != nil) && isReversing()
        let prevPos:V3
        let prevDir:V2
        if let chassis {
            prevPos=chassis.center
            prevDir=chassis.axis
        } else if weave==nil && !hasAccess && !isRev {
            prevPos=field.members[i].position
            prevDir=field.members[i].heading
        } else {
            let (pos,d)=poseSnapshot()
            prevPos=pos
            prevDir=isRev ? -d:d
        }
        let initialYaw=jointYaw ?? (chassis.flatMap{coupling?.initial(self,$0)} ?? 0)
        if let w=weave,w.shoulder==true || w.avoidance==true {
            pace.limit(w.shoulder==true ? 12.5:8.3,.paceMerge)
        }else if let w=weave,let back=w.returnRun,w.returningEarly != true {
            pace.limit(back*0.35,.paceMerge)
        }
        if let gap=returnHold {
            maxStep=min(maxStep,gap)
            pace.limit(following?.approachSpeed(room:gap) ?? sqrt(2*brake*gap),.paceMerge)
        }
        if let curbLimit {
            let approach=following?.approachSpeed(room:curbLimit) ?? .infinity
            pace.limit(min(approach,sqrt(2*min(2.25,brake)*curbLimit)),.priorityQueue)
            if newYielding != nil {pace.limit(curbLimit/1.28,.priorityQueue)}
            maxStep=min(maxStep,curbLimit)
        }
        if flags.hasHarbor,let gap=tPtr.pointee.boomLimit(self,brake:brake){
            pace.limit(sqrt(2*brake*gap),.spanQueue);maxStep=min(maxStep,gap)
        }
        var updatedFootOffset:Float?=nil
        var hasUpdatedFootOffset=false
        var clampAccZero=false
        if !nonGround {
            let onFoot=field.members[i].pedestrian
            if onFoot {
                let target=field.lateralAvoidance(i)*(isStreetGroup ? 0.23:1)
                updatedFootOffset=mixF(prevFootOffset ?? target,target,1-exp(-dt*5.1))
                hasUpdatedFootOffset=true
            }
            if front.gap.isFinite {
                let v=front.speed
                let reserve:Float=front.obstacleLength>0 && weave==nil && front.gap>=5.8 ? 6.9:0
                let free=max(0,front.gap-gap-reserve)
                let next=following?.followingSpeed(room:free,leader:v) ??
                    min(sqrt(max(0,v*v+2*brake*free)),free/headway+0.1*v)
                if onFoot && (prevGranted || wait>1.5) {
                    let threshold:Float=prevGranted ? 1.5:6
                    let flow:Float=front.gap < -0.1 && wait<threshold ? 0:0.48
                    let cap=pace.target*flow
                    maxStep=min(maxStep,max(free,dt*cap))
                    pace.limit(max(next,cap),.paceFollowing)
                } else {
                    // A moving vehicle can first come into view from the
                    // side, already inside the desired standstill gap.
                    // Match at most one step of its forward motion, while
                    // keeping a physical gap even if it stops this tick.
                    var room=free
                    if following != nil,v>0.3,front.obstacleLength==0 {
                        let moving=min(v*min(dt,0.1),front.gap-gap*0.5)
                        room=max(room,moving)
                    }
                    maxStep=min(maxStep,room)
                    pace.limit(next,.paceFollowing)
                }
            }
            if let result=verdict {
                let stop=max(0,result.stopDistance)
                if stop.isFinite {
                    let limit=following?.approachSpeed(room:stop) ?? sqrt(2*brake*stop)
                    pace.limit(min(limit,stop/max(0.1,dt)),result.red ? .signalQueue:.priorityQueue)
                    maxStep=min(maxStep,stop)
                    if stop<1 && rate<0.3 {
                        if result.red {c.redWait+=1}else{c.priorityWait+=1}
                    }
                }
                pace.limit(result.turnSpeed,.paceBend)
            }
            if flags.hasAccidents,let events=tPtr.pointee.accidents {
                for hit in events where hit.road==road {
                    if let gap=hit.obstructs(self) {
                        let free=max(0,gap-1)
                        maxStep=min(maxStep,free);pace.limit(sqrt(2*brake*free),.incidentQueue)
                        if free==0 {clampAccZero=true}
                    }
                }
            }
            if (flags.hasLift && tPtr.pointee.lift[road]==true && (!flags.hasHarbor || tPtr.pointee.harbor?.span(road)==nil)) ||
               (flags.hasIncidents && tPtr.pointee.incidents[road] != nil && user != .rescue && !human) {
                pace.limit(0,flags.hasLift && tPtr.pointee.lift[road]==true ? .spanQueue:.incidentQueue)
            }
        }
        let dims=dimensions
        let segCount=guide?.segments.count ?? 0
        let gateCount=guide?.gates.count ?? 0
        var clearWeave=false
        let priorAxis=driver!.read{$0.pointee.steeringAxis}
        driver!.modify { d in
            d.yieldingAtKerb=newYielding
            d.previousPosition=prevPos
            d.previousDir=priorAxis ?? prevDir
            if let result=verdict,!nonGround {
                d.granted=result.granted;d.stageStop=result.stageStop;d.stopped=result.stopped
                if result.granted {d.through=result.through}
                else if d.through.map({$0>d.gate})==true {d.through=nil}
            }
            if clampAccZero {d.acceleration=min(0,d.acceleration)}
            if hasUpdatedFootOffset {d.footOffset=updatedFootOffset}
            if (!stops.isEmpty || d.dwell>0) &&
               (d.hire != nil || d.street?.roundTrip==true || line>0 || d.emptyReturn==true || d.cargoID != nil || d.taskID != nil || d.deliveryID != nil || d.cab != nil) {
                if d.dwell>0 {
                    d.dwell=max(0,d.dwell-dt);pace.target=0;pace.reason = .paceDwell;maxStep=0
                } else if let stop=stops.min() {
                    if stopMetres?.count != stops.count {
                        var stations=[Float](),at:Float=0
                        for j in 1..<route.count {
                            at+=simd_distance(route[j-1],route[j])
                            if stops.contains(j){stations.append(at)}
                        }
                        stopMetres=stations
                    }
                    let remaining=(stopMetres?.first ?? distance)-distance
                    if remaining<0.21 {
                        stops.remove(stop)
                        if stopMetres?.isEmpty==false {stopMetres?.removeFirst()}
                        d.stopIndex+=1
                        let sIdx=d.stopIndex
                        if d.cab != nil {
                            d.riders=sIdx==1 ? 1:0
                            d.dwell=sIdx==1 ? 2.9:2.16
                        }
                        else if let service=d.departure {
                            d.riders=service.aboard(after:sIdx)
                            d.dwell=kind==3 ? 4.5:kind==2 ? 2.7:1.4
                        }
                        else if d.hire != nil {d.dwell=sIdx==1 ? 1.84:1.35}
                        else if let visit=d.street,visit.roundTrip {d.dwell=visit.journey == .outing ? 18.5:3.2}
                        else if d.cargoID != nil {d.dwell=6.87}
                        else if let work=d.assignment {
                            d.dwell=work.handler == .fireEngine ? (model ?? .fireTender).suppression.seconds:clamp(work.seconds/78,1.5,15)
                        }
                        else if d.deliveryID != nil {d.dwell=sIdx >= (d.unloading ?? 1) ? (heavy ? 5.8:3.1):1.6}
                        else{d.dwell=kind==3 ? 4.5:kind==2 ? 2.7:1.4}
                        pace.target=0;pace.reason = .paceDwell;maxStep=0
                    } else {
                        maxStep=min(maxStep,max(0,remaining-0.046))
                        let stopping=following?.approachSpeed(room:max(0,remaining-0.14)) ?? sqrt(2*brake*remaining)
                        pace.limit(stopping,.paceStop)
                    }
                }
            }
            if let pause=d.gearPause {
                d.gearPause=pause>dt+0.0001 ? pause-dt:nil
                d.acceleration=0;pace.target=0;pace.reason = .paceShift;maxStep=0
            }
            // Let the jerk limiter track a changing braking curve without
            // alternating between maximum braking and acceleration.
            let speed=pace.target
            let tracking=pace.reason == .paceFollowing || pace.reason == .paceAhead || pace.reason == .paceStop ||
                         pace.reason == .paceBend && turn != nil ||
                         pace.reason == .signalQueue || pace.reason == .priorityQueue ||
                         pace.reason == .paceMerge && returnHold != nil
            let preparingMerge=pace.reason == .paceMerge && speed==mergeTarget && returnHold==nil
            let response:Float=preparingMerge ? 1.35:following != nil && tracking ? (heavy ? 0.5:0.38):0.15
            let desired=clamp((speed-rate)/max(response,dt),-2.1*brake,acceleration)
            let change=dt*(heavy ? 2.6:5.5)
            let prevAcc=d.acceleration
            // New conflicts can appear inside the normal stopping distance.
            // Apply the brake promptly, before the hard position bound has
            // to absorb the remaining speed in a single step.
            let urgent=following != nil && tracking && desired < -brake
            let apply=urgent ? max(change,dt*9):change
            let newAcc=clamp(desired,prevAcc-apply,prevAcc+change)
            d.acceleration=newAcc
            var predicted=max(0,rate+dt*newAcc)
            // Release the brake on reaching a new cruising speed. Do not
            // let residual deceleration turn a lower sign into a stop.
            if predicted<speed && rate>=speed &&
               (hasAccess || (following != nil && (pace.freeFlow || pace.reason == .paceConditions))) {
                predicted=speed
                d.acceleration=(speed-rate)/dt
            }
            if let turn,distance+dt*max(0,predicted)>=turn.station {
                predicted=min(speed,predicted,turn.speed)
                if speed>0 && predicted<=0 && rate>=speed {predicted=speed;d.acceleration=0}
            }
            rate=clamp(predicted,0,max(0,min(maxStep/dt,max(oldRate,speed))))
            d.braking=rate<oldRate-0.08 || (rate<0.1 && !human)
            d.side=0
            if d.gate>=0 && d.gate<gateCount {
                let gate=guide!.gates[d.gate]
                if gate.line-distance<24 {
                    d.side=gate.turn == .leftTurn || gate.turn == .turnAround ? -1:gate.turn == .rightTurn ? 1:0
                }
            }
            if let w=weave {
                if w.until<=distance {clearWeave=true}
                else if w.fraction(at:distance)<1 {
                    d.side = (w.lateral>0)==(w.returningEarly != true && distance<w.enter+w.run) ? 1:-1
                }
            }
            wait=rate<0.3 && d.dwell==0 ? wait+dt:0
            if wait>0 {c.queueMeterSeconds+=Double(dt*dims.x)}
            d.wheelAngle=(d.wheelAngle+(isRev ? -dt:dt)*rate/0.35).truncatingRemainder(dividingBy:2*Float.pi)
        }
        let before=distance
        let arrived=advance(dt,stopAt:cusp)
        if let cusp,cursor>cusp {
            let excess=max(0,dt*rate-(distance-before))
            rate=0
            driver!.modify { d in
                d.wheelAngle-=(isRev ? -excess:excess)/0.35
                d.gearPause=0.4;d.acceleration=0;d.braking=true
            }
        }
        if let shiftAt,distance>=shiftAt-0.0001 {
            distance=max(distance,shiftAt)
            rate=0
            driver!.modify {d in d.gearPause=0.39;d.acceleration=0;d.braking=true}
        }
        let updatedRig=coupling?.rig(self)
        if onRoad && kind<=2 && !user.isRail {
            if driver!.read({$0.pointee.gearPause != nil}) {pace.target=0;pace.reason = .paceShift}
            driver!.pace=pace
            let axis=Self.steeredAxis(from:priorAxis ?? prevDir,toward:updatedRig?.axis ?? heading,dt:dt,heavy:heavy)
            if axis != nil || priorAxis != nil {driver!.modify{$0.steeringAxis=axis}}
        }
        let newJoint:JointHistory?=(coupling != nil && chassis != nil) ? coupling!.advance(chassis!,updatedRig!,old:initialYaw):nil
        let releaseLoan=driver?.borrowed.map{distance >= $0.exit+dims.x*0.5} ?? false
        let needsPostMut=driver!.read { d -> Bool in
            if newJoint != nil || clearWeave || releaseLoan {return true}
            if d.pointee.leg+1<segCount && distance>=guide!.segments[d.pointee.leg+1].start {return true}
            if d.pointee.gate>=0 && d.pointee.gate<gateCount {
                let gIdx=d.pointee.gate
                let gate=guide!.gates[gIdx]
                let release=min(gate.exit+dims.x*0.5,gIdx+1<gateCount ? guide!.gates[gIdx+1].line-dims.x*0.5:guide!.distance)
                if distance+0.01>=max(gate.line,release) {return true}
            }
            if let w=d.pointee.weave,w.shoulder==true,d.pointee.roadHabits?.recorded==false,w.fraction(at:distance)>0.78 {return true}
            return false
        }
        var events:UInt8=0
        if needsPostMut {
            driver!.modify { d in
                if let newJoint {d.joint=newJoint}
                if clearWeave {d.weave=nil}
                if releaseLoan {d.borrowed=nil}
                if segCount>0 || gateCount>0 {
                    while d.leg+1<segCount && distance>=guide!.segments[d.leg+1].start {d.leg+=1}
                    while d.gate>=0 && d.gate<gateCount {
                        let gIdx=d.gate
                        let gate=guide!.gates[gIdx]
                        let release=min(gate.exit+dims.x*0.5,gIdx+1<gateCount ? guide!.gates[gIdx+1].line-dims.x*0.5:guide!.distance)
                        if distance+0.01<max(gate.line,release) {break}
                        if gate.fee>0 {d.feePaid+=gate.fee}
                        d.gate+=1;d.granted=false;d.stageStop=nil;d.stopped=0;c.passed+=1
                        if let end=d.through,d.gate>end {d.through=nil}
                    }
                }
                if let w=d.weave,w.shoulder==true,d.roadHabits?.recorded==false,w.fraction(at:distance)>0.78 {
                    d.roadHabits?.recorded=true
                    events |= StepOutcome.observeShoulder
                }
            }
        }
        var deliveryStop=false
        driver!.read { d in
            if wasDwell>d.pointee.dwell,d.pointee.assignment?.handler == .fireEngine,d.pointee.taskID != nil,model != nil {
                events |= StepOutcome.fireDischarge
            }
            if d.pointee.hire != nil && d.pointee.stopIndex != oldStopIndex {
                events |= StepOutcome.hireTransition
            }
            deliveryStop=d.pointee.deliveryID != nil && d.pointee.stopIndex>oldStopIndex
            if d.pointee.cab != nil && d.pointee.stopIndex>=2 && d.pointee.passengerID != nil {
                events |= StepOutcome.dropoffCab
            }
            if d.pointee.cargoID != nil && d.pointee.stopIndex>=1 {
                events |= StepOutcome.dockCargo
            }
            if d.pointee.feePaid>priorFee && d.pointee.cab==nil && !(control.tollExempt && user == .rescue) {
                events |= StepOutcome.tollPaid
            }
            if arrived {
                events |= StepOutcome.reached
            } else if control.despawn && wait>Float(control.maxWait) && d.pointee.taskID==nil && d.pointee.deliveryID==nil && line==0 {
                events |= StepOutcome.checkDespawn
            }
        }
        let countOnRoad=onRoad && kind != 4 && (!hasAccess || activeAccess()==nil)
        return StepOutcome(events:events,deliveryStop:deliveryStop,countOnRoad:countOnRoad,road:road,rate:rate,
                           driverID:driverID,priorFee:priorFee,wasDwell:wasDwell)
    }
}

extension Traffic {
    mutating func simulateStep(_ dt:Float,town t:inout Town,net g:borrowing StreetGraph,land:borrowing Land?=nil,recordCounts:Bool=true,wearTable:UnsafeBufferPointer<Float>=UnsafeBufferPointer(start:nil,count:0)) {
        if !g.lanes.tidal.isEmpty {updateReversals(g,town:&t)}
        let hasHarbor=t.hasHarbor
        if hasHarbor {t.sail(dt,land:land,traffic:running)}
        let now=simulationTime+Double(dt)
        exactClock=now;time=Float(now);phase+=dt
        if !g.roadGates.isEmpty && now >= (regional?.nextEntry ?? 0) {
            admitHighwayTraffic(g,town:t)
        }
        if recordCounts {counts.removeAll(keepingCapacity:true)}
        var c=meter
        let control=preferences
        c.seconds+=Double(dt)
        guard !running.isEmpty else{
            sampleDetectors(g.lanes,field:nil,before:now-Double(dt))
            queues=nil;counters=c;average=0;return
        }
        var serial=vehicleCursor
        if serial>Self.maxArchiveVehicleID-running.count {
            let needed=running.reduce(0){$0+($1.driver==nil ? 1:0)}
            guard serial<=Self.maxArchiveVehicleID-needed else{return}
        }
        for i in running.indices {
            running[i].prepareStep(serial:&serial)
            if running[i].kind<=2,running[i].rate>0,running[i].driver?.pace==nil,
               let spawned=running[i].driver?.spawnAt,spawned>=now-Double(dt)-0.00001 {
                running[i].matchEntrySpeed(g.lanes,town:t)
            }
        }
        nextVehicle=serial
        let borrowed=admitBorrowers(g.lanes,town:t,time:now)
        let field=StreetOccupancy(running,obstructions:obstructed)
        let merges=field.mergeTargets(running)
        let curb=DrivewayYield(running,snapshot:field,lanes:g.lanes){bus,cars,hold in
            g.watchPlatform(bus,near:cars,hold:hold)
        }
        for turn in curb.turns {running[turn.index].driver?.weave=turn.curve}
        sampleDetectors(g.lanes,field:field,before:now-Double(dt))
        let arbiter=IntersectionArbiter(vehicles:running,snapshot:field,graph:g.lanes,rules:t.rules,time:now,dt:dt,options:control,clocks:clocks,curbs:curb.limits,curbFilter:curb.limitFilter,borrowed:borrowed)
        let frontage=t.frontageIncidents==nil ? nil:g.policies(t).incidents
        if Int(now)>Int(now-Double(dt)){
            queues=TrafficQueues(running,field:field,decisions:arbiter,graph:g.lanes,town:t,frontage:frontage)
        }
        let flags=Move.StepFlags(
            wet:t.environment.wet,
            hasRules:!t.rules.isEmpty,
            hasWear:!t.wear.isEmpty,
            hasSnow:t.environment.snow>0,
            hasHarbor:hasHarbor,
            hasAccidents:t.hasAccidents,
            hasLift:!t.lift.isEmpty,
            hasIncidents:!t.incidents.isEmpty,
            frontage:frontage
        )
        let hasCurbYielding = !curb.yielding.isEmpty
        let hasCurbLimits = !curb.limits.isEmpty
        var reservations=[V3](),finished=[Move]()
        var total:Float=0
        var removedAny=false
        for i in running.indices {
            let out=withUnsafePointer(to: &t) { tPtr in
                running[i].stepTick(
                    dt,index:i,graph:g,town:tPtr,field:field,flags:flags,verdict:arbiter.verdicts[i],
                    mergeTarget:merges.isEmpty ? .infinity:merges[i],
                    curb:curb,hasCurbYielding:hasCurbYielding,hasCurbLimits:hasCurbLimits,
                    control:control,time:time,wearTable:wearTable,reservations:&reservations,counters:&c
                )
            }
            if out.deliveryStop,let state=running[i].driver {recordDrops(state,finished:false)}
            if out.events==0 {
                if recordCounts && out.countOnRoad {counts[out.road,default:0]+=1}
                total+=out.rate
                continue
            }
            if (out.events & Move.StepOutcome.observeShoulder) != 0 {
                observe(.shoulder,running[i],at:running[i].position,road:out.road,town:&t)
            }
            if (out.events & Move.StepOutcome.fireDischarge) != 0,
               let task=running[i].driver!.taskID,let model=running[i].model {
                t.discharge(task,model:model,was:out.wasDwell,remaining:running[i].driver!.dwell)
            }
            if (out.events & Move.StepOutcome.hireTransition) != 0,let q=running[i].driver!.hire {
                let newStopIndex=running[i].driver!.stopIndex
                if newStopIndex==1 {
                    guard t.beginRide(q.bike) else{
                        t.cancelRide(q.bike);resolve(running[i],interrupted:true)
                        running[i].rate = -1;removedAny=true;continue
                    }
                    running[i].kind=9;running[i].cruise=q.riding;running[i].driver!.street?.mode = .shared
                } else if newStopIndex==2 {
                    t.finishRide(q.bike)
                    running[i].kind=4;running[i].cruise=q.walking;running[i].driver!.street?.mode = .foot
                }
                running[i].driver!.footOffset=nil
            }
            if (out.events & Move.StepOutcome.dropoffCab) != 0 {
                // Hand the passenger back to the city at the kerb. Only the
                // empty cab continues to the stand, even across a reload.
                resolve(running[i],interrupted:false)
                running[i].driver!.passengerID=nil
            }
            if (out.events & Move.StepOutcome.dockCargo) != 0 {
                // Post the manifest once at the dock. The empty return leg
                // cannot invoice again or undo the delivery when rerouted.
                resolve(running[i],interrupted:false)
                running[i].driver!.cargoID=nil;running[i].driver!.emptyReturn=true
                arrivals+=1
            }
            if (out.events & Move.StepOutcome.tollPaid) != 0 {
                let feePaid=running[i].driver!.feePaid
                let income=Int64(feePaid-out.priorFee)
                var posted=true
                if let rider=running[i].driver!.passengerID {
                    if parkingLedger==nil {parkingLedger=GarageLedger()}
                    posted=parkingLedger?.bill(rider,cents:income,toll:true)==true
                }
                if posted {t.roadIncome+=income;c.paid+=income}
            }
            if (out.events & Move.StepOutcome.reached) != 0 {
                finished.append(running[i])
                running[i].rate = -1;removedAny=true
            } else if (out.events & Move.StepOutcome.checkDespawn) != 0 &&
                      running[i].driver!.cargoID==nil &&
                      (!flags.hasAccidents || t.accidents?.contains(where:{$0.actor==out.driverID || $0.other==out.driverID}) != true) {
                // Never drive through a closed signal as a timeout shortcut.
                if let bike=running[i].driver!.hire?.bike,running[i].driver!.stopIndex<2 {t.cancelRide(bike)}
                resolve(running[i],interrupted:true);c.removed+=1;c.abandonedTrips+=1;running[i].rate = -1;removedAny=true
            } else {
                if recordCounts && running[i].travelsOnRoad && running[i].kind != 4 && (running[i].guide?.access==nil || running[i].activeAccess()==nil) {
                    counts[out.road,default:0]+=1
                }
                total+=out.rate
            }
        }
        if control.laneChoice,Int(now*2)>Int((now-Double(dt))*2) {
            withUnsafePointer(to: &t) { tPtr in
                relieveCongestion(g,tPtr,at:now,field:field,decisions:arbiter,counters:&c)
            }
        }
        if removedAny {running.removeAll{$0.rate<0}}
        for m in finished {
            if m.driver?.emptyReturn != true {arrivals+=1}
            resolve(m,interrupted:false)
            if m.kind==0 && m.line==0 {finishParking(m,town:&t)}
        }
        average=mixF(average,total/Float(max(1,running.count))*3.6,0.08)
        counters=c
    }
}
