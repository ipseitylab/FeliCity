import Foundation
import simd

/// Parametric transport aircraft. Longitudinal fractions run from the
/// tail cone to the radome. All hard points and controls are in metres.
struct TransportShape {
    let type:Airliner
    let radius,vertical,axis,fin,nose:Float
    let sweep,incidence,dihedral:Float
    let engineRadius:Float
    init(_ type:Airliner) {
        self.type=type
        switch type {
        case .coastalJet:
            radius=1.982;vertical=2.073;axis=3.627;fin=11.84;nose=0.832
            sweep=0.518;incidence=0.043;dihedral=0.082;engineRadius=1.161
        case .oceanJet:
            radius=2.873;vertical=2.988;axis=5.421;fin=17.05;nose=0.831
            sweep=0.725;incidence=0.032;dihedral=0.076;engineRadius=1.784
        case .doubleDeckJet:
            radius=3.592;vertical=4.264;axis=6.391;fin=24.08;nose=0.852
            sweep=0.689;incidence=0.052;dihedral=0.063;engineRadius=1.702
        case .pacificCargo:
            radius=2.971;vertical=3.046;axis=5.706;fin=17.14;nose=0.846
            sweep=0.709;incidence=0.046;dihedral=0.059;engineRadius=1.893
        default:
            radius=3.102;vertical=3.163;axis=5.832;fin=19.42;nose=0.858
            sweep=0.747;incidence=0.044;dihedral=0.068;engineRadius=2.135
        }
    }
    var span:Float {type.spec.span*0.5}
    var size:Float {type.length}
    var long:Bool {type.large}
    var twin:Bool {type.twoDecks}
    var cargo:Bool {type.cargo}
    var short:Bool {!long}
    var deck:Float {twin ? 1.655:1.419}
    var engineX:[Float] {
        switch type {
        case .coastalJet:[5.83]
        case .oceanJet:[9.674]
        case .doubleDeckJet:[14.77,25.712]
        case .pacificCargo:[10.19]
        default:[10.13]
        }
    }
    var fanZ:Float {type.folding ? 0.947:0.891}
    var mainWheelbase:Float {short ? 3.832:twin ? 6.762:5.47}
    var mainAxles:Int {type.folding || type == .pacificCargo ? 3:2}
    var cabinDoors:[Float] {
        if cargo {return [0.225,0.882]}
        if twin {return [0.199,0.312,0.519,0.691,0.852]}
        return short ? [0.199,0.456,0.532,0.84]:[0.185,0.404,0.668,0.868]
    }
    func body(_ u:Float,_ angle:Float,_ gap:Float=0)->V3 {
        let bow=clamp((u-nose)/(1-nose),0,1)
        let stern=1-smooth(u/(short ? 0.269:0.253))
        let rise=stern*vertical*(twin ? 0.633:0.824)
        let chin:Float=twin ? 0.512:type == .oceanJet ? 0.349:0.269
        let taper=sqrt(max(0.000003,1-pow(bow,2.25)))*(1-stern*0.912)
        let cx=sin(angle),cy=cos(angle)
        let breadth=radius*taper+gap
        let side:Float=twin ? copysign(pow(abs(cx),0.897),cx)*(1-0.053*cy):cx
        let y=axis+rise-chin*vertical*bow*bow+(vertical*taper+gap)*cy
        return V3(-side*breadth,y,(u-0.5)*size)
    }
    func wing(_ x:Float,_ chord:Float,_ side:Float,under:Bool=false,gap:Float=0)->V3 {
        let f=saturateSpan(x)
        let radial=mixF(radius*0.756,span,f)
        let edge=size*(twin ? 0.167:short ? 0.119:0.147)-sweep*(radial-radius)
        let root=size*(twin ? 0.302:short ? 0.248:0.283)
        let tip:Float=short ? 1.174:twin ? 3.046:type.folding ? 1.411:1.222
        let length=mixF(root,tip,f)-min(f/0.35,(1-f)/0.65)*size*0.041
        let arc=sin(chord*Float.pi)
        let thickness=length*(0.016+0.775*sqrt(max(chord,0))*(1-chord))*(0.171-0.058*f)
        let camber=length*(0.017*arc+incidence*(0.31-chord))
        let curve:Float=type == .oceanJet ? 1.44:type == .pacificCargo ? 2.31:twin ? 0.29:0.67
        let exponent:Float=type == .pacificCargo ? 16:short ? 7:4.1
        let y=axis-vertical*(twin ? 0.524:0.596)+(radial-radius)*dihedral+curve*pow(f,exponent)
        return V3(radial*side,y+camber+(under ? -thickness-gap:thickness+gap),edge-length*chord)
    }
    private func saturateSpan(_ t:Float)->Float {clamp(t,0,1)}
    func engine(_ x:Float,_ side:Float)->V3 {
        let t=clamp((x-radius*0.756)/(span-radius*0.756),0,1)
        let p=wing(t,0,side)
        return V3(p.x,max(engineRadius+0.588,p.y-1.14*engineRadius),p.z+engineRadius*0.665)
    }
}
extension AutoInstance {
    /// Axial fan centres occupy two otherwise unused road animation channels.
    /// Their y coordinates fit below 16 m. The fractional fleet code carries
    /// a deployment fraction, leaving the integer paint class untouched.
    mutating func configure(_ type:Airliner,gear:Float,phase:Float) {
        guard type.designed else{return}
        let profile=TransportShape(type)
        func packet(_ x:Float)->Float {
            let p=profile.engine(x,1)
            return (p.x*128).rounded()*2048+(p.y*128).rounded()
        }
        let positions=profile.engineX
        motion.w=packet(positions[0])
        motion.y=positions.count==2 ? packet(positions[1]):0
        motion.z=phase
        motion.x=floor(motion.x)+0.5+clamp(gear,0,1)*0.386
    }
}
