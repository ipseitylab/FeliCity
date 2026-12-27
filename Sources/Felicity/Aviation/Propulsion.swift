import Foundation
import simd

extension CoachMesh {
    mutating func turbofan(_ f:TransportShape,side s:Float,position:Float,index:Int) {
        let center=f.engine(position,s),r=f.engineRadius
        let count=[36,24,13,9][lod]
        let chevron=f.type == .oceanJet
        let coat=f.twin || f.short ? AutoFinish.ceramic:AutoFinish.transitLine
        let chrome=AutoFinish.alloy,dark=AutoFinish.carbon
        let mount=f.wing((position-f.radius*0.756)/(f.span-f.radius*0.756),0.238,s,under:true)
        let offset=V3(0.148,0,0)
        let a=center+V3(0,r*0.82,r*0.269),b=mount+V3(0,r*0.24,-r*0.58)
        let c=mount+[0,r*0.33,r*0.641],d=center+[0,r*0.619,-r*0.94]
        quad(a+offset,c+offset,b+offset,d+offset,AutoFinish.satin)
        quad(a-offset,d-offset,b-offset,c-offset,AutoFinish.satin)
        quad(a+offset,a-offset,c-offset,c+offset,chrome)
        quad(b+offset,b-offset,d-offset,d+offset,coat)
        // Intake lip, variable-area nacelle and aft mixing lobes.
        let stages:[(Float,Float,Int)]=[(-1.69,0.764,coat),(-1.191,0.891,coat),
            (-0.538,0.978,coat),(0.367,1.014,coat),(1.006,0.996,coat),
            (1.217,0.94,chrome),(1.245,0.881,chrome),(1.126,0.824,0x414a54),
            (0.736,0.791,dark)]
        func vertex(_ i:Int,_ k:Int)->V3 {
            let station=stages[k]
            let t=Float(i)*2*Float.pi/Float(count)
            var z=station.0
            if chevron && k==0 && i%2==0 {z+=0.212}
            var y=cos(t)*station.1
            if f.short {y=max(-0.88,y)}
            return center+V3(sin(t)*station.1,y,z)*r
        }
        for k in 1..<stages.count {
            for i in 0..<count {
                quad(vertex(i,k-1),vertex(i,k),vertex(i+1,k),vertex(i+1,k-1),stages[k].2)
            }
        }
        let axis=V3(0,0,r)
        tube(center-axis*1.73,center-axis*0.77,r*0.692,dark,other:r*0.736,sides:count,cap:true)
        tube(center-axis*2.21,center-axis*1.307,r*0.461,AutoFinish.satin,other:r*0.667,sides:count)
        tube(center-axis*2.46,center-axis*2.072,r*0.066,chrome,other:r*0.316,sides:count,cap:true)
        let inlet=center+axis*0.741
        tube(inlet-axis*0.097,inlet,r*0.829,AutoFinish.blackGlass,sides:count,cap:true)
        if !medium {return}
        if middle {
            for k in [2,4] {
                let path=(0...count).map{vertex($0,k)}
                edge(path,0.012,0x535e65,sides:3)
            }
            let station=center+[s*r*1.005,0,0]
            bead(station,[0.018,0.202*r,0.217*r],AutoFinish.transitLine,steps:9)
        }
        joint=index==0 ? 14:15
        let hub=center+axis*f.fanZ
        let blades=detail ? (f.type.folding ? 16:20):12
        for j in 0..<blades {
            let angle=2*Float.pi*Float(j)/Float(blades)
            let u=V3(cos(angle),sin(angle),0),v=V3(-u.y,u.x,0)
            let a=hub+u*(0.113*r),b=hub+u*(0.751*r)-v*(0.185*r)-axis*0.082
            let c=hub+u*(0.768*r)+v*(0.021*r)
            quad(a,b,c,a+v*(0.084*r),0x5e6970)
            if detail {tube(b,c,0.012,chrome,sides:4)}
        }
        bead(hub,[r*0.174,r*0.174,r*0.286],dark,steps:middle ? 12:7)
        if middle {
            let spiral=(0...14).map{i->V3 in
                let a=Float(i)*0.389,d=Float(i)*0.0093
                return hub+V3(sin(a)*d,cos(a)*d,0.298*sqrt(1-pow(d/0.177,2)))*r
            }
            edge(spiral,0.012,AutoFinish.ceramic,sides:4)
        }
        joint=0
    }
}
