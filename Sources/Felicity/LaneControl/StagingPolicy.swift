import simd

extension Junction {
    /// Resolve only the selected lane. Every legal outlet for its movement
    /// shares one straight approach, even at a skewed or flared junction.
    mutating func resolvePockets() {
        guard !isCircle,paved,returnPoint==nil,
              active?.movements.contains(where:{$0.pocket != nil})==true ||
              arms.contains(where:{$0.style.laneControl?.values.contains(where:{$0.pocket != nil})==true}) else{return}
        var bays=[LaneEnd:StagingLane]()
        let groups=Dictionary(grouping:links.indices,by:{links[$0].from})
        for (end,indices) in groups {
            guard let stage=configuredPocket(end),
                  let arm=arms.first(where:{$0.id==end.arm}),arm.style.canReverse(end.lane),
                  let mouth=arm.mouth else{continue}
            let targets=indices.filter { i in
                let link=links[i]
                return turn(link)==stage.turn && arms.contains{$0.id==link.to.arm && $0.style.canReverse(link.to.lane)}
            }
            guard let first=targets.first,let origin=links[first].points.first else{continue}
            let axis = -mouth.tangent
            let begin:Float=hasCrossing(arm) ? 3.97:1.36
            var finish=min(dot(center.plane-origin.plane,axis)-1.25,begin+Float(stage.length))
            for i in targets {
                let outlet=links[i].points.last!
                finish=min(finish,dot(outlet.plane-origin.plane,axis)-3.6)
            }
            guard finish-begin>=4.92 else{continue}
            let bay=StagingLane(policy:stage,origin:origin,axis:axis,begin:begin,finish:finish,
                                halfWidth:clamp(arm.style.widthOfLane(end.lane)*0.43,1.17,1.68))
            bays[end]=bay
            for i in targets {
                let dst=arms.first{$0.id==links[i].to.arm}!
                links[i].points=bay.connector(to:links[i].points.last!,outward:dst.mouth?.tangent ?? dst.outward)
            }
        }
        resolvedPockets=bays
    }

    /// Only replace a manually saved plan when enabling a bay that cannot
    /// open under that plan. Automatic controllers follow the resolved lanes.
    mutating func adaptStagingSignal() {
        guard let prior=active?.signal,prior.enabled,let bays=resolvedPockets,!bays.isEmpty,
              !prior.protectsJunction(self) || bays.contains(where:{!prior.supportsStage($0.key.arm,turn:$0.value.policy.turn)}) else{return}
        var next=SignalProgram.protectedTurns(arms,bays:bays)
        guard bays.allSatisfy({next.supportsStage($0.key.arm,turn:$0.value.policy.turn)}) else{return}
        next.timedRightArms=prior.rightTimings
        next.offset=prior.offset;next.group=prior.group;next.actuation=prior.actuation
        active?.signal=next
    }
}

extension SignalProgram {
    func supportsStage(_ arm:ArmID,turn:Maneuver)->Bool {
        phases.indices.contains { offersStage(arm,turn:turn,position:ProgramPosition(phase:$0,age:0,remaining:1,color:.green)) }
    }
}
