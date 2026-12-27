import Foundation
import simd
import FelicityContracts

struct LanePosition:Sendable {
    let lane:Int
    let station:Float
    var berthShift:Float=0
}
struct TravelProfile:Sendable {
    static let freightSpeed:Float=25 // m/s, shared with physical dispatch
    var user:RoadUser = .privateCar
    var stock:VehicleModel?
    var valuePerHour:Float?
    var centsPerKilometer:Float=9
    var comfortWeight:Float=1
    var safetyWeight:Float=1
    var variation:Float=0
    var scenic:Float=0
    var driverID:Int=0
    var originLane:Int?
    var startOn:LanePosition?
    var finishOn:LanePosition?
    var avoidTurn:Int?
    var destinationLane:Int?
    var frontageTrip=false
    var destinationFee:Int=0
    var transferSeconds:Float=0
    var dynamic=true
    var clock:Double?
    var avoidLanes=Set<Int>()
    var avoidRuns=Set<Int>()
    var prohibited=false
    var dispatched=false
    var blueLight:Bool {user == .rescue && dispatched}
    var occupation=[Int:Int]()
    var turnDelays=[Int:Float]()
    var value:Float {max(1,valuePerHour ?? user.valueOfTime)}
    /// Road routing and vehicle dispatch use the same free-flow speed.
    /// The speed at a garage exit or at a regional entry is independent.
    var speed:Float {Self.speed(for:user,stock:stock)}
    static func speed(for user:RoadUser,stock:VehicleModel?)->Float {
        let maximum:Float=switch user {
        case .rescue:42
        case .train:350/3.6
        case .cargoRail:122/3.6
        case .cyclist:6.4
        case .electricCycle:6.94
        case .motorcycle:21.1
        case .brtBus:23.6
        case .pedestrian:1.44
        case .freightTruck:Self.freightSpeed
        case .publicBus:25
        case .serviceVan:Self.freightSpeed
        default:38
        }
        guard let stock,!stock.aerial,!stock.isRail else{return maximum}
        let limit=stock.group == .largeTrucks || stock.group == .lightVans ? min(maximum,freightSpeed):maximum
        return min(limit,stock.topSpeed/3.6)
    }
}
struct SignalGate:Codable,Sendable,Equatable {
    var junction:Int,link:Int
    var source:LaneEnd,target:LaneEnd
    var turn:Maneuver
    var line:Float
    var exit:Float
    var fee:Int
    /// Distance from the cut centre to the mandatory pre-signal stop line.
    var borrowLead:Float?

    /// Use the same bumper tolerance for signals and driveway reservations.
    /// A driver cannot hold an intersection permit and be stopped upstream
    /// of that very intersection by a downstream loading bay.
    @inline(__always) static func hasEntered(clearance:Float)->Bool {clearance < -0.005}
}
struct LaneTrace:Codable,Sendable,Equatable {
    let entry,exit:Int
    let start,end:Float
    let shiftStart,shiftEnd:Float
    func lane(at d:Float)->Int {d<(shiftStart+shiftEnd)*0.5 ? entry:exit}
}
struct Itinerary:Codable,Sendable,Equatable {
    var user:RoadUser
    var segments=[LaneTrace]()
    var gates=[SignalGate]()
    var distance:Float=0
    var access:[AccessRun]?
    var turns:[TurnMotion]?
    var laneChanges:Int {segments.reduce(0){$0+($1.entry==$1.exit ? 0:1)}}
    func validate(points:Int=8192)throws{
        if let turns {
            guard turns.count<=points/2 else{throw Violation("badFile")}
            var last = -1
            for turn in turns {
                guard turn.valid(points:points),turn.start>=last,turn.station<=distance+0.2 else{throw Violation("badFile")}
                last=turn.end
            }
        }
        guard (access?.count ?? 0)<=8192,access?.allSatisfy({$0.valid && $0.end<=distance+0.2}) != false,
          segments.count<=16384,gates.count<=16384,distance.isFinite && distance>=0,
          gates.allSatisfy({$0.junction>=0 && $0.link >= -1 && $0.source.valid && $0.target.valid &&
            ($0.borrowLead.map{$0.isFinite && $0>0 && $0<=64} ?? true) &&
            $0.line>=0 && $0.exit >= $0.line && $0.exit < 10_000_000 && (0...100000).contains($0.fee)}),
          segments.allSatisfy({$0.entry>=0 && $0.exit>=0 && $0.start>=0 && $0.end >= $0.start &&
            $0.shiftStart.isFinite && $0.shiftEnd.isFinite && $0.end<10_000_000})
        else{throw Violation("badFile")}
    }
}

