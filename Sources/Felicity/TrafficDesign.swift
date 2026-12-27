import Foundation
import simd
import FelicityContracts

enum RoadUser: String, CaseIterable, Codable, Sendable {
    case privateCar, freightTruck, publicBus, taxiCab, rescue, serviceVan, cyclist, pedestrian, train, cargoRail, brtBus
    case electricCycle, motorcycle, rideHail
    var bit: UInt16 { 1 << Self.allCases.firstIndex(of: self)! }
    var isRail: Bool { self == .train || self == .cargoRail }
    var isBus:Bool {self == .publicBus || self == .brtBus}
    var isHeavy: Bool { self == .freightTruck || self == .cargoRail || self == .train || isBus }
    var valueOfTime: Float {
        switch self {
        case .rescue: return 100000
        case .privateCar, .taxiCab, .rideHail: return 2200
        case .cyclist, .pedestrian, .electricCycle: return 1450
        case .freightTruck, .cargoRail: return 4500
        default: return 3500
        }
    }
}
struct VehicleSet: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt16
    static let all = VehicleSet(rawValue: (1 << RoadUser.allCases.count)-1)
    static func group(_ kinds: RoadUser...) -> Self { Self(rawValue:kinds.reduce(0){$0 | $1.bit}) }
    func allows(_ kind: RoadUser) -> Bool { rawValue & kind.bit != 0 }
    mutating func permit(_ kind: RoadUser, _ yes: Bool) {
        if yes { insert(.group(kind)) } else { remove(.group(kind)) }
    }
}
enum Maneuver: String, Codable, CaseIterable, Sendable {
    case leftTurn, through, rightTurn, turnAround
    var bit: UInt8 { 1 << Self.allCases.firstIndex(of:self)! }
    init(source:Arm, destination:Arm) {
        let a = -source.outward, b = destination.outward
        if source.id == destination.id { self = .turnAround }
        else if dot(a,b) > 0.68 { self = .through }
        else { self = cross2(a,b) > 0 ? .rightTurn : .leftTurn }
    }
}
struct ArrowSet: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt8
    static let standard = ArrowSet(rawValue:7)
    static let all = ArrowSet(rawValue:15)
    func permits(_ action:Maneuver) -> Bool { rawValue & action.bit != 0 }
    mutating func permit(_ turn:Maneuver, _ enabled:Bool) {
        let item=ArrowSet(rawValue:turn.bit)
        if enabled {insert(item)} else {remove(item)}
    }
}

/// Each arm points away from the intersection, including the approach on a one-way road.
struct ArmID: Hashable, Codable, Sendable, Comparable {
    var road: Int
    var along: Int
    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.road,lhs.along)<(rhs.road,rhs.along)
    }
    var valid:Bool { road>0 && road<1_000_000_000 && (along == -1 || along == 1) }
    func end(_ i:Int) -> LaneEnd { LaneEnd(road:road,lane:i,along:along) }
}
extension Arm { var id:ArmID { ArmID(road:road,along:along) } }
extension LaneEnd {
    var arm:ArmID { ArmID(road:road,along:along) }
    var valid: Bool { arm.valid && (0..<Section.maxParts).contains(lane) }
}
enum RightOfWay:String,Codable,CaseIterable,Sendable {
    case regular, giveWay, fullStop, priority
    var rank:Int {
        switch self {case .priority:3;case .regular:2;case .giveWay:1;case .fullStop:0}
    }
}
struct Approach: Codable, Equatable, Sendable {
    var id: ArmID
    var priority: RightOfWay = .regular
    var uTurns=false
    var crosswalk=true
    var enterBlocked=false
    var changeInside=false
    var crosswalkStyle: CrossingPaint?
    var stopOffset:Float?
    var heads:HeadStyle?
    var rightLane:RightLaneMode?
}
enum CrossingPaint: String, CaseIterable, Codable, Sendable {
    case zebra, ladder, pairs, diagonal
}
struct MovementRule: Codable, Equatable, Sendable {
    var source: LaneEnd
    /// Empty explicit list is a lane closure. Nil retains geometric alternatives.
    var explicit: [LaneEnd]?
    /// Nil keeps lane-discipline defaults. An override may add a turn on an inner lane.
    var arrows: ArrowSet?
    var allowed:VehicleSet = .all
    var pocket:Staging?
}

