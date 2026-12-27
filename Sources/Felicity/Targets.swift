import Foundation
import Metal
import MetalFX
import FelicityContracts

enum Upscale:String,CaseIterable,Sendable {case temporal,spatial,native}
/// MetalFX reports magnification (output / input). Query limits in those
/// units, then round each source extent within the device's integer bounds.
struct RenderExtent:Equatable {
  let width,height:Int
  init(width w:Int,height h:Int,mode:Upscale,low:Bool,minimum:Double,maximum:Double)throws {
    guard (1...8192).contains(w),(1...8192).contains(h) else{throw Violation("capacity")}
    if mode == .native {width=w;height=h;return}
    // Limit shaded pixels, not the viewport or scene detail. A very wide or
    // portrait display has the same bounded HDR/depth/velocity working set
    // as a 16:9 display, subject to the actual MetalFX hardware limits.
    let quality:Double=low ? 0.40:(w>=3400 ? 0.50:w>=2200 ? 0.56:0.65)
    let budget=low ? 1536*864:1920*1080
    let desired=min(quality,sqrt(Double(budget)/Double(w*h)))
    let lo=mode == .temporal ? minimum:1.0,hi=mode == .temporal ? maximum:2.0
    guard lo.isFinite,hi.isFinite,lo>=1,hi>=lo else{throw Violation("metalFXSetup")}
    func extent(_ pixels:Int)throws->Int {
      let n=Double(pixels)
      let least=max(1,Int(ceil(n/hi))),most=Int(floor(n/lo))
      guard least<=most else{throw Violation("metalFXSetup")}
      return min(most,max(least,Int((n*desired).rounded())))
    }
    width=try extent(w);height=try extent(h)
  }
}
final class Targets {
  let width,height,outputW,outputH:Int
  let heap:MTLHeap
  let residency:MTLResidencySet
  let residentIDs:[ObjectIdentifier]
  let color,depth,motion,output,shadow,blockShadow,streetShadow,trafficShadow,hierarchy:MTLTexture
  let tileColor,tileDepth,tileMotion:MTLTexture
  private(set) var ghost,ghostDepth,baseline:MTLTexture?
  private var maskUntil:Double=0,blendUntil:Double=0
  private let reserve:Int
  private let device:MTLDevice
  let scalerFence:MTLFence?
  var temporal:MTL4FXTemporalScaler?
  var spatial:MTL4FXSpatialScaler?
  var kind:Upscale
  let requested:Upscale
  let low:Bool
  init(_ d:MTLDevice,compiler:MTL4Compiler,w:Int,h:Int,mode:Upscale,cap:Int,low:Bool)throws{
    device=d;requested=mode;kind=mode;self.low=low
    let source=try RenderExtent(width:w,height:h,mode:mode,low:low,
      minimum:Double(MTLFXTemporalScalerDescriptor.supportedInputContentMinScale(device:d)),
      maximum:Double(MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device:d)))
    outputW=w;outputH=h;width=source.width;height=source.height
    guard w*h*48<cap else{throw Violation("capacity")}
    if mode == .temporal && MTLFXTemporalScalerDescriptor.supportsDevice(d){
      let desc=MTLFXTemporalScalerDescriptor()
      desc.inputWidth=width;desc.inputHeight=height;desc.outputWidth=w;desc.outputHeight=h
      desc.colorTextureFormat = .rgba16Float;desc.depthTextureFormat = .depth32Float
      desc.outputTextureFormat = .rgba16Float;desc.motionTextureFormat = .rg16Float
      desc.isAutoExposureEnabled=true
      desc.isOutputResolutionMotionVectorsEnabled=false
      desc.isJitteredMotionVectorsEnabled=false
      temporal=desc.makeTemporalScaler(device:d,compiler:compiler)
      guard let fx=temporal,fx.inputWidth==width,fx.inputHeight==height,
            fx.outputWidth==w,fx.outputHeight==h else{throw Violation("metalFXSetup")}
      fx.inputContentWidth=width;fx.inputContentHeight=height
    }
    if mode == .spatial && MTLFXSpatialScalerDescriptor.supportsDevice(d) {
      let desc=MTLFXSpatialScalerDescriptor()
      desc.inputWidth=width;desc.inputHeight=height;desc.outputWidth=w;desc.outputHeight=h
      desc.colorTextureFormat = .rgba16Float;desc.outputTextureFormat = .rgba16Float
      desc.colorProcessingMode = .linear
      spatial=desc.makeSpatialScaler(device:d,compiler:compiler)
    }
    kind=temporal != nil ? .temporal:(spatial != nil ? .spatial:.native)
    guard kind==mode else{throw Violation("metalFXSetup")}
    if kind == .native {
      scalerFence=nil
    }else{
      guard let fence=d.makeFence() else{throw Violation("gpu")}
      fence.label="HDR / MetalFX / presentation"
      scalerFence=fence
      temporal?.fence=fence
      spatial?.fence=fence
    }
    func descriptor(_ format:MTLPixelFormat,_ x:Int,_ y:Int,_ usage:MTLTextureUsage)->MTLTextureDescriptor {
      let t=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:x,height:y,mipmapped:false)
      t.storageMode = .private;t.usage=usage;return t
    }
    let colorUse=temporal?.colorTextureUsage ?? spatial?.colorTextureUsage ?? []
    let outUse=temporal?.outputTextureUsage ?? spatial?.outputTextureUsage ?? []
    let hdr=descriptor(.rgba16Float,width,height,colorUse.union([.renderTarget,.shaderRead]))
    let z=descriptor(.depth32Float,width,height,(temporal?.depthTextureUsage ?? []).union([.renderTarget,.shaderRead]))
    let vel=descriptor(.rg16Float,width,height,(temporal?.motionTextureUsage ?? []).union([.renderTarget]))
    let result=descriptor(.rgba16Float,mode == .native ? 1:w,mode == .native ? 1:h,outUse.union([.shaderRead,.shaderWrite,.renderTarget]))
    let shadowDim=low ? 2048:4096
    let sun=descriptor(.depth32Float,shadowDim,shadowDim,[.renderTarget,.shaderRead])
    let detailDim=low ? 1024:2048
    let detail=descriptor(.depth32Float,detailDim,detailDim,[.renderTarget,.shaderRead])
    let hz=descriptor(.r32Float,(width+15)/16,(height+15)/16,[.shaderRead,.shaderWrite])
    if temporal==nil {vel.storageMode = .memoryless}
    let before=descriptor(.rgba16Float,kind == .native ? width:w,kind == .native ? height:h,[.shaderRead])
    let translucent=descriptor(.rgba8Unorm,w,h,[.renderTarget,.shaderRead])
    let maximum=d.heapTextureSizeAndAlign(descriptor:translucent).size+d.heapTextureSizeAndAlign(descriptor:before).size
    reserve=maximum
    var bytes=0
    var maxAlign=1
    let allocs=[hdr,z,vel,sun,detail,detail,detail,hz,result].filter{$0.storageMode != .memoryless}
    let reqs=allocs.map{d.heapTextureSizeAndAlign(descriptor:$0)}.sorted{$0.align>$1.align}
    for req in reqs {
      let mask=req.align-1
      bytes=(bytes+mask) & ~mask
      bytes+=req.size
      if req.align>maxAlign {maxAlign=req.align}
    }
    if maxAlign>1 {bytes=(bytes+maxAlign-1) & ~(maxAlign-1)}
    guard bytes+maximum<cap else{throw Violation("capacity")}
    // Keep trafficShadow and output disjoint in the untracked automatic heap:
    // separating them avoids depth32Float <-> rgba16Float lossless-compression
    // metadata races and .resourceAlias cache flushes, and lets frame N+1's
    // local shadow pass overlap with frame N's MetalFX + Presentation passes.
    let hd=MTLHeapDescriptor();hd.size=bytes;hd.storageMode = .private;hd.hazardTrackingMode = .untracked;hd.type = .automatic
    guard let heap=d.makeHeap(descriptor:hd),let c=heap.makeTexture(descriptor:hdr),
      let dep=heap.makeTexture(descriptor:z),
      let m=vel.storageMode == .memoryless ? d.makeTexture(descriptor:vel):heap.makeTexture(descriptor:vel),
      let o=heap.makeTexture(descriptor:result),
      let shadow=heap.makeTexture(descriptor:sun),
      let block=heap.makeTexture(descriptor:detail),
      let street=heap.makeTexture(descriptor:detail),
      let local=heap.makeTexture(descriptor:detail),
      let hi=heap.makeTexture(descriptor:hz) else {throw Violation("capacity")}
    trafficShadow=local;blockShadow=block;streetShadow=street
    block.label="Block sunlight";street.label="Street sunlight";local.label="Moving shadows"
    self.heap=heap;color=c;depth=dep;motion=m;output=o;self.shadow=shadow;hierarchy=hi
    let samples=MetalProgram.worldSamples(d)
    func tile(_ resolved:MTLTexture)throws->MTLTexture {
      if samples==1 {return resolved}
      let spec=descriptor(resolved.pixelFormat,resolved.width,resolved.height,.renderTarget)
      spec.textureType = .type2DMultisample;spec.sampleCount=samples;spec.storageMode = .memoryless
      guard let texture=d.makeTexture(descriptor:spec) else{throw Violation("capacity")}
      return texture
    }
    tileColor=try tile(c);tileDepth=try tile(dep);tileMotion=try tile(m)
    heap.label="FeliCity / private targets";shadow.label="Valley sunlight";depth.label="Reversed Z";hierarchy.label="Hi-Z / 16"
    let rd=MTLResidencySetDescriptor();rd.label="FeliCity / targets";rd.initialCapacity=1
    let set=try d.makeResidencySet(descriptor:rd)
    set.addAllocation(heap)
    set.commit()
    set.requestResidency()
    residency=set
    residentIDs=[ObjectIdentifier(heap),ObjectIdentifier(c),ObjectIdentifier(dep),ObjectIdentifier(m),ObjectIdentifier(o),
                 ObjectIdentifier(shadow),ObjectIdentifier(block),ObjectIdentifier(street),ObjectIdentifier(local),ObjectIdentifier(hi)]
  }
  deinit {residency.endResidency()}
  func worldPass(_ pass:MTL4RenderPassDescriptor,flight:MetalFlight)->DrawPass? {
    let hdr=pass.colorAttachments[0]!,velocity=pass.colorAttachments[1]!,z=pass.depthAttachment!
    let msaa=tileColor.sampleCount>1
    hdr.texture=tileColor;velocity.texture=tileMotion;z.texture=tileDepth
    hdr.storeAction=msaa ? .multisampleResolve:.store
    z.storeAction=hdr.storeAction
    velocity.storeAction=temporal==nil ? .dontCare:hdr.storeAction
    if msaa {
      hdr.resolveTexture=color;z.resolveTexture=depth
      // Reversed Z: retain the nearest covered sample for reprojection.
      z.depthResolveFilter = .max
      if temporal != nil {velocity.resolveTexture=motion}
    }
    defer {
      hdr.texture=nil;velocity.texture=nil;z.texture=nil
      hdr.resolveTexture=nil;velocity.resolveTexture=nil;z.resolveTexture=nil
    }
    return flight.pass(pass)
  }
  /// Verify the actual scaler input and its backing textures after encode.
  var reconstructing:Bool {
    guard let fx=temporal else{return false}
    return width<outputW && height<outputH && color.width==width && color.height==height
      && fx.inputContentWidth==width && fx.inputContentHeight==height
      && output.width==outputW && output.height==outputH
  }
  /// Only edited frames need an RGBA selection buffer. A full-resolution
  /// half-float reference exists only during a continuous road transition.
  /// At 5K avoiding these two allocations saves about 169 MiB between edits.
  var editBytes:Int {(ghost?.allocatedSize ?? 0)+(baseline?.allocatedSize ?? 0)}
  var editBudget:Int {reserve}
  func editSurfaces(mask:Bool,blend:Bool,time:Double)throws {
    func texture(_ format:MTLPixelFormat,_ w:Int,_ h:Int,_ usage:MTLTextureUsage,_ transient:Bool=false)throws->MTLTexture{
      let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
      spec.storageMode=transient ? .memoryless:.private;spec.usage=usage
      guard let t=device.makeTexture(descriptor:spec) else{throw Violation("capacity")}
      return t
    }
    if mask {
      if ghost==nil {ghost=try texture(.rgba8Unorm,outputW,outputH,[.renderTarget,.shaderRead])}
      if ghostDepth==nil {ghostDepth=try texture(.depth32Float,outputW,outputH,.renderTarget,true)}
      maskUntil=time+0.31
    }else if time>=maskUntil {ghost=nil;ghostDepth=nil}
    if blend {
      if baseline==nil {
        let src=kind == .native ? color:output
        baseline=try texture(.rgba16Float,src.width,src.height,.shaderRead)
      }
      blendUntil=time+0.35
    }else if time>=blendUntil {baseline=nil}
  }
  func upscale(_ cb:MTL4CommandBuffer,jitter:V2,reset:Bool)->MTLTexture {
    if let t=temporal {
      t.colorTexture=color;t.depthTexture=depth;t.motionTexture=motion;t.outputTexture=output
      t.motionVectorScaleX=1;t.motionVectorScaleY=1;t.isDepthReversed=true
      t.jitterOffsetX=jitter.x;t.jitterOffsetY=jitter.y;t.reset=reset
      t.encode(commandBuffer:cb);return output
    }else if let s=spatial {
      s.colorTexture=color;s.outputTexture=output;s.encode(commandBuffer:cb);return output
    }
    return color
  }
}
/// All buffers are immutable after publication. GPU submissions retain their own generations.
final class BufferedScene:@unchecked Sendable {
  let terrain,verts,batches,forest,lamps,treeMask:MTLBuffer
  let rockCuts,spanDecks:MTLBuffer?
  let coating:MTLBuffer
  let painting:SurfaceAtlas
  let leaves:[Int:Range<Int>]
  let urban:UrbanBuffers
  let regionalAtlas:MTLBuffer
  let datum:SurveySheet
  let patches:SurveyPatches
  var flooded:[Bool] {patches.wet}
  let overlays:[Int:[Float]]
  let trees,commands,vertices,bytes:Int
  let residency:MTLResidencySet
  let residentIDs:[ObjectIdentifier]
  init(_ d:MTLDevice,_ g:Geometry,budget:Int,reusing old:BufferedScene?=nil)throws {
    func buffer<T>(_ items:[T])throws->MTLBuffer {
      guard let buf=d.makeBuffer(length:max(32,items.count*MemoryLayout<T>.stride),options:.storageModeShared) else{throw Violation("capacity")}
      buf.put(items);return buf
    }
    let cells=LightCensus.clusters(g.lamps,shelters:g.roadside.stops)
    let need=(g.rockCuts.count+cells.count)*16+g.floor.count*4+g.verts.count*16+g.batches.count*32+g.forest.count*16+g.cityMesh.memory+g.treeMask.count*4
    painting=g.floor.region.surface
    guard need+g.moving.dynamic.count*16+painting.gpuBytes<=budget else{throw Violation("capacity")}
    if let old,painting==old.painting {coating=old.coating}
    else {coating=try painting.upload(d)}
    spanDecks=g.moving.dynamic.isEmpty ? nil:try buffer(g.moving.dynamic)
    leaves=g.moving.ranges
    urban=try UrbanBuffers(d,g.cityMesh)
    datum=g.floor.region.sheet
    overlays=g.floor.region.detail
    regionalAtlas=try datum.heights.shared(d)
    if let old,old.datum === datum,old.overlays==overlays {
      patches=old.patches
    }else{
      patches=try SurveyPatches(d,sheet:datum,edits:overlays)
    }
    lamps=try buffer(cells);treeMask=try buffer(g.treeMask)
    rockCuts=g.rockCuts.isEmpty ? nil:try buffer(g.rockCuts)
    terrain=try buffer(g.floor.heights);verts=try g.verts.shared(d);batches=try buffer(g.batches);forest=try g.forest.shared(d)
    trees=g.forest.count;commands=g.batches.count;vertices=g.verts.count
    var meshes=0,land=0,water=0
    for batch in g.batches {
      if batch.args.z==0 {meshes+=1}
      else if batch.args.w==1 {water+=1}
      else {land+=1}
    }
    guard land<=FrameSlot.tileCount,water<=FrameSlot.tileCount,meshes<=FrameSlot.maxCommands else{throw Violation("capacity")}
    let scene=treeMask.allocatedSize+lamps.allocatedSize+terrain.allocatedSize+verts.allocatedSize+batches.allocatedSize+forest.allocatedSize
    bytes=coating.allocatedSize+scene+urban.bytes+(spanDecks?.allocatedSize ?? 0)+regionalAtlas.allocatedSize+patches.storage.allocatedSize+(rockCuts?.allocatedSize ?? 0)
    var allocs:[MTLAllocation]=[coating,terrain,verts,batches,forest,lamps,treeMask,regionalAtlas,patches.storage,
                                urban.stock,urban.spans,urban.bands,urban.poles,urban.sites,urban.library]
    if let rockCuts {allocs.append(rockCuts)}
    if let spanDecks {allocs.append(spanDecks)}
    let rd=MTLResidencySetDescriptor();rd.label="FeliCity / scene";rd.initialCapacity=allocs.count
    let set=try d.makeResidencySet(descriptor:rd)
    for a in allocs {set.addAllocation(a)}
    set.commit()
    set.requestResidency()
    residency=set
    residentIDs=allocs.map(ObjectIdentifier.init)
  }
  deinit {residency.endResidency()}
}
final class ResidencyHandle:@unchecked Sendable {
  let set:MTLResidencySet
  init(_ set:MTLResidencySet) {
    self.set=set
    set.requestResidency()
  }
  deinit {set.endResidency()}
}
final class FrameSlot {
  let fire=FireFrame()
  let canopy:CanopyFrame
  var lightTable:MTLBuffer?
  weak var boundField:MTLTexture?
  let waves:MTLTexture
  let pavement:PavementLights
  let region:RegionalFrame
  let landscape:MTLIndirectCommandBuffer
  let landscapeTable:MTLBuffer
  let visibleBatches,range,vehicles,signals:MTLBuffer
  var motors,joints:MTLBuffer
  var maritime,wake:MTLBuffer?
  var hulls=0
  let flight:MetalFlight
  let residencyHandle:ResidencyHandle
  var residency:MTLResidencySet {residencyHandle.set}
  let fixedIDs:[ObjectIdentifier]
  let localShadowPass=MTL4RenderPassDescriptor()
  let dirShadowPass=MTL4RenderPassDescriptor()
  let mainPass=MTL4RenderPassDescriptor()
  let postPass=MTL4RenderPassDescriptor()
  private var dynLightTable,dynMotors,dynJoints,dynElev,dynWater,dynMaritime,dynWake,dynFireGround,dynFireGear,dynFireEmit,dynConstExtra,dynHarborModels:MTLBuffer?
  private weak var cachedTargets:Targets?
  private weak var cachedScene:BufferedScene?
  let ready=DispatchSemaphore(value:1)
  static let maxCommands=16_384
  static let tileCount=1_024
  // compactSplit writes only the three counts. Leave each indexed argument
  // block on a 16-byte boundary, following the mesh arguments.
  static let landOffset=16,waterOffset=48
  func resetDrawCounts()->(visible:Int,wet:Bool) {
    let counts=range.contents().assumingMemoryBound(to:UInt32.self)
    let land=Self.landOffset/4+1,water=Self.waterOffset/4+1
    let result=(Int(counts[1]+counts[land]+counts[water]),counts[water] != 0)
    counts[1]=0;counts[land]=0;counts[water]=0
    return result
  }
  init(_ d:MTLDevice)throws {
    flight=try MetalFlight(d)
    canopy=try CanopyFrame(d)
    region=try RegionalFrame(d)
    waves=try RippleSpectrum.texture(d)
    pavement=try PavementLights(d)
    // Allocate per frame so no CPU or GPU update can race a pending draw.
    let icb=MTLIndirectCommandBufferDescriptor()
    icb.commandTypes=[.draw,.drawIndexed]
    icb.inheritPipelineState=true;icb.inheritBuffers=true
    let encoder=try GPU.library(d).arguments("emitLandscape",at:0)
    guard let commands=d.makeIndirectCommandBuffer(descriptor:icb,maxCommandCount:3,options:[]),
          let table=d.makeBuffer(length:encoder.encodedLength,options:.storageModeShared) else{throw Violation("capacity")}
    commands.label="Civil works • ground • water"
    encoder.setArgumentBuffer(table,offset:0)
    encoder.setIndirectCommandBuffer(commands,index:0)
    landscape=commands;landscapeTable=table
    // uint2 ranges for visible mesh instances follow two lists of tile IDs.
    let entries=Self.tileCount*2+Self.maxCommands
    guard let visible=d.makeBuffer(length:entries*MemoryLayout<SIMD2<UInt32>>.stride,options:.storageModePrivate),
      let range=d.makeBuffer(length:80,options:.storageModeShared),
      let heads=d.makeBuffer(length:32*TrafficHardware.maxCount,options:.storageModeShared),
      let models=d.makeBuffer(length:32*Traffic.cap,options:.storageModeShared),
      let walkers=d.makeBuffer(length:WalkPose.rows*16*64,options:.storageModeShared),
      let poses=d.makeBuffer(length:MemoryLayout<AutoInstance>.stride*Traffic.cap,options:.storageModeShared) else {throw Violation("capacity")}
    range.contents().initializeMemory(as:UInt32.self,repeating:0,count:20)
    range.contents().storeBytes(of:MTLDrawPrimitivesIndirectArguments(vertexCount:UInt32(Batch.vertexCount),
        instanceCount:0,vertexStart:0,baseInstance:UInt32(Self.tileCount*2+2)),as:MTLDrawPrimitivesIndirectArguments.self)
    for (offset,base) in [(Self.landOffset,1),(Self.waterOffset,1+Self.tileCount)] {
      let block=range.contents().advanced(by:offset)
      block.storeBytes(of:MTLDrawIndexedPrimitivesIndirectArguments(indexCount:1536,instanceCount:0,
                       indexStart:0,baseVertex:0,baseInstance:UInt32(base)),as:MTLDrawIndexedPrimitivesIndirectArguments.self)
    }
    vehicles=models;motors=poses;joints=walkers;signals=heads;visibleBatches=visible;self.range=range
    let fixed:[MTLAllocation]=[commands,table,visible,range,models,heads,waves,canopy.buffer,pavement.buffer,region.commands]+flight.constantBuffers
    let rd=MTLResidencySetDescriptor();rd.label="FeliCity / slot";rd.initialCapacity=32
    let set=try d.makeResidencySet(descriptor:rd)
    for a in fixed {set.addAllocation(a)}
    set.commit()
    residencyHandle=ResidencyHandle(set)
    fixedIDs=fixed.map(ObjectIdentifier.init)
    localShadowPass.depthAttachment.loadAction = .clear;localShadowPass.depthAttachment.clearDepth=0;localShadowPass.depthAttachment.storeAction = .store
    dirShadowPass.depthAttachment.loadAction = .clear;dirShadowPass.depthAttachment.clearDepth=0;dirShadowPass.depthAttachment.storeAction = .store
    mainPass.colorAttachments[0].loadAction = .dontCare;mainPass.colorAttachments[0].storeAction = .store
    mainPass.colorAttachments[1].loadAction = .dontCare
    mainPass.depthAttachment.loadAction = .clear;mainPass.depthAttachment.clearDepth=0;mainPass.depthAttachment.storeAction = .store
    postPass.colorAttachments[0].loadAction = .dontCare;postPass.colorAttachments[0].storeAction = .store
  }
  func syncResidency(staticIDs:[ObjectIdentifier],targets:Targets,scene:BufferedScene,harborModels:MTLBuffer?=nil) {
    let constExtra:MTLBuffer?=flight.constantBuffers.count>1 ? flight.constantBuffers[1]:nil
    let dynChanged =
      dynLightTable !== lightTable ||
      dynMotors !== motors ||
      dynJoints !== joints ||
      dynElev !== region.elevations.storage ||
      dynWater !== region.water.storage ||
      dynMaritime !== maritime ||
      dynWake !== wake ||
      dynFireGround !== fire.ground ||
      dynFireGear !== fire.appliance ||
      dynFireEmit !== fire.emitters ||
      dynConstExtra !== constExtra ||
      dynHarborModels !== harborModels
    if !dynChanged && cachedTargets===targets && cachedScene===scene {return}
    if dynChanged {
      func swap<A:MTLAllocation>(_ old:inout A?,_ new:A?) {
        guard old !== new else{return}
        if let prev=old {residency.removeAllocation(prev)}
        if let next=new {residency.addAllocation(next)}
        old=new
      }
      swap(&dynLightTable,lightTable)
      swap(&dynMotors,motors)
      swap(&dynJoints,joints)
      swap(&dynElev,region.elevations.storage)
      swap(&dynWater,region.water.storage)
      swap(&dynMaritime,maritime)
      swap(&dynWake,wake)
      swap(&dynFireGround,fire.ground)
      swap(&dynFireGear,fire.appliance)
      swap(&dynFireEmit,fire.emitters)
      swap(&dynConstExtra,constExtra)
      swap(&dynHarborModels,harborModels)
      residency.commit()
    }
    cachedTargets=targets;cachedScene=scene
    var ids=Set<ObjectIdentifier>(minimumCapacity:staticIDs.count+fixedIDs.count+targets.residentIDs.count+scene.residentIDs.count+16)
    for id in staticIDs {ids.insert(id)}
    for id in fixedIDs {ids.insert(id)}
    for id in targets.residentIDs {ids.insert(id)}
    for id in scene.residentIDs {ids.insert(id)}
    if let b=dynLightTable {ids.insert(ObjectIdentifier(b))}
    if let b=dynMotors {ids.insert(ObjectIdentifier(b))}
    if let b=dynJoints {ids.insert(ObjectIdentifier(b))}
    if let b=dynElev {ids.insert(ObjectIdentifier(b))}
    if let b=dynWater {ids.insert(ObjectIdentifier(b))}
    if let b=dynMaritime {ids.insert(ObjectIdentifier(b))}
    if let b=dynWake {ids.insert(ObjectIdentifier(b))}
    if let b=dynFireGround {ids.insert(ObjectIdentifier(b))}
    if let b=dynFireGear {ids.insert(ObjectIdentifier(b))}
    if let b=dynFireEmit {ids.insert(ObjectIdentifier(b))}
    if let b=dynConstExtra {ids.insert(ObjectIdentifier(b))}
    if let b=dynHarborModels {ids.insert(ObjectIdentifier(b))}
    flight.setPersistent(ids)
  }
}
