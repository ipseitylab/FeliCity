import Foundation
import simd
import CivicCore
import FelicityContracts

/// The regional map uses a shared immutable survey and COW detail blocks. The original
/// 513² valley remains a high frequency hydraulic domain, including legacy save files.
enum RegionalGrid {
    static let width=4097
    static let pitch:Float=8
    static let mapPages=128
    static let pageLength:Float=256
    static let stride=129
    static let pitchFine:Float=2
    static let cells=stride*stride
    static let count=width*width
    static let survey=try! SurveyHeights {values in
        nonisolated(unsafe) let data=values
        let jobs=48
        DispatchQueue.concurrentPerform(iterations:jobs){job in
            fel_elevation_rows(data,Int32(width),Int32(job*width/jobs),Int32((job+1)*width/jobs))
        }
    }
    @inline(__always) static func inCore(_ p:V2)->Bool {max(abs(p.x),abs(p.y))<=Land.half}
    @inline(__always) static func page(_ p:V2)->Int {
        let t=(p+WorldScale.half)/pageLength
        return clamp(Int(t.x),0,mapPages-1)+clamp(Int(t.y),0,mapPages-1)*mapPages
    }
    @inline(__always) static func corner(_ i:Int)->V2 {
        V2(Float(i%mapPages),Float(i/mapPages))*pageLength-WorldScale.half
    }
    static func pages(from a:V2,to b:V2,margin:Float,skipCore:Bool=true,_ f:(Int)->Void) {
        let lo=page(simd_min(a,b)-margin-0.001),hi=page(simd_max(a,b)+margin+0.001)
        for y in (lo/mapPages)...(hi/mapPages) {
            for x in (lo%mapPages)...(hi%mapPages) {
                let key=x+y*mapPages
                if skipCore && inCore(corner(key)+pageLength*0.5) {continue}
                f(key)
            }
        }
    }
    @inline(__always) static func height<C:RandomAccessCollection>(_ field:C,_ width:Int,_ location:V2)->Float where C.Element==Float,C.Index==Int {
        let q=simd_clamp(location,V2.zero,V2(repeating:Float(width-1)))
        let i=min(Int(q.x),width-2),j=min(Int(q.y),width-2),k=i+width*j
        let u=q.x-Float(i),v=q.y-Float(j)
        return mixF(mixF(field[k],field[k+1],u),mixF(field[k+width],field[k+width+1],u),v)
    }
    @inline(__always) static func base(_ p:V2,core:[Float],sheet:SurveySheet = .legacy)->Float {
        let value=height(sheet.heights,width,(p+WorldScale.half)/pitch)
        let extent=max(abs(p.x),abs(p.y))
        if extent>Land.half+140 {return value}
        let e=Land.sample(core,p)
        return mixF(e,value,smooth((extent-Land.half)/140))
    }
    static func makeBlock(_ key:Int,core:[Float],sheet:SurveySheet = .legacy)->[Float] {
        let start=corner(key)
        var page=Array(repeating:Float.zero,count:cells)
        for i in page.indices {
            let p=start+V2(Float(i%stride),Float(i/stride))*pitchFine
            page[i]=base(p,core:core,sheet:sheet)
        }
        return page
    }
}
struct RegionalSurface:Sendable {
    typealias Grid=RegionalGrid
    var datum:SurveySheet?
    var surface=SurfaceAtlas()
    var sheet:SurveySheet {datum ?? .legacy}
    var detail=[Int:[Float]]()
    static let maximumBlocks=2048
    func h(_ p:V2,core:[Float])->Float {
        if Grid.inCore(p){return Land.sample(core,p)}
        let key=Grid.page(p)
        if let block=detail[key] {return Grid.height(block,Grid.stride,(p-Grid.corner(key))/Grid.pitchFine)}
        return Grid.base(p,core:core,sheet:sheet)
    }
    /// The callback never mutates shared pages. A segment that straddles a tile writes
    /// the same sample on both borders to avoid cracks when the view changes LOD.
    mutating func edit(_ a:V2,_ b:V2,_ margin:Float,core:[Float],_ apply:(V2,Float)->Float) {
        guard max(simd_reduce_max(abs(a)),simd_reduce_max(abs(b)))+margin>Land.half else{return}
        Grid.pages(from:a,to:b,margin:margin){key in
            let corner=Grid.corner(key)
            let lo=simd_min(a,b)-margin-corner,hi=simd_max(a,b)+margin-corner
            let x0=clamp(Int(ceil(lo.x/2)),0,128),z0=clamp(Int(ceil(lo.y/2)),0,128)
            let x1=clamp(Int(floor(hi.x/2)),0,128),z1=clamp(Int(floor(hi.y/2)),0,128)
            guard x0<=x1,z0<=z1 else{return}
            if detail[key]==nil {
                guard detail.count<Self.maximumBlocks else{return}
                detail[key]=Grid.makeBlock(key,core:core,sheet:sheet)
            }
            detail[key]!.withUnsafeMutableBufferPointer{block in
                for z in z0...z1 {
                    for x in x0...x1 {
                        let i=x+z*Grid.stride
                        let p=corner+V2(Float(x),Float(z))*2
                        block[i]=apply(p,block[i])
                    }
                }
            }
        }
    }
}

