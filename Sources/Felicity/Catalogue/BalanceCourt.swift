import Foundation
import simd

extension Exterior {
    /// A quiet civic retreat. Two floors follow the garden edge, leaving
    /// the morning side of the court open to the sky. All paths are level.
    mutating func balanceCourt() {
        slab(0,0,0.021,59.887,45.852,Finish.grass)
        let garden=Loop([0,-0.57],[28.483,20.974],5.698)
        volume(garden,0.017,0.172,Finish.limestone,roof:Finish.deck)
        slab(-18.92,19.444,0.157,8.733,6.847,Finish.limestone)
        slab(5.613,20.656,0.154,6.979,4.546,Finish.limestone)
        retreatHouse()
        let court=V2(5.613,5.367)
        let pool=Loop(count:52) { a in court+V2(cos(a),sin(a))*8.246 }
        frame(pool.scaled(1.277),pool,0.169,0.203,Finish.limestone,top:Finish.limestone)
        volume(pool,0.16,0.36,Finish.white,roof:Finish.pool)
        frame(pool,pool.scaled(0.953),0.353,0.526,Finish.limestone,top:Finish.white)
        ring(court.x,court.y,0.215,9.843,0.092,Finish.brass,sides:52)
        let base=Loop(court,[4.013,2.384],2.238)
        volume(base,0.358,0.878,Finish.slate,roof:Finish.limestone)
        pauseDial(court)
        for i in 0..<3 {
            let z=Float(i)*6.387-1.557
            restBay([21.658,z],reverse:i==1)
            tree(26.945,z,5.617+sin(z),0.138)
        }
        for x:Float in [-10.583,-6.1,-1.619,12.616,17.117,21.617] {
            let bed=Loop([x,17.72],[2.249,1.676],0.972,segments:3)
            volume(bed,0.143,0.567,Finish.limestone,roof:Finish.planted)
            tree(x,17.72,5.115+sin(x),0.556)
            tier=1
            block(x,16.017,0.636,3.713,0.471,0.149,Finish.cedar)
            for side:Float in [-1,1] {
                block(x+side*1.263,16.014,0.501,0.131,0.393,0.349,Finish.steel)
            }
            tier=0
        }
        for i in 0...4 {
            let z=Float(i)*4.137-4.213
            let bed=Loop([-7.241,z],[2.433,1.987],1.192,segments:3)
            volume(bed,0.155,0.471,Finish.slate,roof:Finish.planted)
            tier=1
            bed.scaled(0.745).along(0.976) {p,axis in
                let u=axis*0.416
                let y=0.748+0.092*sin(p.x*2.551)
                beam(xyz(p-u,y),xyz(p+u,y),0.767,Finish.canopy,0.277)
            }
            post(-4.913,z,0.439,0.858,0.092,Finish.slate)
            post(-4.913,z,0.858,1.021,0.114,Finish.beacon)
            glow(-4.913,z,1.087)
            tier=0
            if i%2==0 {tree(-7.412,z,4.526,0.456)}
        }
        for i in 0...3 {tree(-27.535,Float(i)*6.374-11.99,5.328+cos(Float(i)),0.151)}
        datum=9.37
    }