struct SignalHead: Codable, Equatable, Sendable {
    var arm:ArmID
    var green:ArrowSet = .all
    var walk=false
    /// Seconds at the end of the parallel vehicle green reserved for people
    /// already crossing. A manually authored head can use the entire green.
    var walkClearance:Int?
    var laneGreens:[Int:ArrowSet]?
    func arrows(_ lane:Int?)->ArrowSet {lane.flatMap{laneGreens?[$0]} ?? green}
    var valid:Bool {
        arm.valid && green.rawValue<=15 && (0...300).contains(walkClearance ?? 0) &&
        (laneGreens?.allSatisfy{(0..<Section.maxParts).contains($0.key) && $0.value.rawValue<=15} ?? true)
    }
    func walkSeconds(_ duration:Int)->Int {
        walk ? max(min(6,duration),duration-(walkClearance ?? 0)):0
    }
    static func clearance(_ section:Section)->Int {
        let curbToCurb=max(0,2*section.half-section.sidewalk(1)-section.sidewalk(-1))
        // Allow a pedestrian at 1.15 m/s to clear the marked width, then
        // leave a short gap for a queued turn before amber.
        return min(300,Int(ceil(curbToCurb/1.15))+3)
    }
}
struct SignalPhase: Codable, Equatable, Sendable {
    var duration=20
    var amber=3
    var clearance=2
    var heads:[SignalHead]=[]
    var demand:PhaseDemand?
    var total:Int { duration + amber + clearance }
    var valid:Bool {
        (3...300).contains(duration) && (1...12).contains(amber) && (1...10).contains(clearance)
          && heads.count<=12 && Set(heads.map(\.arm)).count==heads.count && heads.allSatisfy(\.valid)
          && demand?.valid != false
    }
}
enum SignalAspect: Int, Sendable { case red, amber, green, off }
struct ProgramPosition: Sendable {
    let phase:Int
    let age:Float
    let remaining:Float
    let color:SignalAspect
}
struct SignalProgram: Codable, Equatable, Sendable {
    var phases:[SignalPhase]
    var offset=0
    var group=0
    var enabled=true
    var actuation:DetectorSettings?
    var heldPhase:Int?
    /// Empty on automatic plans. A missing field denotes a pre-switch save.
    var timedRightArms:[ArmID]?
    var rightTimings:[ArmID] {
        if let timedRightArms {return timedRightArms}
        // Legacy templates coupled right and through. Keep separately
        // programmed movements and deliberately closed approaches timed.
        var through=Set<ArmID>(),timed=Set<ArmID>(),known=Set<ArmID>()
        for phase in phases {
            for head in phase.heads {
                known.insert(head.arm)
                let straight=head.green.permits(.through)
                if straight {through.insert(head.arm)}
                if straight != head.green.permits(.rightTurn) {timed.insert(head.arm)}
            }
        }
        return timed.union(known.subtracting(through)).sorted()
    }
    func freeRight(_ arm:ArmID)->Bool {!rightTimings.contains(arm)}
    mutating func timeRight(_ arm:ArmID,_ on:Bool) {
        var list=rightTimings.filter{$0 != arm}
        if on {list.append(arm)}
        timedRightArms=list.sorted()
    }
    func displayedArrows(_ phase:SignalPhase,arm:ArmID)->ArrowSet {
        var result=phase.heads.first{$0.arm==arm}?.green ?? []
        if freeRight(arm) {result.permit(.rightTurn,true)}
        return result
    }
    var cycle:Int { phases.reduce(0){$0+$1.total} }
    var valid:Bool {
        (heldPhase.map{phases.indices.contains($0)} ?? true) && (timedRightArms.map{$0.count<=12 && Set($0).count==$0.count && $0.allSatisfy(\.valid)} ?? true)
        && (1...12).contains(phases.count) && phases.allSatisfy(\.valid) && (-3600...3600).contains(offset) && (0...128).contains(group)
        && (actuation==nil || (group==0 && actuation?.valid==true))
    }
    func position(at seconds:Double,clock:DetectorClock?=nil) -> ProgramPosition {
        guard enabled,seconds.isFinite,!phases.isEmpty else{return .init(phase:0,age:0,remaining:0,color:.off)}
        if let heldPhase,phases.indices.contains(heldPhase) {return .init(phase:heldPhase,age:0,remaining:0,color:.green)}
        if let sensed=clock?.view(self){return sensed}
        let length=Double(cycle)
        guard length>0 else{return .init(phase:0,age:0,remaining:0,color:.off)}
        let elapsed=seconds+Double(offset)
        var clock=elapsed-floor(elapsed/length)*length
        for (i,p) in phases.enumerated() {
            if clock<Double(p.total) {
                let green=Double(p.duration), yellow=green+Double(p.amber)
                return .init(phase:i,age:Float(clock),remaining:Float(Double(p.total)-clock),
                             color:clock<green ? .green : (clock<yellow ? .amber:.red))
            }
            clock-=Double(p.total)
        }
        return .init(phase:0,age:0,remaining:0,color:.red)
    }
    func aspect(_ arm:ArmID,_ turn:Maneuver,at seconds:Double,pedestrian:Bool=false,clock:DetectorClock?=nil,lane:Int?=nil) -> SignalAspect {
        Indications(self,at:seconds,clock:clock).aspect(arm,turn,pedestrian:pedestrian,lane:lane)
    }
    /// Exact integral of waiting time over a uniformly distributed arrival in one cycle.
    func expectedWait(_ arm:ArmID,_ turn:Maneuver,pedestrian:Bool=false,lane:Int?=nil) -> Float? {
        guard enabled else{return 0}
        if !pedestrian,turn == .rightTurn,freeRight(arm) {return 0}
        var closures=[Int](),gap=0,front=0
        var started=false
        for phase in phases {
            let open=phase.heads.first(where:{$0.arm==arm}).map {
                pedestrian ? $0.walkSeconds(phase.duration):($0.arrows(lane).permits(turn) ? phase.duration:0)
            } ?? 0
            if open>0 {
                if started {closures.append(gap)} else {front=gap;started=true}
                gap=phase.total-open
            } else {gap+=phase.total}
        }
        guard started else{return nil}
        closures.append(gap+front)
        return Float(closures.reduce(0){$0+$1*$1})/(2*Float(cycle))
    }
    /// Opposing approaches can share green. Actual crossing conflicts still reserve space.
    static func automatic(_ arms:[Arm],duration:Int=50,offset:Int=0)->Self {
        var assigned=Set<ArmID>(),phases=[SignalPhase]()
        let order=arms.sorted{$0.id<$1.id}
        for a in order where !assigned.contains(a.id) {
            assigned.insert(a.id)
            var phase=SignalPhase(heads:[SignalHead(arm:a.id)])
            if let b=order.filter({!assigned.contains($0.id) && dot(a.outward,$0.outward)<(-0.78)})
                .min(by:{dot(a.outward,$0.outward)<dot(a.outward,$1.outward)}) {
                phase.heads.append(SignalHead(arm:b.id))
                assigned.insert(b.id)
            }
            phases.append(phase)
        }
        for i in phases.indices {
            let share=duration/max(1,phases.count)+(i<duration%max(1,phases.count) ? 1:0)
            phases[i].duration=max(3,share-5)
            for a in order where !phases[i].heads.contains(where:{$0.arm==a.id}) {
                phases[i].heads.append(SignalHead(arm:a.id,green:[],walk:true,walkClearance:SignalHead.clearance(a.style)))
            }
        }
        return Self(phases:phases,offset:offset,timedRightArms:[])
    }
}