struct GroundSurface:Sendable {
    var heights:[Float]
    var region:RegionalSurface
    var count:Int{heights.count}
    subscript(_ i:Int)->Float {
        get{heights[i]}
        set{heights[i]=newValue}
    }
    init(_ land:Land){heights=land.bed;region=land.region}
    init(_ heights:[Float]){self.heights=heights;region=RegionalSurface()}
    func height(_ point:V2)->Float {region.h(point,core:heights)}
}

/// Physical map bounds only. Index and centre are atlas references.
struct Territory:Sendable,Equatable {
    static let tiles=WorldScale.columns*WorldScale.columns
    static func index(_ p:V2)->Int {
        let t=(p+WorldScale.half)/WorldScale.tile
        return clamp(Int(t.x),0,31)+clamp(Int(t.y),0,31)*32
    }
    static func center(_ i:Int)->V2 {
        V2(Float(i%32)+0.5,Float(i/32)+0.5)*WorldScale.tile-WorldScale.half
    }
    func allows(_ p:V2)->Bool {owns(p,margin:0)}
    func owns(_ position:V2,margin:Float)->Bool {
        margin>=0 && position.x.isFinite && position.y.isFinite &&
            simd_reduce_max(abs(position))+margin<WorldScale.half
    }
    func owns(from a:V2,to b:V2,margin r:Float)->Bool {
        owns(a,margin:r) && owns(b,margin:r)
    }
}
extension Land {
    static func sample(_ field:GroundSurface,_ point:V2)->Float{field.height(point)}
    func depth(_ p:V2)->Float{fluid(p).x}
    func fluid(_ p:V2)->V4{
        if RegionalGrid.inCore(p){return water[Self.index(p)]}
        return outerWater.sample(p,height:h(p))
    }
    mutating func regionalPaint(_ brush:Brush,from a:V2,to b:V2,radius:Float,strength:Float) {
        if brush != .flood && brush != .drain {radioRevision &+= 1}
        guard max(simd_reduce_max(abs(a)),simd_reduce_max(abs(b)))+radius>Self.half else{return}
        let terrain=bed,start=h(a),end=h(b)
        let edge=b-a
        func influence(_ q:V2)->(Float,Float) {
            let u=clamp(dot(q-a,edge)/max(length_squared(edge),0.0001),0,1)
            let x=distance(q,a+edge*u)/radius
            return (u,smooth((1-x)*1.5))
        }
        if brush == .flood || brush == .drain {
            let original=region
            outerWater.adjust(a,b,margin:radius,height:{original.h($0,core:terrain)}){p,fluid in
                let amount=influence(p).1*strength
                var w=fluid
                if brush == .flood {w.x=min(64,w.x+amount)}
                else{w*=max(0,1-amount/max(w.x,0.0001))}
                return w
            }
            return
        }
        let old=region
        region.edit(a,b,radius,core:terrain){p,value in
            let (u,weight)=influence(p)
            if weight==0{return value}
            switch brush{
            case .raise:return min(220,value+weight*strength)
            case .lower:return max(-60,value-weight*strength)
            case .level:return mixF(value,start,weight)
            case .slope:return mixF(value,mixF(start,end,u),weight)
            case .soften:
                let x=V2(2,0),y=V2(0,2)
                let avg=old.h(p+x,core:terrain)+old.h(p-x,core:terrain)+old.h(p+y,core:terrain)+old.h(p-y,core:terrain)
                return mixF(value,0.25*avg,weight)
            default:return value
            }
        }
    }
}
