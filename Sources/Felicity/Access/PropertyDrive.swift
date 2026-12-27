import Foundation
import simd

/// All dimensions are metres. Local +z points toward the public right of
/// way, +x along the frontage. The renderer and traffic use identical plans.
enum GateKind:Int,Sendable,Hashable {
    case surface,spiral,subsurface,builtIn,warehouse,aviation,medical,precinct,patio,civic
}
struct DriveLayout:Sendable,Hashable {
    let kind:GateKind
    let half:V2
    var levels=1
    var doors=1
    var court:BuildingEdition?
    var portalX:Float?
    var portalZ:Float?
    var splitAccess=false
    var skew:Float=0
    var w:Float {half.x}
    var d:Float {half.y}
    var visibleParking:Bool {kind == .surface || kind == .spiral || kind == .civic}
    var isGarage:Bool {visibleParking || kind == .subsurface}
    var grade:Float {0.107}
    var outer:Float {min(w,d)-0.42}
    var ramp:Float {max(3.24,outer-7.23)}
    var slotRadius:Float {outer-2.98}
    var crossFall:Float {kind == .spiral ? atan(pitch/(2*Float.pi*slotRadius)):0}
    var pitch:Float {3.25}
    var span:Float {min(2.85,(d*2-1.46)/6)}
    var serviceHeight:Float {kind == .warehouse ? 4.72:kind == .medical ? 3.88:3.04}
    var mouth:Float {max(2.5,min(w*0.49,4.65))}
    var width:Float {
        switch kind{
        case .civic:7.2
        case .surface:6.04
        case .spiral:3.79
        case .subsurface:8.26
        case .warehouse:4.48
        default:3.71
        }
    }
    var aisle:Float {
        if let portalX {return portalX}
        return switch kind{
        case .surface,.subsurface:0
        case .spiral:ramp
        case .precinct: -w*0.68
        case .aviation:w<13 ? 0.74:w*0.86
        case .medical: -w*0.729
        case .warehouse:w*0.39
        default: -w*0.626
        }
    }
    var crown:Float {d-0.38}
    var portal:Float {
        if let portalZ {return portalZ}
        return switch kind {
        case .warehouse:d*0.43+0.47
        case .precinct:d*0.434+0.37
        case .medical:d*0.495
        case .aviation:w<13 ? 7.6:d*0.34
        default: d*0.588
        }
    }
    var rampStart:Float {
        kind == .subsurface ? d-1.52:portal-0.24
    }
    var driveFront:V3 {[mouthX,grade,d]}
    func floor(_ height:Float)->Float {pitch*height+grade}
    func helical(_ laps:Float,radius:Float?=nil)->V3 {
        let a=laps*(Float.pi*2),r=radius ?? ramp
        return [r*cos(a),floor(laps),-r*sin(a)]
    }
    /// Twelve marked parking bays per full turn. The same angular pitch
    /// sets the slope of a parked vehicle's wheel contact plane.
    func spiralSlot(_ ordinal:Int)->Float {(Float(ordinal)+0.5)/12}
    func surfaceSlot(_ ordinal:Int)->V3 {
        let side:Float=ordinal<6 ? -1:1
        return [side*(w-3.216),grade,span*(Float(ordinal%6)-2.5)]
    }
    // Staff parking sits behind the side entrance. Each group of five
    // spaces ends at a planted island, never at a bookable bay.
    static let civicWidth:Float=21
    var civicRows:Int {max(1,Int(((2*d-24.5)/2.82).rounded(.down)))}
    var civicSpaces:Int {2*(civicRows-civicRows/6)}
    func civicStation(_ row:Int)->Float {-d+6.4+Float(row)*2.82}
    func parking(_ ordinal:Int)->(point:V3,heading:V2) {
        switch kind {
        case .civic:
            let index=ordinal/2
            let sign:Float=ordinal.isMultiple(of:2) ? -1:1
            return ([aisle+sign*6.1,grade,civicStation(index+index/5)],[sign,0])
        case .surface:
            return (surfaceSlot(ordinal),[ordinal<6 ? -1:1,0])
        case .spiral:
            let lap=spiralSlot(ordinal)
            let p=helical(lap,radius:slotRadius)
            return (p,unit(p.plane))
        default:
            let x:Float=kind == .subsurface ? 1.81:aisle
            let depth=kind == .subsurface ? crown-min(10.9,1.36*d):max(-d+1.34,rampStart-11.77)
            return ([x,grade-2.92,depth],[0,-1])
        }
    }
    static func plan(_ lot:Lot)->Self {
        if let estate=lot.compound {return estate.passage}
        let half=lot.footprint*0.5
        if lot.edition != nil && (lot.kind.uniqueInstitution || lot.kind == .prosecutorOffice) {
            return Self(kind:.civic,half:half,portalX:half.x-Self.civicWidth/2,portalZ:half.y-10.5)
        }
        // Keep the memorial axis and the bronze histories clear. The two
        // outer curb cuts line up with the breaks between the flower beds.
        if lot.leisureSite == .resistanceMemorial {
            return Self(kind:.patio,half:half,splitAccess:true)
        }
        let category:GateKind
        switch lot.kind {
        case .garage:
            switch (lot.parking ?? ParkingModule()).type {
            case .surfaceLot:category = .surface
            case .underground:category = .subsurface
            case .parkingDeck:category = min(half.x,half.y)>=10.72 ? .spiral:.subsurface
            }
        case .police,.policeHQ:category = .precinct
        case .hospital,.clinic,.welfareCenter:category = .medical
        case .traumaBase,.fireBase:category = .aviation
        case .postHub,.works,.warehouse,.garbage,.servicePoint,.maintenance,.fire,.snowDepot,
             .disasterResponse,.port,.airport:category = .warehouse
        case .park,.wind,.cemetery,.forestWatch,.weatherRadar,.offshoreBuoy,.quakeStation,.observatory,
             .solar,.stadium:category = .patio
        default:category = .builtIn
        }
        var plan=Self(kind:category,half:half,levels:category == .spiral ? lot.level+3:1,
                      doors:category == .warehouse ? lot.edition?.choose(2,3,5) ?? 2:1)
        if lot.industry == .evDealer {
            plan.portalX = -half.x*0.57
            plan.portalZ=half.y*0.43
            return plan
        }
        if lot.industry == .spaceport {
            plan.portalX=0
            plan.portalZ=half.y-min(18,half.y*0.35)
            return plan
        }
        if let yard=lot.dispatchYard {
            // Reserve a straight shared truck throat alongside the finished
            // stock. Never send the property loop across the storage rows.
            plan.portalX=yard.aisle>4 ? yard.right+yard.aisle/2:yard.left-2.52
            plan.portalZ=max(-half.y*0.126,yard.top-1.83)
            return plan
        }
        if lot.kind.governmentFacility {
            let fraction:Float=lot.kind == .civicHall ? 0.402:lot.kind == .courthouse ? 0.556:0.525
            plan.portalX = -0.626*half.x;plan.portalZ=fraction*half.y
        }
        if let layout=lot.asset?.schoolSite {
            plan.portalX=layout.core.x-layout.half.x*0.626
            plan.portalZ=layout.core.y+layout.half.y*0.588
        }
        if lot.kind == .cottage {plan.portalX=lot.edition == .district ? 3.9:half.x*0.438}
        if category == .warehouse {
            let bias:Float=lot.kind == .fire || lot.kind == .disasterResponse ? 0.63:-0.22
            let cell=1.7*half.x/Float(plan.doors+1)
            plan.portalX=bias-0.85*half.x+cell*(Float(plan.doors/2)+0.5)
        }
        if lot.wing?.approach==nil && !plan.isGarage && lot.edition != nil {
            let driveLoop:Bool
            switch lot.kind {
            case .apartment,.mixed,.tower,.affordable,.eco,.department,.finance,.office,.tech,.hotel,
                 .retail,.corporate,.leisure,.works,.warehouse,.postHub,.bank,.airport,.station:
                driveLoop=half.x>=14.5 && half.y>=11 || (half.x>=11 && half.y>=10 && lot.id%3==1)
            default:driveLoop=false
            }
            plan.splitAccess=driveLoop
            // Quantised angles keep the instance library small. Bias each
            // apron toward the inside of the purchased frontage.
            if !plan.through && category != .aviation && !lot.kind.governmentFacility && lot.id%4 != 0 {
                let available=max(0,half.y-plan.portal-1.33)
                let bias:Float=plan.aisle>0 ? -1:1
                plan.skew=bias*min(available*0.42,lot.id%2==0 ? 1.24:2.13)
            }
        }
        return plan
    }
}

struct PropertyDrive:Sendable {
    let layout:DriveLayout
    let site,road:Int
    let base:V3,axis:V2
    var approach:[V3]?
    var outward:V2 {perp(axis)}
    init(_ l:Lot,ground:Float) {
        layout=DriveLayout.plan(l);site=l.id;road=l.road
        base=xyz(l.center,ground+0.16);axis=l.tangent;approach=l.wing?.approach
    }
    func project(_ p:V3)->V3 {base+xyz(axis*p.x+outward*p.z,p.y)}
    func basis(_ v:V2)->V2 {axis*v.x+outward*v.y}
    func berth(_ index:Int)->(position:V3,heading:V2) {
        let (p,v)=layout.parking(index)
        return (project(p),basis(v))
    }
    static func valid(_ l:Lot)->Bool {
        l.spaces>0 && l.inService && l.road>0 && l.kind != .offshoreBuoy
    }
}
extension Lot {
    var drivePlan:DriveLayout {DriveLayout.plan(self)}
}
