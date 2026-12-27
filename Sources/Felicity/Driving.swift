import Foundation
import simd

struct LaneExcursion:Codable,Equatable,Sendable {
    var lane:Int
    var lateral:Float
    var enter,until:Float
    var run:Float
    var shoulder:Bool?
    var avoidance:Bool?
    var returnRun:Float?
    var approachNormal:V2?
    /// When a planned adjacent lane change encounters a parked car, cancel
    /// only the part of the shift already present in the sampled route.
    /// The sign records whether the original route headed toward the kerb.
    struct Overlap:Codable,Equatable,Sendable {
        let start,end:Float
        let outward:Bool
        var valid:Bool {start>=0 && start+0.1<end && end<10_000_000}
        func outerFraction(_ d:Float)->Float {
            let t=clamp((d-start)/max(0.1,end-start),0,1)
            let q=t*t*t*(10+t*(6*t-15))
            return outward ? q:1-q
        }
    }
    var overlap:Overlap?
    /// An optional passing manoeuvre was interrupted before the driver
    /// reached the neighbouring lane. Fade out the current lateral curve
    /// without changing either position or heading on the cancellation tick.
    var returningEarly:Bool?
    var rejoin:Float {until-(returnRun ?? run)}
    var valid:Bool {
        lane>=0 && (0.1...9.1).contains(abs(lateral)) && (0...10_000_000).contains(enter) &&
        (0.5...100).contains(run) && (0.5...100).contains(returnRun ?? run) &&
        (returningEarly==true ? (rejoin>=enter-0.011 && returnRun != nil && overlap==nil && shoulder != true)
                             : enter+run<=rejoin+0.011) && until<10_000_000 &&
        (approachNormal.map{abs(length_squared($0)-1)<0.014} ?? true) &&
        (overlap.map{$0.valid && avoidance==true && shoulder != true} ?? true)
    }
    func fraction(at meters:Float)->Float {
        let into=(meters-enter)/max(0.1,run)
        let back=(until-meters)/max(0.1,returnRun ?? run)
        if returningEarly==true {
            let a=clamp(into,0,1),b=clamp(back,0,1)
            return (a*a*a*(10+a*(6*a-15)))*(b*b*b*(10+b*(6*b-15)))
        }
        if let overlap,overlap.outward {
            // Cancel further drift first. Pulling a partially merged car
            // back by a full lane width would swing its tail into the
            // neighbouring queue. Carry the exact starting tangent through
            // the transition, then centre on the inner lane more gradually.
            guard meters>enter,back>0 else{return 0}
            let from=overlap.outerFraction(enter),current=overlap.outerFraction(meters)
            let d=meters-enter
            let a=clamp(d/(from<0.5 ? max(12,run):run),0,1),b=min(back,1)
            let held=from+(current-from)/(1+d/0.28)
            let offset=current-held*(1-a*a*a*(10+a*(6*a-15)))
            return clamp(offset,0,1)*(b*b*b*(10+b*(6*b-15)))
        }
        let t=clamp(min(into,back),0,1)
        let f=t*t*t*(10+t*(6*t-15))
        return f*(overlap?.outerFraction(meters) ?? 1)
    }
}
struct DriverState:Codable,@unchecked Sendable {
    struct Payload:Codable,Sendable,Equatable {
        var id:Int
        var gate=0,leg=0
        var granted=false
        var stageStop:Float?
        var through:Int?
        var stopped:Float=0
        var acceleration:Float=0
        var gearPause:Float?
        var borrowed:BorrowRun?
        var steeringAxis:V2?
        var dwell:Float=0
        var weave:LaneExcursion?
        var yieldingAtKerb:Int?
        var changes=0
        var feePaid=0
        var passengerID:Int?
        var roadHabits:RoadHabits?
        var patrolBase:Int?
        var cab:CabBooking?
        var cargoID:Int?
        var wagons:WagonLoad?
        var emptyReturn:Bool?
        var taskID:Int?
        var deliveryID:Int?
        var courierID:Int?
        var operatorID:Int?
        var unloading:Int?
        var consignments:[Consignment]?
        var assignment:CallKind?
        var parking:SpaceBooking?
        var stopIndex=0
        var riders=0
        var departure:DepartureLoad?
        var previousPosition:V3?
        var previousDir:V2?
        var joint:JointHistory?
        var footOffset:Float?
        var street:StreetParty?
        var hire:HireLeg?
        var nextChoice:Float=0
        var nextDetour:Double?
        var detours:Int?
        var spawnAt:Double=0
        var dueAt:Int?
        var wheelAngle:Float=0
        var braking=false
        var side:Int=0
    }
    private final class Storage:ManagedBuffer<Payload,Void> {
        @inline(never) static func create(_ data:Payload)->Storage {
            unsafeDowncast(create(minimumCapacity:0){_ in data},to:Storage.self)
        }
        @inline(never) static func copy(_ other:Storage)->Storage {
            other.withUnsafeMutablePointerToHeader { ptr in
                unsafeDowncast(create(minimumCapacity:0){_ in UnsafePointer(ptr).pointee},to:Storage.self)
            }
        }
    }
    private var storage:Storage
    // Derived from one simulation step. Excluded from the Codable payload.
    var pace:RoadPace?
    @inline(__always) private mutating func ensureUnique() {
        if !isKnownUniquelyReferenced(&storage) {copyStorage()}
    }
    @inline(never) private mutating func copyStorage() {
        storage=Storage.copy(storage)
    }
    @inline(__always) mutating func modify<R>(_ body:(inout Payload)->R)->R {
        ensureUnique()
        return storage.withUnsafeMutablePointerToHeader { body(&$0.pointee) }
    }
    @inline(__always) borrowing func read<R>(_ body:(UnsafePointer<Payload>)->R)->R {
        storage.withUnsafeMutablePointerToHeader { body(UnsafePointer($0)) }
    }
    init(
        id:Int,gate:Int=0,leg:Int=0,granted:Bool=false,stageStop:Float?=nil,through:Int?=nil,
        stopped:Float=0,acceleration:Float=0,dwell:Float=0,weave:LaneExcursion?=nil,
        yieldingAtKerb:Int?=nil,changes:Int=0,feePaid:Int=0,passengerID:Int?=nil,
        roadHabits:RoadHabits?=nil,patrolBase:Int?=nil,cab:CabBooking?=nil,cargoID:Int?=nil,
        wagons:WagonLoad?=nil,emptyReturn:Bool?=nil,taskID:Int?=nil,deliveryID:Int?=nil,
        courierID:Int?=nil,operatorID:Int?=nil,unloading:Int?=nil,consignments:[Consignment]?=nil,
        assignment:CallKind?=nil,parking:SpaceBooking?=nil,stopIndex:Int=0,riders:Int=0,
        previousPosition:V3?=nil,previousDir:V2?=nil,joint:JointHistory?=nil,footOffset:Float?=nil,
        street:StreetParty?=nil,hire:HireLeg?=nil,nextChoice:Float=0,nextDetour:Double?=nil,
        detours:Int?=nil,spawnAt:Double=0,dueAt:Int?=nil,wheelAngle:Float=0,braking:Bool=false,side:Int=0
    ) {
        storage=Storage.create(Payload(
            id:id,gate:gate,leg:leg,granted:granted,stageStop:stageStop,through:through,
            stopped:stopped,acceleration:acceleration,dwell:dwell,weave:weave,
            yieldingAtKerb:yieldingAtKerb,changes:changes,feePaid:feePaid,passengerID:passengerID,
            roadHabits:roadHabits,patrolBase:patrolBase,cab:cab,cargoID:cargoID,
            wagons:wagons,emptyReturn:emptyReturn,taskID:taskID,deliveryID:deliveryID,
            courierID:courierID,operatorID:operatorID,unloading:unloading,consignments:consignments,
            assignment:assignment,parking:parking,stopIndex:stopIndex,riders:riders,
            previousPosition:previousPosition,previousDir:previousDir,joint:joint,footOffset:footOffset,
            street:street,hire:hire,nextChoice:nextChoice,nextDetour:nextDetour,
            detours:detours,spawnAt:spawnAt,dueAt:dueAt,wheelAngle:wheelAngle,braking:braking,side:side
        ))
    }
    init(from decoder:Decoder)throws {storage=Storage.create(try Payload(from:decoder))}
    // Compare exactly what is stored. The transient road pace belongs
    // only to the most recent simulation step.
    var savedPayload:Payload {read{$0.pointee}}
    func encode(to encoder:Encoder)throws {try storage.withUnsafeMutablePointerToHeader { try UnsafePointer($0).pointee.encode(to:encoder) }}
    var id:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.id}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.id=newValue}}}
    var gate:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.gate}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.gate=newValue}}}
    var leg:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.leg}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.leg=newValue}}}
    var granted:Bool {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.granted}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.granted=newValue}}}
    var stageStop:Float? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.stageStop}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.stageStop=newValue}}}
    var through:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.through}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.through=newValue}}}
    var stopped:Float {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.stopped}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.stopped=newValue}}}
    var acceleration:Float {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.acceleration}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.acceleration=newValue}}}
    var dwell:Float {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.dwell}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.dwell=newValue}}}
    var weave:LaneExcursion? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.weave}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.weave=newValue}}}
    var yieldingAtKerb:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.yieldingAtKerb}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.yieldingAtKerb=newValue}}}
    var changes:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.changes}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.changes=newValue}}}
    var feePaid:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.feePaid}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.feePaid=newValue}}}
    var passengerID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.passengerID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.passengerID=newValue}}}
    var roadHabits:RoadHabits? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.roadHabits}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.roadHabits=newValue}}}
    var patrolBase:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.patrolBase}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.patrolBase=newValue}}}
    var cab:CabBooking? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.cab}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.cab=newValue}}}
    var cargoID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.cargoID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.cargoID=newValue}}}
    var wagons:WagonLoad? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.wagons}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.wagons=newValue}}}
    var emptyReturn:Bool? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.emptyReturn}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.emptyReturn=newValue}}}
    var taskID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.taskID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.taskID=newValue}}}
    var deliveryID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.deliveryID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.deliveryID=newValue}}}
    var courierID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.courierID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.courierID=newValue}}}
    var operatorID:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.operatorID}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.operatorID=newValue}}}
    var unloading:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.unloading}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.unloading=newValue}}}
    var consignments:[Consignment]? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.consignments}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.consignments=newValue}}}
    var assignment:CallKind? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.assignment}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.assignment=newValue}}}
    var parking:SpaceBooking? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.parking}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.parking=newValue}}}
    var stopIndex:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.stopIndex}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.stopIndex=newValue}}}
    var departure:DepartureLoad? {get{read{$0.pointee.departure}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.departure=newValue}}}
    var riders:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.riders}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.riders=newValue}}}
    var previousPosition:V3? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.previousPosition}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.previousPosition=newValue}}}
    var previousDir:V2? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.previousDir}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.previousDir=newValue}}}
    var joint:JointHistory? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.joint}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.joint=newValue}}}
    var footOffset:Float? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.footOffset}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.footOffset=newValue}}}
    var street:StreetParty? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.street}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.street=newValue}}}
    var hire:HireLeg? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.hire}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.hire=newValue}}}
    var nextChoice:Float {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.nextChoice}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.nextChoice=newValue}}}
    var nextDetour:Double? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.nextDetour}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.nextDetour=newValue}}}
    var detours:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.detours}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.detours=newValue}}}
    var spawnAt:Double {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.spawnAt}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.spawnAt=newValue}}}
    var dueAt:Int? {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.dueAt}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.dueAt=newValue}}}
    var wheelAngle:Float {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.wheelAngle}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.wheelAngle=newValue}}}
    var braking:Bool {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.braking}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.braking=newValue}}}
    var side:Int {@inline(__always) get{storage.withUnsafeMutablePointerToHeader{UnsafePointer($0).pointee.side}} set{ensureUnique();storage.withUnsafeMutablePointerToHeader{$0.pointee.side=newValue}}}
}
struct SpaceBooking:Codable,Sendable,Equatable {
    let key:Int
    let lot:Int
    let road:Int
    let position:V3
    let facing:V2
    var price:Int
    let garage:Int
    var point:Int?
    var hide:Bool?
    var crossFall:Float?
    var grade:Float?
    var unmarked:Bool?
}
struct TrafficOptions: Codable,Sendable,Equatable {
    var despawn=false
    var maxWait=180
    var laneChoice=true
    /// Optional so existing saves inherit the default population mix.
    var speedBiasPercent:Int?
    var speedBiasShare:Int {
        get {speedBiasPercent ?? 20}
        set {speedBiasPercent=clamp(newValue,0,100)}
    }
    var leisureRoutes=true
    var slowTown=false
    var allowGridlock=false
    var parkSearch=175
    var tollExempt=true
}
struct FlowCounters:Codable,Sendable,Equatable {
    var redWait:Int=0
    var priorityWait:Int=0
    var seconds:Double=0
    var queueMeterSeconds:Double=0
    var laneChanges=0
    var deniedTurns=0
    var removed=0
    var recovery=0
    var paid:Int64=0
    var boardings=0
    var alightings=0
    var passed=0
    var abandonedTrips=0
}
extension Move {
    var dimensions:V2 {
        borrowing get {
            if model == .freightLoco,let n=driver?.wagons?.wagons {return V2(VehicleModel.freightLoco.long+Float(n)*(VehicleModel.cargoWagon.long+0.12),VehicleModel.freightLoco.width)}
            if let model {return V2(model.long,model.width)}
            return switch kind {
            case 1:V2(7.3,2.45)
            case 2:V2(11.7,2.52)
            case 3:V2(18.7,2.85)
            case 4:V2(0.5,0.5)
            case 5:V2(20,6)
            case 6:V2(9,4)
            case 7:V2(29,9.3)
            case 8:V2(32,9)
            case 9:V2(1.7,0.65)
            case 10:V2(2.1,2.1)
            default:V2(4.64,1.88)
            }
        }
    }
    var dispatchedResponder:Bool {
        borrowing get {
            guard driver?.taskID != nil,driver?.emptyReturn != true,model?.aerial != true,
                  let work=driver?.assignment else{return false}
            return work == .fireEngine || work == .paramedic
        }
    }
    var priorityResponse:Bool {
        borrowing get {
            guard dispatchedResponder else{return false}
            // An ambulance may carry a patient on the leg back to hospital.
            return driver?.stopIndex==0 || driver?.assignment == .paramedic
        }
    }
    var roadUser:RoadUser {
        borrowing get {
            if kind==4 {return .pedestrian}
            if let u=guide?.user {return u}
            switch kind {
            case 1:return .freightTruck
            case 2:return .publicBus
            case 3:return .train
            case 4:return .pedestrian
            case 9:return .cyclist
            default:return .privateCar
            }
        }
    }
    @inline(__always) borrowing func activeAccess()->AccessRun? {
        guard let list=guide?.access else{return nil}
        for zone in list where zone.start<=distance && distance<zone.end {return zone}
        return nil
    }
    @inline(__always) borrowing func isReversing()->Bool {
        activeAccess()?.backwards(distance)==true || upcomingTurn?.backwards(cursor)==true
    }
    var currentLane:Int? {
        borrowing get {
            if kind==4 {return nil}
            guard let leg=driver?.leg,let segCount=guide?.segments.count,leg>=0 && leg<segCount,activeAccess()==nil else{return nil}
            if let weave=driver?.weave,weave.fraction(at:distance)>0.5 {return weave.lane}
            return guide!.segments[leg].lane(at:distance)
        }
    }
    var basePosition:V3 {borrowing get {lerp(route[cursor-1],route[cursor],progress)}}
    var baseDirection:V2 {borrowing get {unit((route[cursor]-route[cursor-1]).plane)}}
    var visualDirection:V2 {
        borrowing get {
            if guide?.access != nil,let course=kerbCourse {return course}
            let a=unit((route[cursor-1]-route[max(0,cursor-2)]).plane)
            let b=baseDirection,c=unit((route[min(cursor+1,route.count-1)]-route[cursor]).plane)
            let incoming=dot(a,b) < -0.72 ? (upcomingTurn?.changes.contains(cursor-1)==true ? -a:b):a
            let outgoing=dot(b,c) < -0.72 ? (upcomingTurn?.changes.contains(cursor)==true ? -c:b):c
            let heading=unit(lerp(incoming+b,b+outgoing,progress))
            if let s=driver?.weave {
                let direction=(s.fraction(at:distance+0.6)-s.fraction(at:distance-0.6))*s.lateral/1.2
                return unit(heading+(s.approachNormal ?? perp(heading))*direction)
            }
            let travel=length_squared(heading)>0.1 ? heading:b
            return driver?.borrowed?.tangent(travel,at:distance) ?? travel
        }
    }
    var roadPosition:V3 {
        borrowing get {
            var result=basePosition
            if let run=driver?.borrowed {result+=xyz(run.offset(distance),0)}
            if let lateral=driver?.footOffset {result+=xyz(perp(visualDirection)*lateral,0)}
            if let weave=driver?.weave {
                result+=xyz((weave.approachNormal ?? perp(baseDirection))*(weave.lateral*weave.fraction(at:distance)),0)
            }
            return result
        }
    }
    @inline(__always) borrowing func poseSnapshot()->(pos:V3,dir:V2) {
        let base=basePosition
        if guide?.access != nil,let course=kerbCourse {return (base,course)}
        let b=baseDirection
        let a=unit((route[cursor-1]-route[max(0,cursor-2)]).plane)
        let c=unit((route[min(cursor+1,route.count-1)]-route[cursor]).plane)
        let incoming=dot(a,b) < -0.72 ? (upcomingTurn?.changes.contains(cursor-1)==true ? -a:b):a
        let outgoing=dot(b,c) < -0.72 ? (upcomingTurn?.changes.contains(cursor)==true ? -c:b):c
        let heading=unit(lerp(incoming+b,b+outgoing,progress))
        let weave=driver?.weave
        let dir:V2
        if let s=weave {
            let direction=(s.fraction(at:distance+0.6)-s.fraction(at:distance-0.6))*s.lateral/1.2
            dir=unit(heading+(s.approachNormal ?? perp(heading))*direction)
        } else {
            dir=length_squared(heading)>0.1 ? heading:b
        }
        var result=base
        if let lateral=driver?.footOffset {result+=xyz(perp(dir)*lateral,0)}
        if let s=weave {
            result+=xyz((s.approachNormal ?? perp(b))*(s.lateral*s.fraction(at:distance)),0)
        }
        if let run=driver?.borrowed {
            return (result+xyz(run.offset(distance),0),run.tangent(dir,at:distance))
        }
        return (result,dir)
    }
    @inline(__always) borrowing func makeOccupancyBody(index i:Int)->(body:StreetOccupancy.Body,cellKey:Int,travels:Bool) {
        let (q,dir)=poseSnapshot()
        let travels=travelsOnRoad
        let cellKey=travels ? StreetOccupancy.key(q):0
        let lane=currentLane ?? -1
        let half=dimensions*0.5
        let crossing=driver?.granted ?? false
        let id=driver?.id ?? i
        let yielding=driver?.yieldingAtKerb
        let ped=kind==4 || (kind==9 && lane<0)
        var body=StreetOccupancy.Body(position:q,heading:dir,speed:rate,half:half,road:road,
                                      lane:lane,id:id,pedestrian:ped,crossing:crossing,yieldingAtKerb:yielding,next:-1)
        if let w=driver?.weave,lane==w.lane,w.shoulder != true,w.avoidance != true,
           w.returningEarly != true,let leg=driver?.leg,let segments=guide?.segments,segments.indices.contains(leg) {
            body.returnLane=segments[leg].exit
        }
        if let coupling=RoadCoupling(model) {
            let pose=coupling.rig(self)
            let yaw=driver?.joint?.yaw ?? coupling.initial(self,pose)
            body.position=pose.center;body.heading=isReversing() ? -pose.axis:pose.axis
            body.bend=coupling.spine(pose,yaw:yaw,inset:0.38*body.half.y)
        }else if body.crossing && body.half.x>4.5 && driver?.weave==nil {
            let end=body.half.x-0.38*body.half.y
            body.bend=VehicleSpine(front:sampleVehicle(end).plane,joint:q.plane,rear:sampleVehicle(-end).plane)
        }
        return (body,cellKey,travels)
    }
    var travelsOnRoad:Bool {borrowing get {kind<=3 || kind==9 || kind==4}}
    borrowing func approach()->SignalGate? {
        guard let gIdx=driver?.gate,let gCount=guide?.gates.count,gIdx>=0 && gIdx<gCount else{return nil}
        return guide!.gates[gIdx]
    }
}