/// A corridor runs from one junction stop line to the next. Its positive station is the
/// parent alignment's arc length, including wraparound at a roundabout's seam.
struct Corridor:Sendable {
    var road:Int
    var start:Float,end:Float,length:Float
    var lo:Float,hi:Float
    var from:Int,to:Int
    var lanes:Range<Int>
    var footSides:UInt8=3
    var parkingSides:UInt8=3
    func parking(_ side:Int)->Bool {parkingSides & (side<0 ? 1:2) != 0}
    func pedestrian(_ side:Int)->Bool {footSides & (side<0 ? 1:2) != 0}
    var midpoint:Float { ((start+end)*0.5).truncatingRemainder(dividingBy:length) }
    func unwrap(_ raw:Float)->Float { raw < start-0.001 ? raw+length:raw }
    func entered(_ sign:Int)->Float { sign>0 ? lo:hi }
    func left(_ sign:Int)->Float { sign>0 ? hi:lo }
    func endNode(_ sign:Int)->Int { sign>0 ? to:from }
}
struct DrivingLane: Sendable {
    var corridor:Int,road:Int,number:Int,sign:Int
    var offset:Float,limit:Float
    var allowed:VehicleSet
    var change:Bool
    var role:StripKind
    // A dedicated contraflow segment is only reachable through its cut.
    // It is outside the range of ordinary lanes eligible for local access.
    var loanInlet:Int = -1
    var sealed=false
    var hasSectionCache=false
    var hasPostedLimit=false
    var defaultSpeed:Float=50/3.6
    var roadLaneCount:Int=1
    var isTurningHead=false
    var hasDivide=false
    var halfLanes:Int=0
    var isCustomLayout=false
    var hasReversible=false
    var firstNode:Int = -1
    var nodeCount:Int = 0
    var admitsDispatch=true
    var emergencyCapable:Bool {admitsDispatch && !sealed && (role == .drive || role.busway)}
}
struct RoadTurn: Sendable {
    var junction:Int,local:Int,src:Int,dst:Int
    var turn:Maneuver
    var allowed:VehicleSet
    var length:Float
    var mask:SIMD4<UInt64>
    var staging:StagingBox?
}
struct Crossing:Sendable {
    struct TurnMeta:Sendable {
        var maneuver:Maneuver = .through
        var sourceArm:ArmID = ArmID(road:0,along:1)
        var sourcePriority:RightOfWay = .regular
        var enterBlocked=false
        var stopOffset:Float=0
        var defaultWait:Float?=nil
        var defaultGreenPhases:UInt16=0
        var defaultOpenRatio:Float=0
    }
    var node:Junction {
        didSet {refreshCache()}
    }
    var turns:[Int]
    var reference:Int
    var rasterScale:Float=1
    var isPaved=false
    var isTurningHeadReturn=false
    var centerPlane:V2 = .zero
    var isNoSignal=false
    var hasCustomSignal=false
    var customSignal:SignalProgram?=nil
    var defaultProgram:SignalProgram?=nil
    var hasDefaultProgram=false
    var defaultCycle:Int=0
    var defaultOffset:Double=0
    var defaultHasActuation=false
    var defaultEnabled=false
    var defaultPhaseDurations:[Double]=[]
    var defaultPhaseTotals:[Double]=[]
    var ruleSensitive=false
    var detectorKey:Int=0
    var armRoads:[Int]=[]
    var approaches:[Approach]=[]
    var turnMeta:[TurnMeta]=[]

