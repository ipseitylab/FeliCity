import Foundation
import simd

/// Route distances, not vertex numbers. Suffixes and detours can change the
/// public route while leaving a reserved bay, stop and manoeuvre intact.
struct AccessRun:Codable,Equatable,Sendable {
    var lot:Int
    var start,end,limit:Float
    var reverseStart,reverseEnd:Float?
    var singleGate:Bool?
    var kerb:KerbSteering?
    var valid:Bool {
        guard (lot>0 && kerb==nil || lot<0 && kerb?.valid(end-start)==true),start>=0,end>start,end<10_000_000,(0.35...12).contains(limit) else{return false}
        if let a=reverseStart,let b=reverseEnd {return a>=start && b>a && b<=end}
        return reverseStart==nil && reverseEnd==nil
    }
    func shifted(_ offset:Float)->Self {
        Self(lot:lot,start:start+offset,end:end+offset,limit:limit,
             reverseStart:reverseStart.map{$0+offset},reverseEnd:reverseEnd.map{$0+offset},singleGate:singleGate,kerb:kerb)
    }
    func backwards(_ at:Float)->Bool {
        guard let a=reverseStart,let b=reverseEnd else{return false}
        return at>=a && at<b
    }
}

extension Move {
    var onSite:AccessRun? {guide?.access?.first{$0.start<=distance && distance<$0.end}}
    var reversing:Bool {isReversing()}
    var heading:V2 {reversing ? -dir:dir}
    var parkingRoll:Float {
        guard let slope=driver?.parking?.crossFall,slope != 0 else{return 0}
        return slope*smooth(1-(length-distance)/4.37)
    }
    func regulateDriveway(_ allowed:inout Float,braking:Float) {
        guard let zones=guide?.access else{return}
        for zone in zones where zone.end>distance {
            let d=zone.start-distance
            let target=zone.limit
            allowed=min(allowed,sqrt(target*target+2*braking*max(0,d)))
            if let a=zone.reverseStart,let b=zone.reverseEnd {
                if distance<a {
                    allowed=min(allowed,sqrt(0.12+2*braking*(a-distance)))
                }else if distance<b {
                    allowed=min(allowed,1.37,sqrt(0.12+2*braking*(b-distance)))
                }
            }
            if zone.end>=length-0.08 {
                allowed=min(allowed,sqrt(0.092+2*min(1.76,braking)*max(0,length-distance)))
            }
            if d>70 {break}
        }
    }
}

/// Build a C1 access curve in world space using local coordinates in metres.
/// Include the kerb connection in both the driver's and dispatcher's costs.
struct DriveTrail {
    let drive:PropertyDrive
    var points=[V3]()
    var metres:Float=0
    var reverseStart,reverseEnd:Float?
    var stops=Set<Int>()
    init(_ drive:PropertyDrive,at p:V3) {self.drive=drive;points=[p]}
    mutating func put(_ p:V3) {
        let gap=distance(points.last!,p)
        guard gap>0.002 else{return}
        metres+=gap;points.append(p)
    }
    mutating func line(_ p:V3){put(drive.project(p))}
    mutating func curve(_ p:V3,_ entering:V2,_ leaving:V2,reach:Float=8) {
        let a=points.last!,n=clamp(Int(ceil(distance(a,p)*1.48)),5,42)
        let radius=min(reach,distance(a.plane,p.plane)*0.472)
        let c=a.plane+entering*radius,e=p.plane-leaving*radius
        for i in 1..<n {
            let t=Float(i)/Float(n)
            put(xyz(Alignment.cubic(a.plane,c,e,p.plane,t),mixF(a.y,p.y,smooth(t))))
        }
        put(p)
    }
    mutating func arc(_ p:V3,_ enter:V2,_ leave:V2,reach:Float=8) {
        curve(drive.project(p),drive.basis(enter),drive.basis(leave),reach:reach)
    }
    mutating func helix(from a:Float,to b:Float) {
        let n=clamp(Int(ceil(abs(b-a)*48)),1,768)
        for i in 1...n {line(drive.layout.helical(mixF(a,b,Float(i)/Float(n))))}
    }
    func leg(_ user:RoadUser,limit:Float=3.24)->Journey? {
        guard points.count>1,metres>0.016 else{return nil}
        let access=AccessRun(lot:drive.site,start:0,end:metres,limit:limit,reverseStart:reverseStart,reverseEnd:reverseEnd,
                             singleGate:drive.approach==nil && !drive.layout.isGarage && !drive.layout.through ? true:nil)
        return Journey(points:points,roads:[drive.road],seconds:metres/limit,segments:Array(repeating:drive.road,count:points.count),
                       stops:stops,guide:Itinerary(user:user,distance:metres,access:[access]))
    }

