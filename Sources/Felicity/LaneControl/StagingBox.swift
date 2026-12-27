import simd
import Foundation

/// One physical centreline per lane. A downstream lane choice must never
/// move a waiting car sideways or turn its nose across the second stop bar.
struct StagingLane:Sendable,Equatable {
    let policy:Staging
    let origin:V3
    let axis:V2
    let begin,finish,halfWidth:Float
    var tip:V3 {origin+xyz(axis*finish,0)}
    var stem:[V3] {[origin,tip]}

    func connector(to outlet:V3,outward:V2)->[V3] {
        let knee=tip.plane,delta=outlet.plane-knee
        let span=simd_length(delta)
        let hx=min(span*0.48,max(1,dot(delta,axis)*0.66))
        let hy=min(span*0.48,max(1,dot(delta,outward)*0.64))
        // Keep the knee at an even sample so route simplification retains it.
        var points=(0..<12).map{lerp(origin,tip,Float($0)/12)}
        for i in 0...20 {
            let p=Alignment.cubic(knee,knee+axis*hx,outlet.plane-outward*hy,outlet.plane,Float(i)/20)
            points.append(xyz(p,origin.y))
        }
        return points
    }
}

struct StagingBox:Sendable {
    let lane:StagingLane
    let occupation:SIMD4<UInt64>
    let entry:Float
    var begin:Float {lane.begin}
    var finish:Float {lane.finish}
    var halfWidth:Float {lane.halfWidth}
    var length:Float {finish-begin}
    static let setback:Float=0.32
    func fits(_ dimensions:V2)->Bool {
        length>=dimensions.x+Self.setback+0.12 && halfWidth>=dimensions.y*0.5+0.07
    }
    // Locate the body centre on this actual trip. Stop lines can be shifted
    // or clamped, and a service leg can begin between the line and the mouth.
    func frontStop(_ m:borrowing Move,gate:SignalGate)->Float? {
        let half=m.dimensions.x*0.5
        let center=lane.tip.plane-lane.axis*(half+Self.setback)
        var p=m.basePosition,station=m.distance
        for i in m.cursor..<m.route.count {
            let q=m.route[i],run=q-p
            let span=dot(run.plane,lane.axis)
            if span>0.001 {
                let t=dot(center-p.plane,lane.axis)/span
                if t >= -0.001,t<=1.001,distance_squared(lerp(p.plane,q.plane,t),center)<0.0025 {
                    return station+simd_length(run)*t+half
                }
            }
            station+=simd_length(run)
            if station>=gate.exit {break}
            p=q
        }
        return nil
    }

    init?(_ node:Junction,_ link:Connector,scale:Float) {
        guard let bay=node.resolvedPockets?[link.from],node.turn(link)==bay.policy.turn,
              node.arms.contains(where:{$0.id==link.to.arm && $0.style.canReverse(link.to.lane)}) else{return nil}
        lane=bay
        entry=0.36+(node.entry(link.from.arm).stopOffset ?? 0)
        occupation=ReservationPath(bay.stem,center:node.center.plane,factor:scale).cells
    }
}

extension SignalProgram {
    /// Admit a car to an intermediate box only if its own protected
    /// movement is next. Never advance through pedestrian or amber time.
    func offersStage(_ arm:ArmID,turn:Maneuver,at time:Double,clock:DetectorClock?=nil)->Bool {
        offersStage(arm,turn:turn,position:position(at:time,clock:clock))
    }
    func offersStage(_ arm:ArmID,turn:Maneuver,position:ProgramPosition)->Bool {
        guard enabled,position.color == .green,phases.count>=2,
              let head=phases[position.phase].heads.first(where:{$0.arm==arm}),
              !head.walk,!head.green.permits(turn),
              head.green.permits(turn == .leftTurn ? .through:.leftTurn) else{return false}
        let next=phases[(position.phase+1)%phases.count]
        return next.heads.contains{$0.arm==arm && $0.green.permits(turn)}
    }
    /// Separate the two protected movements on each axis while keeping
    /// opposing arms in the same cycle. The player may then tune durations.
    static func protectedTurns(_ arms:[Arm],advance:Maneuver = .leftTurn,bays:[LaneEnd:StagingLane]?=nil)->Self {
        var program=automatic(arms)
        var phases=[SignalPhase]()
        for (index,green) in program.phases.enumerated() {
            let through=green.heads.map{h in
                SignalHead(arm:h.arm,green:h.walk ? []:ArrowSet(rawValue:Maneuver.through.bit|Maneuver.rightTurn.bit),walk:h.walk,walkClearance:h.walkClearance)
            }
            let left=green.heads.map{h in
                SignalHead(arm:h.arm,green:h.walk ? []:ArrowSet(rawValue:Maneuver.leftTurn.bit|Maneuver.turnAround.bit),walk:false)
            }
            let a=SignalPhase(duration:18,amber:3,clearance:1,heads:through)
            let b=SignalPhase(duration:10,amber:2,clearance:1,heads:left)
            let needs=bays?.compactMap { end,bay in
                green.heads.contains{$0.arm==end.arm && !$0.walk} ? bay.policy.turn:nil
            } ?? []
            if needs.contains(.leftTurn),needs.contains(.through),
               phases.count+3+2*(program.phases.count-index-1)<=12 {
                // Two advance windows on the same axis. Keep the total
                // through green time and clearance between conflicting flows.
                var early=a,late=a
                early.duration=10;late.duration=8
                phases.append(contentsOf:[early,b,late])
            }else{
                let first=needs.contains(.leftTurn) ? Maneuver.leftTurn:needs.first ?? advance
                phases.append(contentsOf:first == .leftTurn ? [a,b]:[b,a])
            }
        }
        if phases.count<=12 {program.phases=phases}
        return program
    }
}

extension Junction {
    var managedPocket:Maneuver? {
        if let boxes=resolvedPockets {
            if boxes.values.contains(where:{$0.policy.kind == .turnPocket}) {return .leftTurn}
            return boxes.isEmpty ? nil:.through
        }
        return nil
    }
}

extension Junction {
    /// A box whose outlet is blocked or reversing cannot grant an advance.
    /// The approach signal, tactile boundary and dynamic paint use this gate.
    func activeBay(_ end:LaneEnd,rules:[Int:Control],controller:SignalProgram)->StagingLane? {
        guard let bay=resolvedPockets?[end],
              controller.supportsStage(end.arm,turn:bay.policy.turn),
              motorArrows(end,rules:rules).permits(bay.policy.turn) else{return nil}
        return bay
    }
}

extension SignalProgram {
    /// Inspect the programme itself. An arrow housing alone says nothing
    /// about whether straight traffic runs during the left-turn interval.
    func protectsJunction(_ node:Junction)->Bool {
        guard enabled else{return false}
        var found=false
        for a in node.arms {
            let movements=(a.lampLayout ?? LampLayout(node,a)).movements
            let borrowing=node.borrowSites.contains{$0.arm==a.id}
            guard movements.permits(.leftTurn),movements.permits(.through) || borrowing else{continue}
            var left=false,straight=false
            for phase in phases {
                guard let h=phase.heads.first(where:{$0.arm==a.id}) else{continue}
                let l=h.green.permits(.leftTurn),s=h.green.permits(.through)
                if l && s {return false}
                left = left || l;straight = straight || s
            }
            if !left || (!straight && movements.permits(.through)) {return false}
            found=true
        }
        return found
    }
}
