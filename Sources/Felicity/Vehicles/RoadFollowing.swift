import simd

/// The binding constraint at the last physics step. Keep this next to the
/// live driver so a watch card never has to reconstruct the traffic scene.
struct RoadPace:Sendable {
    enum Reason:String,CaseIterable,Sendable {
        case pacePosted,paceBias,paceCruise,paceConditions,paceAhead,paceBend,paceAccess
        case paceMerge,paceFollowing,paceStop,paceDwell,paceShift
        case signalQueue,priorityQueue,incidentQueue,spanQueue
    }
    let posted:Float?
    var target:Float
    var reason:Reason
    var freeFlow:Bool {reason == .pacePosted || reason == .paceCruise || reason == .paceBias}

    @inline(__always) mutating func limit(_ cap:Float,_ cause:Reason) {
        if cap<target {target=cap;reason=cause}
    }

    @inline(__always) static func condition(wear:Float,wet:Float,ice:Float)->Float {
        max(0.22,1-0.28*wear-0.18*wet-0.25*ice)
    }
}

/// Longitudinal motion of road vehicles. Distances are bumper gaps, speeds
/// are in metres per second. The hard displacement bound stays in stepTick.
struct RoadFollowing {
    let brake:Float
    let headway:Float
    let response:Float

    init(heavy:Bool,brake:Float,condition:Float=1) {
        self.brake=brake
        headway=(heavy ? 1.55:1.11)+(1-condition)*0.85
        response=(heavy ? 0.94:0.72)+(1-condition)*0.45
    }

    /// Leave time to ramp up braking before the constant-deceleration
    /// curve. In a moving queue, ease towards a common speed at one headway.
    func followingSpeed(room:Float,leader:Float)->Float {
        let reserve=brake*response
        let safe=sqrt(leader*leader+2*brake*room+reserve*reserve)-reserve
        let matched=(room+0.4*leader)/(headway+0.4)
        return min(safe,matched)
    }

    /// Target speed at the current station for a fixed constraint ahead.
    /// Reserve time only for the speed that still needs to be shed.
    func approachSpeed(room:Float,target:Float=0)->Float {
        let reserve=brake*response
        let end=target+reserve
        return sqrt(end*end+2*brake*room)-reserve
    }

    func horizon(_ speed:Float)->Float {
        min(320,20+speed*(response+0.4+speed/(2*brake)))
    }

    func signSpeed(at station:Float,nose:Float,lane key:Int,lanes:borrowing LaneTopology,
                   rules:[Int:Control],factor:Float,desired:Float)->Float {
        guard lanes.lanes.indices.contains(key) else{return .infinity}
        let lane=lanes.lanes[key]
        let target=lanes.speed(lane,control:rules[lane.road])*factor
        guard target<desired else{return .infinity}
        // Finish the speed transition in front of the sign, allowing the
        // brake controller to settle without a step change at the boundary.
        return approachSpeed(room:max(0,station-nose-target*response),target:target)
    }
}

extension Move {
    /// Scheduled services retain their timetable and braking curve. For
    /// ordinary road traffic, dispatch provides the initial velocity only.
    var roadCruise:Float? {
        borrowing get {
            guard kind<=2,line==0,!roadUser.isRail,model?.aerial != true,model?.isRail != true else{return nil}
            return TravelProfile.speed(for:model?.roadMode ?? roadUser,stock:model)
        }
    }
    var heavyOnRoad:Bool {borrowing get {roadUser.isHeavy || kind==2 || model?.group == .largeTrucks || (kind==1 && dimensions.x>7)}}

