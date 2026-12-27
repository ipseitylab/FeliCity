import Foundation
import simd

extension StreetOccupancy {
    enum ReturnOrder {case ordinary,first,second}
    /// Two drivers returning to each other's lanes must not both inch
    /// forward into the same gap. Use one shared axis and the frozen poses
    /// so both agree who goes first, regardless of integration order.
    func returnOrder(_ i:Int)->ReturnOrder {
        let me=members[i]
        guard me.returnLane>=0 else{return .ordinary}
        var order=ReturnOrder.ordinary
        nearby(me.position) { other in
            guard order != .second,other.id != me.id,other.lane==me.returnLane,other.returnLane==me.lane,
                  dot(other.heading,me.heading)>0.9 else{return}
            let along=dot((other.position-me.position).plane,unit(me.heading+other.heading))
            guard abs(along)<me.half.x+other.half.x+2 else{return}
            let behind=abs(along)<0.1 ? other.id<me.id:along>0
            order=behind ? .second:.first
        }
        return order
    }

    /// Nearest stopped car in the strip that a passing move would occupy.
    /// A moving leader can hide this obstacle from the usual headway check.
    func blockedPassage(_ m:borrowing Move,lateral:Float,ahead:Float)->Float? {
        guard kerb != nil,lateral>0,ahead>0 else{return nil}
        let p=m.basePosition,axis=m.baseDirection
        let size=m.dimensions*0.5
        var nearest=Float.infinity
        let horizon=min(75,ahead+size.x+4)
        nearby(p+xyz(axis*(horizon*0.5),0),tiles:2){body in
            guard body.id<0,body.road==m.road,dot(axis,body.heading)>0.75 else{return}
            let d=(body.position-p).plane
            let along=dot(d,axis)
            guard along>0,along<horizon,
                  abs(dot(d,perp(axis))-lateral)<size.y+body.half.y+0.62 else{return}
            nearest=min(nearest,along-size.x-body.half.x)
        }
        return nearest.isFinite ? nearest:nil
    }

    /// A tangent cast sees a parked car too late when the route approaches
    /// the outer lane on a long diagonal. Check the actual upcoming turn
    /// only for stretches containing a planned change and a stationary car.
    func kerbOnTaper(_ m:borrowing Move,_ i:Int,front:inout Leader)->Leader? {
        guard kerb != nil,let leg=m.driver?.leg,let guide=m.guide,guide.segments.indices.contains(leg) else{return nil}
        let segment=guide.segments[leg]
        guard segment.entry != segment.exit,m.distance<segment.shiftEnd,
              segment.shiftStart-m.distance<32 else{return nil}
        let me=members[i]
        let ahead=me.position+xyz(me.heading*15,0)
        if (front.id ?? 0)<0 {front=leader(i,curve:m.route,cursor:m.cursor)}
        var result=Leader()
        nearby(ahead){body in
            guard body.id<0,body.road==me.road,abs(body.position.y-me.position.y)<2.65,
                  dot(body.heading,me.heading)>0.72 else{return}
            let delta=(body.position-me.position).plane
            let gap=dot(delta,body.heading)-body.half.x-me.half.x
            guard gap>=0,gap<min(26,result.gap),abs(cross2(delta,body.heading))<7 else{return}
            let safe=me.half.y+body.half.y+0.24
            if Self.sweptConflict(m.route,cursor:m.cursor,start:me.position.plane,other:body,
                                  radius:safe,horizon:gap+body.half.x*2+me.half.x+4) {
                result=Leader(gap:gap,speed:0,id:body.id,driveway:true,obstacleLength:body.half.x*2)
            }
        }
        guard result.id != nil else{return nil}
        if result.gap<=front.gap {front=result}
        // Keep tracking a nearer, moving leader for braking. A driver still
        // on the inner lane can postpone the merging curve independently.
        return me.lane==segment.entry ? result:nil
    }

    /// A driver already occupying the inner lane is cancelling a merge,
    /// not cutting in ahead of a following car. Check its actual clearance
    /// rather than requiring a new two-metre insertion gap in a stopped queue.
    func retainsLane(_ i:Int,shift:Float,axis:V2,claims:[V3])->Bool {
        let me=members[i],aim=me.position+xyz(perp(axis)*shift,0)
        guard !claims.contains(where:{distance_squared($0,aim)<90}) else{return false}
        var clear=true
        nearby(aim){ other in
            guard clear,other.id != me.id,!other.pedestrian else{return}
            let offset=(other.position-aim).plane
            guard abs(cross2(offset,axis))<me.half.y+other.half.y+0.22 else{return}
            let along=dot(offset,axis)
            let closing=along<0 ? other.speed-me.speed:me.speed-other.speed
            if abs(along)<me.half.x+other.half.x+0.48+max(0,closing)*1.05 {clear=false}
        }
        return clear
    }
}

