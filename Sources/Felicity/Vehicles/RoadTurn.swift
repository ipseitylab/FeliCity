import Foundation
import FelicityContracts
import simd

/// Vertex numbers include both ends. The cursor names the next vertex,
/// so reaching a cusp changes gear before we enter the following segment.
/// Use indices for that decision even on very long, concatenated routes.
struct TurnMotion: Codable, Equatable, Sendable {
    var start, end: Int
    var changes: [Int]
    var station, speed: Float

    func valid(points: Int) -> Bool {
        guard start >= 0, end > start, end < points, [0,2,4].contains(changes.count),
              (0...10_000_000).contains(station), (0.5...5.1).contains(speed) else { return false }
        var previous = start
        for point in changes {
            guard point > previous && point < end else { return false }
            previous = point
        }
        return true
    }
    func shifted(by count: Int, metres: Float) -> Self {
        Self(start:start+count,end:end+count,changes:changes.map{$0+count},
             station:max(0,station+metres),speed:speed)
    }
    func backwards(_ cursor: Int) -> Bool {
        guard cursor > start && cursor <= end else {return false}
        return changes.firstIndex(where:{$0 >= cursor}).map{!$0.isMultiple(of:2)} ?? false
    }
}

/// A symmetric series of circular arcs with continuous *body* tangent.
/// In the local frame x is the incoming direction and y points to the exit
/// lane. Integrating (cos θ, sin θ) with a signed radius makes reverse legs
/// advance yaw while moving the chassis backwards. Symmetry cancels x.
/// One reverse gives y=2R(1-2cos α). With two reverses the corresponding
/// displacement is 2R(1-2(cos α - cos β)).
struct RoadTurnPath {
    let radius: Float
    let angles: [Float]
    let speed: Float
    let setback, lead: Float
    var reversals: Int { (angles.count-1)/2 }

    init?(separation width: Float, user: RoadUser, terminal: Bool, cap: Float?=nil, depth: Float=0, stock:VehicleModel?=nil, aperture:Float?=nil, serviceRoom:Float?=nil) {
        // Routes are planned before a particular unit is dispatched. Use
        // the dimensions of the class that will actually be sent.
        let desired,halfBody,halfTrack: Float
        let rig=SteeringGeometry(user,stock:stock)
        if let rig {
            desired=rig.minimumRadius;halfBody=rig.length*0.5;halfTrack=rig.width*0.5
        }else{switch user {
        case .privateCar,.taxiCab,.rideHail: desired=4.15;halfBody=2.5;halfTrack=0.97
        case .serviceVan,.rescue: desired=4.65;halfBody=2.85;halfTrack=1.05
        case .publicBus,.freightTruck: desired=5.9;halfBody=user == .publicBus ? 5.8:4.4;halfTrack=1.25
        default: return nil
        }}
        guard width.isFinite, width>=2.2, width<=80 else {return nil}
        let half=width*0.5
        // Avoid a token reverse of a few centimetres when the vehicle
        // can take a slightly tighter continuous arc.
        if half>=desired-0.35 {
            radius=half;angles=[.pi];speed=min(4,sqrt(2.05*half))
        }else{
            let two=width<desired*0.77
            let r=min(desired,width*(two ? 1.4:1.2))
            let delta=(1-half/r)*0.5
            radius=r
            if two {
                // Split the correction to keep the nose inside a short cap.
                let middle:Float = .pi*0.365
                let spread=asin(delta/(2*sin(middle)))
                let a=middle-spread,b=middle+spread
                angles=[a,b,.pi-b,.pi-a,.pi]
            }else{
                let a=acos(delta)
                angles=[a,.pi-a,.pi]
            }
            speed=min(2.7,sqrt(1.56*r))
        }
        if terminal {
            // Move as far forward as nose and tail swing allow. Only test
            // the two front corners on the inbound half by symmetry. A small
            // overhang is cheaper than an extra change of direction.
            let available=(cap ?? (half+1.85))+0.24
            var intrusion:Float=0,from:Float=0
            var center=V2(0,-half)
            for (i,angle) in angles.enumerated() {
                let to=min(angle,.pi/2),r=i.isMultiple(of:2) ? radius:-radius
                for j in 0...6 {
                    let theta=mixF(from,to,Float(j)/6),axis=V2(cos(theta),sin(theta))
                    let front=center+V2(axis.y-sin(from),cos(from)-axis.x)*r+axis*halfBody
                    for edge in [-halfTrack,halfTrack] {
                        let corner=front+perp(axis)*edge
                        let room=sqrt(max(0,available*available-corner.y*corner.y))
                        intrusion=max(intrusion,corner.x-room)
                    }
                }
                if angle >= .pi/2 {break}
                center+=V2(sin(angle)-sin(from),cos(from)-cos(angle))*r
                from=angle
            }
            // The steering axle leads the rear group. Permit the cab to
            // overhang the rounded kerb instead of starting a long rig early.
            let allowance=rig.map{min($0.forwardRun,halfBody*0.68)} ?? 0
            setback=min(max(0,intrusion-allowance),halfBody+2.2)
            lead=0
        }else{
            // A junction has clear depth ahead of the stop bar. At a cut,
            // bound the nose of the circular arc by the open half-width.
            let reach=angles.count==1 ? radius:radius*sin(angles[0])
            let extra=clamp((depth-reach-halfBody*0.52)*0.52,0,min(3.8,halfBody))
            let advance:Float
            if let rig {
                let room=serviceRoom ?? aperture.map{max(0,$0*0.5-reach-halfTrack)} ?? max(0,depth-reach)
                advance=min(room,extra+rig.forwardRun)
            }else{advance=extra}
            lead=advance>=0.20 ? advance:0
            setback=0
        }
    }

