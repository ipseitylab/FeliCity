import Foundation
import simd

enum RightLaneMode:String,Codable,CaseIterable,Sendable {
    case rightAuto,rightMixed,rightDedicated
}

extension Arm {
    var streetApproach:Bool {style.kind == .avenue || style.kind == .street}
    func passengerLanes(incoming:Bool)->[Int] {
        let direction=along*(incoming ? -1:1)
        var ids=(0..<style.count).filter{i in
            style.role(i) == .drive && !style.reversible(i) && style.sign(i)==direction
        }
        if direction<0 {ids.reverse()}
        return ids
    }
    func available(_ lane:Int,_ incoming:Bool)->Bool {
        style.rights(lane,direction:incoming ? -along:along,orders:mouthOrders ?? []).allowed.allows(.privateCar)
    }
}

extension Junction {
    mutating func samplePolicies(_ roads:[Int:Road]) {
        for i in arms.indices {
            let arm=arms[i]
            guard let road=roads[arm.road],let orders=road.orders,!orders.isEmpty else{
                arms[i].mouthOrders=nil;continue
            }
            let axis=Chainage(road.path)
            let s=axis.closest(center.plane)+Float(arm.along)*0.3
            let f=clamp(s/max(0.01,axis.length),0.000001,0.999999)
            arms[i].mouthOrders=orders.filter{$0.span?.contains(f) ?? true}
        }
    }
    func rightOutlet(_ source:Arm)->Bool {
        guard source.streetApproach,!continuous,!isCircle,returnPoint==nil,!ramp,arms.count>=3 else{return false}
        return arms.contains{arm in
            arm.streetApproach && Maneuver(source:source,destination:arm) == .rightTurn &&
            arm.passengerLanes(incoming:false).contains{arm.available($0,false)}
        }
    }
    /// Reserve the outside regular lane before assigning outgoing ranks. The
    /// through bundle then fans out to the full exit, including on a 3→2 drop.
    /// A dynamic lane cannot be the sole remaining alternative during clearance.
    func rightLaneIndex(_ arm:Arm)->Int? {
        let mode=entry(arm.id).rightLane ?? arm.style.rightLane ?? .rightAuto
        guard mode != .rightMixed,arm.streetApproach,!continuous,!ramp,arms.count>=3 else{return nil}
        let lanes=arm.passengerLanes(incoming:true)
        guard lanes.count>=(mode == .rightAuto ? 3:2),let lane=lanes.last,
              arm.available(lane,true),rightOutlet(arm) else{return nil}
        let end=arm.id.end(lane)
        let rule=active?.movement(end)
        guard rule?.explicit==nil,rule?.arrows==nil,rule?.allowed.allows(.privateCar) != false,
              configuredPocket(end)==nil,arm.style.laneControl?[lane]?.destination==nil else{return nil}
        guard lanes.dropLast().contains(where:{i in
            let edit=active?.movement(arm.id.end(i))
            return arm.available(i,true) && edit?.arrows?.permits(.through) != false &&
                edit?.explicit==nil && edit?.allowed.allows(.privateCar) != false &&
                arm.style.laneControl?[i]?.destination==nil
        }) else{return nil}
        return lane
    }
}

