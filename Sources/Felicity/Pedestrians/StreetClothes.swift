import simd
import Foundation

extension PersonMesh {
    mutating func sportsSuit(_ profile:[V4]) {
        if lod>=3 {return}
        let service=wardrobe == .deliveryJacket
        let accent:Int=service ? 0x252c37:0x264e80
        let strip:Int=service ? 0xe5e6cc:0xe8eced
        // Contrast yoke, zip-through collar, narrow piping and matching
        // outer sleeve and trouser tape on the same skinned surfaces.
        loft([[1.417,0.128,0.093,0.011],[1.467,0.081,0.086,0.012],[1.49,0.068,0.077,0.012]],
             0,accent,BindingPair(1),radial)
        for i in 0...1 {
            let s:Float=i==0 ? -1:1
            let base=3+i*6
            let x=s*0.193
            cord([x,1.374,0.061],[x+s*0.039,1.132,0.042],0.012,strip,base+3)
            cord([x+s*0.039,1.122,0.036],[x+s*0.034,0.841,0.026],0.009,strip,base+4)
            cord([s*0.177,0.894,0.012],[s*0.154,0.491,0.016],0.009,strip,base)
            cord([s*0.154,0.489,0.016],[s*0.144,0.133,0.008],0.007,strip,base+1)
        }
        if !middle {return}
        grid(1,profile.count-1,accent,BindingPair(1),closed:false){u,v in
            let r=profile[Int((v*Float(profile.count-1)).rounded())]
            return [(u-0.5)*0.017,r.x,r.w+r.z+0.009]
        }
        oval([0.085,1.348,0.139],[0.028,0.034,0.006],accent,1,9)
        oval([0.085,1.351,0.144],[0.019,0.022,0.006],0xd5bb7e,1,8)
        if close {
            for s:Float in [-1,1] {
                cord([s*0.144,1.079,0.058],[s*0.061,1.012,0.146],0.006,accent,1)
                cord([s*0.082,1.441,0.097],[s*0.024,1.392,0.132],0.011,strip,1)
            }
        }
    }
    mutating func headgear() {
        let sealed=wardrobe == .commuterHelmet || wardrobe == .deliveryJacket
        let city=wardrobe == .openHelmet
        let paint=wardrobe.helmetPaint
        let m=close ? 24:middle ? 16:8
        func shell(_ u:Float,_ v:Float,_ lift:Float=0)->V3 {
            let a=u*2*Float.pi
            let arc=sealed ? 2.175-0.793*smooth((cos(a)+0.231)/0.979):city ? 2.059-0.859*smooth((cos(a)+0.31)/1.04):1.497-0.303*cos(a)
            let p=mixF(arc,0.027,v),r=sin(p)
            return V3(r*sin(a)*(0.112+lift),1.621+cos(p)*(0.153+lift),r*cos(a)*(0.139+lift)+0.009)
        }
        grid(m,m/2,paint,BindingPair(2)){u,v in shell(u,v)}
        if !middle {return}
        grid(m,2,Hardware.graphite,BindingPair(2)){u,v in shell(u,v*0.075,0.0024)}
        if !sealed {
            grid(16,3,Hardware.graphite,BindingPair(2),closed:false){u,v in
                let a=(u-0.5)*2.49
                let r=0.124+0.059*v
                return [sin(a)*0.106,1.683-0.018*v-0.018*abs(sin(a)),r*cos(a)]
            }
            for side:Float in [-1,1] {
                let jaw=V3(side*0.061,1.527,0.029)
                cord(jaw,[side*0.111,1.639,-0.058],0.005,0x2e3435,2)
                cord(jaw,[side*0.109,1.66,0.061],0.005,0x2e3435,2)
            }
        }
        if sealed {
            grid(m,5,Hardware.visor,BindingPair(2),closed:false){u,v in
                let a=(u-0.5)*2.767
                return [0.116*sin(a),1.578+0.116*v+0.019*abs(sin(a)),0.009+(0.134+0.016*sin(Float.pi*v))*cos(a)]
            }
            grid(m,4,paint,BindingPair(2),closed:false){u,v in
                let a=(u-0.5)*3.493
                return [0.108*sin(a),1.508+0.084*v+0.031*abs(sin(a)),0.008+0.139*cos(a)]
            }
        } else {
            for i in -2...2 {
                let x=Float(i)*0.031
                let p=V3(x,1.784-x*x*5,0.009)
                oval(p,[0.007,0.005,0.042],Hardware.graphite,2,8)
            }
        }
        for sign:Float in [-1,1] {
            let a=V3(sign*0.091,1.64,-0.002)
            pipe(a,[sign*0.095,1.478,0.002],[0,1.51,0.043],0.0077,Hardware.rubber,2)
            if sealed {oval(a+[0.019*sign,0.007,0.01],[0.011,0.021,0.02],Hardware.nickel,2,9)}
        }
    }
    mutating func seniorFeatures() {
        guard close else{return}
        for s:Float in [-1,1] {
            let x=s*0.069
            for i in 0...2 {
                let p=V3(x,1.616+Float(i)*0.005,0.075)
                cord(p,p+V3(-s*0.019,0.004,0.015),0.00113,Cloth.blush,2,sides:4)
            }
        }
        if wardrobe == .grandmother {oval([0,1.674,-0.113],[0.056,0.051,0.054],Cloth.hair,2,13)}
    }
}

