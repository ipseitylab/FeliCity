import Foundation
import simd
import CivicCore

/// Build each affected page in isolation, then publish in key order. The envelope
/// is the maximum shoulder influence or, for a tie on the bed, the lower design.
struct RoadGrading {
    var segments=[Int:[FelGrade]]()
    mutating func add(_ a:V3,_ b:V3,radius:Float,shoulder:Float,keepWet:Bool) {
        let margin=radius+shoulder+3
        if max(simd_reduce_max(abs(a.plane)),simd_reduce_max(abs(b.plane)))+margin<Land.half {return}
        let shape=FelGrade(ax:a.x,az:a.z,ay:a.y,radius:radius,bx:b.x,bz:b.z,by:b.y,falloff:shoulder,keepWet:keepWet ? 1:0)
        RegionalGrid.pages(from:a.plane,to:b.plane,margin:margin){key in segments[key,default:[]].append(shape)}
    }
    func compile(_ land:Land)->RegionalSurface{
        var region=land.region
        let occupied=Set(land.region.detail.keys)
        let keys=segments.keys.sorted()
        let room=RegionalSurface.maximumBlocks-occupied.count
        let open=Set(keys.lazy.filter{!occupied.contains($0)}.prefix(max(room,0)))
        let active=keys.filter{occupied.contains($0) || open.contains($0)}
        if active.isEmpty{return region}
        let source=segments
        var pages=Array(repeating:[Float](),count:active.count)
        pages.withUnsafeMutableBufferPointer{items in
            nonisolated(unsafe) let base=items.baseAddress!
            DispatchQueue.concurrentPerform(iterations:active.count){j in
                let k=active[j],origin=RegionalGrid.corner(k)
                guard let lines=source[k] else{return}
                var block=land.region.detail[k] ?? RegionalGrid.makeBlock(k,core:land.bed,sheet:land.region.sheet)
                if let water=land.outerWater.blocks[k] {
                    var wet=Array(repeating:Float.zero,count:RegionalGrid.cells)
                    for i in wet.indices {wet[i]=water[min(31,(i%129)/4)+min(31,(i/129)/4)*32].x}
                    fel_grade(&block,129,origin.x,origin.y,2,lines,Int32(lines.count),wet)
                }else{
                    fel_grade(&block,129,origin.x,origin.y,2,lines,Int32(lines.count),nil)
                }
                base[j]=block
            }
        }
        for i in active.indices {region.detail[active[i]]=pages[i]}
        return region
    }
}