    init(node:Junction,turns:[Int],reference:Int,rasterScale:Float=1) {
        self.node=node
        self.turns=turns
        self.reference=reference
        self.rasterScale=rasterScale
        refreshCache()
    }
    mutating func refreshCache() {
        isPaved=node.paved
        isTurningHeadReturn=node.returnPoint == .turningHead
        centerPlane=node.center.plane
        isNoSignal=node.returnPoint != nil || node.ramp || node.continuous
        let customRaw=node.active?.signal
        hasCustomSignal=customRaw != nil
        customSignal=customRaw.flatMap{$0.enabled ? $0:nil}
        let defProg=node.program([:])
        defaultProgram=defProg
        hasDefaultProgram=defProg != nil
        if let defProg {
            defaultCycle=defProg.cycle
            defaultOffset=Double(defProg.offset)
            defaultHasActuation=defProg.actuation != nil || defProg.heldPhase != nil
            defaultEnabled=defProg.enabled
            defaultPhaseDurations=defProg.phases.map{Double($0.duration)}
            defaultPhaseTotals=defProg.phases.map{Double($0.total)}
        } else {
            defaultCycle=0
            defaultOffset=0
            defaultHasActuation=false
            defaultEnabled=false
            defaultPhaseDurations=[]
            defaultPhaseTotals=[]
        }
        ruleSensitive = !isNoSignal && customRaw == nil && node.streetProgram != nil
        detectorKey=node.detectorKey
        var roads=[Int]()
        roads.reserveCapacity(node.arms.count)
        var apps=[Approach]()
        apps.reserveCapacity(node.arms.count+(node.active?.approaches.count ?? 0))
        for a in node.arms {
            if !roads.contains(a.road) {roads.append(a.road)}
            let aid=a.id
            if !apps.contains(where:{$0.id==aid}) {apps.append(node.entry(aid))}
        }
        if let configured=node.active?.approaches {
            for app in configured where !apps.contains(where:{$0.id==app.id}) {
                apps.append(app)
            }
        }
        armRoads=roads
        approaches=apps
        var meta=[TurnMeta]()
        meta.reserveCapacity(node.links.count)
        for link in node.links {
            let turn=node.turn(link)
            let app=entry(link.from.arm)
            var defWait:Float?=nil
            var defGreen:UInt16=0
            var defRatio:Float=0
            if let defProg {
                defWait=defProg.expectedWait(link.from.arm,turn,lane:link.from.lane)
                var open=0
                for (pi,phase) in defProg.phases.enumerated() {
                    if phase.heads.contains(where:{$0.arm==link.from.arm && $0.arrows(link.from.lane).permits(turn)}) {
                        open+=phase.duration
                    }
                    if pi<16,phase.heads.first(where:{$0.arm==link.from.arm})?.arrows(link.from.lane).permits(turn)==true {
                        defGreen |= (UInt16(1) << pi)
                    }
                }
                if turn == .rightTurn,defProg.freeRight(link.from.arm) {
                    defGreen = .max;defRatio=1
                }else{defRatio=Float(open)/Float(defaultCycle)}
            }
            var stop=app.stopOffset ?? 0
            // Extending a public turning head into a regional road retains
            // its U-turn. A straight seam has no paved mouth, so its nominal
            // stop line would be *inside* the sweep of an arriving ladder
            // truck. Project the arc onto this approach only and allow room
            // for the outside of the body beyond the centreline.
            if !isPaved,node.returnPoint == .midBlock,node.divider==nil,link.from.road != link.to.road,
               let arm=node.arms.first(where:{$0.id==link.from.arm}) {
                for back in node.links where back.from.road != arm.road && node.turn(back) == .turnAround {
                    for point in back.points {
                        stop=max(stop,dot(point.plane-centerPlane,arm.outward)+2.8)
                    }
                }
            }
            meta.append(TurnMeta(maneuver:turn,sourceArm:link.from.arm,sourcePriority:app.priority,
                                 enterBlocked:app.enterBlocked,stopOffset:stop,
                                 defaultWait:defWait,defaultGreenPhases:defGreen,defaultOpenRatio:defRatio))
        }
        turnMeta=meta
    }

