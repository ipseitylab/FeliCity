import simd
import Foundation

struct FootPlant:Sendable {
    var forward,angle,sole:Float
    var stance:Bool
    init(phase t:Float,span:Float,effort:Float) {
        // A planted sole moves opposite the pelvis at exactly walking
        // velocity. Swing joins with the same derivative at both ends.
        let fraction:Float=0.58
        var x=(0.5*fraction-t)*span
        var lift:Float=0
        var pitch:Float
        if t<fraction {
            stance=true
            pitch = -0.189*(1-smooth(t/0.098))+0.338*smooth((t-0.438)/(fraction-0.438))
        }else{
            stance=false
            let u=(t-fraction)/(1-fraction)
            x+=span*smooth(u)
            let swing=sin(Float.pi*u)
            lift=swing*swing*(0.051+0.035*(1-u))
            pitch=0.338-0.527*smooth(u)+0.302*sin(2*Float.pi*u)*swing
        }
        angle=effort*pitch
        let toe=sin(angle)*0.181,heel = -sin(angle)*0.087
        sole=0.079*cos(angle)+max(toe,heel)+lift*effort
        forward=x*effort
    }
}

/// Fifteen affine joints and one cloth attachment per visible person.
/// All dimensions below are rest-position metres. A bind point wound around
/// a joint is moved by two weighted transforms in both camera and sun passes.
struct WalkPose:Sendable {
    static let bones=16,rows=bones*3+2
    static let up=V3(0,1,0),side=V3(1,0,0),ahead=V3(0,0,1)
    static let pelvis=V3(0,0.929,0),chest=V3(0,1.10,0),neck=V3(0,1.496,0.022)
    static func hip(_ side:Float)->V3 {[side*0.092,0.929,0]}
    static func knee(_ side:Float)->V3 {[side*0.092,0.496,0]}
    static func ankle(_ side:Float)->V3 {[side*0.092,0.079,0]}
    static func shoulder(_ side:Float)->V3 {[side*0.193,1.369,0]}
    static func elbow(_ side:Float)->V3 {[side*0.193,1.076,0]}
    static func wrist(_ side:Float)->V3 {[side*0.193,0.826,0]}