    /// A trip may enter from a map boundary already at speed. Set its
    /// initial velocity before the first occupancy and signal snapshot,
    /// using the lane at the actual insertion point, including seeded trips.
    mutating func matchEntrySpeed(_ lanes:borrowing LaneTopology,town:borrowing Town) {
        guard let key=currentLane,lanes.lanes.indices.contains(key),!roadUser.isRail else{return}
        let lane=lanes.lanes[key]
        let sign=lanes.speed(lane,control:town.rules[lane.road])
        let grip=RoadPace.condition(wear:town.wear[lane.road] ?? 0,wet:town.environment.wet,
                                    ice:town.environment.snow>0 ? town.roadIce(lane.road):0)
        rate=min(rate,min(sign,cruise)*grip,operation?.maximum(cursor,progress) ?? .infinity)
    }
    borrowing func followingModel(condition:Float=1)->RoadFollowing {
        let heavy=heavyOnRoad
        let brake=(operation?.brake ?? (heavy ? 2.3:3.6))*condition
        return RoadFollowing(heavy:heavy,brake:brake,condition:condition)
    }

    /// A small, stable cruise-control error per trip. Driver IDs persist
    /// across reroutes and saves. A separate hash stream avoids correlating
    /// this with the lane-choice interval or the dispatcher's paint choice.
    borrowing func postedSpeedFactor(driverID:Int,share:Int)->Float {
        guard share>0,kind<=2,!roadUser.isRail,!priorityResponse,
              model != .deliveryBot,model?.aerial != true,model?.isRail != true else{return 1}
        return hashF(driverID ^ 0x53504544)<Float(share)*0.01 ? 1.02:1
    }

    /// A speed sign applies at the leading bumper. Look across section
    /// boundaries and planned lane changes, using the same live limits as
    /// the current lane. An increase only takes effect once we get there.
    borrowing func speedForUpcomingLimit(_ model:RoadFollowing,lanes:borrowing LaneTopology,
                                         rules:[Int:Control],condition:Float,factor:Float,desired:Float)->Float {
        guard let leg=driver?.leg,let segments=guide?.segments,segments.indices.contains(leg) else{return .infinity}
        let reach=distance+model.horizon(rate)
        let first=segments[leg]
        let weave=driver?.weave
        guard weave != nil || first.entry != first.exit || (leg+1<segments.count && segments[leg+1].start<=reach) else{return .infinity}
        let nose=distance+dimensions.x*0.5
        var bound=Float.infinity
        // A temporary pass lives outside the permanent lane trace. Use
        // the same halfway points as currentLane in both directions.
        if let w=weave,w.overlap==nil,w.returningEarly != true {
            let back=(w.rejoin+w.until)*0.5
            for entering in [true,false] {
                let key=entering ? w.lane:first.lane(at:back)
                let station=entering ? w.enter+0.5*w.run:back
                guard station>distance,station<=reach else{continue}
                bound=min(bound,model.signSpeed(at:station,nose:nose,lane:key,lanes:lanes,
                                                rules:rules,factor:factor*condition,desired:desired))
            }
        }
        for k in leg..<segments.count {
            let segment=segments[k]
            if segment.start>reach {break}
            let changes=segment.entry != segment.exit
            for step in 0..<(changes ? 2:1) {
                let key=step==0 ? segment.entry:segment.exit
                let station=step==0 ? segment.start:(segment.shiftStart+segment.shiftEnd)*0.5
                guard station>distance,station<=reach else{continue}
                bound=min(bound,model.signSpeed(at:station,nose:nose,lane:key,lanes:lanes,
                                                rules:rules,factor:factor*condition,desired:desired))
            }
        }
        return bound
    }
}

