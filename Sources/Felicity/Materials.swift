import Foundation
import ImageIO
import MetalKit
import FelicityContracts

/// Material IDs are offsets into the versioned bindless table in World.metal.
/// Fully populated before publication. Both the simulation viewport and the
/// model browser use the same read-only textures and committed residency set.
final class Materials:@unchecked Sendable {
  struct Entry:Decodable,Sendable {let file:String}
  let heap:MTLHeap
  let textures:[MTLTexture]
  let stencil:MTLTexture
  let murals:MTLTexture
  let bytes:Int
  let residency:MTLResidencySet

  /// Terrain normal maps {0,3,6,9} -> {1,4,7,10} flow through blendMat() and
  /// explicit normalize() in World.metal, so they preserve full Z precision in
  /// bgra8Unorm. All other 11 normal maps only pass localN.xy to surfaceNormal(),
  /// all 13 ARM maps only read .rg, and alpha maps only read .r.
  private static let terrainNormalIndices:Set<Int>=[1,4,7,10]

  private static let repackSource = """
  #include <metal_stdlib>
  using namespace metal;
  kernel void repackTex(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::write> dst [[texture(1)]],
                        uint2 gid [[thread_position_in_grid]]) {
      if (gid.x < dst.get_width() && gid.y < dst.get_height()) {
          dst.write(src.read(gid), gid);
      }
  }
  """

  private struct TexturePlan:Sendable {
    let index:Int
    let url:URL
    let file:String
    let width:Int
    let height:Int
    let format:MTLPixelFormat
    let isHDR:Bool
    let needsRepack:Bool
    let req:MTLSizeAndAlign
  }

  private final class LoadState:@unchecked Sendable {
    let lock=NSLock()
    let queueLock=NSLock()
    let heap:MTLHeap
    let residency:MTLResidencySet
    let queue:MTL4CommandQueue
    let repackPSO:MTLComputePipelineState
    let maps:[MTLTexture]
    var stencil:MTLTexture?
    var nextJob=0
    var failure:Error?
    init(heap:MTLHeap,residency:MTLResidencySet,queue:MTL4CommandQueue,
         repackPSO:MTLComputePipelineState,maps:[MTLTexture]) {
      self.heap=heap;self.residency=residency;self.queue=queue
      self.repackPSO=repackPSO;self.maps=maps
    }
  }

  private static func targetFormat(index:Int,file:String)->MTLPixelFormat {
    if file.lowercased().hasSuffix(".hdr") {return .rgb9e5Float}
    if file.contains("_alpha_") {return .r8Unorm}
    if file.contains("_arm_") {return .rg8Unorm}
    if file.contains("_nor_gl_") && !terrainNormalIndices.contains(index) {return .rg8Unorm}
    return .bgra8Unorm
  }

  /// Bit-exact Radiance RGBE (8-bit mantissa, bias 136) -> Metal RGB9E5
  /// (9-bit mantissa, bias 24). Every normal pixel with exponent 112..144
  /// round-trips with zero rounding error; out-of-range sun pixels clamp
  /// cleanly to finite 65408.0 instead of overflowing Float16 to +inf.
  @inline(__always) private static func rgbeToRGB9E5(_ r:UInt8,_ g:UInt8,_ b:UInt8,_ e:UInt8)->UInt32 {
    if e==0 {return 0}
    if e>=112 && e<=143 {
      return UInt32(r) | (UInt32(g)<<9) | (UInt32(b)<<18) | (UInt32(e-112)<<27)
    } else if e>143 {
      let sh=Int(e)-143
      let rr:UInt32=r==0 ? 0:(sh>=9 ? 511:min(511,UInt32(r)<<sh))
      let gg:UInt32=g==0 ? 0:(sh>=9 ? 511:min(511,UInt32(g)<<sh))
      let bb:UInt32=b==0 ? 0:(sh>=9 ? 511:min(511,UInt32(b)<<sh))
      return rr | (gg<<9) | (bb<<18) | (31<<27)
    } else {
      let sh=112-Int(e)
      if sh>=9 {return 0}
      let rnd=UInt32(1)<<(sh-1)
      return ((UInt32(r)+rnd)>>sh) | (((UInt32(g)+rnd)>>sh)<<9) | (((UInt32(b)+rnd)>>sh)<<18)
    }
  }