extension Section {
    /// Only a continuous, full-width shoulder adjacent to the nearside lane
    /// can accommodate a car. An empty pier strip is never a shoulder.
    func shoulderDisplacement(_ lane:DrivingLane,width:Float)->Float? {
        guard kind == .freeway,lane.role == .drive,!lane.sealed,lane.change,
              laneControl?[lane.number]?.tidal==nil,profile != .tunnel else{return nil}
        let s=Float(lane.sign)
        if custom {
            guard traveling.indices.contains(lane.number) else{return nil}
            let edge=traveling[lane.number]
            let end=edge.center*s+edge.strip.width*0.5
            for range in layout where range.strip.kind == .shoulder && range.strip.width>=width+0.24 {
                if abs(range.center*s-range.strip.width*0.5-end)<0.015 {return (range.center-lane.offset)*s}
            }
            return nil
        }
        guard lane.number==(lane.sign>0 ? count-1:0),verge>=width+0.24 else{return nil}
        return (self.lane+verge)*0.5
    }
}
extension Move {
    mutating func abandonBlockedPass(_ i:Int,_ near:StreetOccupancy,claims:inout [V3]) {
        guard var w=driver?.weave,w.shoulder != true,w.avoidance != true,w.returningEarly != true,
              distance<w.rejoin,let gap=near.blockedPassage(self,lateral:w.lateral,ahead:w.until-distance),
              gap<w.until-distance+1, gap>4.6 else{return}
        let positionInLane=w.fraction(at:distance)
        let shift = -w.lateral*positionInLane
        let axis=baseDirection
        guard positionInLane<0.5
             ? near.retainsLane(i,shift:shift,axis:axis,claims:claims)
             : near.available(i,lateral:shift,reservations:claims) else{return}
        let length=min(gap-0.7,max(7.1,positionInLane*w.run))
        w.returnRun=length
        w.until=distance+length
        w.returningEarly=true
        guard w.valid else{return}
        claims.append(basePosition)
        driver?.weave=w
    }

    /// A queue can tempt a private driver to use the emergency strip.
    /// Draw once per corridor encounter, never once per display frame.
    mutating func takeShoulder(index:Int,graph:StreetGraph,town:Town,near:StreetOccupancy,
                               front:StreetOccupancy.Leader,reservations:inout [V3]) {
        guard front.gap>=14,front.gap<29,front.speed<9.5,rate<=17,
              kind==0,roadUser == .privateCar,var state=driver,let actor=state.passengerID,
              state.cab==nil,state.taskID==nil,state.weave==nil,var habits=state.roadHabits,
              let guide,guide.segments.indices.contains(state.leg),
              let old=currentLane,graph.lanes.lanes.indices.contains(old) else{return}
        let step=guide.segments[state.leg],lane=graph.lanes.lanes[old]
        guard habits.tested != lane.corridor,step.end-distance>93,distance>step.start+9,
              step.entry==step.exit || distance>step.shiftEnd+8,let style=graph.styles[lane.road],
              let shift=style.shoulderDisplacement(lane,width:dimensions.y),town.incidents[lane.road]==nil,
              town.rules[lane.road]?.directed?[lane.number] != 0,
              town.lift[lane.road] != true,!(town.accidents?.contains{$0.road==lane.road && !$0.cleared} ?? false)
        else{return}
        let span=clamp(rate*1.25,14,20)
        let extent=min(step.end-distance-20,span*4.6)
        let aim=position+xyz(perp(dir)*shift,0)
        guard near.available(index,lateral:shift,reservations:reservations),
              near.leader(index,lateral:shift).gap>span*2 else{return}
        habits.tested=lane.corridor;habits.recorded=false
        state.roadHabits=habits
        driver=state
        let ward=town.jurisdiction(position.plane,fallback:town.watch?.zone(on:lane.road,near:position) ?? -1)
        let law=town.cyclePolicy(ward)
        let lens=law.cameras && (town.watch?.hasView(lane.road,at:aim) ?? false)
        let patrol=law.airWatch && (town.watch?.local(ward).flights ?? 0)>0
        let risk=habits.probability(.shoulder,pressure:1-front.speed/10,camera:lens,patrol:patrol)
        let seed=RoadHabits.seed(actor,lane.road,town.hour) ^ (lane.corridor &* 15917) ^ 0x3418
        guard hashF(seed)<risk else{return}
        reservations.append(aim)
        state.weave=LaneExcursion(lane:old,lateral:shift,enter:distance,
                                  until:distance+extent,run:span,shoulder:true)
        state.changes+=1;driver=state
    }

