import Foundation
import simd

/// Seconds and metres. An actuated junction retains the player's phase
/// order, amber intervals and all-red clearances. A progression corridor
/// always uses its fixed common cycle instead.
struct DetectorSettings:Codable,Equatable,Sendable {
    var minimum=7
    var extensionLimit=12
    var gap=3
    var reach=72
    var publicPriority=true
    var rescuePriority=true
    var valid:Bool {
        (3...45).contains(minimum) && (0...60).contains(extensionLimit)
        && (1...10).contains(gap) && (18...160).contains(reach)
    }
}

extension Junction {
    /// Stable after inserting a different junction earlier in the plan.
    /// 1/16 m coordinates, including deck height on a stack.
    var detectorKey:Int {
        let x=Int((center.x*16).rounded())+262144
        let z=Int((center.z*16).rounded())+262144
        return ((x*524289+z)*32769)+Int((center.y*16).rounded())+16384
    }
}

enum PhaseTest:String,Codable,Sendable,CaseIterable {
    case waitingExceedsFlow,flowPresent,queuePresent,flowEmpty,queueEmpty
    func met(flow:Int,waiting:Int)->Bool {
        switch self {
        case .waitingExceedsFlow:waiting>flow
        case .flowPresent:flow>0
        case .queuePresent:waiting>0
        case .flowEmpty:flow==0
        case .queueEmpty:waiting==0
        }
    }
}
struct PhaseDemand:Codable,Equatable,Sendable {
    var minimum=5
    var maximum=30
    var test:PhaseTest = .waitingExceedsFlow
    var sensitivity=5
    var valid:Bool {(3...300).contains(minimum) && maximum>=minimum && maximum<=300 && (1...10).contains(sensitivity)}
}
extension SignalPhase {
    func serves(_ gate:SignalGate,at ticks:Int=0)->Bool{
        guard let h=heads.first(where:{$0.arm==gate.source.arm}) else{return false}
        if gate.link<0 {return h.walk && (h.walkClearance==nil || ticks<10*h.walkSeconds(duration))}
        return h.arrows(gate.source.lane).permits(gate.turn)
    }
}

struct DetectorCalls:Sendable {
    var queued=0,waiting=0,buses=0,rescue=0,people=0,blocked=0
    var active=0,other=0,urgent=0,opposingUrgent=0,moving=0
    var oldest:Float=0
    var strongest:Float=0
    var competing:Float=0
    mutating func add(_ m:Move,gate:SignalGate,served:Bool,clear:Bool,settings:DetectorSettings) {
        let walk=gate.link<0,slow=m.rate<1.45
        let priority=settings.publicPriority && m.roadUser.isBus
        let ambulance=settings.rescuePriority && m.roadUser == .rescue
        if slow {queued+=1}
        if walk {people+=1}
        if priority {buses+=1}
        if ambulance {rescue+=1}
        oldest=max(oldest,m.wait)
        if !clear {blocked+=1;return}
        let weight:Float=(slow ? 1.55:1)+(walk ? 0.25:0)+(priority ? 4.7:0)+(ambulance ? 25:0)
        let score=weight+min(12,m.wait/4.5)
        if served {
            active+=1;strongest+=score
            if !slow {moving+=1}
            if ambulance {urgent+=1}
        }else{
            other+=1;competing+=score
            if slow {waiting+=1}
            if ambulance {opposingUrgent+=1}
        }
    }
}

/// A clock advances once per physical traffic tick, on the simulation
/// worker. The lamp mesh, map diagram and right-of-way all read that clock.
struct DetectorClock:Codable,Equatable,Sendable {
    var key:Int
    var signature:UInt64
    var phase=0,ticks=0,green=0,gapTicks=0
    var queued=0,redQueue=0,people=0,buses=0,rescue=0,blocked=0
    var oldest:Float=0
    var extended=0,released=0
    var valid:Bool {
        (0...10_000_000_000_000_000).contains(key) && (0..<12).contains(phase)
        && (0...3820).contains(ticks) && (30...3600).contains(green) && (0...3820).contains(gapTicks)
        && [queued,redQueue,people,buses,rescue,blocked].allSatisfy{(0...Traffic.cap).contains($0)}
        && (0...1_000_000_000).contains(oldest) && (0...1_000_000_000_000).contains(extended)
        && (0...1_000_000_000_000).contains(released)
    }
    init(_ node:SignalDetector,at time:Double){
        key=node.key;signature=node.signature
        let begin=node.program.position(at:time)
        phase=begin.phase;ticks=Int((begin.age*10).rounded(.down))
        let first=node.program.phases[phase]
        green=first.duration*10
        if let limit=first.demand {
            if ticks<green {ticks=min(ticks,limit.maximum*10-1)}
            else{ticks+=(limit.maximum-first.duration)*10}
            green=limit.maximum*10
        }
    }
    func view(_ program:SignalProgram)->ProgramPosition? {
        guard program.actuation != nil,program.enabled,program.phases.indices.contains(phase) else{return nil}
        let current=program.phases[phase]
        let rest=green+10*(current.amber+current.clearance)-ticks
        return ProgramPosition(phase:phase,age:Float(ticks)*0.1,remaining:Float(max(0,rest))*0.1,
             color:ticks<green ? .green:ticks<green+current.amber*10 ? .amber:.red)
    }
    mutating func advance(_ node:SignalDetector,_ calls:DetectorCalls) {
        let program=node.program,options=node.options
        let now=program.phases[phase],normal=now.duration*10
        queued=calls.queued;redQueue=calls.waiting;oldest=calls.oldest
        people=calls.people;buses=calls.buses;rescue=calls.rescue;blocked=calls.blocked
        ticks+=1
        // Never re-open amber. With queued traffic on both sides, balance
        // calls against an age-weighted opposing queue. An occupied exit
        // does not request green time the movement could not use.
        if let demand=now.demand {
            // Compare green traffic in motion with stopped red traffic over
            // the same detector reach, at the chosen sampling interval.
            let due=(ticks-demand.minimum*10).isMultiple(of:11-demand.sensitivity)
            if ticks>=demand.minimum*10 && ticks<green && due && calls.urgent==0 &&
                (calls.opposingUrgent>0 || demand.test.met(flow:calls.moving,waiting:calls.waiting)) {
                green=ticks;released+=1
            }
        }else if ticks<=green {
            let floor=min(normal,options.minimum*10)
            let ceiling=normal+options.extensionLimit*10
            gapTicks=calls.active>0 ? 0:gapTicks+1
            let priority=calls.opposingUrgent>0 && calls.urgent==0
            let empty=gapTicks>=options.gap*10 && calls.other>0
            let saturated=calls.waiting>0 && calls.competing>max(2,calls.strongest*2.5) && ticks>=normal*2/3
            if ticks>=floor && ticks<green && calls.urgent==0 && (priority || empty || saturated) {
                if ticks<normal {released+=1}
                green=ticks
            }else if ticks==green && ticks<ceiling && calls.active>0 && !priority &&
                    (calls.urgent>0 || calls.strongest>calls.competing*1.18) {
                // Bound extensions even under continuous emergency demand.
                if ticks==normal {extended+=1}
                green=min(ceiling,ticks+10)
            }
        }
        if ticks>=green+(now.amber+now.clearance)*10 {
            phase=(phase+1)%program.phases.count
            let next=program.phases[phase]
            green=(next.demand?.maximum ?? next.duration)*10
            ticks=0;gapTicks=0
        }
    }
}

