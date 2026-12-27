import MetalKit
import Foundation
import simd
import FelicityContracts

/// Each frame slot owns its upload pages. Pages referenced by a submitted command
/// buffer cannot be reassigned until that slot's completion semaphore is signaled.
final class MapPageCache {
    struct Page {
        let index:Int
        var key:Int
        var used:UInt64
    }
    private(set) var storage:MTLBuffer
    let capacity:Int,pageBytes:Int
    private var touches=0,quiet=0,workingPeak=0
    var allocatedPages:Int {storage.length/pageBytes}
    private var map=[Int:Int]()
    private var pages=[Page]()
    private var clock:UInt64=0
    private(set) var uploaded=0,evictions=0
    var count:Int {pages.count}
    init(_ d:MTLDevice,pages:Int,bytes:Int)throws {
        capacity=pages;pageBytes=bytes
        guard pages>0,bytes>0,pages<=d.maxBufferLength/bytes,
              let b=d.makeBuffer(length:max(16,min(bytes,4096)),options:.storageModeShared) else{throw Violation("capacity")}
        storage=b
    }
    private func resize(_ n:Int,keep:Bool)->Bool {
        let bytes=n==0 ? max(16,min(pageBytes,4096)):n*pageBytes
        guard let b=storage.device.makeBuffer(length:bytes,options:.storageModeShared) else{return false}
        if keep && !pages.isEmpty {
            b.contents().copyMemory(from:storage.contents(),byteCount:pages.count*pageBytes)
        }
        b.label="Clipmap • "+String(n)+" pages"
        storage=b
        return true
    }
    func begin(clear:Bool){
        // A slot is never resized while a submitted command can see it.
        // Grow on demand and shrink after sustained use of a smaller area.
        var reset=clear
        if allocatedPages>=8 && touches*4<allocatedPages {
            quiet+=1;workingPeak=max(workingPeak,touches)
            if quiet>=64 {
                if resize(workingPeak*2,keep:false){reset=true}
                quiet=0;workingPeak=0
            }
        }else{quiet=0;workingPeak=0}
        if reset {pages.removeAll(keepingCapacity:true);map.removeAll(keepingCapacity:true)}
        clock &+= 1
        uploaded=0;touches=0
    }
    func use<T>(_ key:Int,_ source:[T])->Int {
        if source.count*MemoryLayout<T>.stride != pageBytes {return -1}
        if let index=map[key] {
            if pages[index].used != clock {touches+=1;pages[index].used=clock}
            return index
        }
        let index:Int
        if pages.count<capacity && (pages.count<allocatedPages || resize(min(capacity,max(4,pages.count*2)),keep:true)) {
            index=pages.count
            pages.append(Page(index:index,key:key,used:clock))
        }else{
            guard let oldest=pages.min(by:{$0.used<$1.used}),oldest.used != clock else{return -1}
            index=oldest.index
            map.removeValue(forKey:oldest.key)
            pages[index]=Page(index:index,key:key,used:clock);evictions+=1
        }
        map[key]=index
        source.withUnsafeBytes{b in
            storage.contents().advanced(by:index*pageBytes).copyMemory(from:b.baseAddress!,byteCount:b.count)
        }
        uploaded+=pageBytes;touches+=1
        return index
    }
}
struct RegionDraw {
    var cells:Int
    var start:Int
    var count:Int
}
/// Draw one more ring using the border pages' existing height and water data.
/// Only draw commands carry the extension flags. Survey and simulation keys
/// stay in the original 128 × 128 grid (see regionalVertex in World.metal).
enum RegionalBackdrop {
    static let water:Int32 = 1<<14, extendX:Int32 = 1<<15, extendZ:Int32 = 1<<16
    static let side=RegionalGrid.mapPages+2
    // Trees are placed at normal spacing in world space. Each border page
    // supplies heights for four extra 256 m strips, not stretched trees.
    static func treeOffsets(_ page:Int)->ClosedRange<Int> {
        switch page {
        case 0: -4...0
        case RegionalGrid.mapPages-1: 0...4
        default: 0...0
        }
    }
    @inline(__always) static func flags(_ index:Int,_ axis:Int32)->Int32 {
        index==0 || index==RegionalGrid.mapPages-1 ? axis:0
    }
    @inline(__always) static func append(_ page:SIMD4<Int32>,extending axes:Int32,to list:inout [SIMD4<Int32>]) {
        list.append(page)
        var bits=axes
        while bits != 0 {
            var extra=page
            extra.x |= bits
            list.append(extra)
            bits=(bits-1)&axes
        }
    }
}
final class RegionalFrame {
    static let maxCommandEntries=RegionalBackdrop.side*RegionalBackdrop.side*2+512
    let elevations,water:MapPageCache,commands:MTLBuffer
    var landDraws=[RegionDraw]()
    var waterDraws=[RegionDraw]()
    var treeStart=0,treeCount=0
    fileprivate var landLevels=Array(repeating:[SIMD4<Int32>](),count:7)
    fileprivate var waterLevels=Array(repeating:[SIMD4<Int32>](),count:7)
    fileprivate var treeTiles=[SIMD4<Int32>]()
    weak var lastScene:BufferedScene?
    var waterGeneration:UInt64=0
    var lastView:simd_float4x4?
    var tiles=0,fine=0,wetVisible=false
    init(_ d:MTLDevice)throws {
        elevations=try MapPageCache(d,pages:144,bytes:RegionalGrid.cells*4)
        water=try MapPageCache(d,pages:384,bytes:RegionalWater.count*16)
        guard let c=d.makeBuffer(length:Self.maxCommandEntries*16,options:.storageModeShared) else{throw Violation("capacity")}
        commands=c
    }
}
struct RegionalPipeline {
    let grid:TerrainGrid
    let opaquePipeline,opaqueDayPipeline,cutPipeline,waterPipeline,waterDayPipeline,depth:MTLRenderPipelineState
    init(_ library:MetalProgram)throws{
        grid=try TerrainGrid(library.compiler.device)
        opaquePipeline=try library.render("regionalVertex",fragment:"terrainOpaqueLight",output:.lit)
        opaqueDayPipeline=try library.render("regionalVertex",fragment:"terrainOpaqueDayLight",output:.lit)
        cutPipeline=try library.render("regionalVertex",fragment:"terrainCutLight",output:.lit)
        waterPipeline=try library.render("regionalVertex",fragment:"waterLight",output:.lit)
        waterDayPipeline=try library.render("regionalVertex",fragment:"waterDayLight",output:.lit)
        depth=try library.render("regionalVertex",output:.depth)
    }
    func prepare(_ frame:RegionalFrame,scene:BufferedScene,f:FrameData,land:Land,surface:GroundSurface,low:Bool){
        let waterVersion=land.outerWater.revision
        let reset=scene !== frame.lastScene
        let liquid=waterVersion != frame.waterGeneration
        if !reset && !liquid,let m=frame.lastView,simd_equal(m,f.vp){return}
        frame.wetVisible=false
        frame.lastView=f.vp;frame.lastScene=scene;frame.waterGeneration=waterVersion
        frame.elevations.begin(clear:reset);frame.water.begin(clear:reset || liquid)
        let camera=f.eyeTime.xyz3
        let eyeXZ=camera.plane
        let aspectX=length(V3(f.vp[0].x,f.vp[1].x,f.vp[2].x))
        let aspectY=length(V3(f.vp[0].y,f.vp[1].y,f.vp[2].y))
        let maxRadius=max(6500,min(46000,abs(camera.y)*3.1+2500))
        let lo=RegionalGrid.page(eyeXZ-maxRadius),hi=RegionalGrid.page(eyeXZ+maxRadius)
        for i in 0..<7 {
            frame.landLevels[i].removeAll(keepingCapacity:true)
            frame.waterLevels[i].removeAll(keepingCapacity:true)
        }
        frame.treeTiles.removeAll(keepingCapacity:true)
        let close:Float=low ? 1.8:1
        frame.fine=0;frame.tiles=0
        let hasDetail = !surface.region.detail.isEmpty
        let hasOuterWater = !land.outerWater.blocks.isEmpty
        let maxDist=maxRadius+512
        let maxDistSq=maxDist*maxDist
        let aspectX1=aspectX+1,aspectY1=aspectY+1
        let vp0=f.vp[0],vp1=f.vp[1],vp2=f.vp[2],vp3=f.vp[3]
        for z in (lo/128)...(hi/128) {
            let zFlag=RegionalBackdrop.flags(z,RegionalBackdrop.extendZ)
            let cz=Float(z)*256-WorldScale.half+128
            let dz=cz-camera.z
            let dz2=dz*dz
            if dz2>maxDistSq && zFlag==0 {continue}
            for x in (lo%128)...(hi%128) {
                let key=x+z*128
                if (60...67).contains(x) && (60...67).contains(z) {continue}
                let cx=Float(x)*256-WorldScale.half+128
                let dx=cx-camera.x
                let dy:Float=70-camera.y
                let distSq=dx*dx+dy*dy+dz2
                let axes=zFlag | RegionalBackdrop.flags(x,RegionalBackdrop.extendX)
                // The source tile may be behind the camera when looking out
                // over the border. Its stretched copy can still fill the view.
                if distSq>maxDistSq && axes==0 {continue}
                let c=vp0*cx+vp1*70+vp2*cz+vp3
                let radius:Float=292
                if axes==0 && (c.w < -radius || abs(c.x)>c.w+radius*aspectX1 || abs(c.y)>c.w+radius*aspectY1){continue}
                let origin=V2(cx-128,cz-128)
                let center=V2(cx,cz)
                let distance=sqrt(distSq)
                let d=(distance-140)*close
                var level=d<220 ? 0:d<440 ? 1:d<950 ? 2:d<1880 ? 3:d<3650 ? 4:d<6800 ? 5:6
                let seam=max(abs(center.x),abs(center.y))
                var topo = -1,w = -1
                if hasDetail,let page=surface.region.detail[key] {
                    if d<1480 {
                        topo=frame.elevations.use(key,page)
                        if topo>=0 {frame.fine+=1}
                    }
                    if d<3000 {level=min(level,2)}
                }
                if seam<1180 && d<580 {level=min(level,1)}
                if hasOuterWater,let page=land.outerWater.blocks[key] {w=frame.water.use(key,page)}
                let dim=Int32(128>>level)
                let descriptor=SIMD4(Int32(key),dim,Int32(topo),Int32(w))
                RegionalBackdrop.append(descriptor,extending:axes,to:&frame.landLevels[level])
                frame.tiles+=1
                if level<=4 {
                    for j in RegionalBackdrop.treeOffsets(z) {
                        for i in RegionalBackdrop.treeOffsets(x) {
                            let tile=origin+V2(Float(i),Float(j))*256
                            let nearest=simd_clamp(eyeXZ,tile,tile+256)
                            if length_squared(eyeXZ-nearest)>1881*1881 {continue}
                            var trees=descriptor
                            trees.w=Int32((j+4)*9+i+4)
                            frame.treeTiles.append(trees)
                        }
                    }
                }
                if scene.flooded[key] || w>=0 || topo>=0 || seam<1180 {
                    if scene.flooded[key] || w>=0 {frame.wetVisible=true}
                    var water=descriptor;water.x |= RegionalBackdrop.water
                    RegionalBackdrop.append(water,extending:axes,to:&frame.waterLevels[level])
                }
            }
        }
        frame.landDraws.removeAll(keepingCapacity:true)
        frame.waterDraws.removeAll(keepingCapacity:true)
        let dst=frame.commands.contents()
        var offset=0
        for level in 0..<7 where !frame.landLevels[level].isEmpty {
            let values=frame.landLevels[level]
            let count=min(values.count,RegionalFrame.maxCommandEntries-offset)
            if count<=0 {break}
            values.withUnsafeBytes{bytes in
                dst.advanced(by:offset*16).copyMemory(from:bytes.baseAddress!,byteCount:count*16)
            }
            frame.landDraws.append(.init(cells:128>>level,start:offset,count:count));offset+=count
        }
        for level in 0..<7 where !frame.waterLevels[level].isEmpty {
            let values=frame.waterLevels[level]
            let count=min(values.count,RegionalFrame.maxCommandEntries-offset)
            if count<=0 {break}
            values.withUnsafeBytes{bytes in
                dst.advanced(by:offset*16).copyMemory(from:bytes.baseAddress!,byteCount:count*16)
            }
            frame.waterDraws.append(.init(cells:128>>level,start:offset,count:count));offset+=count
        }
        let treeCount=min(frame.treeTiles.count,RegionalFrame.maxCommandEntries-offset)
        frame.treeStart=offset;frame.treeCount=max(0,treeCount)
        if treeCount>0 {
            frame.treeTiles.withUnsafeBytes{bytes in
                dst.advanced(by:offset*16).copyMemory(from:bytes.baseAddress!,byteCount:treeCount*16)
            }
        }
    }
    func draw(_ enc:DrawPass,_ frame:RegionalFrame,_ scene:BufferedScene,
              data:inout FrameData,shadow:Bool){
        if frame.landDraws.isEmpty && (shadow || frame.waterDraws.isEmpty){return}
        enc.uniform(data,0,.vertex)
        enc.buffer(scene.regionalAtlas,1)
        enc.buffer(scene.terrain,2)
        enc.buffer(frame.elevations.storage,3)
        enc.buffer(frame.water.storage,4)
        enc.buffer(frame.commands,5)
        enc.buffer(scene.patches.storage,6)
        let day = !shadow && data.clearDay
        if !frame.landDraws.isEmpty {
            enc.gpu.setRenderPipelineState(shadow ? depth:(scene.rockCuts == nil ? (day ? opaqueDayPipeline:opaquePipeline):cutPipeline))
            for group in frame.landDraws {
                enc.indexed(grid.range(cells:group.cells,skirts:true),type:.uint16,indices:grid.indices,
                            instances:group.count,baseInstance:group.start)
            }
        }
        if !shadow && !frame.waterDraws.isEmpty {
            enc.gpu.setRenderPipelineState(day ? waterDayPipeline:waterPipeline)
            for group in frame.waterDraws {
                enc.indexed(grid.range(cells:group.cells,skirts:false),type:.uint16,indices:grid.indices,
                            instances:group.count,baseInstance:group.start)
            }
        }
    }
}
// A 1 km apron on each side keeps the forest continuous. Only the renderer
// uses this bitmap, with the same 8 m cells on both sides of the boundary.
enum RegionalTreeMask {
    static let half=WorldScale.half+1024
    static let width=4352
    static let words=width*width/32
    static func block(_ p:V2,_ radius:Float,mask:inout [UInt32]) {
        let extent=simd_reduce_max(abs(p))
        if extent+radius<1024 || extent-radius>=half {return}
        let lo=(p+half-radius)/8,hi=(p+half+radius)/8
        let a=clamp(Int(lo.x),0,width-1),b=clamp(Int(hi.x),0,width-1)
        for y in clamp(Int(lo.y),0,width-1)...clamp(Int(hi.y),0,width-1) {
            for x in a...b {
                let bit=x+width*y
                mask[bit>>5] |= 1<<(bit&31)
            }
        }
    }
    static func clearPath(_ a:V2,_ b:V2,width:Float,mask:inout [UInt32]) {
        let steps=max(1,Int(ceil(distance(a,b)/8)))
        for i in 0...steps {
            block(lerp(a,b,Float(i)/Float(steps)),width,mask:&mask)
        }
    }
}
extension Geometry {
    func coverMask(_ city:City,network:Network?=nil)->[UInt32] {
        var mask=Array(repeating:UInt32(0),count:RegionalTreeMask.words)
        func block(_ p:V2,_ radius:Float) {
            RegionalTreeMask.block(p,radius,mask:&mask)
        }
        for road in city.plan.roads {
            let r=road.section.half+3
            for (i,p) in (network?.design.alignment(road) ?? road.path).enumerated() where road.span(at:i-2) != .tunnel || road.span(at:i+2) != .tunnel {block(p.plane,r)}
        }
        if let h=city.town.harbor {for part in h.parts {
            for d in stride(from:Float(0),through:part.kind.size.x,by:7) {block(part.origin.plane+part.axis*d,part.kind.size.y*0.5+1.4)}
        }}
        for bay in city.town.cycling?.bays ?? [] {
            for edge in bay.strip?.edges ?? [] {block(edge.plane,2.38)}
        }
        for lot in city.town.lots {block(lot.center,lot.edition==nil ? 15:length(lot.footprint)/2+2)}
        for c in city.town.estates {
            for area in c.flights?.clearZones ?? [] {
                let e=abs(area.x)*area.half.x+abs(area.z)*area.half.y+6
                let lo=(area.center+WorldScale.half-e)/8,hi=(area.center+WorldScale.half+e)/8
                for y in clamp(Int(lo.y),0,4095)...clamp(Int(hi.y),0,4095) {
                    for x in clamp(Int(lo.x),0,4095)...clamp(Int(hi.x),0,4095) {
                        let p=V2(Float(x),Float(y))*8+(4-WorldScale.half)
                        if simd_reduce_max(abs(p))<1016 || !area.contains(p,extra:6) {continue}
                        let bit=(x+128)+RegionalTreeMask.width*(y+128)
                        mask[bit>>5] |= 1<<(bit&31)
                    }
                }
            }
        }
        if city.town.campuses != nil {
            for l in city.town.lots {for p in l.wing?.approach ?? [] {block(p.plane,5)}}
        }
        if let system=city.town.metro {
            for s in system.stations.values where s.servesHouse {
                let shape=s.plot
                for k in stride(from:-shape.half.x,through:shape.half.x,by:8) {
                    block(shape.center+shape.x*k,max(5,shape.half.y+1))
                }
            }
            for t in system.tracks.values where system.stations[t.a]?.tier.underground==false || system.stations[t.b]?.tier.underground==false {
                for q in t.path {block(q.plane,8)}
            }
        }
        for obj in city.decor.sites {block(obj.point,2)}
        return mask
    }
}