extension PersonMesh {
    mutating func streetwear(_ sections:[V4],_ low:Float) {
        guard lod<3 else{return}
        let kid=wardrobe.play
        let coat=wardrobe == .commuterHelmet || wardrobe == .openHelmet
        let hue=coat ? 0x222932:Cloth.lapel
        // Knit ribbing and a shaped hood. Keep the rest of the outfit
        // casual, including the shorter rounded athletic shoe for children.
        loft([[1.409,0.113,0.091,0],[1.455,0.089,0.082,0.008],[1.466,0.071,0.072,0.01]],
             0,hue,BindingPair(1),radial,power:0.81,texture:0.015)
        if kid {
            oval([0,1.408,-0.109],[0.163,0.089,0.092],Cloth.lapel,1,radial)
            oval([0,1.336,-0.129],[0.146,0.086,0.068],Cloth.shell,1,radial)
        }
        if !middle {return}
        if kid {
            let trim:Int=wardrobe == .girl ? 0xddd5c0:0x363f49
            for s:Float in [-1,1] {
                let x=0.043*s
                pipe([x,1.434,0.091],[x*1.33,1.395,0.157],[x*0.884,1.281,0.157],0.0043,trim,1)
                oval([x*0.884,1.281,0.157],[0.0061,0.011,0.006],Cloth.lapel,1,6)
                let xx=0.121*s
                cord([xx*0.7,1.125,0.125],[xx,1.065,0.116],0.006,Cloth.lapel,1)
            }
            grid(9,3,Cloth.fold,BindingPair(1),weights:{p in BindingPair(0,1,smooth((p.y-0.93)/0.26))},closed:false){u,t in
                let x=u*2-1
                return [x*(0.134-0.054*t),0.995+0.134*t,0.159-0.019*t-0.048*x*x]
            }
        } else {
            grid(1,sections.count-1,hue,BindingPair(1),weights:{p in BindingPair(0,1,smooth((p.y-0.93)/0.26))},closed:false){u,v in
                let r=sections[Int((v*Float(sections.count-1)).rounded())]
                return [(u-0.5)*0.014,r.x,r.z+r.w+0.005]
            }
            if close {
                let x:Float=0.076
                cord([x,1.359,0.13],[0.139,1.359,0.098],0.0051,0x9aa5a3,1)
                for side:Float in [-1,1] {
                    let q=V3(side*0.114,1.147,0.106)
                    cord(q,q+[side*0.031,-0.118,-0.013],0.005,Cloth.seam,1)
                }
            }
        }
        if close {
            loft([[low+0.002,0.188,0.158,-0.004],[low+0.034,0.19,0.154,-0.004]],
                 0,Cloth.fold,BindingPair(0),radial,power:0.86)
        }
    }
}