  private static func peekHDRSize(_ url:URL)->(Int,Int)? {
    guard let data=try? Data(contentsOf:url,options:.mappedIfSafe) else{return nil}
    return data.withUnsafeBytes { raw -> (Int,Int)? in
      let bytes=raw.bindMemory(to:UInt8.self)
      let count=bytes.count
      guard count>32 else{return nil}
      var pos=0
      var isRadiance=false,isRGBE=false
      while pos<count {
        let start=pos
        while pos<count && bytes[pos] != 0x0A {pos+=1}
        var end=pos
        if end>start && bytes[end-1]==0x0D {end-=1}
        pos+=1
        if start==end {break}
        let line=String(decoding:bytes[start..<end],as:UTF8.self)
        if start==0 {
          if line.hasPrefix("#?RADIANCE") || line.hasPrefix("#?RGBE") {isRadiance=true}
          else {return nil}
        } else if line=="FORMAT=32-bit_rle_rgbe" {
          isRGBE=true
        } else if line.hasPrefix("EXPOSURE=") || line.hasPrefix("COLORCORR=") || line.hasPrefix("GAMMA=") {
          return nil
        }
      }
      guard isRadiance,isRGBE,pos<count else{return nil}
      let resStart=pos
      while pos<count && bytes[pos] != 0x0A {pos+=1}
      var resEnd=pos
      if resEnd>resStart && bytes[resEnd-1]==0x0D {resEnd-=1}
      let parts=String(decoding:bytes[resStart..<resEnd],as:UTF8.self).split(separator:" ")
      guard parts.count==4,parts[0]=="-Y",parts[2]=="+X",
            let height=Int(parts[1]),let width=Int(parts[3]),
            width>=8,width<=16384,height>=1,height<=16384 else{return nil}
      return (width,height)
    }
  }