/// Read-only snapshot during a microstep. Positions are never read back from partially
/// integrated vehicles. Each cell chains integer indices instead of allocating per car.
struct StreetOccupancy {
    struct Body {
        var position:V3
        var heading:V2
        var speed:Float
        var half:V2
        var road:Int
        var lane:Int
        var id:Int
        var pedestrian:Bool
        var crossing:Bool
        var yieldingAtKerb:Int?
        var next:Int
        var bend:VehicleSpine?
        var returnLane = -1
    }
    var members=[Body]()
    let kerb:[Int:KerbObstruction]?
    private var cellKeys=[Int]()
    private var cellHeads=[Int32]()
    private var cellMask:Int=0
    private var densityKeys=[Int]()
    private var densityCounts=[Int32]()
    private var densityMask:Int=0
    static let cellSize:Float=20
    @inline(__always) static func key(_ p:V3)->Int {Int(floor(p.x/cellSize))+Int(floor(p.z/cellSize))*4096}
    @inline(__always) private static func hashSlot(_ k:Int,_ mask:Int)->Int {
        let h=UInt(bitPattern:k) &* 0x9e3779b97f4a7c15
        return Int(truncatingIfNeeded:(h >> 32) ^ (h >> 48)) & mask
    }
    @inline(__always) func laneDensity(_ lane:Int)->Int {
        guard lane>=0,densityMask>0 else{return 0}
        var slot=Self.hashSlot(lane,densityMask)
        while true {
            let k=densityKeys[slot]
            if k==lane {return Int(densityCounts[slot])}
            if k == -1 {return 0}
            slot=(slot+1) & densityMask
        }
    }
    init(_ vehicles:borrowing [Move],obstructions:[Int:KerbObstruction]?=nil){
        kerb=obstructions
        let obsCount=obstructions?.count ?? 0
        let total=vehicles.count+obsCount
        members.reserveCapacity(total)
        var cap=64
        let target=max(1,total*4)
        while cap<target {cap <<= 1}
        cellMask=cap-1
        cellKeys=[Int](repeating:Int.min,count:cap)
        cellHeads=[Int32](repeating:-1,count:cap)
        var dCap=64
        let dTarget=max(1,vehicles.count*4)
        while dCap<dTarget {dCap <<= 1}
        densityMask=dCap-1
        densityKeys=[Int](repeating:-1,count:dCap)
        densityCounts=[Int32](repeating:0,count:dCap)

        let cMask=cellMask,dMask=densityMask
        let vCount=vehicles.count
        cellKeys.withUnsafeMutableBufferPointer { ck in
            cellHeads.withUnsafeMutableBufferPointer { ch in
                densityKeys.withUnsafeMutableBufferPointer { dk in
                    densityCounts.withUnsafeMutableBufferPointer { dc in
                        for i in 0..<vCount {
                            var (body,k,travels)=vehicles[i].makeOccupancyBody(index:i)
                            if travels {
                                var slot=Self.hashSlot(k,cMask)
                                while true {
                                    let existing=ck[slot]
                                    if existing==k {
                                        body.next=Int(ch[slot])
                                        ch[slot]=Int32(i)
                                        break
                                    }
                                    if existing==Int.min {
                                        ck[slot]=k
                                        ch[slot]=Int32(i)
                                        break
                                    }
                                    slot=(slot+1) & cMask
                                }
                                if body.lane>=0 {
                                    var ds=Self.hashSlot(body.lane,dMask)
                                    while true {
                                        let existing=dk[ds]
                                        if existing==body.lane {dc[ds]+=1;break}
                                        if existing == -1 {dk[ds]=body.lane;dc[ds]=1;break}
                                        ds=(ds+1) & dMask
                                    }
                                }
                            }
                            members.append(body)
                        }
                        if let obstructions {
                            for (id,object) in obstructions {
                                let k=Self.key(object.position)
                                var slot=Self.hashSlot(k,cMask)
                                var nextIdx = -1
                                let bodyIndex=Int32(members.count)
                                while true {
                                    let existing=ck[slot]
                                    if existing==k {
                                        nextIdx=Int(ch[slot])
                                        ch[slot]=bodyIndex
                                        break
                                    }
                                    if existing==Int.min {
                                        ck[slot]=k
                                        ch[slot]=bodyIndex
                                        break
                                    }
                                    slot=(slot+1) & cMask
                                }
                                let body=Body(position:object.position,heading:object.axis,speed:0,half:object.half,
                                    road:object.road,lane:-2,id:id,pedestrian:false,crossing:false,next:nextIdx)
                                members.append(body)
                            }
                        }
                    }
                }
            }
        }
    }
    @inline(__always) func nearby(_ p:V3,tiles:Int=1,vertical:Float=2.65,_ visit:(Body)->Void) {
        indexedNearby(p,tiles:tiles,vertical:vertical) { _,body in visit(body) }
    }
    @inline(__always) func indexedNearby(_ p:V3,tiles:Int,vertical:Float,_ visit:(Int,Body)->Void) {
        let baseKey=Self.key(p)
        let mask=cellMask
        cellKeys.withUnsafeBufferPointer { ck in
            cellHeads.withUnsafeBufferPointer { ch in
                members.withUnsafeBufferPointer { mb in
                    for y in -tiles...tiles {
                        let rowKey=baseKey+y*4096
                        for x in -tiles...tiles {
                            let k=rowKey+x
                            var slot=Self.hashSlot(k,mask)
                            var index = -1
                            while true {
                                let existing=ck[slot]
                                if existing==k {index=Int(ch[slot]);break}
                                if existing==Int.min {break}
                                slot=(slot+1) & mask
                            }
                            while index>=0 {
                                let body=mb[index]
                                if abs(body.position.y-p.y)<vertical {visit(index,body)}
                                index=body.next
                            }
                        }
                    }
                }
            }
        }
    }
    func freeExit(of gate:SignalGate,for i:Int,network:borrowing LaneTopology,following:Float=0)->Bool {
        exitBlocker(of:gate,for:i,network:network,following:following)==nil
    }
    /// Expose the same blocker used by the arbiter to the queue inspector.
    func exitBlocker(of gate:SignalGate,for i:Int,network:borrowing LaneTopology,following:Float=0)->Int? {
        if !network.turns.indices.contains(gate.link){return nil}
        let move=network.turns[gate.link]
        let ptsCount=network.junctions[move.junction].node.links[move.local].points.count
        guard ptsCount>1 else{return nil}
        let q=network.junctions[move.junction].node.links[move.local].points[ptsCount-1]
        let dir=unit((q-network.junctions[move.junction].node.links[move.local].points[ptsCount-2]).plane)
        var blocker:Int?
        let me=members[i]
        let reach=me.half.x*2+following+11
        nearby(q,tiles:clamp(Int(ceil(reach/Self.cellSize)),1,5)){other in
            if me.id==other.id || other.pedestrian || other.speed>2.5 || blocker != nil{return}
            let r=(other.position-q).plane
            let along=dot(r,dir)
            if along > -1 && along < me.half.x*2+other.half.x+1.5+following && abs(cross2(r,dir))<me.half.y+other.half.y {blocker=other.id}
        }
        return blocker
    }
    struct Leader {
        var gap:Float=Float.infinity
        var speed:Float=0
        var id:Int?
        var driveway=false
        var obstacleLength:Float=0
    }
    /// Bidirectional pedestrians occupy the two sides of the footway. A local
    /// lateral force creates a passing pocket at the landing of a crossing.
    func lateralAvoidance(_ i:Int)->Float {
        let me=members[i],h=me.heading,normal=perp(h)
        var shift:Float=0.285+0.17*(hashF(me.id*73)-0.5)
        nearby(me.position){b in
            if !b.pedestrian || b.id==me.id {return}
            let d=(b.position-me.position).plane,s=dot(h,d)
            if s < -0.45 || s>2.6 {return}
            let w=dot(d,normal),radius=me.half.y+b.half.y+0.31
            if abs(w)>radius {return}
            let opposite=dot(h,b.heading) < -0.2
            let side:Float=opposite ? 1:abs(w)<0.02 ? (me.id<b.id ? 1:-1):(w>0 ? -1:1)
            shift+=side*max(0,radius-abs(w))*(1-min(1,abs(s)/2.6))*0.68
        }
        return clamp(shift,-0.62,0.62)
    }
    /// A tangent cast is deliberately cheap, but it can hit the side of a
    /// truck on the adjacent receiving lane halfway round a turn. Refine
    /// only those potential blockers against the actual upcoming curve.
    @inline(__always) static func sweptConflict(_ path:[V3],cursor:Int,start:V2,other:Body,radius:Float,horizon:Float)->Bool {
        let tip=other.heading*max(0,other.half.x-0.38*other.half.y)
        let u=other.position.plane-tip,v=other.position.plane+tip
        var a=start,left=horizon
        for k in cursor..<min(cursor+64,path.count) {
            let b=path[k].plane
            if let curve=other.bend {
                if curve.overlaps(a,b,radius) {return true}
            }else if TailClearance.overlap(a,b,u,v,radius:radius){return true}
            left-=length(b-a)
            if left<=0 {return false}
            a=b
        }
        // Preserve the conservative answer on a truncated, very dense path.
        return cursor+64<path.count
    }
    func leader(_ i:Int,lateral:Float=0,roadOnly:Bool=false,curve:[V3]?=nil,cursor:Int=0)->Leader {
        let me=members[i],dir=me.heading
        let center=me.position+xyz(perp(dir)*lateral,0)
        var result=Leader()
        nearby(center+xyz(dir*10,0)){other in
            if other.id==me.id || other.pedestrian != me.pedestrian || (roadOnly && other.road != me.road){return}
            let delta=(other.position-center).plane
            let forward=dot(delta,dir)
            let similarity=dot(dir,other.heading)
            if forward < -1.4 || forward>38 || similarity<(me.pedestrian ? 0.76:0.48) {return}
            // Use a shared longitudinal axis. With two individual projections,
            // merging vehicles can each see the other as their leader.
            let along=dot(delta,dir+other.heading)
            if abs(along)<0.04 ? other.id>me.id:along<0 {return}
            if me.pedestrian && me.crossing && !other.crossing {return}
            let w=abs(cross2(delta,dir))
            let safe=me.half.y+other.half.y+(me.pedestrian ? 0.08:0.22)
            let gap:Float
            if let bend=other.bend {
                guard let edge=bend.projection(on:dir,from:center.plane,radius:safe) else{return}
                gap=edge-0.38*other.half.y-me.half.x
            }else{
                if w>safe {return}
                gap=forward-other.half.x-me.half.x
            }
            if gap<result.gap || (gap==result.gap && other.id<(result.id ?? Int.max)) {
                if let curve,other.lane != me.lane || me.lane<0,
                   !Self.sweptConflict(curve,cursor:cursor,start:center.plane,other:other,radius:safe,
                                      horizon:max(14,forward+other.half.x+5)){return}
                result.gap=gap;result.speed=other.speed*similarity;result.id=other.id
                result.driveway=other.lane<0 && !other.crossing
                result.obstacleLength=other.id<0 ? 2*other.half.x:0
            }
        }
        return result
    }
    static func mergeClearance(_ me:Body,_ other:Body,along:Float)->Float {
        let ahead=along>0 ? other.speed:me.speed
        let behind=along>0 ? me.speed:other.speed
        let closing=max(0,behind-ahead)
        // Credit clearance that is already growing during the first part
        // of the shift. Keep the full standstill gap and closing reserve.
        let opening=max(0,ahead-behind)
        return other.half.x+me.half.x+2+max(behind*0.92-0.7*opening,closing*(1.4+closing/9))
    }
    func available(_ i:Int,lateral:Float,reservations:[V3])->Bool {
        let me=members[i],p=me.position+xyz(perp(me.heading)*lateral,0)
        let forward=me.heading
        var clear=true
        // A fast follower can cross several cells during the lateral shift.
        // Allow for its closing distance and the distance needed to match
        // speeds without requiring emergency braking from either driver.
        nearby(p,tiles:5){other in
            if other.id==me.id || other.pedestrian || !clear {return}
            let d=(other.position-p).plane,s=dot(d,forward)
            if abs(cross2(d,forward))>me.half.y+other.half.y+0.25 {return}
            if abs(s)<Self.mergeClearance(me,other,along:s) {clear=false}
        }
        return clear && !reservations.contains{distance_squared($0,p)<90}
    }
}