    /// A parked car reduces the usable lane width. Borrow only a legal
    /// same-direction driving lane. This is required even with discretionary
    /// overtaking disabled and is independent of the offender's disposition.
    mutating func clearKerb(index:Int,graph:StreetGraph,town:Town,near:StreetOccupancy,
                            front:StreetOccupancy.Leader,reservations:inout [V3]) {
        guard let blocker=front.id,blocker<0,front.gap<26,front.gap > -1.4,
              var state=driver,state.weave==nil,kind != 4,let old=currentLane,
              let guide,guide.segments.indices.contains(state.leg),
              graph.lanes.lanes.indices.contains(old) else{return}
        let lane=graph.lanes.lanes[old],run=graph.lanes.runs[lane.corridor]
        let segment=guide.segments[state.leg]
        guard lane.role == .drive,lane.change,front.gap>=5.8 else{return}
        guard let stop=near.kerb?[blocker],stop.road==lane.road,
              abs(stop.position.y-position.y)<2.65,dot(stop.axis,baseDirection)>0.72 else{return}
        // A compulsory move into the outer lane may already be halfway
        // through its taper when the obstacle first comes into view. Keep
        // using the legal inner lane and complete the turn after the stop.
        // Looking for a third lane inside the current one can deadlock a
        // two-lane approach or send a vehicle across the centre line.
        var overlap:LaneExcursion.Overlap?
        var kerbLane=lane
        if segment.entry != segment.exit,distance<segment.shiftEnd,
           graph.lanes.lanes.indices.contains(segment.entry),graph.lanes.lanes.indices.contains(segment.exit) {
            let a=graph.lanes.lanes[segment.entry],b=graph.lanes.lanes[segment.exit]
            let outward=(b.number-a.number)*a.sign>0
            guard a.sign==b.sign,a.corridor==b.corridor,abs(a.number-b.number)==1,
                  a.role == .drive,b.role == .drive,a.change,b.change,!a.sealed,!b.sealed else{return}
            kerbLane=outward ? b:a
            overlap = .init(start:segment.shiftStart,end:segment.shiftEnd,outward:outward)
        }
        // Measure from our front bumper to the *rear* of the obstruction.
        // Do not start to return until both bodies have separated. At the
        // last private driveway keep the lateral vector in street space so
        // the turn into the property continues without swinging the tail.
        let clearance=dot((stop.position-position).plane,stop.axis)+dimensions.x*0.5+stop.half.x+0.76
        let join=distance+clearance
        let span=clamp(front.gap*0.91,7.1,17.7)
        let apron=guide.access?.first{abs($0.start-segment.end)<0.8 && $0.end>join+6.9}
        let exitLimit:Float
        if let apron {
            exitLimit=min(apron.end-0.5,apron.reverseStart ?? length,segment.end+9.4)
        }else {exitLimit=segment.end-0.68}
        let back=min(span,exitLimit-join)
        guard back>=6.5,clearance>=span+0.44 else{return}
        for k in run.lanes {
            let other=graph.lanes.lanes[k]
            guard kerbLane.sign==other.sign,other.role == .drive,
                  other.number==kerbLane.number-kerbLane.sign,!other.sealed,other.change,
                  graph.lanes.hasPassage(k,TravelProfile(user:roadUser,dispatched:priorityResponse),town.rules,[]) else{continue}
            let shift=(other.offset-kerbLane.offset)*Float(kerbLane.sign)
            let entry=shift*(overlap?.outerFraction(distance) ?? 1)
            let staying=overlap != nil && old==k
            guard abs(shift)<4.6,
                  (staying ? near.retainsLane(index,shift:entry,axis:stop.axis,claims:reservations)
                           : near.available(index,lateral:entry,reservations:reservations)),
                  (staying || near.leader(index,lateral:shift).gap>front.gap+7) else{continue}
            let extensionNeeded=join+back>segment.end
            state.weave=LaneExcursion(lane:k,lateral:shift,enter:distance,
                                      until:join+back,run:span,avoidance:true,returnRun:back,
                                      approachNormal:overlap != nil ? perp(stop.axis):extensionNeeded ? perp(baseDirection):nil,
                                      overlap:overlap)
            reservations.append(position+xyz(perp(dir)*entry,0))
            state.changes+=1;driver=state
            return
        }
    }
    /// Finish a voluntary pass only when the original lane can accept us.
    /// While fully alongside, moving the return point preserves the pose.
    /// Keep a buffer for the next junction and never extend a kerb bypass.
    mutating func planReturn(_ i:Int,_ field:borrowing StreetOccupancy)->Float? {
        guard var w=driver?.weave,w.returningEarly != true,
              let hold=returnGap(i,field,w) else{return nil}
        guard w.shoulder != true,w.avoidance != true,distance<=w.rejoin+0.01,
              let leg=driver?.leg,let segments=guide?.segments,segments.indices.contains(leg) else{return hold}
        let last=segments[leg].end-max(6,field.members[i].half.x+1)
        let next=min(last,w.until+max(14,rate*1.5))
        if next>=w.until+2 {
            guard field.blockedPassage(self,lateral:w.lateral,ahead:next-distance)==nil else{return hold}
            w.until=next
        }else{
            // At the last available return, a vehicle on the original
            // lane may already be yielding to us. Pull ahead a few metres
            // on the passing lane and make a slower, shorter return only
            // if the new merge point has full front and rear clearance.
            guard wait>=1,rate<0.3,hold<0.3 else{return hold}
            let order=field.returnOrder(i)
            guard order != .second else{return hold}
            if w.returnRun==nil && order == .ordinary {
                let run=max(11,dimensions.x,3*abs(w.lateral),w.run-6)
                guard run<w.run-1 else{return hold}
                w.returnRun=run
            }else{
                // Two adjacent vehicles swapping back may need more
                // than six metres even on the first attempt. Use the
                // remaining approach at walking speed, keeping the
                // entire nose on this leg until the shift is complete.
                let end=segments[leg].end-field.members[i].half.x-0.2
                let run=max(8.5,dimensions.x,2.6*abs(w.lateral))
                guard end-run>w.rejoin+1,end>=w.until else{return hold}
                w.until=end
                w.returnRun=run
            }
            guard w.valid,field.blockedPassage(self,lateral:w.lateral,ahead:w.until-distance)==nil,
                  returnGap(i,field,w)==nil else{return hold}
        }
        driver?.weave=w
        return nil
    }