  private static func peekImageSize(_ url:URL)->(Int,Int)? {
    guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),
          let props=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
          let w=props[kCGImagePropertyPixelWidth] as? Int,
          let h=props[kCGImagePropertyPixelHeight] as? Int,
          w>=1,h>=1 else{return nil}
    return (w,h)
  }

  /// Stream Radiance 32-bit RLE RGBE directly into RGB9E5Float in 512-row
  /// strips through a single 8 MiB transient staging buffer (half the size of
  /// RGBA16Float) and populate the pre-allocated heap texture in place.
  private static func uploadRadianceHDR(_ device:MTLDevice,url:URL,into texture:MTLTexture,
                                        queue:MTL4CommandQueue,queueLock:NSLock,
                                        heapResidency:MTLResidencySet,
                                        command:MTL4CommandBuffer,allocator:MTL4CommandAllocator,
                                        event:MTLSharedEvent,seq:inout UInt64)throws->Bool {
    try autoreleasepool {
      let data=try Data(contentsOf:url,options:.mappedIfSafe)
      return try data.withUnsafeBytes { raw -> Bool in
        let bytes=raw.bindMemory(to:UInt8.self)
        let count=bytes.count
        guard count>32 else{return false}
        var pos=0
        var isRadiance=false,isRGBE=false
        while pos<count {
          let start=pos
          while pos<count && bytes[pos] != 0x0A {pos+=1}
          var end=pos
          if end>start && bytes[end-1]==0x0D {end-=1}
          pos+=1
          if start==end {break}
          let line=String(decoding:bytes[start..<end],as:UTF8.self)
          if start==0 {
            if line.hasPrefix("#?RADIANCE") || line.hasPrefix("#?RGBE") {isRadiance=true}
            else {return false}
          } else if line=="FORMAT=32-bit_rle_rgbe" {
            isRGBE=true
          } else if line.hasPrefix("EXPOSURE=") || line.hasPrefix("COLORCORR=") || line.hasPrefix("GAMMA=") {
            return false
          }
        }
        guard isRadiance,isRGBE,pos<count else{return false}
        let resStart=pos
        while pos<count && bytes[pos] != 0x0A {pos+=1}
        var resEnd=pos
        if resEnd>resStart && bytes[resEnd-1]==0x0D {resEnd-=1}
        pos+=1
        let parts=String(decoding:bytes[resStart..<resEnd],as:UTF8.self).split(separator:" ")
        guard parts.count==4,parts[0]=="-Y",parts[2]=="+X",
              let height=Int(parts[1]),let width=Int(parts[3]),
              width==texture.width,height==texture.height else{return false}

        let stripRows=min(height,512)
        let stripBytes=width*stripRows*4
        guard let staging=device.makeBuffer(length:stripBytes,options:.storageModeShared) else{throw Violation("textures")}

        let rdesc=MTLResidencySetDescriptor();rdesc.initialCapacity=1
        let set=try device.makeResidencySet(descriptor:rdesc)
        set.addAllocation(staging);set.commit()
        defer {set.removeAllAllocations();set.commit()}

        let basePtr=bytes.baseAddress!
        var scan=[UInt8](repeating:0,count:width*4)
        let out=staging.contents().bindMemory(to:UInt32.self,capacity:width*stripRows)

        return try scan.withUnsafeMutableBufferPointer { scanBuf in
          let sp=scanBuf.baseAddress!
          for stripY in stride(from:0,to:height,by:stripRows) {
            let rows=min(stripRows,height-stripY)
            for ry in 0..<rows {
              guard pos+4<=count else{return false}
              let b0=basePtr[pos],b1=basePtr[pos+1],b2=basePtr[pos+2],b3=basePtr[pos+3]
              let rowOut=out.advanced(by:ry*width)
              if b0==2 && b1==2 && (b2&0x80)==0 && ((Int(b2)<<8)|Int(b3))==width {
                pos+=4
                for ch in 0..<4 {
                  var x=0
                  let dst=sp.advanced(by:ch*width)
                  while x<width {
                    guard pos<count else{return false}
                    let code=Int(basePtr[pos]);pos+=1
                    if code>128 {
                      let run=code-128
                      guard pos<count && x+run<=width else{return false}
                      let val=Int32(basePtr[pos]);pos+=1
                      memset(dst.advanced(by:x),val,run)
                      x+=run
                    } else {
                      let run=code
                      guard run>0 && pos+run<=count && x+run<=width else{return false}
                      memcpy(dst.advanced(by:x),basePtr.advanced(by:pos),run)
                      pos+=run;x+=run
                    }
                  }
                }
                let rRow=sp,gRow=sp.advanced(by:width),bRow=sp.advanced(by:2*width),eRow=sp.advanced(by:3*width)
                for x in 0..<width {
                  rowOut[x]=rgbeToRGB9E5(rRow[x],gRow[x],bRow[x],eRow[x])
                }
              } else {
                guard pos+width*4<=count else{return false}
                for x in 0..<width {
                  let r=basePtr[pos],g=basePtr[pos+1],b=basePtr[pos+2],e=basePtr[pos+3]
                  if r==1 && g==1 && b==1 {return false}
                  pos+=4
                  rowOut[x]=rgbeToRGB9E5(r,g,b,e)
                }
              }
            }
            allocator.reset()
            command.beginCommandBuffer(allocator:allocator)
            command.useResidencySet(heapResidency)
            command.useResidencySet(set)
            guard let enc=command.makeComputeCommandEncoder() else{command.endCommandBuffer();throw Violation("textures")}
            enc.label="Materials HDR upload"
            enc.copy(sourceBuffer:staging,sourceOffset:0,sourceBytesPerRow:width*4,
                     sourceBytesPerImage:width*rows*4,sourceSize:MTLSize(width:width,height:rows,depth:1),
                     destinationTexture:texture,destinationSlice:0,destinationLevel:0,
                     destinationOrigin:MTLOrigin(x:0,y:stripY,z:0))
            if stripY+rows==height {
              enc.barrier(afterEncoderStages:.blit,beforeEncoderStages:.blit,visibilityOptions:.device)
              enc.generateMipmaps(texture:texture)
            }
            enc.endEncoding()
            command.endCommandBuffer()
            seq+=1
            let currentSeq=seq
            try withExtendedLifetime((staging,set,command,allocator)) {
              queueLock.withLock {
                queue.commit([command]);queue.signalEvent(event,value:currentSeq)
              }
              guard event.wait(untilSignaledValue:currentSeq,timeoutMS:10000) else{throw Violation("textures")}
            }
          }
          return true
        }
      }
    }
  }

  init(_ device:MTLDevice,budget:Int)throws {
    guard let manifest=Bundle.module.url(forResource:"sources",withExtension:"json",subdirectory:"Resources/Materials") else{throw Violation("textures")}
    let entries=try JSONDecoder().decode([Entry].self,from:Data(contentsOf:manifest))
    guard entries.count==47 else{throw Violation("textures")}
    let folder=manifest.deletingLastPathComponent()

    var plans=[TexturePlan]()
    plans.reserveCapacity(entries.count)
    var maxAlign=0
    for (idx,item) in entries.enumerated() {
      let url=folder.appendingPathComponent(item.file)
      let isHDR=item.file.lowercased().hasSuffix(".hdr")
      let dims=isHDR ? Self.peekHDRSize(url):Self.peekImageSize(url)
      guard let (w,h)=dims else{throw Violation("textures")}
      let fmt=Self.targetFormat(index:idx,file:item.file)
      let needsRepack=(fmt == .rg8Unorm || fmt == .r8Unorm)
      let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:fmt,width:w,height:h,mipmapped:true)
      desc.storageMode = .private
      desc.usage=needsRepack ? [.shaderRead,.shaderWrite]:.shaderRead
      let req=device.heapTextureSizeAndAlign(descriptor:desc)
      maxAlign=max(maxAlign,req.align)
      plans.append(TexturePlan(index:idx,url:url,file:item.file,width:w,height:h,
                               format:fmt,isHDR:isHDR,needsRepack:needsRepack,req:req))
    }

    let stencilDesc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:StencilAtlas.size,height:StencilAtlas.size,mipmapped:true)
    stencilDesc.storageMode = .private;stencilDesc.usage = .shaderRead
    let stencilReq=device.heapTextureSizeAndAlign(descriptor:stencilDesc)
    let muralDesc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:1280,height:2112,mipmapped:true)
    muralDesc.storageMode = .private; muralDesc.usage = .shaderRead
    let muralReq=device.heapTextureSizeAndAlign(descriptor:muralDesc)
    maxAlign=max(maxAlign,stencilReq.align,muralReq.align)

    // Allocate largest textures first inside a single untracked private MTLHeap
    // to eliminate alignment fragmentation and collapse 48 residency entries to 1.
    let ordered=plans.sorted { a,b in
      if a.req.size != b.req.size {return a.req.size>b.req.size}
      return a.index<b.index
    }
    var plannedBytes=0
    for plan in ordered {
      plannedBytes+=(plan.req.size+plan.req.align-1) & ~(plan.req.align-1)
    }
    plannedBytes+=(stencilReq.size+stencilReq.align-1) & ~(stencilReq.align-1)
    plannedBytes+=(muralReq.size+muralReq.align-1) & ~(muralReq.align-1)
    plannedBytes+=maxAlign
    guard plannedBytes<=budget else{throw Violation("capacity")}

    let hd=MTLHeapDescriptor()
    hd.size=plannedBytes;hd.storageMode = .private;hd.hazardTrackingMode = .untracked;hd.type = .automatic
    guard let materialHeap=device.makeHeap(descriptor:hd) else{throw Violation("textures")}
    materialHeap.label="FeliCity / materials"

    var initialMaps=[MTLTexture?](repeating:nil,count:entries.count)
    for plan in ordered {
      let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:plan.format,width:plan.width,height:plan.height,mipmapped:true)
      desc.storageMode = .private
      desc.usage=plan.needsRepack ? [.shaderRead,.shaderWrite]:.shaderRead
      guard let tex=materialHeap.makeTexture(descriptor:desc) else{throw Violation("textures")}
      tex.label=plan.file
      initialMaps[plan.index]=tex
    }
    var maps=[MTLTexture]()
    maps.reserveCapacity(entries.count)
    for t in initialMaps {
      guard let tex=t else{throw Violation("textures")}
      maps.append(tex)
    }

    let rdesc=MTLResidencySetDescriptor();rdesc.label="FeliCity / materials";rdesc.initialCapacity=1
    let set=try device.makeResidencySet(descriptor:rdesc)
    set.addAllocation(materialHeap);set.commit()

    guard let sharedQueue=device.makeMTL4CommandQueue() else{throw Violation("textures")}

    // Tiny GPU channel-repack kernel avoids allocating 16 MiB CPU readback
    // scratch buffers per worker when converting bgra8Unorm -> rg8Unorm/r8Unorm.
    let repackLib=try device.makeLibrary(source:Self.repackSource,options:nil)
    guard let repackFn=repackLib.makeFunction(name:"repackTex") else{throw Violation("textures")}
    let repackPSO=try device.makeComputePipelineState(function:repackFn)

    let hdrPlans=ordered.filter{$0.isHDR}
    let stdPlans=ordered.filter{!$0.isHDR}
    let state=LoadState(heap:materialHeap,residency:set,queue:sharedQueue,repackPSO:repackPSO,maps:maps)
    let workerCount=max(4,min(7,ProcessInfo.processInfo.activeProcessorCount/2))
    let gpu=device

    DispatchQueue.concurrentPerform(iterations:workerCount) { worker in
      autoreleasepool {
        guard let command=gpu.makeCommandBuffer(),
              let allocator=gpu.makeCommandAllocator(),
              let event=gpu.makeSharedEvent() else{
          state.lock.withLock{if state.failure==nil {state.failure=Violation("textures")}}
          return
        }
        let tableDesc=MTL4ArgumentTableDescriptor()
        tableDesc.maxTextureBindCount=2;tableDesc.initializeBindings=true
        guard let table=try? gpu.makeArgumentTable(descriptor:tableDesc) else{
          state.lock.withLock{if state.failure==nil {state.failure=Violation("textures")}}
          return
        }
        let wdesc=MTLResidencySetDescriptor();wdesc.initialCapacity=2
        guard let wset=try? gpu.makeResidencySet(descriptor:wdesc) else{
          state.lock.withLock{if state.failure==nil {state.failure=Violation("textures")}}
          return
        }
        defer {wset.removeAllAllocations();wset.commit()}

        let loader=MTKTextureLoader(device:gpu)
        let options:[MTKTextureLoader.Option:Any]=[
          .generateMipmaps:false,.SRGB:false,
          .textureUsage:MTLTextureUsage.shaderRead.rawValue,
          .textureStorageMode:MTLStorageMode.private.rawValue
        ]
        var seq:UInt64=0

        if worker==0 {
          for plan in hdrPlans {
            if state.lock.withLock({state.failure != nil}) {return}
            do {
              let dst=state.maps[plan.index]
              let ok=try Self.uploadRadianceHDR(gpu,url:plan.url,into:dst,queue:state.queue,queueLock:state.queueLock,
                                                heapResidency:state.residency,command:command,allocator:allocator,event:event,seq:&seq)
              if !ok {throw Violation("textures")}
            } catch {
              state.lock.withLock{if state.failure==nil {state.failure=error}}
              return
            }
          }
          if state.lock.withLock({state.failure != nil}) {return}
          do {
            let made=try StencilAtlas.make(gpu,into:state.heap,queue:state.queue,queueLock:state.queueLock,heapResidency:state.residency)
            state.lock.withLock{state.stencil=made}
          } catch {
            state.lock.withLock{if state.failure==nil {state.failure=error}}
            return
          }
        }

        while true {
          let job:Int?=state.lock.withLock {
            if state.failure != nil || state.nextJob>=stdPlans.count {return nil}
            let cur=state.nextJob
            state.nextJob+=1
            return cur
          }
          guard let job else{break}
          let plan=stdPlans[job]
          do {
            try autoreleasepool {
              let dst=state.maps[plan.index]
              let src=try loader.newTexture(URL:plan.url,options:options)
              wset.addAllocation(src);wset.commit()
              allocator.reset()
              command.beginCommandBuffer(allocator:allocator)
              command.useResidencySet(state.residency)
              command.useResidencySet(wset)
              guard let enc=command.makeComputeCommandEncoder() else{
                command.endCommandBuffer()
                wset.removeAllocation(src);wset.commit()
                throw Violation("textures")
              }
              enc.label=src.pixelFormat==dst.pixelFormat ? "Materials copy":"Materials repack"
              if src.pixelFormat==dst.pixelFormat {
                enc.copy(sourceTexture:src,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),
                         sourceSize:MTLSize(width:plan.width,height:plan.height,depth:1),
                         destinationTexture:dst,destinationSlice:0,destinationLevel:0,destinationOrigin:MTLOrigin())
                enc.barrier(afterEncoderStages:.blit,beforeEncoderStages:.blit,visibilityOptions:.device)
              } else {
                table.setTexture(src.gpuResourceID,index:0)
                table.setTexture(dst.gpuResourceID,index:1)
                enc.setArgumentTable(table)
                enc.setComputePipelineState(state.repackPSO)
                enc.dispatchThreads(threadsPerGrid:MTLSize(width:plan.width,height:plan.height,depth:1),
                                    threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
                enc.barrier(afterEncoderStages:.dispatch,beforeEncoderStages:.blit,visibilityOptions:.device)
              }
              enc.generateMipmaps(texture:dst)
              enc.endEncoding()
              command.endCommandBuffer()
              seq+=1
              let currentSeq=seq
              try withExtendedLifetime((src,command,allocator,table)) {
                state.queueLock.withLock {
                  state.queue.commit([command]);state.queue.signalEvent(event,value:currentSeq)
                }
                guard event.wait(untilSignaledValue:currentSeq,timeoutMS:10000) else{throw Violation("textures")}
              }
              wset.removeAllocation(src);wset.commit()
            }
          } catch {
            state.lock.withLock{if state.failure==nil {state.failure=error}}
            return
          }
        }
      }
    }
    if let failure=state.failure {throw failure}

    guard let finalStencil=state.stencil else{throw Violation("textures")}
    guard let mural=materialHeap.makeTexture(descriptor:muralDesc) else{throw Violation("textures")}
    try Self.uploadMurals(device,mural,sharedQueue,set)
    murals=mural
    heap=materialHeap
    textures=maps
    stencil=finalStencil
    bytes=materialHeap.size
    residency=set
  }
}