/// Non-conflicting movements may enter together. Opposing left turns, box-blocking,
/// pedestrian intervals and streams that merge to the same lane reserve shared cells.
struct IntersectionArbiter {
    private static let agingInterval:Float=5
    private static let maximumBoost=14
    struct Entry {
        let link:Int
        let source,target:Int
        let mask:SIMD4<UInt64>
        let length:Float
        let passed:Bool
        let entering:Bool
        let width,remaining:Float
        var rearPastLine:Float = -.infinity
        var spine:VehicleSpine?
    }
    struct SmallIntSet {
        var count:UInt8=0
        var a=0,b=0,c=0,d=0
        var overflow:Set<Int>?=nil
        @inline(never) private mutating func insertSlow(_ v:Int) {
            if overflow != nil {overflow!.insert(v);return}
            if a == v || b == v || c == v || d == v {return}
            overflow=Set([a,b,c,d,v])
        }
        mutating func insert(_ v:Int) {
            if count>=4 {insertSlow(v);return}
            if count==0 {a=v;count=1;return}
            if a == v {return}
            if count==1 {b=v;count=2;return}
            if b == v {return}
            if count==2 {c=v;count=3;return}
            if c == v {return}
            d=v;count=4
        }
        func contains(_ v:Int)->Bool {
            if count==0 {return false}
            if a == v {return true}
            if count==1 {return false}
            if b == v {return true}
            if count==2 {return false}
            if c == v {return true}
            if count==3 {return false}
            if d == v {return true}
            return overflow?.contains(v) ?? false
        }
    }
    struct SmallArmSet {
        var count:UInt8=0
        var a=ArmID(road:0,along:0),b=ArmID(road:0,along:0),c=ArmID(road:0,along:0),d=ArmID(road:0,along:0)
        var overflow:Set<ArmID>?=nil
        @inline(never) private mutating func insertSlow(_ v:ArmID) {
            if overflow != nil {overflow!.insert(v);return}
            if a == v || b == v || c == v || d == v {return}
            overflow=Set([a,b,c,d,v])
        }
        mutating func insert(_ v:ArmID) {
            if count>=4 {insertSlow(v);return}
            if count==0 {a=v;count=1;return}
            if a == v {return}
            if count==1 {b=v;count=2;return}
            if b == v {return}
            if count==2 {c=v;count=3;return}
            if c == v {return}
            d=v;count=4
        }
        func contains(_ v:ArmID)->Bool {
            if count==0 {return false}
            if a == v {return true}
            if count==1 {return false}
            if b == v {return true}
            if count==2 {return false}
            if c == v {return true}
            if count==3 {return false}
            if d == v {return true}
            return overflow?.contains(v) ?? false
        }
    }
    struct Occupied {
        var mask:SIMD4<UInt64> = .zero
        var departures=SmallIntSet()
        var arrivals=SmallIntSet()
        var walks=SmallArmSet()
        var paths=SmallArmSet()
        var vehicles=[Entry]()
        var swinging=false
        var pockets=[Int:SIMD4<UInt64>]()
        var occupiedLanes=SmallIntSet()
        // One raster cell can span several lanes on a wide junction.
        // A cell match alone must not lock a separate, parallel waiting bay.
        func conflicts(_ action:RoadTurn,excluding link:Int,graph:borrowing LaneTopology,width:Float)->Bool {
            for (key,bits) in pockets where key != link && (bits & action.mask) != .zero {
                guard let bay=graph.turns[key].staging else{return true}
                let path=graph.junctions[action.junction].node.links[action.local].points
                if TailClearance.overlap(bay.lane.stem,path,remaining:.infinity,radius:bay.halfWidth+width*0.5) {return true}
            }
            return false
        }
        func blocks(_ box:StagingBox,at junction:Int,graph:borrowing LaneTopology)->Bool {
            for (link,bits) in pockets where (bits & box.occupation) != .zero {
                guard let other=graph.turns[link].staging else{return true}
                if TailClearance.overlap(box.lane.origin.plane,box.lane.tip.plane,other.lane.origin.plane,
                                         other.lane.tip.plane,radius:box.halfWidth+other.halfWidth) {return true}
            }
            guard (mask & box.occupation) != .zero || swinging else{return false}
            for v in vehicles {
                let radius=box.halfWidth+v.width*0.5
                if let spine=v.spine,spine.crosses(box.lane.stem,radius:radius) {return true}
                if (v.mask & box.occupation) == .zero {continue}
                let link=graph.junctions[junction].node.links[graph.turns[v.link].local]
                if TailClearance.overlap(box.lane.stem,link.points,remaining:v.remaining,radius:radius) {return true}
            }
            return false
        }