    /// Sweep the same quarter turn for the glazing, shaded walkway and
    /// planted roof. The smaller upper floor leaves a real garden terrace.
    private mutating func retreatHouse() {
        var stations=[(V2,V2)]()
        for i in 0..<8 {stations.append(([-19,11.4-Float(i)*1.96],[1,0]))}
        for i in 0...12 {
            let a=Float(i)*Float.pi/24
            let axis=V2(cos(a),sin(a))
            stations.append((V2(-10.12,-4.28)-axis*8.88,axis))
        }
        for i in 1...15 {stations.append(([-10.12+Float(i)*1.98,-13.16],[0,1]))}
        func p(_ i:Int,_ offset:Float,_ y:Float)->V3 {
            xyz(stations[i].0+stations[i].1*offset,y)
        }
        let last=stations.count-1
        for floor in 0...1 {
            let start=floor*2,end=last-floor*3
            let base:Float=0.162+Float(floor)*4.609
            let roof=base+4.609
            let width:Float=floor==0 ? 5.669:4.137
            let overhang:Float=floor==0 ? 7.214:5.419
            let drop=V3(0,0.429,0)
            let cap=V3(0,0.367,0)
            let rise=V3(0,4.19,0)
            for i in start..<end {
                let j=i+1
                let a=p(i,-overhang,roof),b=p(j,-overhang,roof)
                let c=p(j,overhang,roof),d=p(i,overhang,roof)
                quad(a,b,c,d,floor==0 ? Finish.deck:Finish.planted)
                quad(a-drop,b-drop,c-drop,d-drop,Finish.timber)
                if i==start {quad(a,d,d-drop,a-drop,Finish.ceramic)}
                if j==end {quad(b,c,c-drop,b-drop,Finish.ceramic)}
                for side:Float in [-1,1] {
                    let l=p(i,width*side,base),r=p(j,width*side,base)
                    let left=p(i,overhang*side,roof),right=p(j,overhang*side,roof)
                    let screened=side<0 && i%6<2
                    quad(l,r,r+rise,l+rise,screened ? Finish.cedar:floor==0 ? Finish.lobby:Finish.jade)
                    quad(left,right,right-drop,left-drop,Finish.ceramic)
                    tier=1
                    if floor==0 {
                        let inset=p(i,(overhang-0.727)*side,roof),far=p(j,(overhang-0.727)*side,roof)
                        quad(left,right,right+cap,left+cap,Finish.limestone)
                        quad(inset,far,far+cap,inset+cap,Finish.limestone)
                        quad(left+cap,right+cap,far+cap,inset+cap,Finish.planted)
                        if side>0 && i%4==1 {
                            tree(inset.x,inset.z,2.594,roof+0.31)
                            glow(l.x,l.z,roof-0.591)
                        }
                    } else {
                        tube(left,right,0.136,0.136,Finish.white,sides:4)
                    }
                    if i<=7 || i>=20 || i%3==0 {
                        let u=p(i,(width+0.457)*side,base)
                        let v=p(i,(width+0.856)*side,roof-0.418)
                        tube(u,v,0.124,0.173,Finish.cedar,sides:5)
                    }
                    tier=2
                    if side<0 || i%5<=1 {
                        let count=(8...19).contains(i) ? (side>0 ? 1:4):4
                        let slant=xyz(stations[i].1*(0.431*side),0)
                        for k in 0..<count {
                            let edge=lerp(l,r,(Float(k)+0.5)/Float(count))
                            let tip=edge+slant+xyz(unit((r-l).plane)*0.157,0)
                            quad(edge,tip,tip+rise,edge+rise,Finish.timber)
                            tube(tip,tip+rise,0.046,0.046,Finish.cedar,sides:4)
                        }
                    }
                    tube(left-drop,right-drop,0.039,0.039,Finish.beacon,sides:4)
                    tier=0
                }
            }
            for index in [start,end] {
                let a=p(index,-width,base),b=p(index,width,base)
                quad(a,b,b+rise,a+rise,Finish.curtain)
                tier=1
                for i in -3...3 {
                    let foot=p(index,width*Float(i)/3,base)
                    if floor==0 && index==start && abs(i)<2 {continue}
                    tube(foot,foot+rise,0.111,0.111,Finish.brass,sides:4)
                }
                tier=0
            }
        }
        for i in [4,10,16,22,28] {
            let a=p(i,-1.02,9.634),b=p(i+2,-1.02,9.634)
            let c=p(i+2,1.02,9.634),d=p(i,1.02,9.634)
            let rise=V3(0,0.319,0)
            quad(a,b,c,d,Finish.skylight)
            for (j,k) in [(a,b),(b,c),(c,d),(d,a)] {quad(j,k,k-rise,j-rise,Finish.alloy)}
        }
        door(-19,11.414,4.623,0.173)
        block(-19,12.912,3.741,8.273,3.177,0.287,Finish.brass,top:Finish.seam,soffit:true)
        for side:Float in [-1,1] {
            post(-19+side*3.642,14.178,0.13,3.487,0.118,Finish.steel)
            glow(-19+side*3.642,14.178,3.26)
        }
    }

