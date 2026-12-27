import Foundation
import simd

extension Exterior {
    /// An original architectural relief of the pagoda above the Yan River.
    /// The weathered bronze frame, bevelled bezel and recessed landscape
    /// share a local radius. Positive depth faces out from the stone bay.
    mutating func victoryMedallion(_ center:V3,_ radius:Float) {
        let initial=tier
        let steel=0xa7bbba,light=0xd4dedb,bronze=0x587573,shadow=0x1e3033
        func p(_ x:Float,_ y:Float,_ depth:Float)->V3 {
            center+V3(x,y,depth)*radius
        }
        func radial(_ angle:Float,_ r:Float,_ depth:Float)->V3 {
            p(r*sin(angle),r*cos(angle),depth)
        }
        tier=0
        // Flush octagonal casting with a continuous stepped edge. The
        // dark patina and silver relief read as stonework from a distance.
        let section:[(r:Float,z:Float,finish:Int)] = [
            (0.867,-0.017,shadow), (0.867,0.044,steel),
            (0.841,0.074,bronze), (0.825,0.074,shadow),
            (0.813,0.052,0x345051), (0.716,0.052,0x405e5d),
            (0.713,0.066,steel), (0.699,0.066,shadow),
            (0.692,0.052,0x1c3334)
        ]
        for i in 0..<8 {
            let theta=(Float(i)+0.5)*Float.pi/4
            let next=theta+Float.pi/4
            for (u,v) in zip(section,section.dropFirst()) {
                quad(radial(theta,u.r,u.z),radial(next,u.r,u.z),
                     radial(next,v.r,v.z),radial(theta,v.r,v.z),u.finish)
            }
            tri(p(0,0,0.049),radial(theta,0.713,0.049),radial(next,0.713,0.049),0x223e40)
            tier=1
            let screw=radial(theta,0.766,0.051)
            tube(screw,screw+[0,0,0.027],radius*0.014,radius*0.012,shadow,sides:8,cap:steel)
            tier=0
        }
        let rim:[(r:Float,z:Float,paint:Int)]=[
            (0.61,0.043,shadow),(0.61,0.092,bronze),(0.599,0.102,steel),
            (0.585,0.102,shadow),(0.579,0.093,bronze),(0.567,0.112,steel),
            (0.555,0.111,shadow),(0.555,0.077,shadow)]
        let n=72
        for i in 0..<n {
            let a=Float(i)*2*Float.pi/Float(n),b=Float(i+1)*2*Float.pi/Float(n)
            tri(p(0,0,0.078),radial(a,0.557,0.078),radial(b,0.557,0.078),0x192f38)
            for (left,right) in zip(rim,rim.dropFirst()) {
                quad(radial(a,left.r,left.z),radial(b,left.r,left.z),
                     radial(b,right.r,right.z),radial(a,right.r,right.z),left.paint)
            }
        }
        // Stepped loess ridges. Each band ends beneath the inner lip.
        let ridges:[[V2]]=[
            [[-0.555,0],[-0.478,0.086],[-0.399,0.057],[-0.356,0.119],[-0.228,0.033],
             [-0.181,0.067],[-0.112,0.008],[0.097,-0.031],[0.186,0.047],[0.252,0.026],
             [0.394,0.129],[0.476,0.056],[0.555,0]],
            [[-0.555,0],[-0.433,-0.019],[-0.34,-0.096],[-0.236,-0.042],[-0.111,-0.132],
             [0.11,-0.122],[0.196,-0.076],[0.264,-0.111],[0.437,0.02],[0.555,0]],
            [[-0.555,0],[-0.501,-0.138],[-0.369,-0.169],[-0.237,-0.196],[-0.118,-0.12],
             [0.093,-0.114],[0.194,-0.172],[0.227,-0.206],[0.379,-0.157],[0.466,-0.048],[0.555,0]]]
        for (k,path) in ridges.enumerated() {
            let z:Float=0.084+0.009*Float(k)
            let paint=[0x657d84,0x465e66,0x2a484a][k]
            for (a,b) in zip(path,path.dropFirst()) {
                let u=p(a.x,a.y,z),v=p(b.x,b.y,z)
                let x=Float(k)*0.047
                let base=p(x,-0.282,z)
                tri(base,u,v,paint)
                tier=1
                tube(u,v,radius*0.005,radius*0.005,k==2 ? steel:0x92acab,sides:4)
                tier=0
            }
            for i in 0..<36 {
                let a=Float(i)*Float.pi/36+Float.pi/2,b=a+Float.pi/36
                let base=p(Float(k)*0.047,-0.282,z)
                tri(base,radial(a,0.555,z),radial(b,0.555,z),paint)
            }
        }
        // The river widens towards the foot of the medallion.
        func river(_ i:Int,_ side:Float)->V3 {
            let t=Float(i)/32
            let x=0.261-0.308*t+0.149*sin(2.551*Float.pi*t)*(1-t*0.571)
            let y = -0.213-0.33*t
            return p(x+side*(0.009+0.044*t),y,0.109)
        }
        for i in 0..<32 {
            let a=river(i,-1),b=river(i+1,-1),c=river(i+1,1),d=river(i,1)
            quad(a,b,c,d,0x98bcbd)
            tier=1
            tube(d,c,radius*0.003,radius*0.003,light,sides:4)
            tier=0
        }
        // Front and two oblique facets of the octagonal brick pagoda.
        let sides:[Float]=[-1,-0.4142,0.4142,1]
        let paints=[0xa4b6b6,0xdce1dc,0x778f92]
        let foot:Float = -0.132,step:Float=0.0588
        for floor in 0..<9 {
            let y=foot+step*Float(floor),r=0.096-Float(floor)*0.00564
            let next=r-0.00564
            func face(_ i:Int,_ width:Float,_ level:Float,_ offset:Float=0)->V3 {
                let z:Float=i==0 || i==3 ? 0.121:0.121+width*0.394
                return p(sides[i]*width,y+level,z+offset)
            }
            for i in 0..<3 {
                let a=face(i,r,0),b=face(i+1,r,0)
                let c=face(i+1,next,step),d=face(i,next,step)
                quad(a,b,c,d,paints[i])
                let width=r+0.019
                let e=face(i,width,0.043,0.009),f=face(i+1,width,0.043,0.009)
                let edge=V3(0,0.007*radius,0)
                quad(e,f,f+edge,e+edge,bronze)
                quad(e+edge,f+edge,c,d,i==2 ? bronze:light)
                quad(e,f,lerp(b,c,0.627),lerp(a,d,0.627),shadow)
                tier=1
                // Raised architraves and recessed rounded openings follow
                // the perspective of the oblique faces as the tower narrows.
                let delta=V3(0,0,0.006*radius)
                let left=lerp(a,d,0.096),right=lerp(b,c,0.096)
                let s=lerp(left,right,0.328)+delta,t=lerp(left,right,0.672)+delta
                let h=V3(0,0.018*radius,0)
                quad(s,t,t+h,s+h,0x10292a)
                let center=(s+t)*0.5+h
                for j in 0..<5 {
                    let u=Float(j)*Float.pi/5,v=u+Float.pi/5
                    let x=(t-s)*0.5
                    tri(center,center+x*cos(u)+h*0.449*sin(u),center+x*cos(v)+h*0.449*sin(v),0x10292a)
                }
                tier=2
                tube(e+edge,f+edge,0.0029*radius,0.0029*radius,light,sides:4)
                tube(a,d,0.0025*radius,0.0025*radius,bronze,sides:4)
                tier=0
            }
        }
        let roof=foot+9*step
        let spire=p(0,roof+0.049,0.151)
        for i in 0..<3 {
            let a=p(sides[i]*0.067,roof,i==0 ? 0.12:0.168)
            let b=p(sides[i+1]*0.067,roof,i==2 ? 0.12:0.168)
            tri(a,b,spire,paints[i])
        }
        tube(spire,spire+V3(0,0.044*radius,0),0.012*radius,0.002*radius,light,sides:6,cap:steel)
        tier=1
        // Mirrored cloud scrolls on the enamel field.
        for side:Float in [-1,1] {
            let strokes:[[V2]]=[
                [[0.133,0.168],[0.208,0.173],[0.252,0.206],[0.286,0.209],[0.318,0.238],
                 [0.371,0.247],[0.412,0.223],[0.429,0.198],[0.469,0.197]],
                [[0.208,0.14],[0.307,0.153],[0.35,0.188],[0.391,0.186]],
                [[0.132,0.331],[0.183,0.337],[0.211,0.371],[0.251,0.376],[0.293,0.343],[0.355,0.34]]]
            for stroke in strokes {
                for (a,b) in zip(stroke,stroke.dropFirst()) {
                    let lift:Float=side<0 ? 0.024:0
                    let u=p(a.x*side,a.y+lift,0.093),v=p(b.x*side,b.y+lift,0.093)
                    tube(u,v,radius*0.007,radius*0.007,0x98b4b6,sides:5,cap:steel)
                }
            }
        }
        tier=initial
    }
}
