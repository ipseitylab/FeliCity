import Foundation
import simd

/// Finishes carried in the same 32-byte skinned vertex as fabric. The
/// fragment stage shades metal, enamel, rubber, glass and lenses separately.
enum Hardware {
    static let lacquer = -11, accent = -12, chrome = -13, graphite = -14
    static let tire = -15, lamp = -16, tail = -17, rotor = -18, visor = -19
    static let reflector = -20, nickel = -21, rubber = -22, brass = -23
}

extension PersonMesh {
    mutating func build(_ model:StreetMesh,level:Int) {
        lod=level
        if !model.prop {
            wardrobe=model
            body(model.baseStyle,level)
            return
        }
        if model == .bayField || model == .bayEnd {paving(inside:model == .bayField);return}
        if model == .hireSign {parkingSign();return}
        if model == .trafficCamera {trafficCamera();return}
        let cycle=CycleFrame(mode:model.vehicle)
        switch model.vehicle {
        case .bicycle,.shared:cityBike(cycle)
        case .electric,.motorcycle:motorCycle(cycle,dispatch:model.freight)
        case .kickScooter:standingScooter(cycle)
        case .buggy:pushchair()
        case .cane:walkingStick()
        default:break
        }
    }
    var rollSegments:Int {[40,24,14,9][lod]}
    /// Elliptical rim section in the wheel's local YZ plane. Tyre, braking
    /// surface, reflective stripe and fender share the same wheel centre.
    mutating func hoop(_ c:V3,_ r:Float,_ section:V2,_ color:Int,_ bind:Int,
                       count:Int?=nil,around:Int?=nil,arc:ClosedRange<Float>?=nil) {
        let n=count ?? rollSegments
        let a=arc?.lowerBound ?? 0,b=arc?.upperBound ?? 2*Float.pi
        let cross=around ?? (close ? 8:middle ? 6:4)
        grid(cross,n,color,BindingPair(bind)){u,v in
            let t=a+(b-a)*v,phi=u*Float.pi*2
            let radius=r+section.y*cos(phi)
            return c+V3(section.x*sin(phi),radius*cos(t),radius*sin(t))
        }
    }
    mutating func pipe(_ p:V3,_ q:V3,_ r:V3,_ radius:Float,_ color:Int,_ joint:Int) {
        // Taper-free bent tubes with an analytic tangent, using a transported
        // cross section. No intersections between overlapping segment caps.
        let base=unit3(cross(q-p,r-q),defaultValue:StreetAxes.right)
        grid(close ? 8:5,close ? 9:middle ? 5:3,color,BindingPair(joint)){u,v in
            let dir=unit3(lerp(q-p,r-q,v),defaultValue:StreetAxes.up)
            let binormal=unit3(cross(dir,base),defaultValue:StreetAxes.ahead)
            let normal=cross(binormal,dir)
            let theta=u*Float.pi*2
            return lerp(lerp(p,q,v),lerp(q,r,v),v)+radius*(cos(theta)*normal+sin(theta)*binormal)
        }
    }
    /// Horizontal cross sections for saddles, frame fairings and lamp lenses.
    /// Each row stores longitudinal station, half-width, vertical radius and height.
    mutating func casing(_ rings:[V4],_ color:Int,_ joint:Int,offset:V3 = .zero,power:Float=0.79,n:Int?=nil) {
        let last=rings.count-1
        grid(n ?? radial,last,color,BindingPair(joint)){u,v in
            let q=rings[Int((v*Float(last)).rounded())],t=u*Float.pi*2
            let x=copysign(pow(abs(sin(t)),power),sin(t)),y=copysign(pow(abs(cos(t)),power),cos(t))
            return offset+V3(q.y*x,q.w+q.z*y,q.x)
        }
    }
    mutating func roadWheel(_ rig:CycleFrame,front:Bool) {
        let c=front ? rig.front:rig.rear, bone=front ? 2:1
        let motor=rig.mode.motor,kick=rig.mode == .kickScooter
        let r=rig.radius
        let tread:Float=kick ? 0.026:rig.mode == .motorcycle ? (front ? 0.057:0.077):motor ? 0.041:0.021
        let side:Float=kick ? 0.022:motor ? 0.039:0.019
        let rim=r-side*2
        hoop(c,r-side,[tread,side],Hardware.tire,bone)
        hoop(c,rim,[tread*0.883,motor ? 0.017:0.011],Hardware.graphite,bone,around:4)
        if lod==3 {
            for k in 0..<3 {
                let a=Float(k)*Float.pi/3
                let v=V3(0,rim*cos(a),rim*sin(a))
                cord(c+v,c-v,motor ? 0.018:0.009,Hardware.nickel,bone,sides:3)
            }
            return
        }
        let width=tread+0.019
        let hubSize:Float=kick ? 0.064:rig.mode == .electric && !front ? 0.122:motor ? 0.052:0.022
        oval(c,[width+0.023,hubSize,hubSize],Hardware.graphite,bone,middle ? 12:6)
        let n=motor || kick ? (lod==2 ? 5:8):close ? 28:middle ? 16:8
        for k in 0..<n {
            let a=Float(k)*2*Float.pi/Float(n),direction:Float=k%2==0 ? 1:-1
            let b=a+direction*(motor ? 0.091:0.271)
            let inner=c+V3(direction*0.014,hubSize*cos(b)*0.71,hubSize*sin(b)*0.71)
            let outer=c+V3(0,rim*cos(a),rim*sin(a))
            if motor {
                let f=V3(0,-sin(a),cos(a))
                let q=V3(0.017,0,0)
                panel(inner-f*0.023+q,outer-f*0.012+q,outer+f*0.014+q,inner+f*0.023+q,Hardware.graphite,bone)
                panel(inner-f*0.023-q,outer-f*0.012-q,outer+f*0.014-q,inner+f*0.023-q,Hardware.chrome,bone)
                panel(inner+q,inner-q,outer-q,outer+q,Hardware.graphite,bone)
            } else if !kick {
                cord(inner,outer,close ? 0.00116:0.00211,Hardware.nickel,bone,sides:3)
            }
        }
        if !middle {return}
        for sign:Float in [-1,1] {
            let ring=c+V3(tread*0.903*sign,0,0)
            hoop(ring,rim+0.004,[0.0016,0.003],Hardware.nickel,bone,around:4)
            if close && !motor {
                hoop(c+V3(tread*sign,0,0),r-side,[0.00076,0.0021],0xa5a39b,bone,around:3)
            }
            if close && motor {
                for j in 0..<2 {
                    let v=tread*Float(j+1)*sign*0.29
                    let rise=side*sqrt(1-v*v/(tread*tread))
                    hoop(c+V3(v,0,0),r-side+rise,[0.0019,0.0008],Hardware.rubber,bone,around:3)
                }
            }
        }
        let rotor=c+V3(-tread-0.005,0,0)
        let size:Float=kick ? 0.053:motor ? 0.124:0.067
        hoop(rotor,size*0.89,[0.0035,0.111*size],Hardware.rotor,bone,count:middle ? 27:12,around:4)
        for k in 0..<6 {
            let phi=Float(k)*Float.pi/3
            let p=rotor+V3(0,cos(phi),sin(phi))*size
            cord(rotor,p,0.063*size,Hardware.rotor,bone,sides:4)
        }
        let caliper=rotor+V3(-0.008,size*0.39,-size*0.781)
        oval(caliper,[0.022,0.041,0.024],motor ? Hardware.brass:Hardware.graphite,front ? 3:0,8)
        if close {
            cord(c+[0,-rim+0.009,0],c+[0,-rim+0.034,0],0.003,Hardware.brass,bone)
            if !motor && !kick {
                for j:Float in [-1,1] {
                    oval(c+V3(0,j*rim*0.72,0),[0.006,0.013,0.053],Hardware.reflector,bone,7)
                }
            }
        }
    }
}