    @inline(__always) func usesDefaultProgram(_ rules:[Int:Control])->Bool {
        if !ruleSensitive || rules.isEmpty {return true}
        for road in armRoads {
            if let c=rules[road],c.darkCorridor==true || c.signal {return false}
        }
        return true
    }
    @inline(__always) func program(_ rules:[Int:Control])->SignalProgram? {
        if usesDefaultProgram(rules) {return defaultProgram}
        return node.program(rules)
    }
    @inline(__always) func entry(_ id:ArmID)->Approach {
        for app in approaches where app.id==id {return app}
        return node.entry(id)
    }
    @inline(__always) static func usesDefaultProgram(of jPtr:UnsafePointer<Crossing>,rules:borrowing [Int:Control])->Bool {
        if !jPtr.pointee.ruleSensitive || rules.isEmpty {return true}
        for road in jPtr.pointee.armRoads {
            if let c=rules[road],c.darkCorridor==true || c.signal {return false}
        }
        return true
    }
    @inline(__always) static func isDefaultGreen(of jPtr:UnsafePointer<Crossing>,at seconds:Double,greenPhases:UInt16)->Bool {
        guard jPtr.pointee.defaultEnabled,seconds.isFinite,jPtr.pointee.defaultCycle>0 else{return false}
        if greenPhases == .max {return true}
        let n=jPtr.pointee.defaultPhaseTotals.count
        guard n>0 else{return false}
        let length=Double(jPtr.pointee.defaultCycle)
        let elapsed=seconds+jPtr.pointee.defaultOffset
        var clock=elapsed-floor(elapsed/length)*length
        for i in 0..<n {
            let total=jPtr.pointee.defaultPhaseTotals[i]
            if clock<total {
                return clock<jPtr.pointee.defaultPhaseDurations[i] && ((greenPhases & (UInt16(1) << i)) != 0)
            }
            clock-=total
        }
        return false
    }
    static func edgeDelay(
        of jPtr:UnsafePointer<Crossing>,
        local:Int,road:Int,sign:Int,turn:Maneuver,
        blueLight:Bool,emergency:Bool,hasClock:Bool,clock:Double,nextBase:Float,
        rules:borrowing [Int:Control],hasRules:Bool,
        junctionIndex:Int,fallback:inout [Int:SignalProgram]
    )->Float? {
        if jPtr.pointee.node.controlBoundary {return 0}
        if blueLight {return 0.95}
        let meta=jPtr.pointee.turnMeta[local]
        let priority=meta.sourcePriority
        var delay:Float=priority == .fullStop ? 3.5:priority == .giveWay ? 2.4:priority == .priority ? 0.12:0.55
        let useDefault=jPtr.pointee.hasCustomSignal ? !jPtr.pointee.isNoSignal:(hasRules ? Self.usesDefaultProgram(of:jPtr,rules:rules):true)
        if useDefault {
            if jPtr.pointee.hasDefaultProgram {
                guard let wait=meta.defaultWait else{return nil}
                delay=emergency ? min(2,wait):wait
                if !jPtr.pointee.defaultHasActuation,hasClock {
                    let green=jPtr.pointee.defaultPhaseTotals.count<=16
                        ? Self.isDefaultGreen(of:jPtr,at:clock+Double(nextBase),greenPhases:meta.defaultGreenPhases)
                        : jPtr.pointee.defaultProgram!.aspect(ArmID(road:road,along:-sign),turn,at:clock+Double(nextBase),lane:jPtr.pointee.node.links[local].from.lane) == .green
                    if green {delay*=0.2}
                }
            }
        } else {
            let key=ArmID(road:road,along:-sign)
            let controller:SignalProgram?
            if jPtr.pointee.hasCustomSignal {
                controller=jPtr.pointee.customSignal
            } else if let known=fallback[junctionIndex] {
                controller=known
            } else if let localProg=jPtr.pointee.node.program(rules) {
                fallback[junctionIndex]=localProg;controller=localProg
            } else {controller=nil}
            if let program=controller {
                let lane=jPtr.pointee.node.links[local].from.lane
                guard let wait=program.expectedWait(key,turn,lane:lane) else{return nil}
                delay=emergency ? min(2,wait):wait
                if program.actuation==nil,program.heldPhase==nil,hasClock,program.aspect(key,turn,at:clock+Double(nextBase),lane:lane) == .green {delay*=0.2}
            }
        }
        return delay
    }
    @inline(__always) func isDefaultGreen(at seconds:Double,greenPhases:UInt16)->Bool {
        guard defaultEnabled,seconds.isFinite,defaultCycle>0,!defaultPhaseTotals.isEmpty else{return false}
        if greenPhases == .max {return true}
        let length=Double(defaultCycle)
        let elapsed=seconds+defaultOffset
        var clock=elapsed-floor(elapsed/length)*length
        let n=defaultPhaseTotals.count
        for i in 0..<n {
            let total=defaultPhaseTotals[i]
            if clock<total {
                return clock<defaultPhaseDurations[i] && ((greenPhases & (UInt16(1) << i)) != 0)
            }
            clock-=total
        }
        return false
    }
}
struct LaneTopology:Sendable {
    struct Exit:Hashable {
        let node:Int,road:Int,dir:Int,lane:Int
        init(_ n:Int,_ key:LaneEnd){
            node=n;road=key.road;dir=key.along;lane=key.lane
        }
    }
    var borrowLanes=[Int:BorrowLane]()
    var borrowByKey=[BorrowKey:Int]()
    var runs=[Corridor]()
    var lanes=[DrivingLane]()
    var junctions=[Crossing]()
    var detectors=[Int:SignalDetector]()
    var turns=[RoadTurn]()
    var turnsFrom=[[Int]]()
    var station=[Float]()
    var byRoad=[Int:Range<Int>]()
    var ring=Set<Int>()
    var tidal=[TidalStrip]()
    var centroids=[V2]()
    var trafficSettings:[Int:Section]=[:]
    var speedDefaults:[RoadClass:Int]?
    var coordinateIndex=[Int:[Int]]()
    static func key(_ p:V2)->Int {Int(floor(p.x/48))+Int(floor(p.y/48))*4096}
    static let none = -1

