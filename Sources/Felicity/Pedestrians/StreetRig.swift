import simd
import Foundation

enum StreetMesh:Int,CaseIterable {
    case coat,vest,hood,pack,boy,girl,pupil,schoolgirl,grandfather,grandmother
    case cycleHelmet,cycleStudent,commuterHelmet,openHelmet,deliveryJacket
    case bicycle,shared,kickScooter,electric,motorcycle,dispatchEV,dispatchMotor,buggy,cane
    case bayField,bayEnd,hireSign,trafficCamera
    var prop:Bool {rawValue>=Self.bicycle.rawValue}
    var baseStyle:Int {
        switch self {
        case .coat,.vest,.hood,.pack:return rawValue
        case .girl,.schoolgirl,.grandmother:return 1
        case .pupil,.cycleStudent,.grandfather:return 3
        default:return 0
        }
    }
    var student:Bool {self == .pupil || self == .schoolgirl || self == .cycleStudent}
    var helmet:Bool {self == .cycleHelmet || self == .cycleStudent || self == .openHelmet || self == .commuterHelmet || self == .deliveryJacket}
    var helmetPaint:Int {
        switch self {
        case .deliveryJacket: 0xe5a732
        case .commuterHelmet: 0x262b31
        case .openHelmet: 0x67706c
        default: 0x414b4c
        }
    }
    var play:Bool {self == .boy || self == .girl}
    var training:Bool {student || self == .deliveryJacket}
    var active:Bool {helmet || play || student}
    var elder:Bool {self == .grandfather || self == .grandmother}
    var vehicle:SmallVehicle {
        switch self {
        case .bicycle:.bicycle
        case .shared:.shared
        case .kickScooter:.kickScooter
        case .electric,.dispatchEV:.electric
        case .motorcycle,.dispatchMotor:.motorcycle
        case .buggy:.buggy
        case .cane:.cane
        default:.foot
        }
    }
    var freight:Bool {self == .dispatchEV || self == .dispatchMotor}
}
extension StreetParty {
    var attachment:StreetMesh? {
        switch mode {
        case .bicycle:.bicycle
        case .shared:.shared
        case .kickScooter:.kickScooter
        case .electric:courier ? .dispatchEV:.electric
        case .motorcycle:courier ? .dispatchMotor:.motorcycle
        case .cane:.cane
        case .buggy:.buggy
        case .foot:nil
        }
    }
    /// One pedestrian, or two/three family members occupying a single
    /// physical footway reservation. The baby rides inside the pushchair.
    func actor(_ index:Int,back:Bool)->StreetActor? {
        if let other=companion {
            let school=journey == .dropOff || journey == .collect
            let adult=school ? other:lead,young=school ? lead:other
            if (journey == .dropOff && back) || (journey == .collect && !back) {
                return index==0 ? StreetActor(adult):nil
            }
            if mode == .buggy {
                switch index {
                case 0:return StreetActor(adult,mode:.buggy)
                case 1:if let partner {return StreetActor(partner,shift:V3(0.583,0,-0.13))}
                default:break
                }
                return nil
            }
            let pair=partner==nil
            let gap:Float=young.age<6 ? 0.452:0.538
            let lift=min(0.926,max(0.841,young.size*1.19))
            let middle:Float=pair ? gap*0.5:0
            let l=V3(middle-gap*0.553,lift,0.109)
            let r=V3(middle+gap*0.553,lift,0.109)
            switch index {
            case 0:return StreetActor(adult,shift:V3(middle-gap,0,0),right:l)
            case 1:return StreetActor(young,shift:V3(middle,0,0.105),left:l,right:pair ? nil:r)
            case 2:if let partner {return StreetActor(partner,shift:V3(gap,0,0.017),left:r)}
            default:break
            }
            return nil
        }
        guard index==0 else{return nil}
        return StreetActor(lead,mode:mode,courier:courier)
    }
}