    mutating func inbound(_ heading:V2,_ ordinal:Int) {
        let site=drive.layout,front=drive.outward
        let (bay,final)=site.parking(ordinal)
        switch site.kind {
        case .civic:
            let x=site.aisle+1.23
            curve(drive.project([x,site.grade,site.d]),heading,-front)
            line([x,site.grade,bay.z+4.14])
            arc(bay,[0,-1],final,reach:3.14)
        case .surface:
            let center=V3(0.46,site.grade,min(site.d+0.5,bay.z+4.27))
            curve(drive.project([center.x,site.grade,max(center.z,site.d)]),heading,-front)
            line(center)
            arc(bay,[0,-1],final)
        case .spiral:
            curve(drive.project(site.driveFront),heading,-front)
            line(site.helical(0))
            let lap=max(0,site.spiralSlot(ordinal)-0.102)
            helix(from:0,to:lap)
            arc(bay,-perp(unit(site.helical(lap).plane)),final)
        default:
            let throat=unit(-front-drive.axis*(site.skew/max(1,site.d-site.portal)))
            curve(drive.project([bay.x+site.skew,site.grade,site.d]),heading,throat)
            line([bay.x,site.grade,site.rampStart])
            arc(bay,[0,-1],final)
        }
    }
    mutating func outbound(_ joining:V3,_ heading:V2,_ ordinal:Int) {
        let site=drive.layout,front=drive.outward
        let (bay,facing)=site.parking(ordinal)
        switch site.kind {
        case .civic:
            let x=site.aisle-1.23
            reverseStart=metres
            arc([x,site.grade,bay.z-4.14],-facing,[0,-1],reach:3.14)
            reverseEnd=metres
            line([x,site.grade,site.d])
        case .surface:
            reverseStart=metres
            let at=V3(-0.46,site.grade,max(-site.d+2.23,bay.z-3.71))
            if bay.z-at.z<2.94 {
                // In the end bays use a three-point exit. Reverse into the
                // centre aisle, brake, then swing out toward the street.
                let direction=unit(facing+V2(0,0.72))
                arc([-facing.x*1.47,site.grade,bay.z-0.97],-facing,-direction)
                reverseEnd=metres
                arc([0,site.grade,bay.z+2.51],direction,[0,1])
            }else{
                arc(at,-facing,[0,-1])
                reverseEnd=metres
            }
            line([-0.46,site.grade,site.d])
        case .spiral:
            let lap=min(Float(site.levels),site.spiralSlot(ordinal)+0.097)
            let target=site.helical(lap)
            reverseStart=metres
            arc(target,-facing,-perp(unit(target.plane)))
            reverseEnd=metres
            helix(from:lap,to:0)
            line(site.driveFront)
        default:
            let x=site.kind == .subsurface ? -2.03:site.aisle
            arc([x,site.grade,site.rampStart],[0,1],[0,1])
            line([x+site.skew,site.grade,site.d])
        }
        let throat=unit(front+drive.axis*(site.skew/max(1,site.d-site.portal)))
        leaveGrounds(joining,from:throat,to:heading)
    }
}
extension Journey {
    mutating func enter(_ drive:PropertyDrive,slot:Int) {
        guard points.count>1,let p=points.last else{return}
        let axis=unit((p-points[points.count-2]).plane)
        var lane=DriveTrail(drive,at:p)
        let inbound=lane.enterGrounds(axis)
        lane.inbound(inbound,slot)
        if let leg=lane.leg(guide?.user ?? .privateCar) {join(leg)}
    }
    mutating func leave(_ drive:PropertyDrive,slot:Int) {
        guard points.count>1,let p=points.first else{return}
        let axis=unit((points[1]-p).plane)
        var lane=DriveTrail(drive,at:drive.berth(slot).position)
        lane.outbound(p,axis,slot)
        if var leg=lane.leg(guide?.user ?? .privateCar) {leg.join(self);self=leg}
    }
}
