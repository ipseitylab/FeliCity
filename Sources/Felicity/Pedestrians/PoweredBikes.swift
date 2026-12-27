import Foundation
import simd

extension PersonMesh {
    mutating func motorCycle(_ rig:CycleFrame,dispatch:Bool) {
        let electric=rig.mode == .electric
        let a=rig.rear,c=rig.front,h=rig.steeringAxis
        roadWheel(rig,front:true);roadWheel(rig,front:false)
        let low=lerp(h,c,0.658)
        let t=rig.grip(1)
        let front=V3(0,t.y-0.07,h.z-0.079)
        let n=close ? 12:middle ? 8:5
        for side:Float in [-1,1] {
            let v=V3(side*(electric ? 0.068:0.096),0,0)
            cord(a+v,v+[0,0.348,-0.12],0.038,Hardware.graphite,0,sides:n)
            cord(c+v,low+v,0.033,Hardware.graphite,3,sides:n)
            cord(low+v,h+v,0.025,Hardware.chrome,3,sides:n)
            let grip=rig.grip(side)
            pipe(front,[side*0.183,grip.y+0.008,front.z+0.089],grip,0.0184,Hardware.nickel,3)
            cord(grip+V3(side*0.066,0,0),grip-V3(side*0.071,0,0),0.024,Hardware.rubber,3,sides:n)
            if lod==3 {continue}
            cord(grip-V3(side*0.1,0,0),grip-V3(side*0.072,0,0),0.034,Hardware.graphite,3,sides:n)
            let arm=grip-V3(side*0.073,0,-0.079)
            pipe(grip-V3(side*0.093,0,0),arm,grip+V3(side*0.061,-0.037,0.051),0.007,Hardware.nickel,3)
            let mirror=grip+V3(side*0.038,0.201,0.078)
            cord(arm,mirror,0.0078,Hardware.graphite,3)
            oval(mirror,[0.081,0.051,0.024],Hardware.accent,3,n,roll:side*0.257)
            oval(mirror+[0,0,-0.009],[0.075,0.045,0.019],Hardware.visor,3,n,roll:side*0.257)
            let pin=rig.pedal(side,0)
            if !electric {cord(pin+[0.045*side,0,0],pin-[0.104*side,0,0],0.018,Hardware.rubber,0)}
            let suspension=a+v*1.39
            let linkage=suspension+[0,0.333,0.129]
            cord(suspension,linkage,0.016,Hardware.nickel,0,sides:n)
            if close {
                grid(5,72,Hardware.brass,BindingPair(0)){u,f in
                    let phase=f*Float.pi*13
                    let angle=u*Float.pi*2
                    let radius=0.028+0.005*cos(angle)
                    let coil=V3(radius*sin(phase),0.005*sin(angle),radius*cos(phase))
                    return lerp(suspension,linkage,0.319+0.56*f)+coil
                }
            }
        }
        cord(h,front,0.054,Hardware.graphite,3,sides:n)
        hoop(c,rig.radius+0.031,[electric ? 0.062:0.081,0.018],Hardware.lacquer,3,count:rollSegments/2,around:5,arc:-1.19...0.814)
        hoop(a,rig.radius+0.034,[electric ? 0.063:0.094,0.019],Hardware.graphite,0,count:rollSegments/2,around:5,arc:-1.36...0.853)
        if electric {stepThrough(rig)}
        else {sportBike(rig)}
        let back=V3(0,rig.saddle.y-0.1,a.z-0.138)
        if lod<3 {
            let w:Float=electric ? 0.081:0.107
            oval(back,[w,0.034,0.053],Hardware.tail,0,n)
            panel(back+[-0.074,-0.097,-0.038],back+[0.074,-0.097,-0.038],
                  back+[0.074,-0.022,0.002],back+[-0.074,-0.022,0.002],0xdfd9c9,0)
            for side:Float in [-1,1] {
                let light=back+V3(side*(w+0.046),-0.02,0.015)
                cord(back,light,0.012,Hardware.rubber,0)
                oval(light,[0.027,0.016,0.031],Hardware.reflector,0,n)
            }
        }
        guard dispatch else{return}
        let y=rig.saddle.y+0.068,z=a.z+0.008
        let pallet=V3(0,y,z)
        for s:Float in [-1,1] {
            cord(pallet+V3(s*0.194,0,-0.19),pallet+V3(s*0.081,-0.163,0.191),0.014,Hardware.nickel,0)
        }
        let bin:[V4]=[[-0.239,0.029,0.031,0.209],[-0.227,0.225,0.193,0.211],
                      [-0.202,0.244,0.211,0.211],[0.192,0.244,0.211,0.211],
                      [0.215,0.231,0.196,0.207],[0.222,0.019,0.012,0.203]]
        casing(bin,Hardware.lacquer,0,offset:pallet,power:0.18,n:close ? 24:12)
        if lod<3 {
            for sign:Float in [-1,1] {
                let x=sign*0.246
                for u:Float in [-0.161,0.161] {
                    cord(pallet+[x,0.036,u],pallet+[x,0.386,u],0.016,Hardware.graphite,0,sides:4)
                }
                cord(pallet+[x,0.34,-0.21],pallet+[x,0.34,0.21],0.012,Hardware.accent,0,sides:4)
                for k in 0...2 {
                    let zz=Float(k)*0.039-0.072
                    cord(pallet+[x,0.158,zz],pallet+[x,0.263,zz+0.051],0.013,Hardware.accent,0)
                }
            }
            for k in 0...2 {
                let xx=Float(k)*0.041-0.054
                cord(pallet+[xx,0.139,-0.236],pallet+[xx+0.061,0.267,-0.236],0.016,Hardware.accent,0)
            }
        }
    }
    /// A small battery step-through with a low deck, hub motor, knee apron
    /// and upright seat. Body surfaces end at their visible panel edges.
    private mutating func stepThrough(_ rig:CycleFrame) {
        let n=close ? 16:middle ? 10:7
        casing([[-0.723,0.025,0.014,0.655],[-0.687,0.121,0.047,0.658],
            [-0.512,0.163,0.103,0.584],[-0.302,0.17,0.168,0.473],
            [-0.117,0.147,0.201,0.417],[-0.032,0.123,0.189,0.413],
            [0.053,0.094,0.034,0.226]],Hardware.lacquer,0,n:n)
        casing([[-0.598,0.025,0.018,0.72],[-0.52,0.128,0.058,0.704],
            [-0.253,0.146,0.071,0.678],[-0.108,0.14,0.071,0.671],
            [-0.017,0.079,0.055,0.647],[0.003,0.014,0.022,0.63]],Hardware.rubber,0,n:n)
        casing([[-0.187,0.123,0.044,0.196],[0.234,0.161,0.047,0.196],
            [0.319,0.145,0.048,0.241],[0.416,0.123,0.041,0.349]],Hardware.graphite,0,power:0.45,n:n)
        loft([[0.224,0.126,0.058,0.313],[0.353,0.139,0.081,0.356],
            [0.509,0.164,0.058,0.35],[0.702,0.159,0.086,0.368],[0.856,0.119,0.099,0.406],
            [0.884,0.024,0.036,0.412]],0,Hardware.lacquer,BindingPair(0),n,power:0.7)
        let lens=V3(0,0.985,0.433)
        oval(lens,[0.121,0.094,0.098],Hardware.accent,3,n)
        oval(lens+[0,0,0.032],[0.101,0.08,0.081],Hardware.nickel,3,n)
        oval(lens+[0,0,0.043],[0.09,0.068,0.077],Hardware.lamp,3,n)
        if middle {
            for s:Float in [-1,1] {
                cord([0.148*s,0.218,0.297],[0.142*s,0.207,-0.134],0.016,Hardware.accent,0)
                oval([s*0.14,0.73,0.413],[0.014,0.036,0.024],Hardware.reflector,0,9)
            }
        }
    }

private mutating func sportBike(_ rig:CycleFrame) {
        let n=close ? 18:middle ? 11:7
        let body:[V4]=[[-0.794,0.018,0.007,0.771],[-0.654,0.112,0.051,0.734],
                       [-0.349,0.146,0.085,0.684],[-0.158,0.153,0.114,0.617],
                       [0.128,0.167,0.163,0.478],[0.313,0.099,0.071,0.514],[0.362,0.027,0.022,0.577]]
        casing(body,Hardware.accent,0,n:n)
        let saddle:[V4]=[[-0.692,0.026,0.019,0.813],[-0.608,0.117,0.061,0.811],
                         [-0.427,0.139,0.061,0.804],[-0.299,0.142,0.076,0.753],
                         [-0.147,0.123,0.066,0.741],[-0.011,0.091,0.041,0.771],[0.033,0.046,0.02,0.81]]
        casing(saddle,Hardware.rubber,0,n:n)
        let tank:[V4]=[[-0.083,0.071,0.074,0.688],[0.053,0.114,0.105,0.782],
                       [0.163,0.158,0.143,0.812],[0.286,0.168,0.153,0.842],[0.378,0.139,0.118,0.872],
                       [0.417,0.076,0.102,0.86],[0.429,0.029,0.035,0.849]]
        casing(tank,Hardware.lacquer,0,n:n)
        oval([0,0.992,0.262],[0.063,0.015,0.068],Hardware.graphite,0,n)
        let cowling=V3(0,0.914,0.529)
        casing([[-0.14,0.113,0.09,0.052],[0,0.186,0.15,0.028],
                [0.079,0.158,0.103,-0.015],[0.11,0.028,0.023,-0.064]],Hardware.lacquer,3,offset:cowling,n:n)
        for s:Float in [-1,1] {
            let x=s*0.119
            let pin=V3(x,0.375,-0.123)
            cord(pin,V3(x*0.81,0.826,0.353),0.04,Hardware.graphite,0)
            cord(pin,V3(x,0.758,-0.541),0.031,Hardware.lacquer,0)
            oval([s*0.157,0.46,0.025],[0.032,0.143,0.145],Hardware.graphite,0,n)
            oval([s*0.184,0.451,0.026],[0.022,0.094,0.095],Hardware.nickel,0,n)
            let lamp=cowling+V3(s*0.082,0.014,0.074)
            oval(lamp,[0.079,0.042,0.027],Hardware.graphite,3,n,roll:s*0.227)
            oval(lamp+[0,0.006,0.012],[0.069,0.018,0.022],Hardware.lamp,3,n,roll:s*0.227)
            if middle {
                oval(cowling+V3(0.184*s,0.017,0.011),[0.027,0.017,0.034],Hardware.reflector,3,n)
                for k in 0..<5 {
                    cord(V3(s*0.159,0.575+Float(k)*0.021,0.154),
                         V3(s*0.157,0.55+Float(k)*0.02,0.258),0.009,Hardware.nickel,0,sides:5)
                }
                pipe([0.062*s,0.548,0.25],[0.092*s,0.246,0.382],
                     [x,0.244,-0.112],0.025,Hardware.brass,0)
            }
        }
        if lod<3 {
            let side=V3(0.217,0.302,-0.232),end=V3(0.236,0.508,-0.738)
            cord(side,end,0.066,Hardware.graphite,0,sides:n)
            cord(lerp(side,end,0.104),lerp(side,end,0.922),0.069,Hardware.nickel,0,sides:n)
            oval(end,[0.057,0.058,0.026],Hardware.rubber,0,n)
            grid(n,4,Hardware.visor,BindingPair(3),closed:false){u,v in
                let t=Float.pi*(u-0.5)
                return V3(0.16*sin(t)*(1-0.217*v),0.992+0.219*v,0.44+0.087*cos(t)-v*0.115)
            }
        }
    }
}