    var point:V3
    var aim:V2
    let scale,step,phase,effort,clock,variation:Float
    let id:Int,style:Int
    let actor:StreetActor?
    var right:V3 {V3(aim.y,0,-aim.x)}
    var forward:V3 {V3(aim.x,0,aim.y)}
    func world(_ p:V3)->V3 {right*p.x+Self.up*p.y+forward*p.z}
    init(_ v:Move,blend:Float,id:Int,clock:Float,actor:StreetActor?=nil) {
        self.actor=actor
        let now=v.renderedPose(blend)
        let delay=(blend-1)*v.rate*0.1
        let nose=v.sampleVehicle(delay+0.476),tail=v.sampleVehicle(delay-0.444)
        let direction=unit((nose-tail).plane)
        aim=length_squared(direction)>0.71 ? direction:now.direction
        if length_squared(aim)<0.71 {aim=[0,1]}
        point=now.position
        // Road routes are measured just above the slab to support the
        // mobility solver. The walking rig has a true sole as its origin.
        if v.kind==4 || (v.kind==9 && v.guide?.segments.isEmpty==true) {point.y-=0.074}
        if let shift=actor?.shift {
            point+=V3(aim.y,0,-aim.x)*shift.x+V3(aim.x,0,aim.y)*shift.z
        }
        self.id=id
        let r=hashF(id &* 1031 &+ 762)
        variation=hashF(id &* 749 &+ 109)
        style=clamp(Int(r*4),0,3)
        scale=actor?.person.size ?? ((style==1 || style==3 ? 0.915:0.972)+hashF(id &* 1237 &+ 71)*0.105)
        step=(1.17+0.189*variation)*(actor?.shortStride ?? 1)
        let cycles=(v.distance+delay)/(scale*step)+hashF(id &* 461 &+ 713)
        phase=cycles-floor(cycles)
        effort=smooth((v.rate-0.035)/1.03)
        self.clock=clock
    }
    init(standing p:V3,facing:V2,actor:StreetActor,clock:Float) {
        self.actor=actor
        point=p;aim=facing;id=actor.person.id
        variation=actor.person.variation;style=actor.person.style;scale=actor.person.size
        phase=hashF(id &* 461 &+ 713);effort=0;step=1.22;self.clock=clock
    }
    static func palette(_ id:Int)->V4 {
        let tops=[0x334755,0x726c5b,0x456373,0xb9ada0,0xc0936b,0x2d3836,0x5c7871,0x8e463e,0x3a475a,0xe2d9c7,0x443749,0x47523d]
        let jeans=[0x24303a,0x2e353b,0x3c505c,0x3c3933,0x232730,0x463b36,0x656254,0x323848]
        let skin=[0xcc9877,0xa36c50,0xc58b67,0x875840,0xbe8662,0xd6a181,0xb47b5a,0x985e44]
        let hair=[0x3e3128,0x241f1c,0x604436,0x27221f,0x262227,0x44332d,0x725840,0x352f29]
        func choice(_ list:[Int],_ salt:Int)->Float {
            Float(list[Int(hashF(id &* salt &+ 773)*Float(list.count))%list.count])
        }
        return V4(choice(tops,119),choice(jeans,633),choice(skin,927),choice(hair,179))
    }
    /// Return the plane of the supporting surface under each foot,
    /// plus the sideways correction for a bend in the footway.
    func support(_ v:Move,offset:Float,blend:Float)->V2 {
        let d=(blend-1)*v.rate*0.1
        let a=v.sampleVehicle(d),b=v.sampleVehicle(d+offset*scale)
        let delta=(b-a)/scale
        return [clamp(dot(right,delta),-0.11,0.11),clamp(delta.y,-0.14,0.14)]
    }
    func write(_ v:Move,blend:Float,into rows:UnsafeMutableBufferPointer<V4>) {
        pose(rate:v.rate,into:rows){support(v,offset:$0,blend:blend)}
    }
    func standing(into rows:UnsafeMutableBufferPointer<V4>) {
        pose(rate:0,into:rows){_ in .zero}
    }
    private func pose(rate:Float,into rows:UnsafeMutableBufferPointer<V4>,floor:(Float)->V2) {
        let age=clock+11.16*variation
        let omega=phase*Float.pi*2
        let beat=cos(omega-0.17),sway=sin(omega-0.13)
        let idle=1-effort
        let breathing=sin(age*1.89)
        let hipR=simd_quatf(angle:beat*0.108*effort,axis:Self.up)*simd_quatf(angle:0.034*sway*effort,axis:Self.ahead)
        var hip=Self.pelvis+V3((0.007*idle+0.032*effort)*sway,0.003*breathing-0.012*idle,0)
        hip.y-=effort*(0.029+0.024*cos((phase-0.041)*Float.pi*4))
        let foot0=FootPlant(phase:phase,span:step,effort:effort)
        let foot1=FootPlant(phase:phase<0.5 ? phase+0.5:phase-0.5,span:step,effort:effort)
        func foot(_ contact:FootPlant,_ side:Float)->V3 {
            let h=floor(contact.forward)
            let x=side*(0.092-0.019*effort)+h.x
            return [x,contact.sole+h.y+0.003,contact.forward+0.035*idle*side]
        }
        let a=foot(foot0,-1),b=foot(foot1,1)
        func bearing(_ leg:V3,_ side:Float)->Float {
            let anchor=hipR.act(Self.hip(side)-Self.pelvis)
            let reach=leg-hip-anchor
            return leg.y-anchor.y+sqrt(max(0.12,0.848*0.848-length_squared(reach.plane)))
        }
        hip.y=min(hip.y,bearing(a,-1),bearing(b,1))
        let posture:Float=actor?.mode == .cane ? 0.144:actor?.mode == .buggy ? 0.084:actor?.person.older==true ? 0.073:0
        let lean=0.043*effort+0.01+0.005*breathing+posture
        let spine=simd_quatf(angle:lean,axis:Self.side)*simd_quatf(angle:-0.124*beat*effort,axis:Self.up)
        let torso=hip+hipR.act(Self.chest-Self.pelvis)
        let head=torso+spine.act(Self.neck-Self.chest)+V3(0,0.004*breathing,0)
        let glance=sin(0.77*age)*pow(max(0,sin(0.599*age+0.19)),3)
        let headR=simd_quatf(angle:glance*(0.153+idle*0.223)-beat*effort*0.026,axis:Self.up) *
            simd_quatf(angle:0.024+0.007*breathing-0.012*cos(2*omega)*effort,axis:Self.side)
        func set(_ key:Int,_ joint:V3,_ to:V3,_ rotation:simd_quatf) {
            let ratio:Float=key==2 ? (actor?.headScale ?? 1):1
            let c=point+world(to-rotation.act(joint)*ratio)*scale
            let index=3*key
            rows[index]=V4(world(rotation.act(Self.side))*(scale*ratio),c.x)
            rows[index+1]=V4(world(rotation.act(Self.up))*(scale*ratio),c.y)
            rows[index+2]=V4(world(rotation.act(Self.ahead))*(scale*ratio),c.z)
        }
        set(0,Self.pelvis,hip,hipR);set(1,Self.chest,torso,spine);set(2,Self.neck,head,headR)
        let down = -Self.up
        for k in 0...1 {
            let sign:Float=k==0 ? -1:1
            let offset=3+k*6
            let hips=Self.hip(sign),knee=Self.knee(sign),shoe=Self.ankle(sign)
            let root=hip+hipR.act(hips-Self.pelvis)
            let ankle=k==0 ? a:b
            let stride=ankle-root
            let length=clamp(simd_length(stride),0.12,0.8499),axis=normalize(stride)
            let h=(0.433*0.433-0.417*0.417+length*length)/(2*length)
            let bend=sqrt(max(0,0.433*0.433-h*h))
            let kneecap=normalize(Self.ahead-axis*axis.z)
            let joint=root+axis*h+kneecap*bend
            set(offset,hips,root,simd_quatf(from:down,to:normalize(joint-root)))
            set(offset+1,knee,joint,simd_quatf(from:down,to:normalize(ankle-joint)))
            let toe=(k==0 ? foot0:foot1).angle
            let roll=simd_quatf(angle:sign*0.046,axis:Self.up)*simd_quatf(angle:toe,axis:Self.side)
            set(offset+2,shoe,ankle,roll)
            let sh=Self.shoulder(sign),elbow=Self.elbow(sign),wrist=Self.wrist(sign)
            let arm0=torso+spine.act(sh-Self.chest)
            if let actor,let target=actor.grip(sign,phase:phase,step:step,effort:effort) {
                let local=(target-actor.shift)/scale
                let handle=ArmReach(shoulder:arm0,palm:local,side:sign,bar:actor.mode != .foot)
                set(offset+3,sh,arm0,handle.upper)
                set(offset+4,elbow,handle.elbow,handle.lower)
                set(offset+5,wrist,handle.wrist,handle.palm)
                continue
            }
            let arc = -sign*effort*(0.337-variation*0.067)*cos(omega-0.092)
            let angle=0.118+arc+idle*0.023*sin(age*0.86)
            let spread=simd_quatf(angle:sign*(0.097+abs(arc)*0.082),axis:Self.ahead)
            let upper=spread*simd_quatf(angle:angle,axis:Self.side)
            let arm1=arm0+upper.act(elbow-sh)
            let flex:Float=0.277+effort*(0.177-arc*0.47)
            let lower=simd_quatf(angle:sign*0.012,axis:Self.ahead)*simd_quatf(angle:angle-flex,axis:Self.side)
            let hand=arm1+lower.act(wrist-elbow)
            set(offset+3,sh,arm0,upper);set(offset+4,elbow,arm1,lower)
            set(offset+5,wrist,hand,lower*simd_quatf(angle:0.011+0.087*sin(omega)*effort*sign,axis:Self.side))
        }
        set(15,Self.chest,torso+V3(0,effort*0.011*sin(omega*2),-0.002),spine)
        rows[48]=actor?.colors ?? Self.palette(id)
        rows[49]=V4(forward*rate,effort)
    }
}
