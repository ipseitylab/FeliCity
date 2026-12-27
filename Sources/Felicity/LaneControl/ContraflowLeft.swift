import Foundation
import simd

/// Distances are on the original lane trace. Both blends have zero lateral
/// velocity at their ends, including the stop bar. Never change the trip's
/// service stops, signal indices, detour anchors or toll positions.
struct BorrowRun:Codable,Sendable,Equatable {
    let road,cut:Int
    let begin,settled,bar,exit:Float
    let shift:V2
    func valid(length:Float)->Bool {
        (1...1_000_000_000).contains(road) && (1...1_000_000_000).contains(cut) &&
        begin>=0 && settled-begin>=8 && bar-settled>=3 && exit-bar>=7 && exit<=length+0.25 &&
        (1...28).contains(simd_length(shift))
    }
    func offset(_ s:Float)->V2 {
        if s<=begin || s>=exit {return .zero}
        if s<settled {return shift*smooth((s-begin)/(settled-begin))}
        if s<=bar {return shift}
        return shift*(1-smooth((s-bar)/(exit-bar)))
    }
    func tangent(_ axis:V2,at s:Float)->V2 {
        if s<=begin || s>=exit || (s>=settled && s<=bar) {return axis}
        let span=s<settled ? settled-begin:exit-bar
        let f=(s-(s<settled ? begin:bar))/span
        let lateral=shift*(6*f*(1-f)/span)
        let d=axis+(s<settled ? lateral:-lateral)
        return length_squared(d)>0.05 ? unit(d):axis
    }
}

extension DriverState {
    var borrowed:BorrowRun? {
        @inline(__always) get {read{$0.pointee.borrowed}}
        set {modify{$0.borrowed=newValue}}
    }
}

struct BorrowLane:Sendable {
    let site:BorrowSite
    let inlet,approach,opposite,feeder:Int
    let conflicts:Set<Int>
    init?(_ site:BorrowSite,inlet:Int,dedicated:Int?,network:LaneTopology) {
        let j=site.junction
        guard network.junctions.indices.contains(j),network.junctions.indices.contains(inlet),
              let span=network.byRoad[site.road]?.first(where:{
                  let strip=network.runs[$0]
                  return strip.endNode(site.sign)==j && strip.endNode(-site.sign)==inlet
              }) else{return nil}
        let ids=network.runs[span].lanes
        guard let a=ids.first(where:{network.lanes[$0].number==site.lane && network.lanes[$0].sign==site.sign}),
              let b=ids.first(where:{network.lanes[$0].number==site.opposing && network.lanes[$0].sign == -site.sign}),
              !network.lanes[a].sealed,!network.lanes[b].sealed,
              !network.lanes[a].allowed.intersection(network.lanes[b].allowed).isEmpty,
              !site.required || dedicated != nil,
              network.turnsFrom[dedicated ?? a].contains(where:{network.turns[$0].turn == .leftTurn}) else{return nil}
        self.site=site;self.inlet=inlet;approach=dedicated ?? a;opposite=b;feeder=a
        var blocked=Set<Int>()
        for node in [inlet,j] {
            for id in network.junctions[node].turns {
                let turn=network.turns[id]
                if turn.dst==b || (turn.turn == .turnAround && (node==inlet || turn.src==a)) {
                    blocked.insert(id)
                }
            }
        }
        conflicts=blocked
    }
    func claimant(_ m:borrowing Move,network:borrowing LaneTopology)->BorrowRun? {
        guard let driver=m.driver,driver.borrowed==nil,driver.weave==nil,driver.stageStop==nil,
              !m.roadUser.isRail,m.kind<=2,m.activeAccess()==nil,
              let nav=m.guide,nav.gates.indices.contains(driver.gate+1) else{return nil}
        let entry=nav.gates[driver.gate],turn=nav.gates[driver.gate+1]
        guard entry.junction==inlet,entry.turn == .through,
              turn.junction==site.junction,turn.source==site.arm.end(site.required ? site.opposing:site.lane),turn.turn == .leftTurn,
              network.turns.indices.contains(entry.link),network.turns.indices.contains(turn.link),
              network.turns[entry.link].dst==approach,network.turns[turn.link].src==approach,
              network.lanes[opposite].allowed.allows(m.roadUser),
              site.length>site.transition*0.5+m.dimensions.x+6 else{return nil}
        let begin=entry.exit-site.transition*0.5
        let waitingLine=entry.exit-(entry.borrowLead ?? site.transition*0.5)
        guard m.distance<=begin,waitingLine-m.distance<=max(4,m.rate*0.7,m.dimensions.x*0.5+1.5),
              nav.segments.contains(where:{$0.entry==approach && $0.exit==approach && abs($0.start-entry.exit)<0.6}) else{return nil}
        let course=BorrowRun(road:site.road,cut:site.cut,begin:begin,settled:begin+site.transition,
                             bar:turn.line,exit:turn.exit,shift:site.shift)
        return course.valid(length:nav.distance) ? course:nil
    }
}

