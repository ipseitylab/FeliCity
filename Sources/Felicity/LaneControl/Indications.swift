import Foundation

/// A single indication is sampled at the committed traffic instant. The
/// reservation solver, render instances and junction UI share this lookup.
/// A green indication grants eligibility, never ownership of a blocked exit.
struct Indications:Sendable {
    let position:ProgramPosition
    let heads:[SignalHead]
    let duration:Int
    let timedRights:[ArmID]
    init(_ program:SignalProgram,at time:Double,clock:DetectorClock?=nil) {
        let now=program.position(at:time,clock:clock)
        timedRights=program.rightTimings
        position=now
        let current=program.phases.indices.contains(now.phase) ? program.phases[now.phase]:nil
        heads=current?.heads ?? []
        duration=current?.duration ?? 0
    }
    func aspect(_ arm:ArmID,_ turn:Maneuver,pedestrian:Bool=false,lane:Int?=nil)->SignalAspect {
        guard position.color != .off else{return .off}
        if !pedestrian,turn == .rightTurn,!timedRights.contains(arm) {return .green}
        guard let head=heads.first(where:{$0.arm==arm}) else{return .red}
        if pedestrian {
            // An actuated extension never reopens a cleared crosswalk.
            let accepting=head.walkClearance==nil || position.age<Float(head.walkSeconds(duration))
            return head.walk && accepting && position.color == .green ? .green:.red
        }
        return head.arrows(lane).permits(turn) ? position.color:.red
    }
    func inbound(_ gate:SignalGate)->SignalAspect {
        aspect(gate.source.arm,gate.turn,pedestrian:gate.link == -1,lane:gate.source.lane)
    }
}
extension SignalAspect {
    func holds(_ speed:Float,gap:Float,inPocket:Bool)->Bool {
        switch self {
        case .off,.green:return false
        case .red:return true
        // A stationary or sufficiently distant approach cannot start on
        // amber. Only a vehicle unable to brake before the stripe proceeds.
        case .amber:return inPocket || speed<0.5 || gap>=speed*speed/7
        }
    }
}
extension LaneGantry {
    /// Both faces show a red cross while the lane is draining.
    static func indication(flow:Int,observer:Int)->SignalAspect {
        flow != 0 && flow == -observer ? .green:.red
    }
}