    init(){}
    init(_ plan:Plan,network net:Network,base g:StreetGraph) {
        var borrowSites=[Int:BorrowSite]()
        station=Array(repeating:0,count:g.nodes.count)
        var inbound=[Exit:Int](),outbound=[Exit:Int]()
        trafficSettings=g.styles;speedDefaults=plan.speedDefaults
        // Lane-only cuts share the normal A* links, reservation maps and
        // steering curves. They never subdivide a road ID or its addresses.
        var extra=[Junction]()
        // New regional approaches use a freeway cross section. Restore a
        // return only on the adjoining local road, never on the freeway.
        let approaches=Set(plan.roads.lazy.filter{$0.group==399_999}.map(\.id))
        var returns=[Int:[Connector]]()
        for r in plan.roads {
            let id=r.id,base=g.first[id]!,last=r.path.count-1
            if r.ring {ring.insert(id)}
            if r.section.laneControl != nil {
                for i in 0..<r.section.count where r.section.reversible(i) {
                    if let schedule=r.section.laneControl?[i]?.tidal {
                        tidal.append(TidalStrip(road:id,slot:i,sign:r.section.sign(i),schedule:schedule))
                    }
                }
            }
            for j in 0...last {
                let k=base+j
                coordinateIndex[Self.key(g.nodes[k].xyz.plane),default:[]].append(k)
                if j>0 {station[k]=station[k-1]+simd_distance(g.nodes[k].xyz,g.nodes[k-1].xyz)}
            }
            let length=station[base+last]
            guard length>0.01 else{continue}
            struct Mark {
                var pos:Float,node:Int
                var before:Float,after:Float
            }
            var cuts=[Mark]()
            for index in net.byRoad[id] ?? [] {
                let node=net.junctions[index]
                let arms=node.arms.filter{$0.road==id}
                guard let a=arms.first else{continue}
                let j=clamp(Int(a.pos),0,last-1)
                var s=mixF(station[base+j],station[base+j+1],clamp(a.pos-Float(j),0,1))
                if r.ring && s>=length-0.02 {s=0}
                var mark=Mark(pos:s,node:index,before:0,after:0)
                for arm in arms {
                    if let m=arm.mouth,node.paved {
                        let d=(station[base+m.index]-s)*Float(arm.along)
                        let meters=r.ring && d < -0.01 ? length+d:d
                        if arm.along>0 {mark.after=max(0,meters)}else{mark.before=max(0,meters)}
                    }
                }
                cuts.append(mark)
                // A regional extension of a formerly public turning head
                // must keep its return movement. Saved responders and
                // buses may already be committed to that exact lane pair.
                if node.continuous,!node.controlBoundary,!r.regionMaintained,!r.ring,
                   node.arms.contains(where:{approaches.contains($0.road)}),
                   r.section.ending != .temporaryEnd,r.section.kind != .freeway,
                   r.section.profile != .bridge,r.section.twoWayRoad,
                   min(s,length-s)<0.06,
                   let head=Junction.atDivider(r,axis:Chainage(net.fitted(r)),opening:nil,terminal:s>length/2) {
                    returns[index]=head.links
                }
            }
            if !r.ring && r.section.twoWayRoad {
                let freeHeads=[false,true].filter{lastEnd in
                    r.section.ending != .temporaryEnd && (r.section.ending == .turningHead ||
                      (r.section.profile != .bridge && r.section.kind != .freeway))
                    && !cuts.contains{abs($0.pos-(lastEnd ? length:0))<0.06}
                }
                if r.openings != nil || !freeHeads.isEmpty {
                    let rule=Chainage(net.fitted(r))
                    func insert(_ node:Junction?,_ s:Float){
                        guard let node else{return}
                        let pos=rule.position(s),j=clamp(Int(pos),0,last-1)
                        let meters=mixF(station[base+j],station[base+j+1],pos-Float(j))
                        if cuts.contains(where:{abs($0.pos-meters)<0.03}) {return}
                        cuts.append(Mark(pos:meters,node:net.junctions.count+extra.count,before:0,after:0))
                        extra.append(node)
                    }
                    for m in r.openings ?? [] {
                        let start=extra.count
                        insert(.atDivider(r,axis:rule,opening:m,terminal:nil),m.station)
                        if extra.count>start,m.borrow != nil,let site=net.borrowSite(road:r.id,cut:m.id) {
                            borrowSites[net.junctions.count+start]=site
                        }
                    }
                    for end in freeHeads {insert(.atDivider(r,axis:rule,opening:nil,terminal:end),end ? rule.length:0)}
                }
            }
            // Controls are anchored to the design survey. Convert to the
            // running surface's 3D distance once, including grades and rings.
            var boundaries=[Float:Float]()
            if r.orders?.contains(where:{$0.span != nil})==true {
                let design=Chainage(net.design.alignment(r)),physical=Chainage(net.fitted(r))
                if r.ring,let orders=r.orders,orders.contains(where:{item in
                    guard let span=item.span else{return false}
                    return (span.start==0) != (span.end==1)
                }),!cuts.contains(where:{$0.pos<0.16 || length-$0.pos<0.16}) {
                    // A local edit can end at the drawing seam. Keep the two
                    // arcs distinct even when no side road joins there.
                    cuts.append(Mark(pos:0,node:net.junctions.count+extra.count,before:0,after:0))
                    extra.append(.control(r,axis:physical,at:0))
                }
                for f in r.policyBounds {
                    let at=design.position(f*design.length),j=clamp(Int(at),0,last-1)
                    let pos=mixF(station[base+j],station[base+j+1],clamp(at-Float(j),0,1))
                    boundaries[f]=pos
                    guard pos>0.05,pos<length-0.05,!cuts.contains(where:{abs($0.pos-pos)<0.16}) else{continue}
                    let m=physical.station(j,clamp(at-Float(j),0,1))
                    cuts.append(Mark(pos:pos,node:net.junctions.count+extra.count,before:0,after:0))
                    extra.append(.control(r,axis:physical,at:m))
                }
            }
            cuts.sort{($0.pos,$0.node)<($1.pos,$1.node)}
            if r.ring && !cuts.isEmpty {
                var final=cuts[0];final.pos+=length
                cuts.append(final)
            } else {
                if (cuts.first?.pos ?? length)>0.01 {cuts.insert(Mark(pos:0,node:-1,before:0,after:0),at:0)}
                if (cuts.last?.pos ?? 0)<length-0.01 {cuts.append(Mark(pos:length,node:-1,before:0,after:0))}
            }
            let first=runs.count
            for (a,b) in zip(cuts,cuts.dropFirst()) {
                guard b.pos>a.pos+0.01 else{continue}
                let lower=a.pos+min(a.after,(b.pos-a.pos)*0.49)
                let upper=b.pos-min(b.before,(b.pos-a.pos)*0.49)
                let key=runs.count
                let laneStart=lanes.count
                let rules=(r.orders ?? []).filter{rule in
                    if let span=rule.span {
                        let m=((a.pos+b.pos)*0.5).truncatingRemainder(dividingBy:length)
                        return m>=(boundaries[span.start] ?? 0) && m<(boundaries[span.end] ?? length)
                    }
                    return rule.inside(a.pos,b.pos,length,ring:r.ring)
                }
                let s=r.section
                let sectionHasRev=s.laneControl != nil && (0..<s.count).contains(where:{s.reversible($0)})
                let sectionLaneCount=max(1,s.count)
                let sectionIsTurningHead=s.ending == .turningHead
                let sectionHasDivide=s.divide>0
                let sectionHalfLanes=s.lanes/2
                let sectionCustom=s.custom
                for i in 0..<s.count {
                    let declared=s.sign(i),role=s.role(i)
                    let fallback=s.laneControl?[i]
                    let count=fallback?.tidal==nil ? 1:2
                    for side in 0..<count {
                    let sign=side==0 ? declared:-declared
                    let limit=Float(PostedLimit.configured(s,rules,lane:i,sign:sign))
                    let rights=s.rights(i,direction:sign,orders:rules)
                    var lane=DrivingLane(corridor:key,road:id,number:i,sign:sign,offset:s.offset(i),
                        limit:limit,allowed:rights.allowed,change:rights.change,role:role,sealed:rights.closed,
                        hasSectionCache:true,hasPostedLimit:Int(limit)>0,
                        defaultSpeed:Float(PostedLimit.value(Int(limit),category:s.kind,control:nil,template:speedDefaults?[s.kind]))/3.6,
                        roadLaneCount:sectionLaneCount,isTurningHead:sectionIsTurningHead,
                        hasDivide:sectionHasDivide,halfLanes:sectionHalfLanes,
                        isCustomLayout:sectionCustom,hasReversible:sectionHasRev,
                        firstNode:base,nodeCount:last+1)
                    let begin=sign>0 ? a.node:b.node,end=sign>0 ? b.node:a.node
                    if begin>=0 {outbound[Exit(begin,LaneEnd(road:id,lane:i,along:sign))]=lanes.count}
                    if end>=0 {inbound[Exit(end,LaneEnd(road:id,lane:i,along:-sign))]=lanes.count}
                    lane.admitsDispatch=rights.canDispatch
                    lanes.append(lane)
                    }
                }
                runs.append(Corridor(road:id,start:a.pos,end:b.pos,length:length,lo:lower,hi:upper,from:a.node,to:b.node,lanes:laneStart..<lanes.count))
                for rule in rules {
                    if rule.walk==false {runs[key].footSides &= rule.sign<0 ? 2:1}
                    if rule.parking==false {runs[key].parkingSides &= rule.sign<0 ? 2:1}
                }
                let u=Int(min(Float(last),((a.pos+b.pos)*0.5).truncatingRemainder(dividingBy:length)*Float(last)/length))
                centroids.append(g.nodes[base+u].xyz.plane)
            }
            byRoad[id]=first..<runs.count
        }
        turnsFrom=Array(repeating:[],count:lanes.count)
        for i in 0..<(net.junctions.count+extra.count) {
            var node=i<net.junctions.count ? net.junctions[i]:extra[i-net.junctions.count]
            if let links=returns[i] {
                node.links+=links
                node.returnPoint = .midBlock
            }
            let extent=max(12,node.arms.compactMap{$0.mouth?.reach}.max() ?? node.span*2.8)
            var crossing=Crossing(node:node,turns:[],reference:node.arms.map(\.road).min() ?? 0,rasterScale:7.60/extent)
            for (j,link) in node.links.enumerated() {
                guard let src=inbound[Exit(i,link.from)],let dst=outbound[Exit(i,link.to)] else{continue}
                let a=lanes[src],b=lanes[dst],turn=crossing.turnMeta[j].maneuver
                var permitted=a.allowed.intersection(b.allowed)
                if let extra=node.active?.movement(link.from) {permitted.formIntersection(extra.allowed)}
                let lead:Float=(node.arms.first{$0.id==link.from.arm}?.mouth?.lead ?? 0)+(node.arms.first{$0.id==link.to.arm}?.mouth?.lead ?? 0)
                let tape=ReservationPath(link.points,center:node.center.plane,factor:crossing.rasterScale)
                let mask=tape.cells,meters=lead+tape.metres
                let step=RoadTurn(junction:i,local:j,src:src,dst:dst,turn:turn,allowed:permitted,
                                  length:node.paved || (node.returnPoint != nil && turn == .turnAround) ? meters:0,mask:mask,
                                  staging:node.staging(link.from)==nil ? nil:StagingBox(node,link,scale:crossing.rasterScale))
                crossing.turns.append(turns.count)
                turnsFrom[src].append(turns.count)
                turns.append(step)
            }
            junctions.append(crossing)
        }
        // Append after all normal IDs so existing saves keep their bindings.
        for id in borrowSites.keys.sorted() {
            guard let site=borrowSites[id] else{continue}
            let dedicated=site.required ? addBorrowRoute(site,inlet:id,inbound:inbound,outbound:outbound):nil
            if let lane=BorrowLane(site,inlet:id,dedicated:dedicated,network:self) {
                borrowLanes[id]=lane
                borrowByKey[BorrowKey(road:site.road,cut:site.cut)]=id
            }
        }
        refreshDetectors()
    }
    func corridors(_ node:Int,road:Int)->[Int] {
        guard station.indices.contains(node),let range=byRoad[road] else{return []}
        var matches=[Int]()
        for key in range {
            let run=runs[key]
            // Only a ring shares station zero with the end of its last
            // corridor. An open approach must travel past every junction.
            let d=ring.contains(road) ? run.unwrap(station[node]):station[node]
            if d>=run.start-0.01 && d<=run.end+0.01 {matches.append(key)}
            else if ring.contains(road) && d==run.length && run.start==0 {matches.append(key)}
        }
        return matches
    }
    @inline(__always) func speed(_ lane: DrivingLane, control:Control?) -> Float {
        if lane.hasSectionCache {
            if lane.hasPostedLimit {return lane.defaultSpeed}
            if let speed=control?.postedSpeed {return Float(speed)/3.6}
            return lane.defaultSpeed
        }
        let kind=trafficSettings[lane.road]?.kind
        return Float(PostedLimit.value(Int(lane.limit),category:kind,control:control,template:kind.flatMap{speedDefaults?[$0]}))/3.6
    }
    func permits(_ turn:RoadTurn,_ profile:TravelProfile)->Bool {
        turn.allowed.allows(profile.user) || (profile.blueLight && lanes[turn.src].emergencyCapable && lanes[turn.dst].emergencyCapable)
    }
    func hasPassage(_ laneID:Int, _ profile:TravelProfile,_ rules:[Int:Control],_ closed:Set<Int>)->Bool {
        let l=lanes[laneID],user=profile.user
        if profile.prohibited || (!l.allowed.allows(user) && !(profile.blueLight && l.emergencyCapable)) || profile.avoidRuns.contains(l.corridor) || closed.contains(l.road) || profile.avoidLanes.contains(laneID) {return false}
        if l.loanInlet>=0 && !allowsBorrowing(l.loanInlet,profile,rules) {return false}
        if !tidal.isEmpty,let style=trafficSettings[l.road],style.reversible(l.number),
           style.flow(l.number,rule:rules[l.road]) != l.sign {return false}
        guard let c=rules[l.road] else{return true}
        if (user == .privateCar || user == .taxiCab || user == .rideHail) && !c.allowCars {return false}
        if user == .freightTruck && !c.allowTrucks {return false}
        return c.speed>0
    }
}
/// A 16×16 conflict map. Work backwards from the exit so the same code can
/// rasterise the complete movement and the portion still ahead of the tail.
/// Each segment is subdivided in raster space, including unusually long links.
struct ReservationPath {
    var cells=SIMD4<UInt64>.zero
    var metres:Float=0
    init(_ points:[V3],center:V2,factor:Float,beforeExit:Float = .infinity) {
        let count=points.count
        guard count>0,beforeExit>0 else{return}
        points.withUnsafeBufferPointer { buf in
            let pts=buf.baseAddress!
            var c0:UInt64=0,c1:UInt64=0,c2:UInt64=0,c3:UInt64=0
            @inline(__always) func mark(_ p:V2) {
                let k=clamp(Int(p.x),0,15)+clamp(Int(p.y),0,15)*16
                let bit:UInt64 = 1 &<< (k & 63)
                switch k >> 6 {
                case 0: c0 |= bit
                case 1: c1 |= bit
                case 2: c2 |= bit
                default: c3 |= bit
                }
            }
            var end=(pts[count-1].plane-center)*factor+8
            mark(end)
            if count>=2 {
                var i=count-1
                while i>=1 {
                    let pPrev=pts[i-1]
                    let span=distance(pPrev,pts[i])
                    let start=(pPrev.plane-center)*factor+8
                    let spacing=max(1,Int(ceil(simd_reduce_max(abs(start-end))*1.62)))
                    let fSpacing=Float(spacing)
                    var j=1
                    while j<=spacing {
                        let frac=Float(j)/fSpacing
                        let p=lerp(end,start,frac)
                        mark(p)
                        if metres+span*frac>=beforeExit {
                            cells=SIMD4(c0,c1,c2,c3)
                            return
                        }
                        j+=1
                    }
                    metres+=span
                    end=start
                    i-=1
                }
            }
            cells=SIMD4(c0,c1,c2,c3)
        }
    }
}
extension Crossing {
    func occupied(_ turn:RoadTurn,metresLeft:Float)->SIMD4<UInt64> {
        if metresLeft>=turn.length || !isPaved || !node.links.indices.contains(turn.local) {return turn.mask}
        return ReservationPath(node.links[turn.local].points,center:centerPlane,
                               factor:rasterScale,beforeExit:metresLeft).cells
    }
    static func occupied(of ptr:UnsafePointer<Crossing>,turn:RoadTurn,metresLeft:Float)->SIMD4<UInt64> {
        if metresLeft>=turn.length || !ptr.pointee.isPaved || !ptr.pointee.node.links.indices.contains(turn.local) {return turn.mask}
        return ReservationPath(ptr.pointee.node.links[turn.local].points,center:ptr.pointee.centerPlane,
                               factor:ptr.pointee.rasterScale,beforeExit:metresLeft).cells
    }
}