    /// The day is divided into three arcs, each with eight hour markers.
    /// Two suspended porcelain bars form a pause in the clear centre.
    private mutating func pauseDial(_ c:V2) {
        let center=xyz(c,6.371)
        let up=normalize(V3(0,1,-0.206)),right=V3(1,0,0),normal=cross(right,up)
        func point(_ t:Float,_ r:Float,_ offset:Float)->V3 {
            center+(right*sin(t)+up*cos(t))*r+normal*offset
        }
        let paints=[0xb7633d,0x237879,Finish.brass]
        for arc in 0..<3 {
            let a=Float(arc)*2*Float.pi/3+0.019
            let step=(2*Float.pi/3-0.038)/24
            let paint=paints[arc]
            for i in 0..<24 {
                let t=a+step*Float(i),u=t+step
                let p=point(t,4.775,0.438),q=point(t,5.899,0.438)
                let r=point(u,5.899,0.438),s=point(u,4.775,0.438)
                let back=normal*0.876
                quad(p,q,r,s,paint)
                quad(p-back,q-back,r-back,s-back,paint)
                quad(q,r,r-back,q-back,Finish.brass)
                quad(p,s,s-back,p-back,Finish.timber)
                if i==0 {quad(p,q,q-back,p-back,Finish.white)}
                if i==23 {quad(s,r,r-back,s-back,Finish.white)}
                tier=1
                tube(p,s,0.051,0.051,Finish.beacon,sides:4)
                if i%3==1 {
                    let k=t+step*0.5
                    let end:Float=i%6==1 ? 5.744:5.497
                    tube(point(k,4.976,0.452),point(k,end,0.452),0.073,0.073,Finish.white,sides:4)
                }
                tier=0
            }
        }
        for side:Float in [-1,1] {
            let low=center+right*(side*0.956)-up*2.297
            let a=low-right*0.464+normal*0.257,b=a+right*0.928
            let h=up*4.594,back=normal*0.514
            quad(a,b,b+h,a+h,Finish.ceramic)
            quad(a-back,b-back,b+h-back,a+h-back,Finish.ceramic)
            quad(a,a+h,a+h-back,a-back,Finish.brass)
            quad(b,b+h,b+h-back,b-back,Finish.brass)
            quad(a,b,b-back,a-back,Finish.white)
            quad(a+h,b+h,b+h-back,a+h-back,Finish.white)
            for offset:Float in [-0.299,0.299] {
                let p=low+right*offset
                tube(p+h,p+up*7.031,0.025,0.025,Finish.steel,sides:4)
                tube(p,p-up*2.458,0.021,0.021,Finish.steel,sides:4)
            }
            glow(c.x+side*2.737,c.y+0.891,0.991)
        }
    }

    /// Shaded reading bays have a reclining seat and a separate side table.
    private mutating func restBay(_ c:V2,reverse:Bool) {
        let x=c.x,z=c.y
        block(x,z,0.287,6.995,5.447,0.132,Finish.timber)
        let side:Float=reverse ? -1:1
        let a=V3(x-3.121,3.895,z-side*2.483),b=V3(x+3.121,3.095,z-side*2.483)
        let d=V3(x-3.121,3.095,z+side*2.483),e=V3(x+3.121,3.895,z+side*2.483)
        for p in [a,b,d,e] {
            tube(xyz(p.plane,0.286),p,0.076,0.076,Finish.cedar,sides:5)
        }
        for i in 0..<8 {
            let t=Float(i)/8,u=Float(i+1)/8
            quad(lerp(a,b,t),lerp(a,b,u),lerp(d,e,u),lerp(d,e,t),Finish.canvas)
        }
        tier=1
        for (p,q) in [(a,b),(b,e),(e,d),(d,a)] {tube(p,q,0.073,0.073,Finish.brass,sides:5)}
        for s:Float in [-1,1] {
            let y=z+s*1.173
            block(x,y,0.666,2.267,0.877,0.377,Finish.cedar,top:Finish.canvas)
            beam([x+0.591,0.703,y],[x+1.375,1.302,y],0.879,Finish.canvas,0.115)
            slab(x-0.683,y,0.682,0.444,0.869,reverse ? 0x397e74:0xb85235)
        }
        post(x,z,0.282,0.838,0.104,Finish.steel)
        post(x,z,0.827,0.903,0.514,Finish.timber,sides:12)
        glow(x,z,3.231)
        tier=0
    }
}
