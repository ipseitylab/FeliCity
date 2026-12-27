import Foundation
import FelicityContracts
import simd

/// A bounded interior test on welded islands. Interior hits are flagged
/// for review. A finite number of rays cannot prove full invisibility.
enum ShellAudit {
    struct Island {
        var low = V3(repeating:Float.infinity)
        var high = V3(repeating:-Float.infinity)
        var triangles = [Int]()
        var closed = true
    }
    static func inspect(_ points:[V3], topology:[SIMD3<Int>], multiplicity:[SIMD2<Int>:Int]) throws -> Bool {
        var owner = [SIMD2<Int>:Int]()
        var adjacency = Array(repeating:[Int](),count:topology.count)
        var open = Set<Int>()
        for (i,f) in topology.enumerated() {
            for j in 0..<3 {
                let a = f[j], b = f[(j+1)%3]
                let edge = SIMD2(min(a,b),max(a,b))
                if multiplicity[edge] == 1 {open.insert(i)}
                if let other = owner[edge] {
                    adjacency[i].append(other)
                    adjacency[other].append(i)
                } else {owner[edge] = i}
            }
        }
        var seen = Set<Int>()
        var groups = [Island]()
        for first in topology.indices where !seen.contains(first) {
            var island = Island()
            var pending = [first]
            while let i = pending.popLast() {
                if !seen.insert(i).inserted {continue}
                island.triangles.append(i)
                if open.contains(i) {island.closed = false}
                for j in 0..<3 {
                    island.low = simd_min(island.low,points[3*i+j])
                    island.high = simd_max(island.high,points[3*i+j])
                }
                pending += adjacency[i]
            }
            groups.append(island)
        }
        var budget = 600_000
        let directions:[V3] = [[1,0.021,0.145],[0.176,1,0.442],[0.33,0.262,1]]
        for shell in groups where shell.closed {
            for inner in groups {
                budget -= 1
                if budget < 0 {return true}
                guard simd_reduce_min(inner.low-shell.low)>0,simd_reduce_min(shell.high-inner.high)>0 else {continue}
                let origin = points[3*inner.triangles[0]]
                var enclosed = true
                for direction in directions {
                    budget -= shell.triangles.count
                    if budget < 0 {return true}
                    var hits = 0
                    for index in shell.triangles {
                        let a = points[3*index], b = points[3*index+1], c = points[3*index+2]
                        let edge = b-a, end = c-a
                        let p = cross(direction,end)
                        let det = dot(edge,p)
                        if abs(det)<1e-8 {continue}
                        let q = origin-a
                        let u = dot(q,p)/det
                        if u<0 || u>1 {continue}
                        let r = cross(q,edge)
                        let v = dot(direction,r)/det
                        if v>=0 && u+v<=1 && dot(end,r)/det>0 {hits+=1}
                    }
                    if hits.isMultiple(of:2) {enclosed = false;break}
                }
                if enclosed {return true}
            }
        }
        return false
    }
}