struct SignalDetector:Sendable {
    let key:Int
    let signature:UInt64
    let program:SignalProgram
    let options:DetectorSettings
    init?(_ node:Junction) {
        guard let p=node.active?.signal,p.enabled,p.heldPhase==nil,p.group==0,let policy=p.actuation,
              p.valid else{return nil}
        key=node.detectorKey
        program=p;options=policy
        // Stable across processes, unlike Swift's randomized hashValue.
        var h:UInt64=14695981039346656037
        func add(_ i:Int){h=(h ^ UInt64(bitPattern:Int64(i))) &* 1099511628211}
        add(p.offset);add(p.phases.count)
        for arm in p.rightTimings {add(arm.road);add(arm.along)}
        for phase in p.phases {
            add(phase.duration);add(phase.amber);add(phase.clearance);add(phase.heads.count)
            if let demand=phase.demand {
                add(demand.minimum);add(demand.maximum);add(demand.sensitivity)
                add(PhaseTest.allCases.firstIndex(of:demand.test) ?? 0)
            }
            for head in phase.heads {
                if let lanes=head.laneGreens {
                    for lane in lanes.keys.sorted() {add(lane);add(Int(lanes[lane]!.rawValue))}
                }
                add(head.arm.road);add(head.arm.along);add(Int(head.green.rawValue));add(head.walk ? 1:0);add(head.walkClearance ?? -1)
            }
        }
        signature=h
    }
}
extension LaneTopology {
    mutating func refreshDetectors() {
        detectors=[:]
        for i in junctions.indices {
            if let item=SignalDetector(junctions[i].node) {detectors[i]=item}
        }
    }
}
extension Traffic {
    func detector(_ node:Junction)->DetectorClock? {
        guard node.active?.signal?.actuation != nil else{return nil}
        return clocks?[node.detectorKey]
    }
    mutating func reconcileClocks(_ map:LaneTopology) {
        guard let clocks else{return}
        if map.detectors.isEmpty {self.clocks=nil;return}
        var retained=[Int:DetectorClock]()
        for d in map.detectors.values {
            if let prior=clocks[d.key],prior.signature==d.signature,d.program.phases.indices.contains(prior.phase) {
                retained[d.key]=prior
            }
        }
        self.clocks=retained.isEmpty ? nil:retained
    }
    mutating func sampleDetectors(_ graph:LaneTopology,field:StreetOccupancy?,before time:Double) {
        guard !graph.detectors.isEmpty else{if clocks != nil {clocks=nil};return}
        var values=clocks ?? [:]
        clocks=nil
        var calls=[Int:DetectorCalls]()
        for (index,m) in running.enumerated() {
            guard m.driver?.granted != true,let gate=m.approach(),let detector=graph.detectors[gate.junction] else{continue}
            let gap=gate.line-m.distance-m.dimensions.x/2
            if gap>Float(detector.options.reach) || (gate.link<0 && gap>6.5) {continue}
            let current:DetectorClock
            if let existing=values[detector.key],existing.signature==detector.signature,
               detector.program.phases.indices.contains(existing.phase) {current=existing}
            else{current=DetectorClock(detector,at:time);values[detector.key]=current}
            if gate.link>=0,gate.turn == .rightTurn,detector.program.freeRight(gate.source.arm) {continue}
            let served=detector.program.phases[current.phase].serves(gate,at:current.ticks)
            if !served && !detector.program.phases.contains(where:{$0.serves(gate)}) {continue}
            let open=gate.link<0 || field?.freeExit(of:gate,for:index,network:graph) != false
            calls[detector.key,default:DetectorCalls()].add(m,gate:gate,served:served,clear:open,settings:detector.options)
        }
        for node in graph.detectors.values {
            var current=values[node.key] ?? DetectorClock(node,at:time)
            if current.signature != node.signature || !node.program.phases.indices.contains(current.phase){
                current=DetectorClock(node,at:time)
            }
            current.advance(node,calls[node.key] ?? DetectorCalls())
            values[node.key]=current
        }
        clocks=values
    }
}
