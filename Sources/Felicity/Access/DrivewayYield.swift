import Foundation
import simd

/// Reserve space *before* the kerb. Comparing tangent leaders alone is too
/// late when a vehicle leaves a courtyard perpendicular to a moving lane.
struct DrivewayYield {
    private struct Request {
        let id,index:Int
        let point:V3
        let heading,half:V2
        let toLine,remaining,wait:Float
        let blocked:Bool
        let leader:Int?
        let sweep,across:Float
        var committed:Bool {toLine < -0.015}
        var courtesy:Bool {toLine<=0.2 && wait>6}
        var horizon:Float {sweep+half.x+8}

        /// A long trailer can retain its junction permit after the tractor
        /// has joined the receiving lane. If it has already stopped for us,
        /// waiting for the tail to clear creates a circular right of way.
        /// Verify both the actual leader and the articulated body's sweep.
        func stoppedFollower(_ i:Int,in cars:[Move],snapshot:StreetOccupancy)->Bool {
            let b=snapshot.members[i]
            guard across==0,b.lane>=0,b.speed<0.01,cars.indices.contains(i),
                  cars[i].wait>6,let gate=cars[i].approach(),cars[i].distance>gate.exit,
                  let run=cars[index].activeAccess(),
                  let lane=cars[index].guide?.segments.first(where:{$0.end>run.end+0.01}),
                  lane.entry==b.lane,lane.start<=run.end+0.6 else{return false}
            let front=snapshot.drivingLeader(i,for:cars[i])
            guard front.id==id,front.gap>=1.33 else{return false}
            return !StreetOccupancy.sweptConflict(cars[index].route,cursor:cars[index].cursor,
                start:snapshot.members[index].position.plane,other:b,radius:half.y+b.half.y+0.35,horizon:horizon)
        }

