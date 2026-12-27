import Foundation
import simd

/// Cars use +Z for the nose and +X for the driver's left. Street chainage
/// uses perp(direction) for the right. Keep the convention in one place.
struct PassengerInterior:Equatable {
    var fraction:Float=0
    var door:Float=0  // signed travel, -1 right, 1 left
    init(_ passengers:Int=0,_ places:Int=0,door:Float=0) {
        fraction=places>0 ? clamp(Float(passengers)/Float(places),0,1):0
        self.door=clamp(door,-1,1)
    }

    /// Transit stock does not use the rotor clock. Reuse its float, holding
    /// ten bits for occupancy and eight for travel. The sign selects a side.
    func packed(reversed:Bool=false)->Float {
        let value=(abs(door)*255).rounded()*1024+(fraction*1023).rounded()
        return (door<0) != reversed ? -value:value
    }
    static func slide(_ remaining:Float,of duration:Float)->Float {
        let ramp=min(0.59,duration*0.45)
        return smooth((min(remaining,duration-remaining)-0.06)/max(0.01,ramp))
    }
    static func bus(_ driver:DriverState?,_ line:Line?,_ plan:Plan,_ asset:VehicleModel,blend:Float)->Self {
        guard let driver else{return Self()}
        var cabin=Self(driver.riders,asset.passengerLimit)
        guard driver.dwell>0,let line,line.mode.usesStopPost else{return cabin}
        var left=false
        if line.mode == .brt {
            let back=driver.departure?.back==true
            let pattern=line.through
            let k=back ? pattern.count-1-driver.stopIndex:driver.stopIndex
            guard pattern.indices.contains(k),let calls=line.callsAt,calls.indices.contains(pattern[k]) else{return cabin}
            let at=calls[pattern[k]]
            guard let section=plan.roads.first(where:{$0.id==at.road})?.section,
                  let berth=section.brtBerth(back ? -at.forward:at.forward) else{return cabin}
            left=berth.left
            if left && asset != .rapidBus {return cabin}
        }
        cabin.door=slide(driver.dwell+0.1*(1-blend),of:2.7)*(left ? 1:-1)
        return cabin
    }
}

/// The animation clock is continuous at normal operating speeds even
/// when the city calendar advances an hour. Match each displayed consist to
/// one departure in its own slot of the latest settled timetable.
struct RailManifest {
    private var rows=[StationCall]()
    private var runs=[RunKey:[Int:Int]]()
    private var hour:Int?
    mutating func refresh(_ calls:[StationCall],hour:Int,lines:[Int:Line]) {
        if self.hour==hour,rows.count==calls.count,
           rows.withUnsafeBufferPointer({a in calls.withUnsafeBufferPointer{b in a.baseAddress==b.baseAddress}}) {return}
        self.hour=hour
        rows=calls
        runs.removeAll(keepingCapacity:true)
        var starts=[RunKey:Int64]()
        let target=Int64(hour)*3600
        for c in rows {
            guard let line=lines[Int(c.line)],line.route != nil,let report=line.dispatches else{continue}
            let span=Int64(max(1,report.active*report.interval))
            let key=RunKey(line:c.line,back:c.back,start:(c.start%span+span)%span)
            if let other=starts[key],other != c.start {
                if abs(other-target)<abs(c.start-target) || (abs(other-target)==abs(c.start-target) && other<c.start) {continue}
                runs[key]=nil
            }
            starts[key]=c.start
            runs[key,default:[:]][Int(c.stop)]=Int(c.aboard)
        }
    }
    func interior(_ train:TrainPosition,_ line:Line)->PassengerInterior {
        let key=RunKey(line:Int32(line.id),back:train.reverse ? 1:0,start:train.runPhase)
        let load=runs[key]?[train.ordinal] ?? 0
        return PassengerInterior(load,line.ratedCapacity,door:train.door)
    }
}


extension VehicleModel {
    /// Gate centres drive both the mesh and selective release. A platform
    /// edge may bisect a car, but must never bisect an open doorway.
    var railNose:Float {
        switch self {
        case .rapid350:10.38
        case .rapid300:8.22
        case .rapid250:5.64
        case .localEMU:1.78
        case .railCoach,.urbanCoach,.regionalCoach:0
        default:1.33
        }
    }
    var expressDoors:Bool {self == .rapid250 || self == .rapid300 || self == .rapid350 || self == .railCoach}
    var railDoorWidth:Float {expressDoors ? 0.95:1.291}
    var railDoors:[Float] {
        if self == .freightLoco || self == .cargoWagon || !isRail {return []}
        let a=0.16-long/2,b=long/2-railNose
        return expressDoors ? [a+1.47,b-1.55]:[a+2,-3.15,2.675,b-1.63]
    }
    func doorMask(_ offset:Float,flipped:Bool,platform:Float)->Int {
        var mask=0
        for (j,z) in railDoors.enumerated() where abs(offset+(flipped ? -z:z))+railDoorWidth/2+0.07<platform/2 {
            mask |= 1<<j
        }
        return mask
    }
}