    /// Before moving back, look both ways along the original lane. The
    /// vehicle must remain entirely on the borrowed strip until a gap opens.
    func returnGap(_ i:Int,_ snapshot:StreetOccupancy,_ w:LaneExcursion)->Float? {
        let start=w.rejoin,remaining=start-distance
        guard remaining>=(-0.06),distance>=w.enter+w.run-0.01 else{return nil}
        let ordinary=w.shoulder != true && w.avoidance != true
        // At arterial speeds a fixed 22 m lookout leaves too little room
        // to stop in the passing lane if the queue closes up.
        guard remaining <= (ordinary ? max(22,followingModel().horizon(rate)):22) else{return nil}
        let me=snapshot.members[i]
        let projection=sampleVehicle(max(0,remaining))
        let axis=unit((sampleVehicle(max(0,remaining)+0.5)-projection).plane)
        let leadTime=min(3,max(0,remaining)/max(1,rate))
        var blocked=false
        snapshot.nearby(projection,tiles:ordinary ? 5:2){ other in
            guard !blocked,other.id != me.id,!other.pedestrian,other.id>=0,dot(other.heading,axis)>0.55 else{return}
            let v=(other.position-projection).plane
            if abs(cross2(v,axis))>other.half.y+me.half.y+0.17 {return}
            let d=dot(v,axis)
            if ordinary {
                let atJoin=d+other.speed*dot(other.heading,axis)*leadTime
                guard abs(atJoin)<StreetOccupancy.mergeClearance(me,other,along:atJoin) else{return}
                // A stopped follower can be halfway through a taper into
                // our passing lane. It cannot back up to create an insertion
                // gap. Moving away is safe if its entire nose is already
                // behind our rear bumper, including the angle of the taper.
                if d<0,other.speed<0.15,dot(other.heading,axis)>0.92 {
                    let nose=other.half.x*dot(other.heading,axis)+other.half.y*abs(cross2(other.heading,axis))
                    let behind=dot((me.position-other.position).plane,axis)-me.half.x-nose
                    if behind>=0.95 {return}
                }
                blocked=true
                return
            }
            let h=other.half.x+me.half.x+1.8
            if d > -h-other.speed*1.21 && d<h+min(9,w.run*0.6) {blocked=true}
        }
        return blocked ? max(0,remaining):nil
    }
}