extension BorrowSite {
    func matches(_ run:BorrowRun)->Bool {run.road==road && run.cut==cut}
    func occupied(_ m:borrowing Move)->Bool {
        guard m.travelsOnRoad,m.kind != 4 else{return false}
        if let run=m.driver?.borrowed,matches(run){return false}
        return contains(m.position,margin:m.dimensions.x*0.5+1)
    }
}

extension BorrowLane {
    /// The miniature signal and the simulation use the same clearance test.
    /// Include reservations made before the vehicle physically enters the lane.
    func light(_ traffic:borrowing Traffic,node:Junction,town:borrowing Town,time:Double)->SignalAspect {
        guard site.admission(node,rules:town.rules,time:time,clock:traffic.detector(node)) == .green,
              town.incidents[site.road]==nil,town.lift[site.road] != true,
              town.accidents?.contains(where:{!$0.cleared && ($0.lane==approach || $0.lane==opposite || $0.lane==feeder)}) != true else{return .red}
        var count=0
        for m in traffic.running {
            if let run=m.driver?.borrowed,site.matches(run) {
                // Keep the indication visible to the admitted driver until
                // reaching the crossover. The holder lock prevents a second grant.
                if site.required && m.distance<run.begin {return .green}
                count+=1
                // Dedicated followers queue farther back at the mast. The
                // lead vehicle must clear the centre of the opening with
                // its rear before a follower can start from the stop line.
                let clear=site.required ? (run.begin+run.settled)*0.5:run.settled
                if count>=site.capacity || m.distance<clear+max(6,m.dimensions.x*0.5+2) {return .red}
            }else if site.occupied(m) {return .red}
            if let d=m.driver,let nav=m.guide,d.granted || d.stageStop != nil {
                let end=min(nav.gates.count-1,max(d.gate,d.through ?? d.gate))
                if d.gate>=0 && d.gate<=end && nav.gates[d.gate...end].contains(where:{conflicts.contains($0.link)}) {
                    return .red
                }
            }
        }
        return .green
    }
}

extension Traffic {
    /// With a regular left turn the excursion is optional. A dedicated
    /// route instead waits upstream for this grant in the arbiter.
    /// Once occupied, keep the opposing entrance and conflicting U-turns
    /// closed through amber and red until the last rear axle has cleared.
    mutating func admitBorrowers(_ graph:borrowing LaneTopology,town:borrowing Town,time:Double)->Set<Int> {
        guard !graph.borrowLanes.isEmpty else{return []}
        var locks=Set<Int>(),pending=[Int:[Int]](),holders=[Int:[Int]]()
        for i in running.indices {
            let m=running[i]
            if let active=m.driver?.borrowed {
                if let id=graph.borrowByKey[BorrowKey(road:active.road,cut:active.cut)] {
                    holders[id,default:[]].append(i)
                }
                continue
            }
            if let gate=m.approach(),let lane=graph.borrowLanes[gate.junction],
               gate.exit-m.distance<=(gate.borrowLead ?? lane.site.transition*0.5)+18,gate.exit>m.distance {
                pending[gate.junction,default:[]].append(i)
            }
        }
        for index in holders.keys {
            if let lane=graph.borrowLanes[index] {locks.formUnion(lane.conflicts)}
        }
        for id in pending.keys.sorted() {
            guard let lane=graph.borrowLanes[id],let waiting=pending[id] else{continue}
            let site=lane.site,node=graph.junctions[site.junction].node
            let active=holders[id] ?? []
            guard lane.light(self,node:node,town:town,time:time) == .green else{continue}
            let queued=active.reduce(Float.zero){sum,i in
                guard let run=running[i].driver?.borrowed,running[i].distance<run.bar else{return sum}
                return sum+running[i].dimensions.x+2
            }
            // Trips may start at different addresses. Compare distance to
            // this cut, never total mileage since departure.
            for i in waiting.sorted(by:{ a,b in
                let x=(running[a].approach()?.exit ?? .infinity)-running[a].distance
                let y=(running[b].approach()?.exit ?? .infinity)-running[b].distance
                return x==y ? a<b:x<y
            }) {
                guard let run=lane.claimant(running[i],network:graph),
                      queued+running[i].dimensions.x+2<run.bar-run.settled,
                      active.allSatisfy({k in
                          guard let other=running[k].driver?.borrowed else{return true}
                          let separation=site.required ? site.transition*0.5:site.transition
                          return running[k].distance-other.begin > separation+running[i].dimensions.x
                      }) else{continue}
                running[i].driver?.borrowed=run
                locks.formUnion(lane.conflicts)
                break
            }
        }
        return locks
    }
}
struct BorrowKey:Hashable,Sendable {let road,cut:Int}