extension Materials {
  /// The four vector originals are baked into a single opaque R8 atlas.
  /// Upload once with the same private heap as the other world materials.
  private static func uploadMurals(_ gpu:MTLDevice,_ target:MTLTexture,_ queue:MTL4CommandQueue,
                                   _ residency:MTLResidencySet)throws {
    let w=target.width,h=target.height
    guard let url=Bundle.module.url(forResource:"HistoryMurals",withExtension:"png",subdirectory:"Resources"),
          let src=CGImageSourceCreateWithURL(url as CFURL,nil),
          let image=CGImageSourceCreateImageAtIndex(src,0,nil),image.width==w,image.height==h,
          let pixels=gpu.makeBuffer(length:w*h,options:.storageModeShared),
          let ctx=CGContext(data:pixels.contents(),width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
          let allocator=gpu.makeCommandAllocator(),let cmd=gpu.makeCommandBuffer(),
          let done=gpu.makeSharedEvent() else {throw Violation("textures")}
    ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
    let temporary=try gpu.makeResidencySet(descriptor:MTLResidencySetDescriptor())
    temporary.addAllocation(pixels);temporary.commit()
    cmd.beginCommandBuffer(allocator:allocator)
    cmd.useResidencySet(residency);cmd.useResidencySet(temporary)
    guard let enc=cmd.makeComputeCommandEncoder() else {cmd.endCommandBuffer();throw Violation("textures")}
    enc.label="Memorial wall plates"
    enc.copy(sourceBuffer:pixels,sourceOffset:0,sourceBytesPerRow:w,sourceBytesPerImage:w*h,
             sourceSize:MTLSize(width:w,height:h,depth:1),destinationTexture:target,destinationSlice:0,
             destinationLevel:0,destinationOrigin:MTLOrigin())
    enc.generateMipmaps(texture:target)
    enc.endEncoding();cmd.endCommandBuffer()
    try withExtendedLifetime((pixels,allocator,temporary,cmd)) {
      queue.commit([cmd]);queue.signalEvent(done,value:1)
      guard done.wait(untilSignaledValue:1,timeoutMS:10000) else {throw Violation("textures")}
    }
  }
}
