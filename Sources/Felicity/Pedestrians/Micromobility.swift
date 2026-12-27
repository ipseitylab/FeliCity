import Foundation
import simd

/// Horizontal vehicle frame at pavement height. Bone translations use
/// metres in the frame, even for riders of different stature.
struct StreetAxes {
    let anchor,x,y,z:V3
    static let right=V3(1,0,0),up=V3(0,1,0),ahead=V3(0,0,1)
    static let idle=simd_quatf(angle:0,axis:up)
    init(_ point:V3,_ direction:V2,grade:Float=0,lean:Float=0) {
        anchor=point
        z=unit3(V3(direction.x,grade,direction.y),defaultValue:Self.ahead)
        let h=unit3(cross(Self.up,z),defaultValue:Self.right)
        x=abs(lean)>0.00001 ? simd_quatf(angle:lean,axis:z).act(h):h
        y=cross(z,x)
    }
    func direction(_ p:V3)->V3 {x*p.x+y*p.y+z*p.z}
    func put(_ rows:UnsafeMutableBufferPointer<V4>,_ joint:Int,at target:V3,
             bind:V3 = .zero,rotation q:simd_quatf=Self.idle,size:Float=1) {
        let p=anchor+direction(target-q.act(bind)*size),i=joint*3
        rows[i]=V4(direction(q.act(Self.right))*size,p.x)
        rows[i+1]=V4(direction(q.act(Self.up))*size,p.y)
        rows[i+2]=V4(direction(q.act(Self.ahead))*size,p.z)
    }
}

