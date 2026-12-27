import Foundation
import simd
import CivicCore

/// Street corridors provide ducts irrespective of lane use, direction or deck
/// type. Underground ties join separate road systems without creating a turn,
/// intersection, vehicle route or a fictional utility source.
struct ServiceLink:Sendable,Equatable {
    let from:Int,to:Int,road:Int
    let entry:V2,exit:V2
    var metres:Float {distance(entry,exit)}
}
private struct ServiceSets {
    var root=[Int](),sizes=[Int]()
    init(_ n:Int){root=Array(0..<n);sizes=Array(repeating:1,count:n)}
    mutating func key(_ id:Int)->Int{
        var node=id
        while node != root[node] {
            root[node]=root[root[node]]
            node=root[node]
        }
        return node
    }
    @discardableResult mutating func join(_ a:Int,_ b:Int)->Bool{
        var x=key(a),y=key(b)
        if x==y {return false}
        if sizes[x]<sizes[y] {swap(&x,&y)}
        root[y]=x;sizes[x]+=sizes[y]
        return true
    }
}
extension RoutingGrid {
    /// Sparse geometric spanning tree. Only topology changes rebuild it.
    /// Consecutive candidates in any one ordering guarantee connectivity;
    /// the other projections make shorter and more local tunnels available.
    mutating func communalMains(_ graph:StreetGraph) {
        let lanes=graph.lanes
        let n=lanes.runs.count
        guard n>1 else{return}
        var set=ServiceSets(count)
        for c in ducts {set.join(Int(c.u),Int(c.v))}
        let main=set.key(0)
        var islands=Set<Int>()
        for i in 0..<n {let k=set.key(i);if k != main {islands.insert(k)}}
        guard !islands.isEmpty else{return}
        struct Access{let x:V2,i:Int}
        var list=[Access]()
        list.reserveCapacity(2*graph.first.count+n)
        for i in 0..<n {list.append(Access(x:lanes.centroids[i],i:i))}
        for road in graph.first.keys.sorted() {
            guard let first=graph.first[road],let size=graph.size[road],size>0 else{continue}
            for i in [first,first+size-1] {
                if let k=address(i){list.append(Access(x:graph.nodes[i].xyz.plane,i:k))}
            }
        }
        var edges=[(Float,Int,Int)]()
        let axes:[V2]=[[1,0],[0,1],[1,1],[1,-1]]
        for axis in axes {
            let order=list.indices.sorted{i,j in
                let a=list[i].x,b=list[j].x
                let x=dot(a,axis),y=dot(b,axis)
                if x != y {return x<y}
                let m=cross2(axis,a),n=cross2(axis,b)
                return m==n ? i<j:m<n
            }
            for k in 1..<order.count {
                let i=order[k],a=list[i]
                let root=set.key(a.i)
                var best:Float = .infinity
                var other:Int?
                for l in max(0,k-6)..<k {
                    let j=order[l],b=list[j]
                    if root==set.key(b.i) {continue}
                    let w=distance_squared(a.x,b.x)
                    if l==k-1 {edges.append((w,i,j))}
                    if w<best {best=w;other=j}
                }
                if let other,other != order[k-1] {edges.append((best,i,other))}
            }
        }
        edges.sort{a,b in
            if a.0 != b.0 {return a.0<b.0}
            return a.1==b.1 ? a.2<b.2:a.1<b.1
        }
        for (d2,i,j) in edges {
            let a=list[i],b=list[j]
            if !set.join(a.i,b.i){continue}
            let road=lanes.runs[a.i].road
            let span=max(1,sqrt(d2)),km=span/1000
            let factor=Double(1/(1+km*0.09))
            links.append(ServiceLink(from:a.i,to:b.i,road:road,entry:a.x,exit:b.x))
            ducts.append(FelConduit(u:Int32(a.i),v:Int32(b.i),road:Int32(road),length:Int32(span),
                              high:180_000_000,low:Int64(52_000_000*factor),
                              water:Int64(3_960_000_000*factor),sewer:Int64(3_650_000_000*factor),
                              heat:Int64(42_000_000*factor),data:488_000_000))
            if links.count>=islands.count {break}
        }
    }
    func tap(_ lot:Lot,graph:StreetGraph)->Int?{
        if let v=address(graph.address(lot)) {return v}
        let place=lot.wing?.approach?.first?.plane ?? lot.center
        return address(graph.closest(place,limit:max(96,length(lot.footprint)*0.72)))
    }
}
extension UtilityBand {
    var sourceKinds:[Use] {
        switch self {
        case .electricity:[.power,.solar,.wind,.transformer]
        case .drinking:[.waterworks]
        case .sewer:[.treatment]
        case .heat:[.heating]
        case .telemetry:[.telecom]
        }
    }
}