        /// Opposing turns and conflicting kerb crossings remain exclusive.
        /// A platoon on the very same path may follow at a safe headway.
        /// Return the extra downstream storage it would consume.
        func requiredSpace(_ gate:SignalGate,_ graph:borrowing LaneTopology,width:Float)->Float? {
            guard graph.turns.indices.contains(gate.link) else{
                return paths.contains(gate.source.arm) ? nil:0
            }
            if walks.contains(gate.source.arm) || walks.contains(gate.target.arm) {return nil}
            let action=graph.turns[gate.link]
            guard action.junction==gate.junction,graph.junctions.indices.contains(gate.junction),
                  graph.junctions[gate.junction].node.links.indices.contains(action.local) else{return nil}
            if !pockets.isEmpty && conflicts(action,excluding:gate.link,graph:graph,width:width){return nil}
            if !swinging && !departures.contains(action.dst) && !arrivals.contains(action.src) && (mask & action.mask) == .zero {return 0}
            var storage:Float=0
            for v in vehicles {
                if v.link==gate.link {
                    // Followers using exactly the same ordered link can
                    // occupy it as a platoon after the previous rear bumper
                    // is clear. A turning platoon keeps a longer gap.
                    let minimum:Float=gate.turn == .through ? 1.58:2.95
                    if gate.turn == .turnAround || v.rearPastLine<minimum {return nil}
                    storage+=v.length+(gate.turn == .through ? 1.93:2.45)
                }else if v.target==action.dst || (v.entering && v.source==action.src) {return nil}
                else if let spine=v.spine,spine.crosses(graph.junctions[gate.junction].node.links[action.local].points,
                        radius:(v.width+width)*0.5+0.18) {return nil}
                else if (v.mask & action.mask) != .zero {
                    // Very wide intersections put both sides of a median
                    // in the same 16x16 cell. Resolve the actual swept
                    // clearance once the lead vehicle has entered.
                    guard v.passed else{return nil}
                    let links=graph.junctions[gate.junction].node.links
                    let tail=graph.turns[v.link]
                    let clearance=(v.width+width)*0.5+0.51
                    if TailClearance.overlap(links[action.local].points,links[tail.local].points,
                                             remaining:v.remaining,radius:clearance) {return nil}
                }
            }
            return storage
        }
    }
    struct Request {
        let index:Int,key:Int,rank:Int,eta:Float,id:Int,through:Int
    }
    struct RequestState {
        var stopDistance:Float = .infinity
        var turnSpeed:Float = .infinity
        var stageStop:Float?
        var granted=false
        var through:Int?
        var stopped:Float=0
        var red=false
    }
    private var borrowedConflicts=Set<Int>()
    private var reservedSlot=[Int32]()
    private var reservedList=[Occupied]()
    private(set) var verdicts=[RequestState?]()
    /// A blocked driver may request another legal exit. This only
    /// filters routes. The alternate turn still needs a fresh grant and
    /// the matching green indication on the following simulation step.
    func usableExit(_ gate:SignalGate,_ i:Int,_ graph:borrowing LaneTopology,_ field:borrowing StreetOccupancy)->Bool {
        guard graph.turns.indices.contains(gate.link),graph.turns[gate.link].junction==gate.junction,
              reservedSlot.indices.contains(gate.junction) else{return false}
        let slot=reservedSlot[gate.junction]
        let extra:Float
        if slot>=0 {
            guard let space=reservedList[Int(slot)].requiredSpace(gate,graph,width:field.members[i].half.y*2) else{return false}
            extra=space
        } else {
            extra=0
        }
        return field.freeExit(of:gate,for:i,network:graph,following:extra)
    }
    private var candidates=[Request]()
    private var staging=[Request]()
    private struct Arrival {
        let index,junction,link,rank,id:Int
        let eta,gap:Float
    }
    private var approaching=[Arrival]()
    private var signals=[Int:SignalProgram]()
    private var lightSlot=[Int32]()
    private var lightList=[Indications]()
    private var evaluated=Set<Int>()
    @inline(__always) private mutating func ensureReserved(_ junction:Int)->Int {
        let existing=reservedSlot[junction]
        if existing>=0 {return Int(existing)}
        let idx=reservedList.count
        reservedList.append(Occupied())
        reservedSlot[junction]=Int32(idx)
        return idx
    }
    private mutating func system(_ key:Int,_ graph:borrowing LaneTopology,_ rules:[Int:Control])->SignalProgram? {
        if graph.junctions[key].usesDefaultProgram(rules) {return graph.junctions[key].defaultProgram}
        if !evaluated.contains(key) {
            evaluated.insert(key)
            signals[key]=graph.junctions[key].node.program(rules)
        }
        return signals[key]
    }
    private mutating func claim(_ gate:SignalGate,_ graph:borrowing LaneTopology,length:Float,width:Float,tail:Float = -.infinity,spine:VehicleSpine?=nil) {
        let idx=ensureReserved(gate.junction)
        if graph.turns.indices.contains(gate.link),graph.turns[gate.link].junction==gate.junction {
            let link=graph.turns[gate.link]
            let advanced=gate.turn != .turnAround && tail>gate.line+0.94
            let mask:SIMD4<UInt64>
            if advanced {
                mask=graph.junctions.withUnsafeBufferPointer { jBuf in
                    Crossing.occupied(of:jBuf.baseAddress!.advanced(by:gate.junction),turn:link,metresLeft:gate.exit-tail+0.94)
                }
            } else {
                mask=link.mask
            }
            reservedList[idx].vehicles.append(
                Entry(link:gate.link,source:link.src,target:link.dst,mask:mask,length:length,
                      passed:tail>gate.line+3.3,entering:tail<gate.line+4.4,width:width,remaining:max(0,gate.exit-tail+0.94),
                      rearPastLine:tail-gate.line,spine:spine))
            if spine != nil {reservedList[idx].swinging=true}
            reservedList[idx].mask |= mask
            reservedList[idx].departures.insert(link.dst)
            if tail<gate.line+4.4 {
                reservedList[idx].arrivals.insert(link.src)
                reservedList[idx].paths.insert(gate.source.arm)
            }
            reservedList[idx].paths.insert(gate.target.arm)
        } else {reservedList[idx].walks.insert(gate.source.arm)}
    }
    private mutating func evaluateVehicle(
        _ i:Int,_ m:borrowing Move,snapshot:borrowing StreetOccupancy,graph:borrowing LaneTopology,
        rules:[Int:Control],time:Double,dt:Float,options:TrafficOptions,
        clocks:[Int:DetectorClock]?,hasClocks:Bool,curbs:[Int:Float],hasCurbs:Bool,
        curbFilter:SIMD4<UInt64>,useCurbFilter:Bool,jCount:Int
    ) {
        guard let gate=m.approach(),let driver=m.driver,gate.junction>=0 && gate.junction<jCount else{return}
        let dims=m.dimensions
        let length=dims.x,dist=m.distance,rate=m.rate,wait=m.wait
        let tail=dist-length*0.5
        let front=gate.line-dist-length*0.5
        let gap=max(0,front)
        let driverID=driver.id
        let granted=driver.granted
        if let lead=gate.borrowLead,driver.borrowed==nil {
            // This route has no legal fallback in the ordinary approach.
            let gap=max(0,gate.exit-lead-0.4-dist-length*0.5)
            verdicts[i]=RequestState(stopDistance:gap,red:true)
            return
        }
        if !granted,borrowedConflicts.contains(gate.link) {
            verdicts[i]=RequestState(stopDistance:gap,red:true)
            return
        }
        let stageStop=driver.stageStop
        let crossed=SignalGate.hasEntered(clearance:front)
        // A queueing motor vehicle can give up an unused turn reservation.
        // On a shared crossing the leading wheel or foot can already be on
        // the stripes while the centre is still on the kerb. A brief stop
        // behind a walker must not revoke that crossing on the next red.
        let committedWalk=gate.link<0 && crossed && snapshot.members[i].pedestrian
        let stalledBeforeEntry=granted && !committedWalk && wait>=0.65 && dist<gate.line+0.04 &&
            (front>=0.04 || snapshot.leader(i).gap<3)
        if !granted && gap>30 {
            // Observe an indication far enough ahead to brake. This does
            // not reserve the intersection until the ordinary request line.
            let reach=m.kind<=2 && !m.roadUser.isRail ? m.followingModel().horizon(rate):rate*rate/5+5
            if gap>reach {return}
        }
        if hasCurbs && !crossed && stageStop==nil {
            let b=driverID & 255
            if !useCurbFilter || (curbFilter[b >> 6] & (1 &<< (b & 63))) != 0,
               let stop=curbs[driverID],stop<=gap+0.02 {
                var delay=RequestState()
                delay.stopDistance=stop
                verdicts[i]=delay
                return
            }
        }
        let lSlot=lightSlot[gate.junction]
        let aspect:SignalAspect
        if lSlot>=0 {
            aspect=lightList[Int(lSlot)].inbound(gate)
        } else if lSlot == -2 {
            aspect = .off
        } else if let control=system(gate.junction,graph,rules) {
            let sensed=hasClocks ? clocks?[graph.junctions[gate.junction].detectorKey]:nil
            let ind=Indications(control,at:time,clock:sensed)
            lightSlot[gate.junction]=Int32(lightList.count)
            lightList.append(ind)
            aspect=ind.inbound(gate)
        } else {
            lightSlot[gate.junction] = -2
            aspect = .off
        }
        let holdSignal=aspect.holds(rate,gap:gap,inPocket:stageStop != nil)
        let crossingOnCall=m.priorityResponse && holdSignal
        let held=holdSignal && !crossingOnCall
        if granted && !stalledBeforeEntry && (crossed || !held) {
            claim(gate,graph,length:length,width:dims.y,tail:tail,
                  spine:RoadCoupling(m.model)==nil ? nil:snapshot.members[i].bend)
            let turnCap:Float=gate.turn == .turnAround ? 4:gate.turn == .through ? .infinity:8.5
            verdicts[i]=RequestState(turnSpeed:crossingOnCall ? min(6.1,turnCap):turnCap,granted:true,through:driver.through)
            return
        }
        let approachPriority:RightOfWay
        let enterBlocked:Bool
        let hasTurn=graph.turns.indices.contains(gate.link) && graph.turns[gate.link].junction==gate.junction
        if hasTurn,
           graph.junctions[gate.junction].turnMeta.indices.contains(graph.turns[gate.link].local),
           graph.junctions[gate.junction].turnMeta[graph.turns[gate.link].local].sourceArm==gate.source.arm {
            let meta=graph.junctions[gate.junction].turnMeta[graph.turns[gate.link].local]
            approachPriority=meta.sourcePriority
            enterBlocked=meta.enterBlocked
        } else {
            let app=graph.junctions[gate.junction].entry(gate.source.arm)
            approachPriority=app.priority
            enterBlocked=app.enterBlocked
        }
        var state=RequestState()
        state.stopDistance=gap
        let user=m.roadUser
        let emergency=user == .rescue
        let pocket=hasTurn && driver.borrowed==nil ? graph.turns[gate.link].staging:nil
        let inside=stageStop != nil && pocket != nil
        if inside,let pocket,let waitAt=stageStop {
            let src=graph.turns[gate.link].src
            let idx=ensureReserved(gate.junction)
            reservedList[idx].pockets[gate.link]=pocket.occupation
            reservedList[idx].occupiedLanes.insert(src)
            if tail<waitAt+StagingBox.setback-pocket.length {reservedList[idx].paths.insert(gate.source.arm)}
            state.stageStop=waitAt
            state.stopDistance=max(0,waitAt-dist-length/2)
            state.turnSpeed=4.6
        }
        let driverGate=driver.gate
        if held {
            state.red=true;verdicts[i]=state
            if !inside,let pocket,pocket.fits(dims),gap<6.25,driver.weave==nil,
               let control=system(gate.junction,graph,rules),
               graph.junctions[gate.junction].node.activeBay(gate.source,rules:rules,controller:control) != nil,
               control.offersStage(gate.source.arm,turn:gate.turn,at:time,clock:hasClocks ? clocks?[graph.junctions[gate.junction].detectorKey]:nil),
               snapshot.leader(i).gap>gap+pocket.entry+pocket.finish+0.35 {
                staging.append(.init(index:i,key:gate.junction,rank:0,eta:gap,id:driverID,through:driverGate))
            }
            return
        }
        if approachPriority == .fullStop && !emergency && aspect == .off {
            state.stopped=(gap<0.5 && rate<0.22) ? driver.stopped+dt:0
            if state.stopped<1.2 {verdicts[i]=state;return}
        }
        let cap:Float=gate.turn == .turnAround ? 4:gate.turn == .through ? .infinity:8.5
        let clearance=crossingOnCall ? min(6.1,cap):cap
        state.turnSpeed=sqrt(clearance*clearance+4.6*gap)
        if gap>max(2.8,rate*1.05) {
            // A green light cannot dissipate a queue across the exit.
            // Leave room to stop before the box while the queue drains.
            if options.allowGridlock || enterBlocked || gate.link<0 ||
               snapshot.freeExit(of:gate,for:i,network:graph) {
                state.stopDistance = .infinity
                if hasTurn,m.kind<=2,!user.isRail,driver.borrowed==nil,rate>1.5 {
                    let rank=m.priorityResponse ? 31:emergency ? 20:approachPriority.rank
                    approaching.append(Arrival(index:i,junction:gate.junction,link:gate.link,rank:rank,
                                               id:driverID,eta:gap/rate,gap:gap))
                }
            }
            verdicts[i]=state
            return
        }
        if gate.link>=0 && (front>0.05 || stalledBeforeEntry || (dist<gate.line && wait>0.65)) {
            let turning=m.activeAccess() != nil || granted
            let ahead=snapshot.leader(i,curve:turning ? m.route:nil,cursor:m.cursor)
            if ahead.gap<gap+max(1.5,length*0.36) {
                verdicts[i]=state;return
            }
        }
        if !options.allowGridlock && !enterBlocked && !snapshot.freeExit(of:gate,for:i,network:graph) {
            verdicts[i]=state;return
        }
        let enteringTail=(driverGate>0 && (m.guide?.gates[driverGate-1].exit ?? 0)>tail-1)
        var through=driverGate
        if gate.link>=0,!options.allowGridlock,!enterBlocked,!enteringTail,let gCount=m.guide?.gates.count {
            let space=length+(user.isHeavy ? 2.8:1.8)
            while through<driverGate+4,through+1<gCount {
                let a=m.guide!.gates[through],b=m.guide!.gates[through+1]
                if b.borrowLead != nil || b.line-a.exit>=space || b.junction==a.junction || b.link<0 {break}
                if b.junction<0 || b.junction>=jCount {break}
                through+=1
            }
        }
        let prior=enteringTail || (driver.through.map{$0>=driverGate} ?? false)
        let priority=inside ? 48:prior ? 36:m.priorityResponse ? 31:emergency ? 20 : (m.kind==4 ? 6:approachPriority.rank)
        let rank=priority+min(Self.maximumBoost,Int(wait/Self.agingInterval))
        candidates.append(.init(index:i,key:gate.junction,rank:rank,eta:gap/max(0.2,rate),id:driverID,through:through))
        verdicts[i]=state
    }
    private mutating func grantCandidate(
        _ candidate:Request,_ car:borrowing Move,snapshot:borrowing StreetOccupancy,
        graph:borrowing LaneTopology,options:TrafficOptions
    ) {
        let i=candidate.index
        guard let start=car.driver?.gate,car.guide != nil else{return}
        let end=candidate.through
        let dims=car.dimensions
        for k in start...end {
            let gate=car.guide!.gates[k]
            if borrowedConflicts.contains(gate.link) {return}
            let extra:Float
            if k>start {
                extra=0
            }else {
                let slot=reservedSlot[gate.junction]
                if slot>=0 {
                    guard let space=reservedList[Int(slot)].requiredSpace(gate,graph,width:dims.y) else{
                        // The first eligible movement can be blocked by a
                        // slow traveller finishing the previous phase. At
                        // maximum waiting priority, keep a fresh conflicting
                        // wave from starting while the last one clears.
                        // This is only for this tick. Occupants retain their
                        // grants and the signal is checked again next tick.
                        if car.wait>=Self.agingInterval*Float(Self.maximumBoost),
                           gate.line-car.distance-dims.x*0.5<0.6 {
                            if gate.link<0 {
                                reservedList[Int(slot)].walks.insert(gate.source.arm)
                            }else{
                                reservedList[Int(slot)].paths.insert(gate.source.arm)
                                reservedList[Int(slot)].paths.insert(gate.target.arm)
                            }
                        }
                        return
                    }
                    extra=space
                } else {
                    extra=0
                }
            }
            if k>start || extra>0 {
                if !options.allowGridlock && !snapshot.freeExit(of:gate,for:i,network:graph,following:extra) {return}
            }
        }
        claim(car.guide!.gates[start],graph,length:dims.x,width:dims.y)
        verdicts[i]?.through=end>start ? end:nil
        verdicts[i]?.granted=true
        verdicts[i]?.stageStop=nil
        verdicts[i]?.stopDistance = .infinity
    }
    private mutating func grantStaging(_ request:Request,_ m:borrowing Move,graph:borrowing LaneTopology) {
        let i=request.index
        guard let gate=m.approach(),let box=graph.turns[gate.link].staging else{return}
        let action=graph.turns[gate.link]
        let slot=reservedSlot[gate.junction]
        if slot>=0 {
            let rIdx=Int(slot)
            if reservedList[rIdx].occupiedLanes.contains(action.src) || reservedList[rIdx].walks.contains(gate.source.arm) ||
                reservedList[rIdx].arrivals.contains(action.src) ||
                reservedList[rIdx].blocks(box,at:gate.junction,graph:graph) {return}
        }
        guard let front=box.frontStop(m,gate:gate) else{return}
        let delta=front-m.distance-m.dimensions.x*0.5
        guard delta>0,front<gate.exit else{return}
        let idx=ensureReserved(gate.junction)
        reservedList[idx].occupiedLanes.insert(action.src)
        reservedList[idx].pockets[gate.link]=box.occupation
        reservedList[idx].paths.insert(gate.source.arm)
        verdicts[i]=RequestState(stopDistance:delta,turnSpeed:4.6,stageStop:front,red:true)
    }
    init(vehicles:borrowing [Move],snapshot:borrowing StreetOccupancy,graph:borrowing LaneTopology,town:borrowing Town,time:Double,dt:Float,options:TrafficOptions,clocks:[Int:DetectorClock]?=nil,curbs:[Int:Float]=[:]) {
        self.init(vehicles:vehicles,snapshot:snapshot,graph:graph,rules:town.rules,time:time,dt:dt,options:options,clocks:clocks,curbs:curbs)
    }
    init(vehicles:borrowing [Move],snapshot:borrowing StreetOccupancy,graph:borrowing LaneTopology,rules:[Int:Control],time:Double,dt:Float,options:TrafficOptions,clocks:[Int:DetectorClock]?=nil,curbs:[Int:Float]=[:],curbFilter:SIMD4<UInt64>?=nil,borrowed:Set<Int>=[]) {
        borrowedConflicts=borrowed
        let vCount=vehicles.count
        let jCount=graph.junctions.count
        verdicts=[RequestState?](repeating:nil,count:vCount)
        reservedSlot=[Int32](repeating:-1,count:jCount)
        lightSlot=[Int32](repeating:-1,count:jCount)
        let hasCurbs = !curbs.isEmpty
        let useCurbFilter = curbFilter != nil
        let filterBits = curbFilter ?? .zero
        let hasClocks = !(clocks?.isEmpty ?? true)
        for i in 0..<vCount {
            evaluateVehicle(i,vehicles[i],snapshot:snapshot,graph:graph,rules:rules,time:time,dt:dt,
                            options:options,clocks:clocks,hasClocks:hasClocks,curbs:curbs,hasCurbs:hasCurbs,
                            curbFilter:filterBits,useCurbFilter:useCurbFilter,jCount:jCount)
        }
        candidates.sort {
            if $0.key != $1.key {return $0.key<$1.key}
            if $0.rank != $1.rank {return $0.rank>$1.rank}
            return $0.eta != $1.eta ? $0.eta<$1.eta:$0.id<$1.id
        }
        for candidate in candidates {
            grantCandidate(candidate,vehicles[candidate.index],snapshot:snapshot,graph:graph,options:options)
        }
        if !staging.isEmpty {
            staging.sort{($0.key,$0.eta,$0.id)<($1.key,$1.eta,$1.id)}
            for request in staging {
                grantStaging(request,vehicles[request.index],graph:graph)
            }
        }
        // Observe the completed set of grants, independent of array order.
        // An approaching driver can ease off for a conflicting occupant
        // without claiming any cells or delaying a compatible movement.
        predictConflicts(vehicles,graph)
    }