/// Wheel axes, contact points, pedal throw and handlebars are read by both
/// the bind mesh and the limb solver. All wheel rotations follow distance.
struct CycleFrame {
    let mode:SmallVehicle
    var radius:Float {
        switch mode {
        case .shared:0.319
        case .electric:0.259
        case .motorcycle:0.316
        case .kickScooter:0.127
        default:0.347
        }
    }
    var halfBase:Float {
        switch mode {
        case .electric:0.598
        case .motorcycle:0.706
        case .kickScooter:0.488
        case .shared:0.532
        default:0.509
        }
    }
    var front:V3 {[0,radius,halfBase]}
    var rear:V3 {[0,radius,-halfBase]}
    var bottom:V3 {[0,0.306,-0.095]}
    var saddle:V3 {
        switch mode {
        case .motorcycle:[0,0.805,-0.174]
        case .electric:[0,0.741,-0.145]
        case .shared:[0,0.831,-0.207]
        default:[0,0.859,-0.221]
        }
    }
    var steeringAxis:V3 {
        switch mode {
        case .electric:[0,0.851,0.422]
        case .motorcycle:[0,0.89,0.449]
        case .kickScooter:[0,0.881,0.368]
        default:[0,0.809,0.381]
        }
    }
    func grip(_ s:Float)->V3 {
        switch mode {
        case .motorcycle:[s*0.342,1.015,0.311]
        case .electric:[s*0.292,1.034,0.307]
        case .kickScooter:[s*0.238,1.134,0.341]
        case .shared:[s*0.267,1.049,0.296]
        default:[s*0.279,1.019,0.352]
        }
    }
    func pedal(_ s:Float,_ theta:Float)->V3 {
        switch mode {
        case .motorcycle:return [s*0.201,0.347,-0.015]
        case .electric:return [s*0.145,0.244,0.174]
        case .kickScooter:return [s*0.047,0.156,0.064+0.169*s]
        default:return bottom+V3(s*0.139,0.162*s*cos(theta),0.162*s*sin(theta))
        }
    }
    var paints:V4 {
        switch mode {
        case .shared:[0x0cb6b0,0x124653,0xb4c2c3,0x263137]
        case .electric:[0xe5e3dc,0x344150,0xa5adaf,0x27282a]
        case .motorcycle:[0x873631,0x2c3139,0xd4bc86,0x252326]
        case .kickScooter:[0x39434d,0xc05334,0xa4b1b3,0x212328]
        default:[0x456e87,0x293843,0xaabbbe,0x27232a]
        }
    }
    func paint(_ id:Int,courier:Bool=false)->V4 {
        var p=paints
        if mode == .shared || mode == .kickScooter {return p}
        if courier {p.x=0xe7ac29;p.y=0x20262c;return p}
        let set:[Int]=mode.motor ?
            [0x355a60,0xb8b8b3,0x272932,0x8b3e38,0xe6e3df,0x374866,0x44443c]:
            [0x476987,0xad4c28,0xc7c7bc,0x1c343b,0x293138,0x6e8480,0x813845]
        p.x=Float(set[abs(id%set.count)])
        return p
    }
}
struct RollingPose {
    let rig:CycleFrame,frame:StreetAxes
    let theta,wheel:Float
    let steer:simd_quatf
    let pace:Float
    init(_ v:Move,_ mode:SmallVehicle,blend:Float) {
        let rig=CycleFrame(mode:mode);self.rig=rig
        let rendered=v.renderedPose(blend),delta=(blend-1)*v.rate*0.1
        let front=v.sampleVehicle(delta+rig.halfBase),rear=v.sampleVehicle(delta-rig.halfBase)
        let ahead=v.sampleVehicle(delta+rig.halfBase+0.43)
        let axis=unit((front-rear).plane)
        let dir=length_squared(axis)>0.66 ? axis:rendered.direction
        let aim=unit(ahead.plane-front.plane)
        let grade=clamp((front.y-rear.y)/max(0.17,length((front-rear).plane)),-0.318,0.318)
        let bend=clamp(dot(aim,V2(dir.y,-dir.x)),-0.391,0.391)
        let tip = -clamp(bend*min(1.6,v.rate*0.202),-0.225,0.225)
        let walk=v.kind==9 && v.guide?.segments.isEmpty==true
        frame=StreetAxes(rendered.position-V3(0,walk ? 0.074:0.021,0),dir,grade:grade,lean:tip)
        wheel=(v.distance+delta)/rig.radius
        theta=(v.distance+delta)*(mode == .shared ? 1.76:1.486)
        let fork=unit3(rig.steeringAxis-rig.front,defaultValue:StreetAxes.up)
        steer=simd_quatf(angle:bend,axis:fork)
        pace=v.rate
    }
    init(parked p:V3,direction:V2,grade:Float,mode:SmallVehicle = .shared) {
        frame=StreetAxes(p,direction,grade:grade,lean:0.078)
        rig=CycleFrame(mode:mode);theta=0.44;wheel=0;pace=0
        steer=simd_quatf(angle:0.115,axis:StreetAxes.up)
    }
    func steering(_ p:V3)->V3 {rig.steeringAxis+steer.act(p-rig.steeringAxis)}
    func bicycle(_ rows:UnsafeMutableBufferPointer<V4>,id:Int,courier:Bool,parked:Bool=false) {
        let roll=simd_quatf(angle:wheel,axis:StreetAxes.right)
        frame.put(rows,0,at:.zero)
        frame.put(rows,1,at:rig.rear,bind:rig.rear,rotation:roll)
        frame.put(rows,2,at:steering(rig.front),bind:rig.front,rotation:steer*roll)
        frame.put(rows,3,at:rig.steeringAxis,bind:rig.steeringAxis,rotation:steer)
        frame.put(rows,4,at:rig.bottom,bind:rig.bottom,rotation:simd_quatf(angle:theta,axis:StreetAxes.right))
        for k in 0...1 {
            let s:Float=k==0 ? -1:1
            frame.put(rows,5+k,at:rig.pedal(s,theta),bind:rig.pedal(s,0))
        }
        let hinge=rig.bottom+V3(-0.043,-0.01,-0.141)
        frame.put(rows,7,at:hinge,bind:hinge,rotation:simd_quatf(angle:parked ? 0:1.389,axis:StreetAxes.right))
        rows[48]=rig.paint(id,courier:courier)
        rows[49]=V4(frame.z*pace,parked ? 0:1)
    }
}