struct JunctionSettings:Codable,Equatable,Sendable {
    var anchor:V3
    var roads:[Int]
    var approaches:[Approach]=[]
    var movements:[MovementRule]=[]
    var signal:SignalProgram?
    var signalArms:[ArmID]?
    var shape:NodeShape?
    var valid:Bool {
        abs(anchor.x)<=WorldScale.half && abs(anchor.z)<=WorldScale.half && abs(anchor.y)<=600
        && roads.count>=2 && roads.count<=12 && Set(roads).count==roads.count
        && approaches.count<=12 && approaches.allSatisfy{$0.id.valid && abs($0.stopOffset ?? 0)<=8}
        && Set(approaches.map(\.id)).count==approaches.count
        && movements.count<=288 && movements.allSatisfy{ rule in
            rule.source.valid && rule.pocket?.valid != false && (rule.arrows?.rawValue ?? 0)<=15
              && (rule.explicit?.count ?? 0)<=96 && rule.explicit?.allSatisfy(\.valid) != false
        } && Set(movements.map(\.source)).count==movements.count
        && (signalArms?.count ?? 0)<=12 && (signalArms?.allSatisfy(\.valid) ?? true)
        && signal?.valid != false && shape?.valid != false
    }
    func approach(_ id:ArmID)->Approach { approaches.first{$0.id==id} ?? Approach(id:id) }
    func movement(_ src:LaneEnd)->MovementRule? {movements.first{$0.source==src}}
    mutating func modify(_ id:ArmID,update:(inout Approach)->Void) {
        var a=approach(id);update(&a)
        approaches.removeAll{$0.id==id};approaches.append(a)
    }
    mutating func modify(_ lane:LaneEnd,update:(inout MovementRule)->Void) {
        var m=movement(lane) ?? MovementRule(source:lane);update(&m)
        movements.removeAll{$0.source==lane};movements.append(m)
    }
    func matches(_ node:Junction)->Bool {
        let distanceSquared=length_squared(anchor-node.center)
        if distanceSquared>144 {return false}
        return roads.lazy.filter{r in node.arms.contains{$0.road==r}}.prefix(2).count>=2
    }
}
struct NodeShape: Codable, Equatable, Sendable {
    var radius:Float=6.5
    var stretch:Float=1
    var flatness:Float=1
    var bank:Float=0
    var skew:Float=0
    var valid: Bool {
        (1...45).contains(radius) && (0.55...2).contains(stretch) && (0...1).contains(flatness)
        && abs(bank)<=12 && abs(skew)<=30
    }
}