    private mutating func predictConflicts(_ vehicles:borrowing [Move],_ graph:borrowing LaneTopology) {
        guard !approaching.isEmpty else{return}
        // An actual reservation always wins. For two uncommitted drivers
        // arriving together, only the one behind in the normal priority
        // order should ease off. No cells are reserved in this preview.
        approaching.sort {
            if $0.junction != $1.junction {return $0.junction<$1.junction}
            if $0.rank != $1.rank {return $0.rank>$1.rank}
            return $0.eta != $1.eta ? $0.eta<$1.eta:$0.id<$1.id
        }
        var start=0
        for k in approaching.indices {
            let a=approaching[k],i=a.index
            if a.junction != approaching[start].junction {start=k}
            let slot=reservedSlot[a.junction]
            if slot>=0,let gate=vehicles[i].approach(),
               reservedList[Int(slot)].requiredSpace(gate,graph,width:vehicles[i].dimensions.y)==nil {
                verdicts[i]?.stopDistance=a.gap
                continue
            }
            guard a.eta<=5,k>start else{continue}
            let turn=graph.turns[a.link]
            for j in start..<k {
                let b=approaching[j]
                guard abs(b.eta-a.eta)<1.6,b.link != a.link,
                      verdicts[b.index]?.stopDistance.isFinite==false else{continue}
                let other=graph.turns[b.link]
                guard turn.src != other.src,turn.dst==other.dst || (turn.mask & other.mask) != .zero else{continue}
                verdicts[i]?.stopDistance=a.gap
                break
            }
        }
    }
}
