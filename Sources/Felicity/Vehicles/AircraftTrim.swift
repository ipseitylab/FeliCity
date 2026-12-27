import Foundation
import simd

extension CoachMesh {
    /// Electric pod, rotor cap, vents and anti-collision lights share the
    /// same axle positions used by the instanced blade rotations.
    mutating func pod(_ p:V3,top:V3,radius r:Float,out:V3,forward:Bool) {
        let shaft=V3(0,1,0)
        let dark=AutoFinish.trim,metal=AutoFinish.satin
        let v=top-p,mid=lerp(p,top,0.53)
        let n=detail ? 18:9
        tube(p+v*0.221,mid,r*1.048,AutoFinish.paint,other:r*1.033,sides:n)
        tube(p+v*0.196,p+v*0.244,r*1.071,dark,sides:n)
        tube(mid,p+v*0.773,r*1.035,dark,other:r*0.989,sides:n)
        tube(p+v*0.769,p+v*0.868,r,metal,other:r*0.894,sides:n)
        tube(top,top+shaft*r*0.27,r*0.307,dark,other:r*0.16,sides:n,cap:true)
        let lamp=p+out*r*0.949+v*0.364
        bead(lamp,V3(0.383,0.169,0.383)*r,forward ? AutoFinish.led:AutoFinish.tail,steps:7)
        if detail {
            let basis=(0..<12).map{a -> V3 in
                let angle=Float(a)*Float.pi/6
                return V3(cos(angle),0,sin(angle))
            }
            for axis in basis {
                let a=p+axis*r*1.024
                tube(a+v*0.581,a+v*0.725,r*0.032,AutoFinish.satin,sides:4)
            }
            for axis in basis.prefix(6) {
                let b=p+axis*r*1.101+v*0.364
                bead(b,[r*0.046,r*0.046,r*0.046],metal,steps:4)
            }
        }
    }

    mutating func quadEquipment(_ center:V3,scale:Float,patrol:Bool) {
        let paint=AutoFinish.paint,black=AutoFinish.carbon
        let y=center.y
        let top=y+scale*0.087
        if patrol{
            box([0,top+0.033,-scale*0.052],[scale*0.223,0.049,scale*0.169],black)
            for sign:Float in [-1,1] {
                let light=V3(scale*sign*0.078,top+0.056,-0.051)
                box(light,[0.079,0.029,0.171],AutoFinish.beacon)
                box(light+[0,0.004,0],[0.082,0.004,0.172],AutoFinish.satin)
                let pivot=V3(0.112*sign,y-0.112,0.201)
                tube(pivot,pivot+[0,0.082,-0.069],0.017,black,sides:9,cap:true)
                tube(pivot,pivot-[0.041*sign,0,0],0.046,AutoFinish.alloy,sides:9,cap:true)
                let aerial=V3(sign*0.096,top-0.039,-0.196)
                tube(aerial,aerial+V3(sign*0.017,0.131,-0.041),0.008,black,sides:7)
            }
            let p=V3(0,y-0.139,0.342)
            tube(p-[0,0,0.033],p,0.066,AutoFinish.satin,sides:12)
            tube(p,p+[0,-0.002,0.005],0.048,AutoFinish.optic,sides:12,cap:true)
            bead(p,[0.037,0.036,0.017],AutoFinish.blackGlass,steps:9)
            bead(p+[0.008,0.011,0.016],[0.008,0.006,0.004],AutoFinish.chrome,steps:6)
            let old=joint;joint = -4
            skin(6,6,AutoFinish.crest){u,v in
                let dx=(u-0.5)*0.112,dz=0.14+(v-0.5)*0.113
                let k=1-dx*dx/0.055-dz*dz/0.111
                return center+V3(dx,scale*0.092*sqrt(max(0,k))+0.005,dz)
            }
            joint=old
        }else{
            box([0,0.478,0],[0.501,0.038,0.579],black)
            for x:Float in [-0.244,0.244]{
                for z:Float in [-0.279,0.279]{
                    let p=V3(x,0.111,z)
                    tube(p,p+[0,0.366,0],0.019,AutoFinish.satin,sides:6)
                    tube(p+[0,0.359,0],[x*0.82,y,z*0.641],0.017,black,sides:6)
                }
                box([x*0.617,0.384,0.308],[0.074,0.132,0.027],black)
                box([x*0.617,0.399,0.326],[0.044,0.039,0.009],AutoFinish.chrome)
            }
            for sign:Float in [-1,1] {
                skin(1,1,AutoFinish.lettering){u,v in [sign*0.372*(u-0.5),0.304-v*0.1,0.303*sign]}
                box([0,0.149,0.298*sign],[0.472,0.038,0.009],AutoFinish.reflector)
            }
            tube([0,top-0.043,-0.032],[0,top+0.019,-0.032],0.087,AutoFinish.trim,sides:14,cap:true)
            tube([0,top+0.019,-0.032],[0,top+0.034,-0.032],0.087,paint,sides:14,cap:true)
        }
        for s:Float in [-1,1] {
            let d=scale*0.214
            let strut=V3(s*d,0,0)
            tube(strut-[0,0,d],strut+[0,0,d],scale*0.013,AutoFinish.carbon,sides:7)
            let lens=center+V3(s*0.087*scale,0.047*scale,0.246*scale)
            bead(lens,scale*V3(0.052,0.035,0.053),black,steps:10)
            bead(lens+V3(0,0,0.043*scale),scale*V3(0.023,0.017,0.013),AutoFinish.optic,steps:7)
            if detail {
                for i in 0..<5 {
                    let z=Float(i)*0.023-0.154
                    let p=V3(s*0.179*scale,y+scale*0.029,z)
                    tube(p,p+[0,-0.061,0.01],0.006,black,sides:4)
                }
            }
        }
    }
}
