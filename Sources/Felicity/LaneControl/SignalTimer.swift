import Foundation

extension SignalProgram {
    /// Count to the next change of THIS lamp, including any intervening
    /// phases and all-red intervals. An actuated cycle cannot promise a
    /// second in advance, so its street display stays blank.
    func remaining(_ arm:ArmID,_ turn:Maneuver,at time:Double,lane:Int?=nil)->Int? {
        guard enabled,heldPhase==nil,actuation==nil,!phases.isEmpty,time.isFinite else{return nil}
        if turn == .rightTurn,freeRight(arm) {return nil}
        let now=position(at:time)
        let p=phases[now.phase]
        let open=p.heads.contains{$0.arm==arm && $0.arrows(lane).permits(turn)}
        if open && now.color == .green {return max(1,Int(ceil(Float(p.duration)-now.age)))}
        if open && now.color == .amber {return max(1,Int(ceil(Float(p.duration+p.amber)-now.age)))}
        var seconds=now.remaining
        for j in 1...phases.count {
            let phase=phases[(now.phase+j)%phases.count]
            if phase.heads.contains(where:{$0.arm==arm && $0.arrows(lane).permits(turn)}) {
                return max(1,Int(ceil(seconds)))
            }
            seconds+=Float(phase.total)
        }
        return nil
    }
}

extension Junction {
    func representative(_ a:Arm,_ head:DirectionLight)->Maneuver {
        if let k=head.movement {return k}
        if let mask=a.lampLayout?.movements,let first=Maneuver.allCases.first(where:{mask.permits($0)}) {return first}
        return links.first(where:{$0.from.arm==a.id}).map{turn($0)} ?? .through
    }
}
extension ProgramPosition {
    /// remaining includes clearance. Display the time until the colour
    /// changes, so a green lamp never counts the amber/all-red tail.
    func colourSeconds(_ program:SignalProgram)->Int {
        guard program.phases.indices.contains(phase),color != .off else{return 0}
        let p=program.phases[phase]
        let after=color == .green ? p.amber+p.clearance:color == .amber ? p.clearance:0
        return max(0,Int(ceil(remaining-Float(after)-0.00001)))
    }
}
