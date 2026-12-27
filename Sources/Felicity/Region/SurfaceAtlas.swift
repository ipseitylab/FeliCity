import Foundation
import ImageIO
import Metal
import simd
import FelicityContracts

// The raw values form the SURF file and Metal ABI. A stroke replaces only
// its own layer. Restoring natural ground does not erase ore or decals.
enum Cover:UInt32,CaseIterable,Sendable {
    case natural,concrete,asphalt,paving,gravel,sand,grass,ruins
    var label:String {"cover"+String(rawValue)}
}
enum Deposit:UInt32,CaseIterable,Sendable {
    case none,soil,forest,ore,oil,stone,aquifer
    var label:String {"deposit"+String(rawValue)}
    func supplies(_ p:Product)->Bool {
        switch self {
        case .soil:[Product.grain,.cotton,.livestock,.vegetables].contains(p)
        case .forest:p == .timber
        case .ore:p == .ore || p == .coal
        case .oil:p == .oil
        case .stone:p == .stone
        default:false
        }
    }
}
struct DecalStamp:Sendable {
    let width,height:Int
    let pixels:[UInt16]
    init(url:URL)throws {
        let bytes=try AssetAdapter.read(url,limit:16<<20)
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil),
              let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,let h=info[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(w),(1...8192).contains(h),w*h<=16_777_216 else{throw Violation("stampError")}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:256]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,
                bytesPerRow:image.width*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),
              let data=context.data else{throw Violation("stampError")}
        width=image.width;height=image.height
        context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        let rgba=data.assumingMemoryBound(to:UInt8.self)
        // Premultiplied sRGB. Keep transparency even when the source file disappears.
        var result=[UInt16](repeating:0,count:width*height)
        for i in result.indices {
            for c in 0..<4 {result[i] |= UInt16(rgba[i*4+c]>>4) << (c*4)}
        }
        guard result.contains(where:{$0>0}) else{throw Violation("stampError")}
        pixels=result
    }
    func sample(_ uv:V2)->UInt32 {
        let xy=uv*(Float(max(width,height))*0.5)+V2(Float(width),Float(height))*0.5
        guard xy.x>=0,xy.y>=0,xy.x<Float(width),xy.y<Float(height) else{return 0}
        return UInt32(pixels[Int(xy.x)+width*Int(xy.y)])<<16
    }
}
enum GroundInk:Sendable {
    case cover(Cover),deposit(Deposit,UInt8),decal(DecalStamp,Float),eraseDecal
    func apply(_ previous:UInt32,_ uv:V2)->UInt32 {
        switch self {
        case .cover(let c):return (previous & ~15) | c.rawValue
        case let .deposit(kind,quality):
            let raw=kind == .none || quality==0 ? 0:(kind.rawValue<<4 | UInt32(quality)<<8)
            return (previous & ~0xfff0) | raw
        case let .decal(stamp,yaw):
            let axis=V2(cos(yaw),sin(yaw))
            let color=stamp.sample(V2(dot(uv,axis),dot(uv,perp(axis))))
            return color==0 ? previous:(previous & 65535) | color
        case .eraseDecal:return previous & 65535
        }
    }
}
struct SurfaceAtlas:Sendable,Equatable {
    // Sparse 256 m pages, one 32-bit sample per 2x2 metres. Empty maps have no leaves.
    static let count=128*128,limit=1024
    var pages=[Int:[UInt32]]()
    static func valid(_ word:UInt32)->Bool {
        let q=(word>>8)&255,kind=(word>>4)&15
        let alpha=word>>28
        return word&15<=7 && kind<=6 && (q==0)==(kind==0) &&
            (word>>16)&15<=alpha && (word>>20)&15<=alpha && (word>>24)&15<=alpha
    }
    func sample(_ p:V2)->UInt32 {
        if pages.isEmpty || !p.x.isFinite || !p.y.isFinite || simd_reduce_max(abs(p))>=WorldScale.half{return 0}
        let key=RegionalGrid.page(p)
        guard let leaf=pages[key] else{return 0}
        let t=(p-RegionalGrid.corner(key))*0.5
        return leaf[min(127,Int(t.x))+128*min(127,Int(t.y))]
    }
    func productivity(_ product:Product,at p:V2)->Float {
        let word=sample(p)
        guard word != 0,Deposit(rawValue:(word>>4)&15)?.supplies(product)==true else{return 1}
        return 1+0.8*Float((word>>8)&255)/255
    }
    func wellFlow(at p:V2)->Float {
        let word=sample(p)
        return (word>>4)&15 == Deposit.aquifer.rawValue ? 1+Float((word>>8)&255)/255:1
    }
    // Stage only modified leaves. If the allocation guard fails, even a stroke
    // crossing hundreds of pages leaves the original map and treasury intact.
    func stroke(_ ink:GroundInk,from a:V2,to end:V2,radius:Float)throws->([Edit.PageChange<UInt32>],Int){
        let b:V2
        if case .decal=ink {b=a}else{b=end}
        guard (2...160).contains(radius),Territory().owns(from:a,to:b,margin:radius) else{throw Violation("tileBoundary")}
        var edits=[Edit.PageChange<UInt32>](),changed=0,total=pages.count
        let delta=b-a,inv=1/max(0.00001,length_squared(delta))
        func nearest(_ q:V2)->V2{a+delta*clamp(dot(q-a,delta)*inv,0,1)}
        let reach=radius+182
        var overflow=false
        RegionalGrid.pages(from:a,to:b,margin:radius,skipCore:false){key in
            let origin=RegionalGrid.corner(key),center=origin+128
            guard !overflow,distance_squared(center,nearest(center))<=reach*reach else{return}
            let lower=simd_max(.zero,(simd_min(a,b)-radius-origin)*0.5)
            let upper=simd_min(V2(repeating:127),(simd_max(a,b)+radius-origin)*0.5)
            guard lower.x<128,lower.y<128,upper.x>=0,upper.y>=0 else{return}
            let before=pages[key]
            var next=before ?? [UInt32](repeating:0,count:Self.count)
            let initial=changed
            for y in Int(lower.y)...Int(upper.y) {
                for x in Int(lower.x)...Int(upper.x) {
                    let point=origin+V2(Float(2*x+1),Float(2*y+1))
                    let uv=(point-nearest(point))/radius
                    if length_squared(uv)>1 {continue}
                    let i=x+y*128,value=ink.apply(next[i],uv)
                    if value != next[i] {next[i]=value;changed+=1}
                }
            }
            guard changed>initial else{return}
            let after=next.allSatisfy{$0==0} ? nil:next
            total += (before==nil ? 1:0)-(after==nil ? 1:0)
            overflow=total>Self.limit
            edits.append(.init(key:key,before:before,after:after))
        }
        guard !overflow else{throw Violation("capacity")}
        return (edits,changed)
    }