    func sample(from a: V3, to b: V3, entering direction: V2) -> (points:[V3],changes:[Int]) {
        let side=unit((b-a).plane)
        var forward=perp(side)
        if dot(forward,direction)<0 {forward = -forward}
        var points=[a],changes=[Int]()
        let origin=a+xyz(forward*lead,0)
        if lead>0 {points.append(origin)}
        var position=V2.zero,from:Float=0
        for (index,to) in angles.enumerated() {
            if index>0 {changes.append(points.count-1)}
            let sign:Float=index.isMultiple(of:2) ? 1:-1
            let n=max(3,Int(ceil((to-from)/0.105)))
            for step in 1...n {
                let angle=mixF(from,to,Float(step)/Float(n))
                let local=position+V2(sin(angle)-sin(from),cos(from)-cos(angle))*(sign*radius)
                let p=origin.plane+forward*local.x+side*local.y
                points.append(xyz(p,mixF(a.y,b.y,smooth(angle / .pi))))
            }
            position += V2(sin(to)-sin(from),cos(from)-cos(to))*(sign*radius)
            from=to
        }
        points[points.count-1]=b+xyz(forward*lead,0)
        if lead>0 {points.append(b)}
        return (points,changes)
    }
}

extension Move {
    var upcomingTurn: TurnMotion? {
        borrowing get {
            guard let turns=guide?.turns else{return nil}
            return turns.first{$0.end>=cursor}
        }
    }
    /// Limit angular speed before the turn. Stop at the exact vertex on
    /// each change of gear without consuming a transit stop or service call.
    borrowing func regulateTurn(_ turn:TurnMotion, speed:inout Float, brake:Float)->Int? {
        let approach=max(0,turn.station-distance)
        speed=min(speed,sqrt(turn.speed*turn.speed+2*brake*approach))
        guard approach<12,let next=turn.changes.first(where:{$0>=cursor}),next<route.count else{return nil}
        var metres=simd_distance(route[cursor-1],route[cursor])*(1-progress)
        if next>cursor {
            for i in cursor..<next {
                if metres>12 {break}
                metres+=simd_distance(route[i],route[i+1])
            }
        }
        if turn.backwards(cursor) {speed=min(speed,1.38)}
        speed=min(speed,sqrt(0.0025+2*min(2.05,brake)*metres))
        return next
    }
}

extension Journey {
    /// Successive service legs can finish and start on opposite sides of the
    /// same road. A straight segment between those endpoints causes two
    /// right-angle snaps. Preserve the boarding vertex and connect both legs
    /// with the same turning geometry used at junctions. Driveways have their
    /// own explicit reverse intervals and must not be joined a second time.
    func returnLink(to next:Journey)->RoadTurnPath? {
        guard let current=guide,let following=next.guide,
              !current.segments.isEmpty,!following.segments.isEmpty,
              current.user==following.user,points.count>=2,next.points.count>=2,
              let road=segments.last,road==next.segments.first,
              current.access?.last.map({$0.end>=current.distance-0.05}) != true,
              following.access?.first.map({$0.start<0.05}) != true else{return nil}
        let a=points[points.count-1],b=next.points[0]
        let width=distance(a.plane,b.plane)
        guard (2.2...26).contains(width),abs(a.y-b.y)<0.75 else{return nil}
        let heading=unit((a-points[points.count-2]).plane)
        let outward=unit((next.points[1]-b).plane)
        let side=unit((b-a).plane)
        guard dot(heading,outward) < -0.96,abs(dot(side,heading))<0.14,abs(dot(side,outward))<0.14 else{return nil}
        // A turnaround at a service stop has no junction mouth. Limit the
        // extension by the cross section and the two adjacent service legs.
        let room=min(width*0.6,current.distance*0.25,following.distance*0.25)
        return RoadTurnPath(separation:width,user:current.user,terminal:false,stock:next.stock ?? stock,serviceRoom:room)
    }

    mutating func appendReturn(_ turn:RoadTurnPath,to next:Journey) {
        let first=points.count-1,a=points[first]
        let arc=turn.sample(from:a,to:next.points[0],entering:(a-points[first-1]).plane)
        let length=zip(arc.points,arc.points.dropFirst()).reduce(Float.zero){$0+distance($1.0,$1.1)}
        let road=segments.last!
        points.append(contentsOf:arc.points.dropFirst())
        segments.append(contentsOf:repeatElement(road,count:arc.points.count-1))
        var nav=guide!
        if nav.turns==nil {nav.turns=[]}
        nav.turns!.append(TurnMotion(start:first,end:points.count-1,changes:arc.changes.map{$0+first},
                                     station:nav.distance,speed:turn.speed))
        nav.distance+=length;guide=nav
        seconds+=length/turn.speed+Float(turn.reversals)*1.35
    }
}

extension Move {
    /// Last-resort steering limit for legacy routes, driveway joins and a
    /// route replaced by a road edit. Never blend two antipodal directions
    /// through a zero vector. Travel direction still drives collision checks.
    static func steeredAxis(from previous:V2,toward target:V2,dt:Float,heavy:Bool)->V2? {
        let limit=min(Float.pi,dt*(heavy ? 0.88:1.18))
        let alignment=dot(previous,target)
        guard alignment<cos(limit),length_squared(previous)>0.8,length_squared(target)>0.8 else{return nil}
        let angle=cross2(previous,target)>0 ? limit:-limit
        return unit(previous*cos(angle)+perp(previous)*sin(angle))
    }
}
