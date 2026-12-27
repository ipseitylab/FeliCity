import CoreGraphics
import CoreText
import Metal
import FelicityContracts
import Foundation

/// One monochrome glyph table for registration numbers and large exterior
/// lettering. Rasterise a local system face, never ship its font program.
enum StencilAtlas {
    static let cells=32, size=2048
    // Keep positions of the original 64 glyphs. Trucks, rolling stock,
    // shipping containers and signal boards refer to these directly.
    static let letters:[UInt16] = {
        var list=Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ -等候+消防救援应急医疗警察港务空运货物流城际快线进区".utf16)
        let labels="花日咖啡烘焙书店面包坊茶室便利生活超市广场鲜果剧院客栈中央酒店大厦商服务公寓工社美术馆餐厅西点百图文购物食居园村里路南北东西门口出入站台出租车网约上下右左转停靠慢行直道专用去往地铁机场高速桥隧收费国省县内外环绕行向通道请勿逆公交安全行人注意减速提前变让号码头快速客运深水主辅出城方向限量停车小型大型车辆桥梁防风潮汐检查长途火车东部新老城区线中心枢纽厨房电动厂手修理卖展厅配餐汽天下为公和平纪念月海光潮汐馆嫦娥四号劳工一战碑丝绸之路"
        for c in (labels + FacadeNames.glyphs + EntranceNames.glyphs).utf16 where !list.contains(c) {list.append(c)}
        precondition(list.count<=cells*cells)
        return list
    }()
    static let index:[UInt16:Int] = {
        var table=[UInt16:Int]()
        for (i,b) in letters.enumerated() {table[b]=i}
        return table
    }()
    static func make(_ device:MTLDevice,into heap:MTLHeap?=nil,queue sharedQueue:MTL4CommandQueue?=nil,
                     queueLock:NSLock?=nil,heapResidency:MTLResidencySet?=nil)throws->MTLTexture {
        let cell=size/cells
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:size,height:size,mipmapped:true)
        desc.storageMode = .private;desc.usage = .shaderRead
        guard let texture=(heap?.makeTexture(descriptor:desc) ?? device.makeTexture(descriptor:desc)) else{throw Violation("textures")}
        texture.label="Exterior typography / monochrome mip chain"
        var pixels=[UInt8](repeating:0,count:size*size)
        try pixels.withUnsafeMutableBytes { body in
            guard let ctx=CGContext(data:body.baseAddress,width:size,height:size,bitsPerComponent:8,bytesPerRow:size,
                                    space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else{throw Violation("textures")}
            ctx.setFillColor(gray:1,alpha:1)
            let latin=CTFontCreateWithName("HelveticaNeue-Bold" as CFString,64,nil)
            let cjk=CTFontCreateWithName("PingFangSC-Semibold" as CFString,64,nil)
            for (i,unit) in letters.enumerated() {
                let font=unit>127 ? cjk:latin
                var character=unit,glyph=CGGlyph(0)
                guard CTFontGetGlyphsForCharacters(font,&character,&glyph,1),
                      let path=CTFontCreatePathForGlyph(font,glyph,nil) else{continue}
                let rect=path.boundingBoxOfPath
                let x=CGFloat((i%cells)*cell+cell/2)
                let y=CGFloat(size-(i/cells)*cell-cell/2)
                ctx.saveGState()
                ctx.translateBy(x:x,y:y)
                // A hyphen sits in the middle of the cap height. Stretching
                // its own tiny bounding box to a cell produced a solid tile.
                let height=unit==45 ? CTFontGetCapHeight(latin):rect.height
                let scale=CGFloat(cell-6)/max(1,height)
                ctx.scaleBy(x:min(scale,CGFloat(cell-6)/max(1,rect.width)),y:scale)
                ctx.translateBy(x:-rect.midX,y:-rect.midY)
                ctx.addPath(path);ctx.fillPath()
                ctx.restoreGState()
            }
        }
        // Pack the exact CPU mip chain into one transient staging buffer and
        // blit every level into private storage via MTL4 so texels stay bit-identical.
        let levels=texture.mipmapLevelCount
        var total=0,dim=size
        for _ in 0..<levels {
            total=(total+dim*dim+15) & ~15
            dim=max(1,dim/2)
        }
        try autoreleasepool {
            guard let staging=device.makeBuffer(length:total,options:.storageModeShared),
                  let queue=sharedQueue ?? device.makeMTL4CommandQueue(),
                  let command=device.makeCommandBuffer(),
                  let allocator=device.makeCommandAllocator(),
                  let event=device.makeSharedEvent() else{throw Violation("textures")}
            let out=staging.contents().bindMemory(to:UInt8.self,capacity:total)
            var offsets=[Int](),widths=[Int]()
            offsets.reserveCapacity(levels);widths.reserveCapacity(levels)
            var offset=0,width=size
            for _ in 0..<levels {
                let count=width*width
                _=pixels.withUnsafeBytes {src in
                    memcpy(out.advanced(by:offset),src.baseAddress!,count)
                }
                offsets.append(offset);widths.append(width)
                offset=(offset+count+15) & ~15
                if width==1 {break}
                let half=width/2
                for j in 0..<half {for i in 0..<half {
                    let v=2*(j*width+i)
                    let sum=Int(pixels[v])+Int(pixels[v+1])+Int(pixels[v+width])+Int(pixels[v+width+1])
                    pixels[j*half+i]=UInt8((sum+2)/4)
                }}
                width=half
            }
            let rdesc=MTLResidencySetDescriptor();rdesc.initialCapacity=2
            let set=try device.makeResidencySet(descriptor:rdesc)
            set.addAllocation(staging)
            if heapResidency==nil {set.addAllocation(texture)}
            set.commit()
            command.beginCommandBuffer(allocator:allocator)
            if let heapResidency {command.useResidencySet(heapResidency)}
            command.useResidencySet(set)
            guard let enc=command.makeComputeCommandEncoder() else{
                command.endCommandBuffer()
                set.removeAllAllocations();set.commit()
                throw Violation("textures")
            }
            enc.label="StencilAtlas upload"
            for level in 0..<offsets.count {
                let w=widths[level]
                enc.copy(sourceBuffer:staging,sourceOffset:offsets[level],sourceBytesPerRow:w,
                         sourceBytesPerImage:w*w,sourceSize:MTLSize(width:w,height:w,depth:1),
                         destinationTexture:texture,destinationSlice:0,destinationLevel:level,destinationOrigin:MTLOrigin())
            }
            enc.endEncoding()
            command.endCommandBuffer()
            try withExtendedLifetime((staging,set,command,allocator)) {
                if let queueLock {
                    queueLock.withLock {
                        queue.commit([command]);queue.signalEvent(event,value:1)
                    }
                } else {
                    queue.commit([command]);queue.signalEvent(event,value:1)
                }
                guard event.wait(untilSignaledValue:1,timeoutMS:10000) else{throw Violation("textures")}
            }
            set.removeAllAllocations();set.commit()
        }
        return texture
    }
}
