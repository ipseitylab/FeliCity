import Foundation
import simd

/// Stationing of the actual fitted ribbon. Sampling a lateral offset at
/// each vertex keeps paint attached on crests, vertical curves and bends.
struct RoadCurve {
    let points:[V3],stations:[Float],normals:[V2]
    var length:Float {stations.last ?? 0}
    init(_ p:[V3],normals:[V2]?=nil) {
        points=p
        var st=[Float]();st.reserveCapacity(p.count)
        var d:Float=0
        for i in p.indices {
            if i>0 {d+=distance(p[i].plane,p[i-1].plane)}
            st.append(d)
        }
        stations=st
        self.normals=normals ?? p.indices.map{perp(unit((p[min(p.count-1,$0+1)]-p[max(0,$0-1)]).plane))}
    }
    func index(_ at:Float)->Int {
        var x=0,y=points.count-1
        while y-x>1 {
            let j=(x+y)/2
            if stations[j]>at {y=j}else{x=j}
        }
        return x
    }
    func point(_ at:Float,lateral x:Float=0,lift:Float=0)->V3 {
        guard points.count>=2 else{return points.first ?? .zero}
        let k=index(at),delta=stations[k+1]-stations[k]
        let u=clamp((at-stations[k])/max(0.001,delta),0,1)
        let n=lerp(normals[k],normals[k+1],u)
        return lerp(points[k],points[k+1],u)+xyz(n*x,lift)
    }
    func room(_ at:Float,lateral:Float,half:Float=3.87)->Bool {
        guard at>=half,at<=length-half else{return false}
        let p=point(at,lateral:lateral)
        let a=p-point(at-half,lateral:lateral),b=point(at+half,lateral:lateral)-p
        let low=half*0.807,high=half*1.22
        return (low...high).contains(simd_length(a.plane)) && (low...high).contains(simd_length(b.plane)) &&
            dot(unit(a.plane),unit(b.plane))>0.946 && abs(a.y-b.y)<0.225
    }
}

extension Geometry {
    /// A metric turn stencil. Each wing follows its own painted direction,
    /// with a curved branch joined to one shared shaft.
    mutating func turnArrow(in path:RoadCurve,at station:Float,lateral:Float,sign:Int,actions:ArrowSet,
                            size:Float=1,lift:Float=0.083,color:Int=0xe6e4d7) {
        guard !actions.isEmpty else{return}
        let s=Float(sign)*size
        func point(_ local:V2)->V3 {
            path.point(station+local.y*s,lateral:lateral+local.x*s,lift:lift)
        }
        func patch(_ p:V2,_ q:V2,_ r:V2,_ t:V2) {
            quad(point(p),point(q),point(r),point(t),color)
        }
        let direct=actions.permits(.through)
        let left=actions.permits(.leftTurn),right=actions.permits(.rightTurn)
        let shaft:Float=direct ? 0.93:(left || right ? -0.62:0.17)
        let bottom:Float = -2.57
        patch([-0.123,bottom],[0.123,bottom],[0.123,shaft],[-0.123,shaft])
        if direct {
            tri(point([0,2.54]),point([-0.517,0.86]),point([0.517,0.86]),color)
        }
        for f:Float in [-1,1] where f<0 ? left:right {
            let off:Float=direct ? -0.16:0.74
            let bend:Float=direct ? -0.73:-0.87
            let center=V2(0.59*f,off)
            var previous=V2(0,bend),a=V2(-0.113,bend),b=V2(0.113,bend)
            for i in 1...5 {
                let t=Float(i)*0.2
                let p=Alignment.cubic([0,bend],[0,off-0.27],[0.134*f,off],center,t)
                let n=perp(unit(p-previous))*0.114
                patch(a,b,p-n,p+n);a=p+n;b=p-n;previous=p
            }
            let tip=V2(f*1.191,off)
            tri(point(tip),point([f*0.469,off+0.511]),point([f*0.469,off-0.511]),color)
        }
        if actions.permits(.turnAround) {
            let offset:Float=direct ? 0.71:0.84
            var a=V2(-0.107,offset),b=V2(0.107,offset)
            if !direct {patch([-0.11,shaft],[0.11,shaft],b,a)}
            for k in 1...10 {
                let h=Float(k)*Float.pi/10
                let radial=V2(cos(h),sin(h)),p=V2(-0.477,offset)
                let u=p+radial*0.369,v=p+radial*0.585
                patch(a,b,v,u);a=u;b=v
            }
            tri(point([-0.956,offset-0.76]),point([-1.27,offset+0.055]),point([-0.644,offset+0.055]),color)
        }
    }
}
