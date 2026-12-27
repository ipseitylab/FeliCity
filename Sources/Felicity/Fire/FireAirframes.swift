import Foundation
import simd

extension CoachMesh {
    mutating func waterTank(){
        let drone=model.isDrone,rotor=model.isRotor
        let paint=AutoFinish.paint,steel=AutoFinish.alloy,dark=AutoFinish.carbon
        let z:Float=drone ? 0:rotor ? -0.32:-0.11
        let half:Float=drone ? 0.427:rotor ? 2.12:1.83
        let width:Float=drone ? 0.323:1.025
        let center=V3(0,drone ? 0.436:0.472,z)
        let depth:Float=drone ? 0.256:0.349
        let spans=middle ? 17:8
        skin(spans,spans,AutoFinish.ceramic){u,v in
            let a=u*2*Float.pi
            let r=sqrt(max(0.0001,1-pow(abs(2*v-1),7)))
            return center+V3(cos(a)*width*r,sin(a)*depth*r,(2*v-1)*half)
        }
        let bottom=center-[0,depth,0]
        let end=bottom+[0,0.084,0]
        if drone {
            tube(end,end+[0,-0.149,0],0.086,dark,other:0.059,sides:10,cap:true)
            tube(end,end+[0.03,-0.096,0.172],0.053,steel,sides:10)
            tube(end+[0.03,-0.096,0.172],end+[0.03,-0.151,0.272],0.052,dark,other:0.027,sides:10)
        }else{
            box(end,[width*1.21,0.19,half*1.32],dark)
            for s:Float in [-1,1] {
                box(end+V3(width*0.276*s,-0.112,0),[width*0.52,0.046,half*1.28],paint)
                if medium {
                    box(end+V3(width*0.276*s,-0.136,0),[width*0.376,0.028,half*0.39],AutoFinish.reflector)
                }
            }
        }
        if medium {
            for s:Float in [-1,1]{
                let x=width*s
                let root=center+[x*0.98,0,0]
                if !drone {
                    bead(root,[0.132,0.193,0.844],paint,steps:middle ? 12:7)
                    tube(root+[s*0.127,0,0.63],root+[s*0.127,0,-0.63],0.035,AutoFinish.band)
                }
                tube(root+[0,0,-half*0.711],root+[0,0,half*0.711],width*0.042,paint,sides:7)
                for u:Float in [-0.7,0,0.7] {
                    let p=root+V3(0,0,u*half)
                    tube(p+[0,0.02,0],p+[0,depth*1.8,0],0.034,steel,sides:7)
                    tube(p,bottom+[0,0,u*half],0.028,steel,sides:6)
                }
                if !drone {
                    let a=center+V3(s*0.62,0.14,0.81)
                    let b=a+V3(s*0.56,0.17,0.274)
                    tube(a,b,0.101,dark,sides:10)
                    tube(b,b+[0,0.144,-1.095],0.081,steel,sides:9,cap:true)
                    bead(b+[0,0.216,-1.11],[0.112,0.102,0.142],paint,steps:10)
                }
            }
        }
    }
}