extension StreetOccupancy {
    /// Use the actual lane ribbon for distant queues. A tangent alone can
    /// point into another lane on a bend, or miss the queue on a crest.
    /// The near-field test still handles side overlap and articulated tails.
    func drivingLeader(_ i:Int,for m:borrowing Move,weaving:Bool?=nil,following:RoadFollowing?=nil)->Leader {
        guard members.count>1 else{return Leader()}
        let me=members[i]
        let shifted=weaving ?? (m.driver?.weave != nil)
        if m.driver?.borrowed != nil {return leader(i)}
        if shifted,let pass=m.driver?.weave {
            guard pass.shoulder != true,pass.avoidance != true else{return leader(i)}
            // During the sideways motion a tangent can point beyond the
            // next lane. Keep tracking the queue along the actual sweep.
            let reach=min((following ?? m.followingModel()).horizon(me.speed),
                          pass.until-m.distance+12,m.length-m.distance)
            guard reach>0 else{return leader(i)}
            var sweep=[V3]()
            sweep.reserveCapacity(Int(reach/4)+1)
            var x:Float=0
            while x<reach {
                x=min(reach,x+4)
                sweep.append(m.futureCentre(x))
            }
            var front=leader(i,curve:sweep,cursor:0)
            if front.gap>1 {
                preview(me,from:m.roadPosition,path:sweep,cursor:0,reach:reach,front:&front)
            }
            return front
        }
        if m.activeAccess() != nil || (me.crossing && m.kind>2) {
            return leader(i,curve:m.route,cursor:m.cursor)
        }
        guard m.kind<=2,!m.roadUser.isRail else{return leader(i)}
        var front=leader(i,curve:m.route,cursor:m.cursor)
        // A tight turn can hide the next vehicle even at walking speed.
        // Dropping the curved preview mid-turn makes a follower accelerate
        // into the back of a vehicle it was already tracking.
        guard front.gap>7,me.speed>4 || me.crossing else{return front}
        let model=following ?? m.followingModel()
        var reach=min(model.horizon(me.speed),front.gap+me.half.x+10)
        // The junction controller owns the crossing. Never look through
        // a hairpin into traffic on the return leg of the same journey.
        if !me.crossing,let gate=m.approach(),gate.turn != .through {
            reach=min(reach,gate.line-m.distance+me.half.x)
        }
        guard reach>7 else{return front}
        preview(me,from:m.basePosition,path:m.route,cursor:m.cursor,reach:reach,front:&front)
        return front
    }

    /// Scan the grid in short windows along the path, independent of its
    /// sampling density. A 30 m arc lies within 15 m of the midpoint of
    /// its chord, leaving space for the vehicle widths in the 20 m cells.
    private func preview(_ me:Body,from origin:V3,path:[V3],cursor:Int,reach:Float,front:inout Leader) {
        var start=origin,index=cursor,station:Float=0
        while index<path.count && station<reach && station<front.gap+me.half.x+10 {
            let first=index
            var end=start,span:Float=0
            let limit=min(30,reach-station)
            while index<path.count {
                let edge=path[index]-end
                let distance=length(edge)
                if distance>limit-span {
                    end+=edge*((limit-span)/distance)
                    span=limit
                    break
                }
                span+=distance;end=path[index];index+=1
                if span>=limit {break}
            }
            guard span>0.0001 else{break}
            nearby((start+end)*0.5,vertical:span*0.5+2.65) { other in
                guard !other.pedestrian,other.id != me.id else{return}
                let width=me.half.y+other.half.y+0.22
                var a=start,along=station
                for j in first...index {
                    let b=j==index ? end:path[j]
                    let segment=b-a
                    let distance=length(segment)
                    defer {a=b;along+=distance}
                    guard distance>0.0001 else{continue}
                    let axis=segment/distance
                    let forward=dot(other.position-a,axis)
                    guard forward >= -0.12,forward<=distance+0.12 else{continue}
                    let offset=other.position-a-axis*forward
                    guard abs(offset.y)<2.65,length_squared(offset.plane)<width*width else{continue}
                    let heading=unit(axis.plane)
                    let similarity=dot(other.heading,heading)
                    let at=along+forward
                    guard similarity>0.55,at>me.half.x+other.half.x else{continue}
                    let gap:Float
                    if let spine=other.bend {
                        // A trailer entering from a side street can still
                        // be nearly perpendicular to the cab. Use the same
                        // swept rear as the near-field leader calculation.
                        guard let rear=spine.projection(on:heading,from:a.plane,radius:width) else{continue}
                        gap=along+rear-0.38*other.half.y-me.half.x
                    }else{gap=at-me.half.x-other.half.x}
                    if gap<front.gap || (gap==front.gap && other.id<(front.id ?? Int.max)) {
                        front=Leader(gap:gap,speed:other.speed*similarity,id:other.id,
                                     driveway:other.lane<0 && !other.crossing,obstacleLength:other.id<0 ? 2*other.half.x:0)
                    }
                    break
                }
            }
            station+=span;start=end
        }
    }
}