    var gpuBytes:Int {pages.isEmpty ? 16:(1+Self.count+pages.count*Self.count)*4}
    func upload(_ device:MTLDevice)throws->MTLBuffer {
        guard let buffer=device.makeBuffer(length:gpuBytes,options:.storageModeShared) else{throw Violation("capacity")}
        let base=buffer.contents().assumingMemoryBound(to:UInt32.self)
        base.initialize(repeating:0,count:pages.isEmpty ? 4:Self.count+1)
        base[0]=UInt32(pages.count)
        var offset=1+Self.count
        for key in pages.keys.sorted(){
            guard let leaf=pages[key],leaf.count==Self.count,(0..<Self.count).contains(key) else{throw Violation("badFile")}
            base[key+1]=UInt32(offset)
            leaf.withUnsafeBufferPointer{base.advanced(by:offset).initialize(from:$0.baseAddress!,count:Self.count)}
            offset+=Self.count
        }
        buffer.label="Ground cover and mineral survey"
        return buffer
    }
}
extension City {
    mutating func coat(_ ink:GroundInk,from a:V2,to b:V2,radius:Float,history:inout History)throws {
        let (pages,count)=try land.region.surface.stroke(ink,from:a,to:b,radius:radius)
        guard !pages.isEmpty else{return}
        var candidate=town
        let cents:Int64
        switch ink {
        case .deposit:cents=0
        case .cover(let c):cents=[80,680,540,740,180,100,120,310][Int(c.rawValue)]
        case .decal,.eraseDecal:cents=90
        }
        try candidate.pay(Int64(count)*cents)
        let edit=Edit(surfaces:pages,delta:candidate.balance-town.balance)
        try history.push(edit)
        for page in pages {land.region.surface.pages[page.key]=page.after}
        town=candidate
    }
}
