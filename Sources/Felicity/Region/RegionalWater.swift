import Foundation
import simd
import Metal
import FelicityContracts

/// Outside the fine valley we keep only disturbed 8 m finite-volume pages live.
/// Undisturbed estuary cells are a hydrostatic lake with zero flux at sea level.
struct RegionalWater:Sendable {
    static let n=32,count=n*n,area:Float=64,maximum=1024
    var blocks=[Int:[V4]]()
    var revision:UInt64=0
    static func cell(_ p:V2,key:Int)->Int {
        let q=(p-RegionalGrid.corner(key))/8
        return clamp(Int(q.x),0,31)+32*clamp(Int(q.y),0,31)
    }
    static func center(_ index:Int,key:Int)->V2 {
        RegionalGrid.corner(key)+V2(Float(index%32)*8+4,Float(index/32)*8+4)
    }
    func sample(_ p:V2,height:Float)->V4 {
        let key=RegionalGrid.page(p)
        if let page=blocks[key]{return page[Self.cell(p,key:key)]}
        return V4(max(0,-height),0,0,0)
    }
    mutating func activate(_ key:Int,height:(V2)->Float) {
        if blocks[key] != nil || blocks.count>=Self.maximum{return}
        var page=Array(repeating:V4.zero,count:Self.count)
        for i in page.indices {
            page[i].x=max(0,-height(Self.center(i,key:key)))
        }
        blocks[key]=page
        revision &+= 1
    }
    mutating func adjust(_ a:V2,_ b:V2,margin:Float,height:(V2)->Float,_ update:(V2,V4)->V4) {
        RegionalGrid.pages(from:a,to:b,margin:margin+8){key in
            activate(key,height:height)
            blocks[key]?.withUnsafeMutableBufferPointer{page in
                for i in 0..<Self.count {page[i]=update(Self.center(i,key:key),page[i])}
            }
        }
        revision &+= 1
    }
    var volume:Double {
        var total=0.0
        for key in blocks.keys.sorted(){total+=blocks[key]!.reduce(0){$0+Double($1.x)*Double(Self.area)}}
        return total
    }
    var pollutant:Double {
        blocks.keys.sorted().reduce(0){value,key in value+blocks[key]!.reduce(0){$0+Double($1.w)*Double(Self.area)}}
    }
    /// Open the next ring of blocks only once a moving wet front reaches an edge.
    mutating func extend(_ surface:GroundSurface) {
        guard !blocks.isEmpty,blocks.count<Self.maximum else{return}
        var added=Set<Int>()
        for key in blocks.keys.sorted() {
            let page=blocks[key]!
            for j in 0..<4 {
                let next=key+[-1,1,-128,128][j]
                if next<0 || next>=128*128 || blocks[next] != nil || abs(key%128-next%128)>1 {continue}
                if RegionalGrid.inCore(RegionalGrid.corner(next)+128){continue}
                for k in 0..<32 {
                    let index=j==0 ? 32*k:j==1 ? 32*k+31:j==2 ? k:992+k
                    let p=page[index]
                    if abs(p.y)+abs(p.z)+p.w>0.0001 || (p.x>0.01 && surface.height(Self.center(index,key:key))>0) {
                        added.insert(next);break
                    }
                }
            }
        }
        for key in added.sorted().prefix(32) {activate(key,height:surface.height)}
    }
}
extension Solver {
    func stepOuter(_ floor:GroundSurface,_ source:RegionalWater,steps:Int)throws->RegionalWater {
        // Queue4.run normally waits for completion. After a timeout retain
        // the pool untouched until its last GPU submission actually retires.
        if let queue=regionalPool?.submission,queue.event.signaledValue<queue.epoch {throw Violation("gpu")}
        guard !source.blocks.isEmpty else{regionalPool=nil;return source}
        guard (1...25).contains(steps),source.blocks.count<=RegionalWater.maximum,
              source.blocks.allSatisfy({(0..<RegionalGrid.mapPages*RegionalGrid.mapPages).contains($0.key) && $0.value.count==RegionalWater.count})
              else{throw Violation("capacity")}
        var water=source;water.extend(floor)
        let keys=water.blocks.keys.sorted(),n=keys.count*RegionalWater.count
        if regionalPool == nil || n>(regionalPool?.capacity ?? 0) || (regionalPool?.capacity ?? 0)>max(n*6,32768) {
            regionalPool=try RegionalPool(device,minimum:n)
        }
        guard let pool=regionalPool else{throw Violation("gpu")}
        let deepest=pool.stage(keys,water,floor)
        let a=pool.start,b=pool.end
        let sub=clamp(Int(ceil(0.04*2*(12+sqrt(9.81*max(deepest*1.2,1)))/(8*0.45))),1,16)
        pool.interval.contents().storeBytes(of:Float(0.04)/Float(sub),as:Float.self)
        let it=steps*sub
        let src=a.gpuAddress,dst=b.gpuAddress
        try pool.submission.run(regionalHydro,count:it,MTLSize(width:n,height:1,depth:1),MTLSize(width:128,height:1,depth:1)){i,table in
            if i==0 {
                table.setAddress(pool.terrain.gpuAddress,index:0)
                table.setAddress(pool.adjacency.gpuAddress,index:3)
                table.setAddress(pool.interval.gpuAddress,index:4)
            }
            table.setAddress(i%2==0 ? src:dst,index:1)
            table.setAddress(i%2==0 ? dst:src,index:2)
        }
        let result=(it%2==0 ? a:b).contents().assumingMemoryBound(to:V4.self)
        for (i,key) in keys.enumerated() {
            let output=result.advanced(by:i*RegionalWater.count)
            // Preserve identical dry or still pages across simulation snapshots.
            if water.blocks[key]!.withUnsafeBytes({memcmp($0.baseAddress!,output,$0.count) != 0}) {
                water.blocks[key]=Array(UnsafeBufferPointer(start:output,count:RegionalWater.count))
            }
        }
        water.revision &+= 1
        return water
    }
}
/// Private to the serialized solver. Reuse GPU allocations across hydraulic
/// steps and release the excess after switching to a smaller watershed.
final class RegionalPool {
    let capacity:Int
    let start,end,terrain,adjacency,interval:MTLBuffer
    let submission:Queue4
    private var layout=[Int]()
    private weak var survey:SurveySheet?
    private var immutable=[Bool]()
    init(_ d:MTLDevice,minimum n:Int)throws {
        let page=RegionalWater.count
        var k=page
        while k<n {k*=2}
        capacity=k
        func allocate(_ bytes:Int)throws->MTLBuffer {
            guard let b=d.makeBuffer(length:max(32,bytes),options:.storageModeShared) else{throw Violation("capacity")}
            return b
        }
        start=try allocate(k*16);end=try allocate(k*16)
        terrain=try allocate(k*4);adjacency=try allocate(k/page*16);interval=try allocate(16)
        submission=try Queue4(d,resources:[terrain,start,end,adjacency,interval])
    }
    /// Keep the adjacency table and unmodified, outlying survey pages in
    /// place. The solver actor owns this pool through submission and readback.
    fileprivate func stage(_ keys:[Int],_ water:RegionalWater,_ floor:GroundSurface)->Float {
        let changed=layout != keys
        if changed {
            let index=Dictionary(uniqueKeysWithValues:keys.enumerated().map{($0.element,Int32($0.offset))})
            let links=adjacency.contents().bindMemory(to:SIMD4<Int32>.self,capacity:keys.count)
            for (i,key) in keys.enumerated() {
                let left=key%128>0 ? (index[key-1] ?? -1):-1
                let right=key%128<127 ? (index[key+1] ?? -1):-1
                links[i]=SIMD4(right,left,index[key+128] ?? -1,index[key-128] ?? -1)
            }
            layout=keys
        }
        let sheet=floor.region.sheet
        if changed || survey !== sheet {
            survey=sheet
            immutable=Array(repeating:false,count:keys.count)
        }
        let heights=terrain.contents().bindMemory(to:Float.self,capacity:capacity)
        let input=start.contents().bindMemory(to:V4.self,capacity:capacity)
        var deepest:Float=0
        for (page,key) in keys.enumerated() {
            let base=page*RegionalWater.count
            // Exclude the core and its first surrounding ring, which can
            // sample the editable valley through RegionalGrid.base's blend.
            let center=RegionalGrid.corner(key)+RegionalGrid.pageLength*0.5
            let fixed=simd_reduce_max(abs(center))>Land.half+RegionalGrid.pageLength && floor.region.detail[key]==nil
            if !fixed || !immutable[page] {
                for i in 0..<RegionalWater.count {
                    heights[base+i]=floor.height(RegionalWater.center(i,key:key))
                }
                immutable[page]=fixed
            }
            water.blocks[key]!.withUnsafeBufferPointer { values in
                input.advanced(by:base).update(from:values.baseAddress!,count:values.count)
                for value in values {deepest=max(deepest,value.x)}
            }
        }
        return deepest
    }
}