struct StreetActor:Sendable {
    var person:StreetPerson
    var mode:SmallVehicle
    var shift:V3
    var left,right:V3?
    var courier:Bool
    init(_ p:StreetPerson,mode:SmallVehicle = .foot,shift:V3 = .zero,left:V3?=nil,right:V3?=nil,courier:Bool=false) {
        person=p;self.mode=mode;self.shift=shift;self.left=left;self.right=right;self.courier=courier
    }
    var model:StreetMesh {
        let styled=person.style==1 || person.style==3
        if mode.riding {
            if courier {return .deliveryJacket}
            if person.dress != .casual {return .cycleStudent}
            if mode.motor {return mode == .electric ? .openHelmet:.commuterHelmet}
            if mode == .shared && person.variation<0.45 {return styled ? .vest:.hood}
            return .cycleHelmet
        }
        if person.dress != .casual {return styled ? .schoolgirl:.pupil}
        if person.older {return styled ? .grandmother:.grandfather}
        if person.child {return styled ? .girl:.boy}
        return StreetMesh(rawValue:person.style) ?? .coat
    }
    var colors:V4 {
        var p=WalkPose.palette(person.id)
        switch person.dress {
        case .nursery:p.x=0xf0c46f;p.y=0x375d67
        case .primary:p.x=0xe2eced;p.y=0x244979
        case .junior:p.x=0x445e81;p.y=0x202f46
        case .senior:p.x=0x2e434e;p.y=0x313740
        case .casual:
            if person.child {
                let swatches=[0xb06446,0x669292,0x9f605b,0xdfba76,0x678ca1,0x6f8579]
                p.x=Float(swatches[abs(person.id%6)])
            }
            if person.older {p.w=person.age>=76 ? 0xbbbab0:person.variation>0.5 ? 0x838383:0x565756}
        }
        if courier {p.x=0xd59726;p.y=0x273342}
        return p
    }
    var headScale:Float {person.age<6 ? 1.32:person.age<10 ? 1.19:person.age<14 ? 1.095:1}
    var shortStride:Float {mode == .cane ? 0.71:person.older ? 0.847:mode == .buggy ? 0.901:1}
    func grip(_ sign:Float,phase:Float,step:Float,effort:Float)->V3? {
        switch mode {
        case .cane:
            guard sign>0 else{return nil}
            return cane(phase:phase,step:step,effort:effort).hand
        case .buggy:return [sign*0.191,1.011,0.396]
        default:break
        }
        return sign<0 ? left:right
    }
    // The ferrule has the same stance speed as the opposite foot. The
    // tipped shaft is kept at constant length throughout the swing.
    func cane(phase:Float,step:Float,effort:Float)->(foot:V3,hand:V3) {
        let strength=person.size
        let swing=FootPlant(phase:phase,span:step,effort:effort)
        let foot=V3(0.329,max(0,swing.sole-0.09),0.21+swing.forward)*strength
        let direction=normalize(V3(-0.043,0.89,-0.67*swing.forward))
        return (foot,foot+direction*(0.867*strength))
    }
}

/// Two-link reach in the body's rest units. Contacts are fixed in the
/// shared party frame. A small wrist rotation brings the palm onto a grip.
struct ArmReach {
    let upper,lower,palm:simd_quatf
    let elbow,wrist:V3
    init(shoulder:V3,palm end:V3,side:Float,bar:Bool) {
        let down=V3(0,-1,0)
        let direction=unit3(end-shoulder,defaultValue:down)
        let hand=bar ? unit3(direction+V3(-side*0.12,-0.12,0.74),defaultValue:direction):direction
        let aligned=simd_quatf(from:down,to:hand)
        palm=aligned*simd_quatf(angle:bar ? 1.17*side:0.26*side,axis:down)
        wrist=end-palm.act(V3(0,-0.055,0.003))
        let stride=wrist-shoulder
        let d=clamp(simd_length(stride),0.048,0.5429)
        let span=(0.293*0.293-0.25*0.25+d*d)/(2*d)
        let arc=sqrt(max(0,0.293*0.293-span*span))
        let axis=unit3(stride,defaultValue:direction)
        let outward=V3(side*0.31,-0.64,-0.91)
        let bend=unit3(outward-axis*dot(axis,outward),defaultValue:V3(side,0,0))
        elbow=shoulder+axis*span+bend*arc
        upper=simd_quatf(from:down,to:unit3(elbow-shoulder,defaultValue:down))
        lower=simd_quatf(from:down,to:unit3(wrist-elbow,defaultValue:down))
    }
}
@inline(__always) func unit3(_ p:V3,defaultValue v:V3)->V3 {
    let q=length_squared(p)
    return q>1e-10 ? p/sqrt(q):v
}
