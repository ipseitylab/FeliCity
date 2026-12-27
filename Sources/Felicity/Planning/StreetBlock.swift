import Foundation
import simd

extension Network {
    /// Trace the bounded ground-level face under a pointer. The grid is
    /// anchored to the world (not the cursor), so moving inside a block
    /// produces exactly the same polygon. A flyover is not a boundary.
    func blockBoundary(at point:V2,land:Land)->Boundary? {
        guard abs(point.x)<16380,abs(point.y)<16380 else{return nil}
        let n=339,mid=n/2,step:Float=2
        let anchor=V2(floor(point.x/step),floor(point.y/step))
        let low=(anchor-Float(mid))*step
        let center=low+Float(mid)*step+step/2
        var cells=Array(repeating:UInt8(0),count:n*n)
        let key=Self.key(center)
        for j in -13...13 {
            for i in -13...13 {
                guard let segments=self.cells[key+i+j*2048] else{continue}
                for s in segments where !s.covered {
                    let a=s.a.plane,b=s.b.plane
                    if (s.a.y+s.b.y)*0.5>land.h((a+b)*0.5)+4.3 {continue}
                    let v=b-a,inv=1/max(0.00001,length_squared(v))
                    let more=max(extraWidth(s.road,s.i,sign:1),extraWidth(s.road,s.i,sign:-1))
                    let r=s.half+more+0.25
                    let lo=(simd_min(a,b)-r-low)/step,hi=(simd_max(a,b)+r-low)/step
                    let x0=max(0,Int(floor(lo.x))),x1=min(n-1,Int(floor(hi.x)))
                    let y0=max(0,Int(floor(lo.y))),y1=min(n-1,Int(floor(hi.y)))
                    if x0>x1 || y0>y1 {continue}
                    for y in y0...y1 {for x in x0...x1 {
                        let index=y*n+x
                        if cells[index] != 0 {continue}
                        let p=low+(V2(Float(x),Float(y))+0.5)*step
                        let t=clamp(dot(p-a,v)*inv,0,1)
                        let radius=more==0 ? r:s.half+0.25+extraWidth(s.road,s.i,sign:cross2(v,p-a))
                        if distance_squared(p,a+t*v)<radius*radius {cells[index]=1}
                    }}
                }
            }
        }
        let seed=mid*n+mid
        guard cells[seed]==0 else{return nil}
        var queue=[seed],head=0,first=seed
        cells[seed]=2
        let neighbours=[-1,1,n,-n]
        while head<queue.count {
            let id=queue[head];head+=1
            if id%n==0 || id%n==n-1 || id<n || id>=n*(n-1){return nil}
            first=min(first,id)
            for dv in neighbours where cells[id+dv]==0 {
                cells[id+dv]=2;queue.append(id+dv)
            }
        }
        if queue.count<56 {return nil}
        // Walk only the exterior. The placement pass independently clips each
        // lot against internal islands, tracks, water, parcels and structures.
        let stride=n+1
        var edges=[Int:[Int]]()
        for id in queue {
            let v=id+id/n
            if cells[id-n] != 2 {edges[v,default:[]].append(v+1)}
            if cells[id+1] != 2 {edges[v+1,default:[]].append(v+1+stride)}
            if cells[id+n] != 2 {edges[v+1+stride,default:[]].append(v+stride)}
            if cells[id-1] != 2 {edges[v+stride,default:[]].append(v)}
        }
        let start=first+first/n
        var node=start,ring=[V2](),visited=Set<Int>()
        repeat {
            guard let following=edges[node],following.count==1,visited.insert(node).inserted else{return nil}
            ring.append(low+V2(Float(node%stride),Float(node/stride))*step)
            node=following[0]
        }while node != start
        return Boundary.simplified(ring,around:point,land:land)
    }
}
extension Boundary {
    fileprivate static func simplified(_ ring:[V2],around center:V2,land:Land)->Boundary? {
        guard ring.count>3 else{return nil}
        let closed=ring+[ring[0]]
        for tolerance:Float in [1.68,2.45,3.2,4.25] {
            var keep=Array(repeating:false,count:closed.count)
            var ranges=[(0,closed.count-1)]
            keep[0]=true
            while let (i,j)=ranges.popLast() {
                if j-i<=1 {continue}
                let a=closed[i],v=closed[j]-a
                let inv=1/max(0.00001,length_squared(v))
                var score=tolerance*tolerance,furthest:Int?
                for k in i+1..<j {
                    let p=closed[k],t=clamp(dot(p-a,v)*inv,0,1)
                    let d=distance_squared(p,a+t*v)
                    if d>score {score=d;furthest=k}
                }
                if let k=furthest {
                    keep[k]=true
                    ranges.append((i,k));ranges.append((k,j))
                }
            }
            let outline=Boundary(ring:ring.indices.compactMap{keep[$0] ? ring[$0]:nil})
            if outline.within(land.territory) && outline.contains(center) {return outline}
        }
        return nil
    }
}
