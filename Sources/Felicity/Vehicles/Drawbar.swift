import Foundation
import simd

/// Angles are relative to the front chassis. Both samples belong to the
/// simulation, so off-screen moves and reloads retain the same trailer yaw.
struct JointHistory:Codable,Equatable,Sendable {
    var prior,yaw:Float
    var valid:Bool {abs(prior)<0.99 && abs(yaw)<0.99}
    func sample(_ blend:Float)->Float {mixF(prior,yaw,blend)}
}

struct ChassisPose:Sendable {
    let center:V3,axis:V2
    func station(_ distance:Float)->V2 {center.plane+axis*distance}
}

/// Stations are measured on the same axis used by the body and tyre meshes.
/// The trailer bogie is represented by the centre axle of its wheel group.
struct RoadCoupling:Sendable {
    let pivot,steering,drive,bogie,limit,half:Float
    init?(_ model:VehicleModel?) {
        switch model {
        case .tractorTrailer:
            pivot=3.421;steering=6.539;drive=3.083;bogie = -5.103;limit=0.947;half=7.9
        case .link16,.rapidBus:
            pivot = -1.14;steering=5.02;drive=2.21;bogie = -5.01;limit=0.816;half=8
        default:return nil
        }
    }
    var length:Float {pivot-bogie}
    func rig(_ m:Move)->ChassisPose {
        let center=m.position,heading=m.heading
        // The axle chord cannot straddle a reverse cusp. Use the signed
        // body tangent throughout the manoeuvre, starting on the straight.
        if m.reversing || m.driver?.weave != nil || m.driver?.borrowed != nil ||
             m.upcomingTurn.map({$0.station-m.distance < steering+1})==true {
            return ChassisPose(center:center,axis:heading)
        }
        // A chord through the front axle group follows a tight turn without
        // rotating a long cab instantaneously at each polyline vertex.
        let steer=m.sampleVehicle(steering),driven=m.sampleVehicle(drive)
        let axis=unit((steer-driven).plane)
        if dot(axis,heading)<0.38 {return ChassisPose(center:center,axis:heading)}
        let correction=driven.plane-axis*drive-center.plane
        let anchor=center+xyz(correction*min(1,0.74/max(0.001,simd_length(correction))),0)
        return ChassisPose(center:anchor,axis:axis)
    }
    func rear(_ d:V2,_ angle:Float)->V2 {d*cos(angle)+perp(d)*sin(angle)}
    func relative(_ axis:V2,_ aft:V2)->Float {
        clamp(atan2(cross2(axis,aft),dot(axis,aft)),-limit,limit)
    }
    func initial(_ move:Move,_ pose:ChassisPose)->Float {
        let last=move.sampleVehicle(bogie).plane
        return relative(pose.axis,unit(pose.station(pivot)-last))
    }
    /// Implicit midpoint integration. The trailing axle has zero transverse
    /// displacement in the mean wheel frame, including during reverse.
    func advance(_ from:ChassisPose,_ to:ChassisPose,old:Float)->JointHistory {
        var tail=rear(from.axis,old)
        let delta=to.station(pivot)-from.station(pivot)
        // A reroute can move the car to another approach. Do not integrate a
        // teleport as a high angular velocity or spin a standing assembly.
        let norm=length_squared(delta)
        if norm>169 {return JointHistory(prior:0,yaw:0)}
        if norm>1e-10 {
            let n=max(1,Int(ceil(sqrt(norm)/1.4)))
            let step=delta/Float(n)
            for _ in 0..<n {
                let a=2*atan2(cross2(tail,step),2*length+dot(tail,step))
                tail=rear(tail,a)
            }
        }
        return JointHistory(prior:old,yaw:relative(to.axis,tail))
    }
    func spine(_ chassis:ChassisPose,yaw:Float,inset:Float)->VehicleSpine {
        let pin=chassis.station(pivot)
        return VehicleSpine(front:chassis.station(half-inset),joint:pin,
                            rear:pin-rear(chassis.axis,yaw)*(pivot+half-inset))
    }
}

/// Two capsule axes. The front and rear portions remain rigid at every
/// articulation angle. Treating the trailer as a straight box would miss
/// its rear swing while simultaneously blocking the adjacent exit.
struct VehicleSpine:Sendable {
    var front,joint,rear:V2
    @inline(__always) func overlaps(_ a:V2,_ b:V2,_ r:Float)->Bool {
        TailClearance.overlap(a,b,rear,joint,radius:r) || TailClearance.overlap(a,b,joint,front,radius:r)
    }
    func crosses(_ path:[V3],radius:Float)->Bool {
        for k in 1..<path.count where overlaps(path[k-1].plane,path[k].plane,radius){return true}
        return false
    }
    /// First station where either rigid part intersects a longitudinal strip.
    /// The caller supplies the half width plus the desired side margin.
    @inline(__always) func projection(on axis:V2,from p:V2,radius:Float)->Float? {
        @inline(__always) func clip(_ a:V2,_ b:V2)->Float? {
            let a0=a-p,b0=b-p,ax=cross2(axis,a0),bx=cross2(axis,b0)
            if min(ax,bx)>radius || max(ax,bx) < -radius {return nil}
            let d=bx-ax
            if abs(d)<0.00001 {return min(dot(a0,axis),dot(b0,axis))}
            let u=clamp((-radius-ax)/d,0,1),v=clamp((radius-ax)/d,0,1)
            return min(dot(lerp(a0,b0,u),axis),dot(lerp(a0,b0,v),axis))
        }
        let u=clip(rear,joint),v=clip(joint,front)
        if let u,let v {return min(u,v)}
        return u ?? v
    }
}
