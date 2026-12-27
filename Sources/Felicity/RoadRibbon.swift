import Foundation
import simd

/// Increase only the on-screen curve tessellation. Survey indices, simulation
/// addresses and all stop lines continue to refer to the original samples.
struct RoadRibbon {
    var path=[V3]()
    var normals=[V2]()
    var hidden=Set<Int>()
    var sourceEdge=[Int]()
    func source(_ i:Int)->Int{sourceEdge.isEmpty ? i:sourceEdge[i]}
    init(_ road:Road,_ drawing:Network,_ physical:[V3],_ excluded:Set<Int>,fine:Bool) {
        let frames=drawing.normals(road,physical.map(\.plane))
        if !fine && road.openings==nil && drawing.byRoad[road.id]?.contains(where:{drawing.junctions[$0].continuous}) != true {
            path=physical;normals=frames;hidden=excluded;return
        }
        path.reserveCapacity(physical.count);normals.reserveCapacity(physical.count)
        path.append(physical[0]);normals.append(frames[0]);sourceEdge.append(0)
        for i in 1..<physical.count {
            let a=physical[i-1],b=physical[i],na=frames[i-1],nb=frames[i]
            let cosine=dot(na,nb)
            if excluded.contains(i) {hidden.insert(path.count)}
            else if cosine<0.9986 && cosine>0.70 {
                let length=distance(a.plane,b.plane)
                let count=min(9,Int(ceil(acos(cosine)/(fine ? 0.042:0.082))))
                let c=a.plane-perp(na)*(length/3),d=b.plane+perp(nb)*(length/3)
                if count>1 && length>0.68 {
                    for j in 1..<count {
                        let f=Float(j)/Float(count),q=1-f
                        let p=Alignment.cubic(a.plane,c,d,b.plane,f)
                        let n=unit(lerp(na,nb,f))
                        path.append(xyz(p,a.y*q+b.y*f));normals.append(n);sourceEdge.append(i)
                    }
                }
            }
            path.append(b);normals.append(nb);sourceEdge.append(i)
        }
        if let openings=road.openings,!openings.isEmpty {
            split(at:openings.flatMap{[$0.station-$0.width/2,$0.station+$0.width/2]}.sorted())
        }
    }
    /// Keep each island nose at its surveyed station instead of snapping
    /// the edge to the nearest 3.5 m mesh sample.
    mutating func split(at cuts:[Float]) {
        let old=self
        var next=0,offset:Float=0
        path=[old.path[0]];normals=[old.normals[0]];sourceEdge=[0];hidden=[]
        for i in 1..<old.path.count {
            let a=old.path[i-1],b=old.path[i]
            let run=distance(a.plane,b.plane)
            while next<cuts.count && cuts[next]<offset+run-0.01 {
                let t=(cuts[next]-offset)/max(0.01,run)
                if cuts[next]>offset+0.01 && !old.hidden.contains(i) {
                    path.append(lerp(a,b,t));normals.append(unit(lerp(old.normals[i-1],old.normals[i],t)))
                    sourceEdge.append(old.source(i))
                }
                next+=1
            }
            if old.hidden.contains(i){hidden.insert(path.count)}
            path.append(b);normals.append(old.normals[i]);sourceEdge.append(old.source(i))
            offset+=run
        }
    }
}