extension RollingPose {
    func rider(_ rows:UnsafeMutableBufferPointer<V4>,actor:StreetActor,time:Float) {
        let s=actor.person.size
        let foot=rig.mode == .kickScooter
        let stopped=1-smooth(pace/0.831)
        let pulse=sin(1.66*time+actor.person.variation*2.79)
        let sway:Float=rig.mode.pedals ? sin(theta)*(1-stopped):0
        let hips=rig.saddle+V3(0.013*sway,0.111*s,0)
        var hip=foot ? V3(0,0.878*s+0.156,-0.081):hips
        hip+=V3(-0.071*stopped,-(foot ? 0.073:0.053)*stopped,0.063*stopped)
        let lean:Float=(rig.mode == .motorcycle ? 0.35:rig.mode == .bicycle ? 0.307:rig.mode == .electric ? 0.127:0.193)+0.009*pulse
        let pitch=simd_quatf(angle:lean,axis:StreetAxes.right)
        let torsoTurn=simd_quatf(angle:-0.037*sway,axis:StreetAxes.up)
        let spine=pitch*torsoTurn
        let torso=hip+pitch.act(WalkPose.chest-WalkPose.pelvis)*s
        let head=torso+spine.act(WalkPose.neck-WalkPose.chest)*s+V3(0,0.003*pulse,0)
        let gaze=simd_quatf(angle:0.061+0.014*pulse,axis:StreetAxes.right)
        let neck=simd_quatf(angle:0.47*steer.imag.y,axis:StreetAxes.up)*gaze
        func set(_ k:Int,_ joint:V3,_ to:V3,_ rot:simd_quatf) {
            frame.put(rows,k,at:to,bind:joint,rotation:rot,size:k==2 ? actor.headScale*s:s)
        }
        set(0,WalkPose.pelvis,hip,simd_quatf(angle:0.091,axis:StreetAxes.right))
        set(1,WalkPose.chest,torso,spine);set(2,WalkPose.neck,head,neck)
        set(15,WalkPose.chest,torso,spine)
        for k in 0...1 {
            let side:Float=k==0 ? -1:1
            let base=3+k*6
            let hips=WalkPose.hip(side),knee=WalkPose.knee(side),shoe=WalkPose.ankle(side)
            let root=hip+(hips-WalkPose.pelvis)*s
            let pedal=rig.pedal(side,theta)
            let pitch:Float=rig.mode.pedals ? 0.067+0.095*side*cos(theta):0
            let shoeRoll=simd_quatf(angle:pitch,axis:StreetAxes.right)
            let toe=simd_quatf(angle:side*(foot ? -0.146:0.043),axis:StreetAxes.up)*shoeRoll
            let contact=rig.mode.pedals ? V3(0,0.011,0):V3.zero
            let planted=pedal+contact-toe.act(V3(0,-0.079,0.084)*s)
            let ankle=k==0 ? lerp(planted,V3(-0.206,0.079*s,0.027),stopped):planted
            let stride=ankle-root
            let l=clamp(length(stride)/s,0.125,0.8499)
            let axis=unit3(stride,defaultValue:-StreetAxes.up)
            let a=(0.433*0.433-0.417*0.417+l*l)/(2*l)
            let b=sqrt(max(0,0.433*0.433-a*a))
            let outward=V3(side*(rig.mode.motor ? 0.36:0.094),0,1)
            let kneeDir=unit3(outward-axis*dot(axis,outward),defaultValue:StreetAxes.ahead)
            let joint=root+(axis*a+kneeDir*b)*s
            let down = -StreetAxes.up
            set(base,hips,root,simd_quatf(from:down,to:unit3(joint-root,defaultValue:down)))
            set(base+1,knee,joint,simd_quatf(from:down,to:unit3(ankle-joint,defaultValue:down)))
            set(base+2,shoe,ankle,toe)
            let sh=WalkPose.shoulder(side),rootArm=torso+spine.act(sh-WalkPose.chest)*s
            let bar=steering(rig.grip(side))
            let reach=ArmReach(shoulder:rootArm/s,palm:bar/s,side:side,bar:true)
            set(base+3,sh,rootArm,reach.upper)
            set(base+4,WalkPose.elbow(side),reach.elbow*s,reach.lower)
            set(base+5,WalkPose.wrist(side),reach.wrist*s,reach.palm)
        }
        rows[48]=actor.colors;rows[49]=V4(frame.z*pace,1)
    }
}

extension WalkPose {
    func accessory(_ v:Move,party:StreetParty,blend:Float,into rows:UnsafeMutableBufferPointer<V4>) {
        let ax=StreetAxes(point,aim)
        if party.mode == .cane,let actor {
            let pair=actor.cane(phase:phase,step:step,effort:effort)
            let axis=unit3(pair.hand-pair.foot,defaultValue:Self.up)
            ax.put(rows,0,at:pair.foot,rotation:simd_quatf(from:Self.up,to:axis),size:scale)
        } else {
            ax.put(rows,0,at:.zero)
            let span=v.distance+(blend-1)*v.rate*0.10
            for k in 0...1 {
                let p=Pushchair.wheel(k),angle=span/p.y
                ax.put(rows,k+1,at:p,bind:p,rotation:simd_quatf(angle:angle,axis:Self.side))
            }
        }
        rows[48]=WalkPose.palette(party.companion?.id ?? party.lead.id)
        rows[49]=V4(forward*v.rate,effort)
    }
}
