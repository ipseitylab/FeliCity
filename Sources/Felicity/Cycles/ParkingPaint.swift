import Foundation
import simd

/// A metre-wide template is stretched between two consecutive survey
/// sections. The prop uses the same instancing and shadow pass as the bikes.
struct BayTransform {
    let p,x,z:V3
    let off:Bool
    func write(_ out:UnsafeMutableBufferPointer<V4>) {
        out[0]=V4(x,p.x);out[1]=V4(0,1,0,p.y);out[2]=V4(z,p.z)
        out[48]=off ? [0x716d69,0xbfb8ab,0x646769,0x484745]:[0x247c71,0xf5f1df,0x37675f,0x586866]
        out[49] = .zero
    }
}
extension FootTraffic {
    func parkingAreas(_ scheme:CycleService,_ cars:MotorPool) {
        func mark(_ type:StreetMesh,_ transform:BayTransform,_ level:Int) {
            let index=paint.count
            paint.append(transform)
            groups[type.rawValue*4+level].append(Instance(index:0,mark:index))
            count+=1
        }
        for bay in scheme.bays {
            guard let strip=bay.strip else{continue}
            let points=strip.edges
            let px=cars.visible(strip.center,radius:distance(points[0],points[points.count-1])*0.5+2.23)
            if px<0.36 {continue}
            let level=px>80 ? 0:px>25 ? 1:px>6 ? 2:3
            let side=Float(bay.side)
            for j in 0..<(points.count-1) {
                let v=points[j+1]-points[j]
                let dir=unit(v.plane)
                let n=xyz(perp(dir)*side,0)
                let data=BayTransform(p:(points[j]+points[j+1])*0.5,x:v*1.019,z:n*(strip.half*2),off:bay.closed)
                mark(j==0 || j==points.count-2 ? .bayEnd:.bayField,data,level)
                if j==0 {
                    let base=points[j]+v*0.081+n*(strip.half-0.134)
                    mark(.hireSign,BayTransform(p:base,x:xyz(dir,0),z:n,off:bay.closed),level)
                }
            }
            guard bay.online,px>=1.13 else{continue}
            for (k,spot) in bay.places.enumerated() {
                guard let id=spot.physical else{continue}
                let pose=strip.stalls[k]
                parked(pose.point,pose.forward,pose.slope,id:id,mode:.shared,pixels:px)
            }
        }
    }
}
extension PersonMesh {
    mutating func paving(inside:Bool) {
        func pt(_ x:Float,_ z:Float,_ h:Float)->V3 {[x,h,z]}
        func paint(_ left:Float,_ front:Float,_ right:Float,_ back:Float,_ y:Float,_ color:Int,_ m:inout PersonMesh) {
            m.panel(pt(left,front,y),pt(right,front,y),pt(right,back,y),pt(left,back,y),color,0)
        }
        let edge=0.506 as Float
        paint(-edge,-0.5,edge,0.5,0,inside ? Cloth.shell:0xb0aea3,&self)
        for side:Float in [-0.5,0.5] {
            panel(pt(-edge,side,0),pt(edge,side,0),pt(edge,side,-1.36),pt(-edge,side,-1.36),0x858379,0)
            if !inside {
                panel(pt(side,-0.5,0),pt(side,0.5,0),pt(side,0.5,-1.36),pt(side,-0.5,-1.36),0x929287,0)
            }
        }
        guard inside else{
            if middle {
                paint(-0.015,-0.5,0.015,0.5,0.005,0x857e74,&self)
                for s:Float in [-0.31,0,0.31] {
                    paint(-0.5,s-0.006,0.5,s+0.006,0.006,0x878578,&self)
                }
            }
            return
        }
        for s:Float in [-1,1] {
            paint(-0.51,0.43*s,0.51,0.479*s,0.009,Cloth.trouser,&self)
            paint(-0.5,0.231*s,-0.445,0.45*s,0.012,Cloth.trouser,&self)
            paint(0.445,0.231*s,0.5,0.45*s,0.012,Cloth.trouser,&self)
        }
        if lod>=2 {return}
        // Bicycle stencil. Aspect is adjusted for parallel parking bays
        // by the matching survey template and paint pass.
        for x:Float in [-0.179,0.179] {
            grid(4,18,Cloth.trouser,BindingPair(0)){u,t in
                let a=2*Float.pi*t,r=0.108+0.012*sin(2*Float.pi*u)
                return [x+cos(a)*r,0.007+0.004*cos(2*Float.pi*u),sin(a)*r*0.514]
            }
        }
        let chain=V3(-0.021,0.009,0.001),seat=V3(-0.076,0.009,0.094)
        let head=V3(0.098,0.009,0.086)
        for (a,b) in [(V3(-0.179,0.009,0),seat),(seat,chain),(chain,V3(-0.179,0.009,0)),
                      (chain,head),(head,seat),(head,V3(0.179,0.009,0))] {
            cord(a,b,0.009,Cloth.trouser,0,sides:4)
        }
    }
    mutating func parkingSign() {
        cord([0,0,0],[0,2.44,0],0.043,Hardware.nickel,0,sides:lod<2 ? 9:5)
        let h:Float=2.113
        for sign:Float in [-1,1] {
            let z:Float=sign*0.053
            panel([-0.311,h-0.386,z],[0.311,h-0.386,z],[0.311,h+0.386,z],[-0.311,h+0.386,z],Cloth.trouser,0)
            let t=z+0.005*sign
            panel([-0.281,h-0.353,t],[0.281,h-0.353,t],[0.281,h+0.353,t],[-0.281,h+0.353,t],Cloth.shell,0)
            if lod==3 {continue}
            let u=t+0.009*sign
            let a=V3(-0.089*sign,h-0.052,u),b=a+[0,0.312,0]
            cord(a,b,0.032,Cloth.trouser,0)
            pipe(b,b+V3(0.202*sign,0.021,0),b+V3(0.202*sign,-0.066,0),0.029,Cloth.trouser,0)
            pipe(b+V3(0.202*sign,-0.066,0),b+V3(0.202*sign,-0.188,0),a+[0,0.151,0],0.029,Cloth.trouser,0)
            for side:Float in [-1,1] {
                grid(4,16,Cloth.trouser,BindingPair(0)){s,v in
                    let angle=v*Float.pi*2,r=0.068+0.008*cos(s*Float.pi*2)
                    return [0.142*side+r*sin(angle),h-0.228+r*cos(angle),u+0.008*sin(s*Float.pi*2)]
                }
                let bar=V3(side*0.142,h-0.228,u)
                cord(bar,[0,h-0.124,u],0.011,Cloth.trouser,0,sides:4)
                cord(bar,[0,h-0.228,u],0.009,Cloth.trouser,0,sides:4)
            }
        }
    }
}
