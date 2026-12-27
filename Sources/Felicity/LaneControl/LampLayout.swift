import Foundation
import simd

/// Offsets along an inbound mast. All offsets are measured from the road
/// centre, positive toward the driver's left. A shared lane contributes
/// once per movement even if there are several exit lanes for that movement.
struct LampLayout:Sendable {
    private(set) var movements=ArrowSet()
    private(set) var centres=V4.zero
    private(set) var split=false
    init(_ node:Junction,_ a:Arm,rules:[Int:Control]?=nil) {
        let style=a.style
        var byLane=Array(repeating:ArrowSet(),count:style.count)
        for link in node.links where link.from.arm==a.id {
            if let rules,!node.permits(link,rules:rules){continue}
            let lane=link.from.lane,kind=style.role(lane)
            guard kind == .drive || kind.busway || kind == .railTrack,
                  let outlet=node.arms.first(where:{$0.id==link.to.arm}),
                  !outlet.style.role(link.to.lane).cycleFacility else{continue}
            let turn=node.turn(link)
            byLane[lane].permit(turn,true);movements.permit(turn,true)
        }
        var counts=V4.zero,exclusive=V4.zero,preferred=V4.zero
        var lanes=0,hasLeftOnly=false
        for (i,mask) in byLane.enumerated() where !mask.isEmpty {
            let across=style.offset(i)*Float(a.along)
            let left=mask.permits(.leftTurn) || mask.permits(.turnAround)
            let right=mask.permits(.rightTurn)
            let through=mask.permits(.through)
            if left && !through && !right {hasLeftOnly=true}
            if style.role(i) == .drive {lanes+=1}
            for (k,turn) in Maneuver.allCases.enumerated() where mask.permits(turn) {
                counts[k]+=1;centres[k]+=across
                if mask.rawValue.nonzeroBitCount==1 || (left && !through && !right) {
                    preferred[k]+=across;exclusive[k]+=1
                }
            }
        }
        for k in 0..<4 {
            centres[k]=exclusive[k]>0 ? preferred[k]/exclusive[k]:centres[k]/max(1,counts[k])
        }
        let loan=node.borrowSites.first{site in
            guard site.arm==a.id else{return false}
            if let rules {return site.available(node,rules:rules)}
            return true
        }
        if let loan,!movements.permits(.leftTurn) {
            movements.permit(.leftTurn,true)
            centres[Maneuver.leftTurn.bit.trailingZeroBitCount]=style.offset(loan.opposing)*Float(a.along)
        }
        split=loan != nil || ((hasLeftOnly || lanes>=3) && movements.permits(.leftTurn) && movements.permits(.through))
    }
    func x(_ turn:Maneuver)->Float {centres[turn.bit.trailingZeroBitCount]}

    /// Find the nearest free point on each side of the lane centre.
    /// A fixed lattice misses the narrow gap between the pole and a board.
    static func freeMount(_ target:Float,right:Bool,boards:[Float],taken:[Float])->Float {
        let minimum:Float=boards.isEmpty ? 0.98:0.60
        let goal=max(minimum,target)
        func search(_ dir:Float)->Float {
            var x=goal
            while x>=minimum {
                if let board=boards.first(where:{abs($0-x)<1.34}) {
                    x=board+dir*1.42
                }else if let head=taken.first(where:{abs($0-x)<0.805}) {
                    x=head+dir*0.874
                }else{return x}
            }
            return -.infinity
        }
        let high=search(1)
        if high==goal {return goal}
        let low=search(-1)
        return goal-low<high-goal+(right ? 0.001:0) ? low:high
    }

    /// Resolve coincident lenses on shared lanes as a group. Keep the
    /// ordering for unorthodox custom lane layouts and clear staging boards.
    func mounts(_ heads:[DirectionLight],span:Float,occupied:[Float])->[Float] {
        var positions=heads.map{span+0.46+x($0.movement ?? .through)}
        let priority=positions.indices.sorted {i,j in
            func rank(_ turn:Maneuver?)->Int {
                switch turn {case .through:0;case .leftTurn:1;case .rightTurn:2;default:3}
            }
            return rank(heads[i].movement)<rank(heads[j].movement)
        }
        var taken=[Float]()
        for i in priority {
            positions[i]=Self.freeMount(positions[i],right:heads[i].movement == .rightTurn,boards:occupied,taken:taken)
            taken.append(positions[i])
        }
        return positions
    }
}

extension SignalProgram {
    /// An exclusive turn lane is a trigger for the entire junction. Never
    /// leave a side road with a permissive green in a protected controller.
    static func street(_ arms:[Arm],split:Set<ArmID>,duration:Int,offset:Int,coordinated:Bool=false)->Self {
        var plan=automatic(arms,duration:duration,offset:offset)
        guard !split.isEmpty,plan.phases.count*2<=12 else{return plan}
        var phases=[SignalPhase]()
        for phase in plan.phases {
            var straight=phase,turns=phase
            straight.duration=max(12,phase.duration-3)
            turns.duration=10;turns.amber=3;turns.clearance=2
            if coordinated {
                // Preserve the corridor cycle when adding a protected phase.
                // Both greens keep the minimum clearance even on a short cycle.
                let green=max(6,phase.duration-turns.amber-turns.clearance)
                turns.duration=clamp(green/3,3,20)
                straight.duration=green-turns.duration
            }
            for i in phase.heads.indices {
                let walk=phase.heads[i].walk
                straight.heads[i].green=walk ? []:ArrowSet(rawValue:Maneuver.through.bit|Maneuver.rightTurn.bit)
                turns.heads[i].green=walk ? []:ArrowSet(rawValue:Maneuver.leftTurn.bit|Maneuver.turnAround.bit)
                turns.heads[i].walk=false
            }
            phases.append(straight);phases.append(turns)
        }
        if phases.count<=12 {plan.phases=phases}
        return plan
    }
}