        /// A long, shallow turn can graze the nose of the car waiting at
        /// this same gate. Steer toward the receiving lane a little earlier,
        /// with zero displacement and slope at both ends of the manoeuvre.
        func crossingPath(_ car:Move,_ snapshot:StreetOccupancy,caller:Door?)->(path:[V3],cursor:Int,turn:LaneExcursion?) {
            let original:([V3],Int,LaneExcursion?)=(car.route,car.cursor,nil)
            guard across != 0,caller != nil || car.driver?.weave != nil,
                  let run=car.activeAccess(),run.singleGate==true else{return original}
            let reach=min(horizon,car.length-car.distance)
            func sample(_ m:Move)->[V3] {
                let n=min(64,max(1,Int(ceil(reach/0.5))))
                return (1...n).map{m.futureCentre(reach*Float($0)/Float(n))}
            }
            if let turn=car.driver?.weave {
                return turn.until==run.end ? (sample(car),0,nil):original
            }
            guard let caller,!blocked,!committed,courtesy,remaining>=max(12,5*half.x),
                  car.driver?.borrowed==nil,let lane=car.guide?.segments.first(where:{$0.end>run.end+0.01})?.entry else{return original}
            let me=snapshot.members[index],other=snapshot.members[caller.index]
            guard me.speed<0.15,me.bend==nil,other.speed<0.15,!other.crossing,dot(heading,other.heading) < -0.9,
                  StreetOccupancy.sweptConflict(car.route,cursor:car.cursor,start:me.position.plane,other:other,
                                                 radius:half.y+other.half.y+0.35,horizon:horizon) else{return original}
            let toward:Float=across<0 ? 1:-1
            let shift=min(0.8,remaining*0.045)*toward
            let turn=LaneExcursion(lane:lane,lateral:shift,enter:car.distance,until:run.end,
                                   run:remaining*0.5,avoidance:true,approachNormal:perp(heading))
            guard turn.valid else{return original}
            var proposed=car
            proposed.driver?.weave=turn
            let path=sample(proposed)
            // Stay on our side of the target centreline. Check the whole
            // curve against nearby bodies before requesting a normal gap.
            guard !path.contains(where:{cross2(heading,($0-point).plane)*toward>0.05}) else{return original}
            var clear=true
            snapshot.nearby(point,tiles:2){b in
                guard clear,b.id != id else{return}
                if StreetOccupancy.sweptConflict(path,cursor:0,start:me.position.plane,other:b,
                        radius:half.y+b.half.y+0.5,horizon:remaining) {clear=false}
            }
            return clear ? (path,0,turn):original
        }
        func interferes(_ b:Request)->Bool {
            let v=b.point-point
            guard abs(v.y)<2.65 else{return false}
            let delta=v.plane+perp(b.heading)*(b.across*0.5)-perp(heading)*(across*0.5)
            let width=(abs(across)+abs(b.across))*0.5
            let size=half.x+b.half.x+1.96+width
            if length_squared(delta)>size*size {return false}
            return abs(cross2(delta,heading))<half.y+b.half.y+width+0.45 || abs(dot(heading,b.heading))<0.78
        }
    }
    /// A vehicle can join an inner lane, for example from a property next
    /// to a bus lane. The waiting line belongs outside the first live lane
    /// crossed by the access curve. The previous segment is the arrival
    /// lane and can be on a different road or carriageway.
    static func crossingWidth(_ car:borrowing Move,at end:Float,side:Float,lanes:borrowing LaneTopology)->Float {
        guard abs(side)>0.1,let segment=car.guide?.segments.first(where:{$0.end>end+0.01}),
              segment.start<=end+0.6,lanes.lanes.indices.contains(segment.entry) else{return 0}
        let entry=lanes.lanes[segment.entry]
        guard lanes.runs.indices.contains(entry.corridor) else{return 0}
        let toward:Float=side>0 ? 1:-1
        var span:Float=0
        for i in lanes.runs[entry.corridor].lanes where lanes.lanes.indices.contains(i) {
            let strip=lanes.lanes[i]
            guard i != segment.entry,strip.role.active,strip.loanInlet<0 else{continue}
            let offset=(strip.offset-entry.offset)*Float(entry.sign)*toward
            if offset>span {span=offset}
        }
        return span*toward
    }
    @inline(__always) private static func separation(_ offset:Float,_ across:Float)->Float {
        max(0,abs(offset-across*0.5)-abs(across)*0.5)
    }
    /// The point where the access spline ends can be several metres down
    /// the running lane. Hold the full body off the lane, including on a
    /// shallow exit. Reserve the upstream end of the turn, not just its tip.
    static func mergeSpace(_ car:borrowing Move,remaining:Float,point:V3,axis:V2,half:V2,available:Float,across:Float=0)
       ->(setback:Float,tail:Float) {
        let nominal=min(half.x+3.86,available)
        let cap=min(available,nominal+12)
        var back=nominal
        var tail=half.x
        while back>0 {
            let delta=remaining-back
            let site=(car.sampleVehicle(delta)-point).plane
            let d=unit((car.sampleVehicle(delta+0.42)-car.sampleVehicle(delta-0.42)).plane)
            let cosine=abs(dot(d,axis)),sine=abs(cross2(d,axis))
            let width=half.y*cosine+half.x*sine
            if separation(cross2(axis,site),across)>=width+1.65 {break}
            tail=max(tail,half.x*cosine+half.y*sine-dot(site,axis))
            if back>=cap {break}
            back=min(back+0.8,cap)
        }
        return (back,tail)
    }
    private struct Door {
        let id:Int,lot:Int,index:Int
        let remaining,half:Float
        func precedes(_ other:Door)->Bool {(remaining,id)<(other.remaining,other.id)}
    }
    private(set) var limits=[Int:Float]()
    private(set) var yielding=[Int:Int]()
    private(set) var turns=[(index:Int,curve:LaneExcursion)]()
    private(set) var limitFilter=SIMD4<UInt64>.zero
    private(set) var yieldingFilter=SIMD4<UInt64>.zero
    @inline(__always) private mutating func setLimit(_ id:Int,_ value:Float) {
        limits[id]=min(value,limits[id] ?? value)
        let b=id & 255
        limitFilter[b >> 6] |= 1 &<< (b & 63)
    }
    @inline(__always) private mutating func setYielding(_ id:Int,_ to:Int) {
        yielding[id]=to
        let b=id & 255
        yieldingFilter[b >> 6] |= 1 &<< (b & 63)
    }
    @inline(__always) func limit(for id:Int)->Float? {
        let b=id & 255
        if (limitFilter[b >> 6] & (1 &<< (b & 63))) == 0 {return nil}
        return limits[id]
    }
    @inline(__always) func yieldingTo(for id:Int)->Int? {
        let b=id & 255
        if (yieldingFilter[b >> 6] & (1 &<< (b & 63))) == 0 {return nil}
        return yielding[id]
    }
    init(_ cars:[Move],snapshot:StreetOccupancy,lanes:borrowing LaneTopology=LaneTopology(),trace:Set<Int>=[],
         boarding:(StreetOccupancy.Body, StreetOccupancy, (Int,Float)->Void)->Void={_,_,_ in}) {
        guard !cars.isEmpty else{return}
        var approaches=[Request](),doors=[Int:Door](),callers=[Door](),heldCallers=[Int:Door]()
        cars.withUnsafeBufferPointer { buf in
            let base=buf.baseAddress!
            let count=buf.count
            for i in 0..<count {
                let mPtr=base.advanced(by:i)
                let k=mPtr.pointee.kind
                guard k<=2 || k==9 else{continue}
                let who=snapshot.members[i]
                if k==2,mPtr.pointee.line>0,(mPtr.pointee.driver?.dwell ?? 0)>0 {
                    boarding(who,snapshot){setLimit($0,$1)}
                }
                guard !who.pedestrian,let run=mPtr.pointee.guide?.access?.first(where:{$0.end>mPtr.pointee.distance}) else{continue}
                let dist=mPtr.pointee.distance
                if let steering=run.kerb,run.start>0.05,run.start-dist<46,
                   let change=run.reverseEnd,dist<change {
                    // The nose turns away from the following driver while a
                    // car reverses. Protect the whole sweep before that car
                    // disappears from the forward-looking leader query.
                    let anchor=mPtr.pointee.sampleVehicle(run.start-dist)
                    let end=mPtr.pointee.sampleVehicle(change-dist)
                    let heading=steering.forward(0)
                    let reach=dot((anchor-end).plane,heading)+who.half.x+1.32
                    let behind=max(0,dot((anchor-who.position).plane,heading)+1)
                    snapshot.nearby(anchor-xyz(heading*22,0),tiles:2){other in
                        guard other.id != who.id,other.id>0,!other.pedestrian,
                              dot(other.heading,heading)>0.51 else{return}
                        let d=(anchor-other.position).plane
                        let upstream=dot(d,heading)
                        guard upstream>behind,upstream<60,
                              abs(cross2(d,heading))<who.half.y+other.half.y+0.26 else{return}
                        let room=max(0,upstream-other.half.x-reach)
                        setLimit(other.id,room)
                        setYielding(other.id,who.id)
                    }
                }
                if run.singleGate==true && run.start-dist<90 {
                    let door=Door(id:who.id,lot:run.lot,index:i,remaining:run.start-dist,half:who.half.x)
                    if door.remaining>0 {callers.append(door)}
                    if let owner=doors[run.lot] {
                        if door.precedes(owner) {doors[run.lot]=door}
                    }else{doors[run.lot]=door}
                }
                let len=mPtr.pointee.length
                guard run.start<=dist,run.end+0.61<len else{continue}
                let remaining=run.end-dist
                // Never stop an inbound driver on the street to reserve a
                // subsequent departure. Wait on the outbound half of a visit.
                let allowance=max(0,run.end-max(run.start,run.reverseEnd ?? run.start))
                let available=min(allowance*0.85,(run.end-run.start)*(run.start<0.1 ? 0.92:0.4))
                guard remaining<min(who.half.x+15.86,available)+4.3,available>0.2,!run.backwards(dist) else{continue}
                let point=mPtr.pointee.sampleVehicle(remaining)
                let axis=unit((mPtr.pointee.sampleVehicle(remaining+min(2.8,len-run.end))-point).plane)
                if length_squared(axis)<0.8 {continue}
                var across:Float=0
                if !lanes.lanes.isEmpty,run.kerb==nil {
                    let site=mPtr.pointee.sampleVehicle(remaining-min(available,who.half.x+15.86))
                    across=Self.crossingWidth(mPtr.pointee,at:run.end,side:cross2(axis,(site-point).plane),lanes:lanes)
                }
                let (setback,sweep)=Self.mergeSpace(mPtr.pointee,remaining:remaining,point:point,axis:axis,
                                                    half:who.half,available:available,across:across)
                let gap=remaining-setback
                guard gap<4.3 else{continue}
                // A waiting taxi behind another vehicle cannot claim a gap
                // for itself and then prevent its own leader from taking it.
                if gap >= -0.015 && (mPtr.pointee.driver?.dwell ?? 0)>0 {continue}
                let front=snapshot.leader(i,curve:mPtr.pointee.route,cursor:mPtr.pointee.cursor)
                let wait=mPtr.pointee.wait
                if !trace.isEmpty,trace.contains(who.id) {print("Offsite",who.id,remaining,"set",setback,"gap",gap,"wait",wait,"lead",front.id ?? -1,"across",across)}
                if front.gap<2.04 && front.driveway {
                    setLimit(who.id,max(0,gap))
                    continue
                }
                approaches.append(Request(id:who.id,index:i,point:point,heading:axis,half:who.half,toLine:gap,remaining:remaining,wait:wait,
                                          blocked:front.gap<2.04,leader:front.id,sweep:sweep,across:across))
            }
            // A reversing service court has no passing room. A driver on
            // the road waits *upstream* of the returning vehicle's merge.
            // Parking structures and separate entrance/exit lanes bypass this.
            for caller in callers {
                if let owner=doors[caller.lot],owner.id != caller.id {
                    let mPtr=base.advanced(by:caller.index)
                    var left=caller.remaining-caller.half-owner.half-3.25
                    // Once across the holding line, keep the permit until
                    // the gate itself. Recomputing it at the junction exit
                    // would trap the vehicle on the throat of the driveway.
                    if left < -0.09 {continue}
                    let dist=mPtr.pointee.distance
                    if !trace.isEmpty,trace.contains(caller.id) {
                        print("Bay",caller.id,"lot",caller.lot,"owner",owner.id,"position",owner.remaining,
                              "entry",caller.remaining,"available",left)
                    }
                    if let gate=mPtr.pointee.approach(),gate.exit+caller.half+0.9>dist+left,
                       gate.line<dist+caller.remaining {
                        // Leave storage before the intersection. A cab already
                        // in the box must finish its turn before the driveway can
                        // merge, otherwise both vehicles yield indefinitely.
                        let line=gate.line-dist-caller.half
                        if !trace.isEmpty,trace.contains(caller.id) {
                            print("Driveway",caller.id,"lot",caller.lot,"owner",owner.id,"stop line",line,
                                  "granted",mPtr.pointee.driver?.granted==true,"remaining",caller.remaining)
                        }
                        if SignalGate.hasEntered(clearance:line) && mPtr.pointee.driver?.granted==true {continue}
                        left=min(left,line-0.32)
                    }
                    setLimit(caller.id,max(0,left))
                    if left<0.15,owner.remaining<=0 {
                        if let first=heldCallers[owner.index],first.precedes(caller) {continue}
                        heldCallers[owner.index]=caller
                    }
                }
            }
        }
        guard !approaches.isEmpty else{return}
        approaches.sort{a,b in
            if a.committed != b.committed {return a.committed}
            if a.wait != b.wait {return a.wait>b.wait}
            if a.toLine != b.toLine {return a.toLine<b.toLine}
            return a.id<b.id
        }
        var claims=[Request]()
        for q in approaches {
            if !q.committed && claims.contains(where:q.interferes) {
                if !trace.isEmpty,trace.contains(q.id){print("Yield",q.id,"to",claims.filter(q.interferes).map(\.id))}
                setLimit(q.id,max(0,q.toLine));continue
            }
            let courtesy=q.courtesy
            let crossing=q.crossingPath(cars[q.index],snapshot,caller:heldCallers[q.index])
            // A through car abreast can block entry while the next car
            // still needs to leave a gap. Do not forfeit courtesy while
            // waiting for the first car to drain at a signal.
            var free = !q.blocked,following=[(Int,Float,Float)](),opposing=[(Int,Float)]()
            // A long vehicle may straddle a taper while following a shorter
            // vehicle in the other lane. Do not hold that vehicle in front of
            // the truck. A courtesy gap starts behind the last body that has
            // to pass before the entrance can be used.
            var drainBefore=Float.infinity
            // At 50 km/h the mainline braking distance, response, merge
            // clearance and the length of both bodies already exceed 40 m.
            // Look far enough upstream before the entrant reaches its line.
            snapshot.indexedNearby(q.point,tiles:4,vertical:2.65){i,b in
                if q.id==b.id || b.pedestrian || b.lane<0 && !b.crossing {return}
                let relative=(b.position-q.point).plane
                if length_squared(relative)>6400 {return}
                let parallel=dot(q.heading,b.heading)
                let skew=abs(cross2(q.heading,b.heading))
                let offset=Self.separation(cross2(q.heading,relative),q.across)
                let breadth=b.half.y*abs(parallel)+b.half.x*skew
                if offset>q.half.y+breadth+0.33 {return}
                let along=dot(relative,q.heading)
                let half=b.half.x*abs(parallel)+b.half.y*skew
                let gap=abs(along)-half-(along<0 ? q.sweep:q.half.x)
                if !trace.isEmpty,trace.contains(q.id) {
                    print("Exit",q.id,"at",q.point.plane,q.heading,"other",b.id,b.lane,b.position.plane,b.heading,b.speed,"gap",gap,"along",along,"offset",offset)
                }
                // An adjacent stationary vehicle can be angled into the
                // merge. If its projected nose is safely behind the rear
                // bumper, reserve the remaining gap until the turn clears.
                // Only a stopped follower beyond the exit can use a queue
                // gap while still holding a junction permit. The braking
                // distance check below continues to apply in either case.
                let pocket=courtesy && parallel>0.86 && b.speed<0.15 &&
                    (!b.crossing || (along<0 && gap>=1.33 && gap<2.06 &&
                        q.stoppedFollower(i,in:cars,snapshot:snapshot)))
                // In an already stopped queue a driver may ease into a
                // staggered opening. Front bumper spacing is then enforced
                // continuously by the longitudinal solver on the spline.
                // The tail still needs the entire swept width and a buffer.
                let reserve:Float=pocket ? (along<0 ? 1.33:1.04):2.06
                let oncoming=q.across != 0 && parallel < -0.6
                if gap<reserve {
                    // A short vehicle joining the near lane can queue
                    // behind a stationary car once its entire length fits.
                    // Stop short of the end of the spline to retain bumper
                    // clearance. The rear gap must still be secured below.
                    if (courtesy || q.committed),q.across==0,q.half.x<=3,
                       b.id>0,!b.crossing,b.speed<0.15,parallel>0.92,along>0,gap>=0 {
                        setLimit(q.id,max(0,q.remaining+gap-2.06))
                        return
                    }
                    // The rectangular sweep spans both directions all the
                    // way to the end of the spline. A caller already held
                    // at a single gate can sit inside that rectangle but
                    // clear of the actual path. Keep it stopped and verify
                    // the entire crossing before releasing the occupant.
                    // On a wide street, two opposing driveways can also
                    // share a receiving lane. A caller held upstream of
                    // one door must not trap the other exit across every
                    // lane when its actual turning path clears the caller.
                    let heldBehind=q.across != 0 && along<0 && parallel>0.6 && b.id != q.leader &&
                        (limit(for:b.id) ?? .infinity)<0.15
                    if (oncoming || heldBehind),b.speed<0.15,!b.crossing,
                       q.committed || courtesy || (limit(for:b.id) ?? .infinity)<0.15,
                       !StreetOccupancy.sweptConflict(crossing.path,cursor:crossing.cursor,
                            start:snapshot.members[q.index].position.plane,other:b,
                            radius:q.half.y+b.half.y+0.35,horizon:q.horizon) {
                        opposing.append((b.id,0))
                        return
                    }
                    free=false
                    // An older save can start between the outer lane and
                    // the receiving lane. Clearing the first lane does not
                    // confer priority over a vehicle ahead in the second.
                    // Use the same joint axis as the leader query so two
                    // overlapping vehicles cannot each hold the other.
                    if q.committed && q.across != 0 {
                        let me=snapshot.members[q.index]
                        let ahead=dot((b.position-me.position).plane,me.heading+b.heading)
                        if abs(ahead)<0.04 ? b.id<q.id:ahead>0 {
                            setLimit(q.id,0)
                            if along<0 {drainBefore=min(drainBefore,along-half)}
                            return
                        }
                    }
                }
                // Traffic in the near lane can approach the crossing from
                // the other direction. Check braking room at the far end of
                // the sweep and keep the whole queue back during the turn.
                if oncoming,along>0 {
                    let v = -b.speed*parallel
                    let brake=v*v/5.6+v*0.4
                    if gap<brake+reserve {free=false}
                    if !b.crossing && (gap>=brake+reserve || b.yieldingAtKerb==q.id) {
                        opposing.append((b.id,max(0,gap-2.67)))
                    }
                    return
                }
                // A rider between our current nose and the end of the
                // spline is ahead of us even if behind the merge point.
                // Holding that rider would form a circular wait.
                if along>=0 || parallel<0.36 {return}
                if b.id==q.leader {
                    if q.blocked {drainBefore=min(drainBefore,along-half)}
                    return
                }
                // Mainline traffic keeps priority. A queued entrant can
                // request a gap only from a driver able to brake comfortably.
                let v=max(0,b.speed*parallel)
                let brake=v*v/5.6+v*0.4
                let target=brake+(q.wait>8 ? reserve:2.3+0.96*v)
                if gap<target {free=false}
                if q.committed {
                    if gap>0 {following.append((b.id,max(0,gap-1.72),along+half))}
                }else if gap>=brake+reserve || b.yieldingAtKerb==q.id && gap>=reserve {
                    // A driver who has begun yielding must finish braking.
                    // Otherwise the speed gain in the first two steps can
                    // make the next snapshot revoke the same reservation.
                    // Leave a vehicle-length hole *as* a stopped queue
                    // drains. Never ask a car already in the gap to stop.
                    if b.crossing && courtesy {return}
                    following.append((b.id,max(0,gap-2.67),along+half))
                }else{
                    drainBefore=min(drainBefore,along-half)
                }
            }
            // Requesting a courtesy gap in moving traffic must not lock
            // a neighbouring gate whose departure would clear that gap.
            // Reserve the crossing itself only when it can be used.
            let entering=q.committed || free && q.toLine<=0.46
            if entering {
                claims.append(q)
                if let turn=crossing.turn {turns.append((q.index,turn))}
                for (id,left) in opposing where left<(limits[id] ?? .infinity) {
                    setLimit(id,left);setYielding(id,q.id)
                }
            }
            if entering || courtesy {
                for (id,left,nose) in following where nose<=drainBefore && left<(limits[id] ?? .infinity) {
                    setLimit(id,left);setYielding(id,q.id)
                }
            }
            if !q.committed && !free {setLimit(q.id,max(0,q.toLine))}
        }
    }
}