/// Overrides apply to one direction of the part between two junctions. The anchor
/// follows the nearest arc-length sample after local resampling of the same road.
struct SectionOrder: Codable, Equatable, Sendable {
    var station:Float
    var sign:Int
    var lane:Int?
    var speed:Int=0
    var access:VehicleSet = .all
    var span:ControlSpan?
    var permissions:VehicleSet?
    var walk:Bool?
    var parking:Bool?
    var closed=false
    var change=true
    var valid:Bool {
        (0...1).contains(station) && (sign==1 || sign == -1) &&
        (lane.map{(0..<Section.maxParts).contains($0)} ?? true) && ((0...350).contains(speed) || speed==PostedLimit.unlimited) &&
        span?.valid != false && access.isSubset(of:.all) && permissions?.isSubset(of:.all) != false &&
        ((walk==nil && parking==nil) || lane==nil)
    }
}
enum WorldScale {
    static let side:Float=32768
    static let half:Float=side/2
    static let tile:Float=1024
    static let columns=32

    // A SIMD maximum can ignore a NaN in one lane. Check both axes before
    // a position reaches terrain sampling or an integer spatial index.
    static func contains(_ point:V2)->Bool {
        abs(point.x)<half && abs(point.y)<half
    }
}
extension Junction {
    var settings:JunctionSettings {
        active ?? JunctionSettings(anchor:center,roads:Set(arms.map(\.road)).sorted())
    }
    func entry(_ id:ArmID)->Approach {
        if let configured=active?.approaches.first(where:{$0.id==id}) {return configured}
        let arm=arms.first{$0.id==id}
        var result=Approach(id:id)
        if returnPoint != nil {result.uTurns=true;result.crosswalk=false;return result}
        if isCircle {result.priority=arm?.mouth?.ring==true ? .priority:.giveWay}
        if ramp {result.priority=arm?.style.kind == .slip ? .giveWay:.priority}
        result.crosswalk=arm?.style.crosswalk != false
        return result
    }
    func turn(_ link:Connector)->Maneuver {
        guard let a=arms.first(where:{$0.id==link.from.arm}),let b=arms.first(where:{$0.id==link.to.arm}) else{return .through}
        return Maneuver(source:a,destination:b)
    }
    func program(_ rules:[Int:Control])->SignalProgram? {
        if returnPoint != nil || ramp || continuous {return nil}
        if let signal=active?.signal {return signal.enabled ? signal:nil}
        guard let streetProgram else{return nil}
        if !rules.isEmpty {
            var manual:Control?
            for a in arms {
                guard let rule=rules[a.road] else {continue}
                if rule.darkCorridor==true {return nil}
                if rule.signal && manual==nil {manual=rule}
            }
            if let manual {
                if let advance=managedPocket {
                    var plan=SignalProgram.protectedTurns(arms,advance:advance,bays:resolvedPockets)
                    plan.offset=manual.phaseOffset
                    return plan
                }
                let divided=Set(arms.compactMap{a in
                    (a.lampLayout ?? LampLayout(self,a,rules:rules)).split ? a.id:nil
                })
                return SignalProgram.street(arms,split:divided,duration:manual.cycle,offset:manual.phaseOffset,coordinated:true)
            }
        }
        if let a=active,a.approaches.contains(where:{$0.priority != .regular}) {return nil}
        return streetProgram
    }
}
extension Plan {
    mutating func set(_ settings:JunctionSettings?,at node:Junction){
        var all=junctionSettings ?? []
        if let k=all.indices.filter({all[$0].matches(node)}).min(by:{distance(all[$0].anchor,node.center)<distance(all[$1].anchor,node.center)}) {
            all.remove(at:k)
        }
        if var settings {
            if let signal=settings.signal {
                let actual=Set(node.arms.map(\.id))
                let shown=Set(signal.phases.flatMap{$0.heads.map(\.arm)})
                settings.signalArms=shown==actual ? nil:actual.sorted()
            }else{settings.signalArms=nil}
            settings.roads=Set(node.arms.map(\.road)).sorted()
            all.append(settings)
        }
        junctionSettings = all.isEmpty ? nil:all
    }
}
