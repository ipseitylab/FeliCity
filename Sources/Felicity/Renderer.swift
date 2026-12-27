import AppKit
import MetalKit
import MetalFX
import os
import simd
import FelicityContracts

struct PresentationData {
  var view:V4
  var sampling:V4 = .zero // source UV jitter, subpixel edge weight, reserved
}

/// Track the scale of motion between submitted views. A sudden jump can
/// leave stale silhouettes on the first frame even when the endpoints
/// still overlap enough for ordinary, continuous reprojection.
struct ProjectionMotion {
  let step:Float
  init(_ camera:Camera,from old:Camera?) {
    guard let old,camera != old else{step=0;return}
    let scale=max(8,min(camera.range,old.range))
    let span=2*tan(min(camera.fov,old.fov) * .pi/360)
    // A dolly changes magnification by the same ratio at any focal
    // length. Only lateral travel is amplified by a narrow field of view.
    let shift=(camera.eye-old.eye)/scale
    let depth=dot(shift,camera.forward)
    let lateral=length(shift-camera.forward*depth)
    let rotation=max(distance(camera.forward,old.forward),distance(camera.right,old.right))
    step=hypot(depth,lateral/span)+rotation/span+abs(camera.fov-old.fov)/min(camera.fov,old.fov)
  }
  func jumps(after prior:ProjectionMotion?)->Bool {
    step>0.08 && step>5*(prior?.step ?? 0)
  }
}

struct FrameData {
  // Culling uses world coordinates. History projects positions expressed
  // relative to the current eye, including the previous eye's displacement.
  var vp,previous,light,localLight:simd_float4x4
  var eyeTime,sun,size,flags,season:V4
  var focalPoint:V4 = .zero
  var current:V4 = .zero
  var weather:V4 = .zero
  var windSnow:V4 = .zero
  var foliage:V4 = V4(1,0,0,0)
  var district:V4 = .zero
  var trafficDelta:Float=0
  var englishSigns:Float=0
  var atmosphere=V4(1,1,0,0)
  var groundScale=V4(1,1,0,0)
  var blockLight=matrix_identity_float4x4,streetLight=matrix_identity_float4x4
  /// Metres per texel, from the widest static map to the moving casters.
  var shadowStep:V4 = .zero
  /// Inverse half-width and zoom weight for each cached inner cascade.
  var shadowBlend:V4 = .zero
  /// True when every uniform-gated dynamic shading branch (contours, water ice,
  /// wildfire, rain wetness, snow pack, night lamps, and service overlay) is
  /// provably inactive, so the `allowDynamic = false` clear-day pipelines match
  /// the full pipelines identically.
  var clearDay:Bool {
    flags.y<=0 && windSnow.w<=0.02 && foliage.w<=0 && weather.x<=0 && sun.w<=0.003 && windSnow.z<=0.003 && season.x>=0.99 && district.w<=0.5
  }
}

/// Anchor shadow maps to whole light-space texels. A sub-texel camera
/// translation must not change the samples under parked cars and railings.
enum ShadowProjection {
  struct Cascade {
    let extent:Float
    private(set) var center:V3?
    init(_ extent:Float) {self.extent=extent}
    func weight(range:Float)->Float {
      let u=clamp((2.25-range/extent)/0.85,0,1)
      return u*u*(3-2*u)
    }
    /// Leave a guard band for camera motion. The shader's transition
    /// ends at 75% of the half-width, inside even the old projection.
    mutating func update(focus:V3,range:Float,dirty:Bool)->Bool {
      if dirty {center=nil}
      guard weight(range:range)>0 else{return false}
      if let center,distance_squared(focus,center)<=0.04*extent*extent {return false}
      center=focus
      return true
    }
  }
  static func matrix(sun:V3,center:V3,extent:Float,depth:Float,resolution:Int)->simd_float4x4 {
    let polar=cross(V3(0,1,0),sun)
    let axis=length_squared(polar)<1e-8 ? V3(1,0,0):normalize(polar)
    let halfPixels=Float(resolution)*0.5
    func row(_ v:V3)->V4 {
      let scaled=v/extent
      return V4(scaled,-(dot(scaled,center)*halfPixels).rounded()/halfPixels)
    }
    return simd_float4x4(rows:[row(axis),row(cross(sun,axis)),
                              V4(sun/depth,0.5-dot(sun,center)/depth),V4(0,0,0,1)])
  }
}

/// GPU completion makes a resource slot reusable, but the corresponding
/// picture can still be waiting in the window compositor. Track the newest
/// presentation, since a superseded drawable may never call its handler.
struct PresentationProgress: Sendable {
  private var displayed = 0
  private var time:Double?
  mutating func presented(_ number:Int, at now:Double) {
    guard number>displayed else{return}
    displayed=number
    time=now
  }
  func canSubmit(after count:Int, at now:Double)->Bool {
    guard let time else{return true}
    // Stop throttling if the window is hidden or callback delivery stalls.
    return count-displayed<3 || now-time>0.05
  }
}

/// Calling present immediately after scheduling the signal can expose the
/// previous contents of a recycled drawable during window composition.
/// The commit callback and signalDrawable can race. Whichever arrives last
/// presents the finished picture, without blocking the input thread.
private final class ReadyPicture: @unchecked Sendable {
  private let drawable: MTLDrawable
  private let number: Int
  private let latest: OSAllocatedUnfairLock<Int>
  private let arrived = OSAllocatedUnfairLock(initialState: false)
  init(_ drawable: MTLDrawable, number: Int, latest: OSAllocatedUnfairLock<Int>) {
    self.drawable=drawable
    self.number=number
    self.latest=latest
  }
  func arrive() {
    let ready=arrived.withLock { previous in
      let second=previous
      previous=true
      return second
    }
    guard ready else{return}
    // A late feedback callback must never replace a newer picture.
    latest.withLock { last in
      guard number>last else{return}
      last=number
      drawable.present()
    }
  }
}

@MainActor
final class Renderer {
  private let startClock=CACurrentMediaTime()
  private var previousFrameTime:CFTimeInterval?
  private var previousMotion:ProjectionMotion?
  private var previousTrafficTime:Double?
  private var hierarchyValid=false
  let precipitation:Precipitation
  let firePass:FirePass
  let launchScatter:MTLRenderPipelineState
  let spectrum:RippleSpectrum
  let field:FieldPass
  let hudGlass:HUDGlass
  let materials:Materials
  let fleet:Fleet
  let harbor:MaritimePass
  let signs:TrafficHardware
  let regional:RegionalPipeline
  let urban:UrbanPipelines
  var drawnTiles=0,finePages=0
  private(set) var waterInView=false
  var lightCenter=V3.zero
  private var blockSun=ShadowProjection.Cascade(272)
  private var streetSun=ShadowProjection.Cascade(64)
  let outerTree,outerTreeDay,shadowOuterTree:MTLRenderPipelineState
  let mobile,mobileDepth,roadCars,roadCarDepth,person,personDepth:MTLRenderPipelineState
  let lightEncoder:MTLArgumentEncoder
  let device:MTLDevice,queue:MTL4CommandQueue
  let compiler:MTL4Compiler
  let staticResidency:MTLResidencySet
  let staticIDs:[ObjectIdentifier]
  let banks,wetTiles:MTLBuffer
  private weak var shoreScene:BufferedScene?
  private var shoreWater:UInt64=0
  private let feedback=OSAllocatedUnfairLock(initialState:(gpuMS:0.0,error:String?.none))
  private let presentation=OSAllocatedUnfairLock(initialState:PresentationProgress())
  private let latestPicture=OSAllocatedUnfairLock(initialState:0)
  // One sample in each eighth of both axes, centred exactly on a pixel.
  static let jitterSequence:[V2]=[
    V2(1,-3),V2(-1,3),V2(5,1),V2(-3,-5),
    V2(-5,5),V2(-7,-1),V2(3,7),V2(7,-7)
  ].map{$0/16}
  var previewID:UInt64=0
  var candidate:BufferedScene?
  var baselineCamera:Camera?
  var baselineRevision:UInt64=0
  var previewStart:Double=0
  var changeTime:Double=0
  var showingCandidate=false
  var previewBuffer:MTLBuffer?,plantBuffer:MTLBuffer?
  var placementModel:(BuildingForm,MTLBuffer,Int)?
  var berthModel:(WharfKind,MTLBuffer,Int)?
  let sitePreview:MTLRenderPipelineState
  let sky,worldOpaque,worldOpaqueDay,worldCut,worldWater,worldWaterDay,tree,treeDay,silhouette,planting,shadowWorld,shadowTree,finish:MTLRenderPipelineState
  let cull,emitLandscape,minDepth,waterField:MTLComputePipelineState,depth:MTLDepthStencilState
  let slots:[FrameSlot]
  // The main actor is the only consumer. A busy GPU may skip a display
  // callback. Leave input queued until it can actually produce a picture.
  var hasFreeFrame:Bool {
    let gate=slots[frame%slots.count].ready
    guard gate.wait(timeout:.now()) == .success else{return false}
    gate.signal()
    return true
  }
  func canPresent(at now:Double)->Bool {
    let submitted=frame
    return presentation.withLock{$0.canSubmit(after:submitted,at:now)}
  }
  let capacity:Capacity
  var targets:Targets?
  var scene:BufferedScene?
  var sceneVersion:UInt64=0
  var last:Camera?
  var frame=0,visible=0
  var gpuMS:Double {feedback.withLock{$0.gpuMS}}
  var stats:Samples?
  var high:UInt64=0
  var lastError:String? {
    get {feedback.withLock{$0.error}}
    set {feedback.withLock{$0.error=newValue}}
  }
  var active:Upscale {targets?.kind ?? .native}
  var used:UInt64 {UInt64(device.currentAllocatedSize)}
  var shadowDirty=true
  let lensFinish:MTLRenderPipelineState
  private var lookupTexture:MTLTexture?
  private var lookupTable:DisplayCube?
  private var lastManual:V3?
  var lastSun:Float = -1
  var lastLatitude:Float = .infinity

  private final class InitBox<T>:@unchecked Sendable {
    var value:T?
    var error:(any Error)?
  }

  private static let precompileCompute:[String]=["compactSplit","emitLandscape","minDepth","shorelineField","riverSpectrum","serviceField","hudGlass"]
  private static let precompileRender:[MetalProgram.RenderSpec]={
    typealias S=MetalProgram.RenderSpec
    var r=[S]()
    r.reserveCapacity(45)
    r.append(S("cityVertex",fragment:"worldOpaqueLight",output:.lit,indirect:true))
    r.append(S("cityVertex",fragment:"worldOpaqueDayLight",output:.lit,indirect:true))
    r.append(S("cityVertex",fragment:"worldCutLight",output:.lit,indirect:true))
    r.append(S("cityVertex",fragment:"waterLight",output:.lit,indirect:true))
    r.append(S("cityVertex",fragment:"waterDayLight",output:.lit,indirect:true))
    r.append(S("cityVertex",fragment:"skyLight",output:.lit))
    r.append(S("regionalVertex",fragment:"terrainOpaqueLight",output:.lit))
    r.append(S("regionalVertex",fragment:"terrainOpaqueDayLight",output:.lit))
    r.append(S("regionalVertex",fragment:"terrainCutLight",output:.lit))
    r.append(S("regionalVertex",fragment:"waterLight",output:.lit))
    r.append(S("regionalVertex",fragment:"waterDayLight",output:.lit))
    r.append(S("blockObject",mesh:"blockMesh",fragment:"blockLight",output:.lit))
    r.append(S("blockObject",mesh:"blockMesh",fragment:"blockDayLight",output:.lit))
    r.append(S("civicObject",mesh:"civicMesh",fragment:"civicLight",output:.lit))
    r.append(S("civicObject",mesh:"civicMesh",fragment:"civicDayLight",output:.lit))
    r.append(S("treesObject",mesh:"treesMesh",fragment:"treeLight",output:.lit))
    r.append(S("treesObject",mesh:"treesMesh",fragment:"treeDayLight",output:.lit))
    r.append(S("outlandTrees",mesh:"treesMesh",fragment:"treeLight",output:.lit))
    r.append(S("outlandTrees",mesh:"treesMesh",fragment:"treeDayLight",output:.lit))
    r.append(S("marineVertex",fragment:"marineLight",output:.lit))
    r.append(S("autoVertex",fragment:"motorLight",output:.lit))
    r.append(S("pedestrianVertex",fragment:"personLight",output:.lit))
    r.append(S("spanObject",mesh:"spanMesh",fragment:"streetLight",output:.lit))
    r.append(S("poleObject",mesh:"poleMesh",fragment:"streetLight",output:.lit))
    r.append(S("signalVertex",fragment:"streetLight",output:.lit))
    r.append(S("vehicleVertex",fragment:"streetLight",output:.lit))
    r.append(S("fireGear",fragment:"motorLight",output:.lit))
    r.append(S("weatherDrop",fragment:"dropLight",output:.particles))
    r.append(S("fireSprite",fragment:"fireScatter",output:.particles))
    r.append(S("exhaustField",fragment:"exhaustScatter",output:.particles))
    r.append(S("screen",fragment:"finish",output:.display))
    r.append(S("screen",fragment:"lensFinish",output:.display))
    r.append(S("cityVertex",output:.depth))
    r.append(S("regionalVertex",output:.depth))
    r.append(S("blockObject",mesh:"blockMesh",output:.depth))
    r.append(S("spanObject",mesh:"spanMesh",output:.depth))
    r.append(S("poleObject",mesh:"poleMesh",output:.depth))
    r.append(S("civicObject",mesh:"civicMesh",output:.depth))
    r.append(S("treesObject",mesh:"treesMesh",fragment:"leafDepth",output:.depth))
    r.append(S("outlandTrees",mesh:"treesMesh",fragment:"leafDepth",output:.depth))
    r.append(S("marineVertex",output:.depth))
    r.append(S("pedestrianVertex",output:.depth))
    r.append(S("autoVertex",output:.depth))
    r.append(S("vehicleVertex",output:.depth))
    r.append(S("cityVertex",fragment:"construction",output:.mask))
    r.append(S("siteVertex",fragment:"sitePreview",output:.mask))
    r.append(S("treesObject",mesh:"treesMesh",fragment:"construction",output:.mask))
    return r
  }()

  init(_ d:MTLDevice)throws {
    device=d;capacity=try Capacity(physicalBytes:ProcessInfo.processInfo.physicalMemory,workingSetBytes:d.recommendedMaxWorkingSetSize)
    guard let queue=d.makeMTL4CommandQueue() else{throw Violation("gpu")}
    self.queue=queue
    // Overlap Materials texture decode, Fleet + FrameSlot initialization,
    // library load/compile, and concurrent MTL4Compiler pipeline compilation.
    let matBudget=capacity[.textures]<<20
    let matBox=InitBox<Materials>()
    let fleetBox=InitBox<Fleet>()
    let slotsBox=InitBox<[FrameSlot]>()
    let group=Dispatch.DispatchGroup()
    let bg=DispatchQueue.global(qos:.userInitiated)
    group.enter()
    bg.async {
      defer {group.leave()}
      do {matBox.value=try Materials(d,budget:matBudget)}catch{matBox.error=error}
    }
    group.enter()
    bg.async {
      defer {group.leave()}
      do {fleetBox.value=try Fleet(d)}catch{fleetBox.error=error}
    }
    let lib:MetalProgram
    let precompileError:(any Error)?
    do {
      lib=try GPU.library(d)
      group.enter()
      bg.async {
        defer {group.leave()}
        do {slotsBox.value=try (0..<3).map{_ in try FrameSlot(d)}}catch{slotsBox.error=error}
      }
      var err:(any Error)?
      do {
        try lib.precompile(compute:Self.precompileCompute,render:Self.precompileRender)
      }catch{err=error}
      precompileError=err
    }catch{
      group.wait()
      throw error
    }
    group.wait()
    if let err=matBox.error {throw err}
    if let err=fleetBox.error {throw err}
    if let err=slotsBox.error {throw err}
    if let err=precompileError {throw err}
    guard let loadedMaterials=matBox.value,let loadedFleet=fleetBox.value,let loadedSlots=slotsBox.value else{throw Violation("gpu")}
    compiler=lib.compiler
    fleet=loadedFleet
    materials=loadedMaterials
    queue.addResidencySet(materials.residency)
    harbor=try MaritimePass(d,lib)
    signs=try TrafficHardware(d,library:lib)
    regional=try RegionalPipeline(lib)
    urban=try UrbanPipelines(lib)
    lightEncoder=try lib.arguments("worldOpaqueLight",at:1)
    cull=try lib.compute("compactSplit")
    emitLandscape=try lib.compute("emitLandscape")
    minDepth=try lib.compute("minDepth")
    waterField=try lib.compute("shorelineField")
    spectrum=try RippleSpectrum(d,lib)
    field=try FieldPass(lib)
    hudGlass=try HUDGlass(lib)
    precipitation=try Precipitation(d,lib)
    firePass=try FirePass(lib)
    launchScatter=try lib.render("exhaustField",fragment:"exhaustScatter",output:.particles)
    func makeWorld(_ shadow:Bool,_ name:String)throws->MTLRenderPipelineState {
      let light=switch name {
      case "pedestrianVertex":"personLight"
      case "autoVertex":"motorLight"
      default:"streetLight"
      }
      return try lib.render(name,fragment:shadow ? nil:light,output:shadow ? .depth:.lit)
    }
    func makeTree(_ shadow:Bool,_ object:String="treesObject")throws->MTLRenderPipelineState {
      try lib.render(object,mesh:"treesMesh",fragment:shadow ? "leafDepth":"treeLight",output:shadow ? .depth:.lit)
    }
    person=try makeWorld(false,"pedestrianVertex");personDepth=try makeWorld(true,"pedestrianVertex")
    roadCars=try makeWorld(false,"autoVertex");roadCarDepth=try makeWorld(true,"autoVertex")
    mobileDepth=try makeWorld(true,"vehicleVertex");mobile=try makeWorld(false,"vehicleVertex")
    sky=try lib.render("cityVertex",fragment:"skyLight",output:.lit)
    worldOpaque=try lib.render("cityVertex",fragment:"worldOpaqueLight",output:.lit,indirect:true)
    worldOpaqueDay=try lib.render("cityVertex",fragment:"worldOpaqueDayLight",output:.lit,indirect:true)
    worldCut=try lib.render("cityVertex",fragment:"worldCutLight",output:.lit,indirect:true)
    worldWater=try lib.render("cityVertex",fragment:"waterLight",output:.lit,indirect:true)
    worldWaterDay=try lib.render("cityVertex",fragment:"waterDayLight",output:.lit,indirect:true)
    shadowWorld=try lib.render("cityVertex",output:.depth)
    tree=try makeTree(false);treeDay=try lib.render("treesObject",mesh:"treesMesh",fragment:"treeDayLight",output:.lit);shadowTree=try makeTree(true)
    outerTree=try makeTree(false,"outlandTrees");outerTreeDay=try lib.render("outlandTrees",mesh:"treesMesh",fragment:"treeDayLight",output:.lit);shadowOuterTree=try makeTree(true,"outlandTrees")
    silhouette=try lib.render("cityVertex",fragment:"construction",output:.mask)
    sitePreview=try lib.render("siteVertex",fragment:"sitePreview",output:.mask)
    planting=try lib.render("treesObject",mesh:"treesMesh",fragment:"construction",output:.mask)
    finish=try lib.render("screen",fragment:"finish",output:.display)
    lensFinish=try lib.render("screen",fragment:"lensFinish",output:.display)
    let z=MTLDepthStencilDescriptor();z.depthCompareFunction = .greaterEqual;z.isDepthWriteEnabled=true
    guard let state=d.makeDepthStencilState(descriptor:z),
          let banks=d.makeBuffer(length:Land.count*8,options:.storageModePrivate),
          let wetTiles=d.makeBuffer(length:1024*4,options:.storageModePrivate) else{throw Violation("gpu")}
    depth=state;self.banks=banks;self.wetTiles=wetTiles
    let immutable:[MTLAllocation]=[fleet.buffer,fleet.cars.points,fleet.cars.indices,fleet.walkers.vertices,fleet.walkers.indices,signs.vertices,spectrum.modesBuffer,banks,wetTiles,regional.grid.indices]
    let rd=MTLResidencySetDescriptor();rd.label="FeliCity / static";rd.initialCapacity=immutable.count
    let staticSet=try d.makeResidencySet(descriptor:rd)
    for a in immutable {staticSet.addAllocation(a)}
    staticSet.commit()
    queue.addResidencySet(staticSet)
    staticResidency=staticSet
    let baseIDs=immutable.map(ObjectIdentifier.init)
    staticIDs=baseIDs
    for lane in loadedSlots {
      var ids=Set<ObjectIdentifier>(minimumCapacity:baseIDs.count+lane.fixedIDs.count)
      for id in baseIDs {ids.insert(id)}
      for id in lane.fixedIDs {ids.insert(id)}
      lane.flight.setPersistent(ids)
    }
    slots=loadedSlots
  }
  func draw(_ view:MTKView,city:City,geometry:Geometry,revision:UInt64,waterRevision:UInt64,
            mode:Upscale,low:Bool,contours:Bool,sunAngle:Float,capture:URL?=nil,ui:CGImage?=nil,ghost:Preview?=nil,ghostID:UInt64=0,site:BuildingProposal?=nil,marine:HarborPreview?=nil,layer:ServiceLayer = .normal,selection:V2?=nil,streets:StreetGraph?=nil,resources:Bool=false,probe:MTLBuffer?=nil,chinese:Bool=true)throws->Bool {
    let slot=slots[frame%slots.count]
    guard slot.ready.wait(timeout:.now()) == .success else{return false}
    var submitted=false
    defer {if !submitted {slot.ready.signal()}}
    // The test driver presents outside MTKView.draw(). Its cached drawable is
    // only retired by that callback, so request a fresh surface explicitly here.
    let surface=view.isPaused ? (view.layer as? CAMetalLayer)?.nextDrawable():view.currentDrawable
    guard let drawable=surface else{return false}
    let w=drawable.texture.width,h=drawable.texture.height
    guard w>=32,h>=32 else{return false}
    if targets?.outputW != w || targets?.outputH != h || targets?.requested != mode || targets?.low != low {
      if targets != nil {
        // Wait for the other in-flight slots before releasing the old Targets so
        // old render targets and MetalFX history buffers are freed prior to
        // allocating the new resolution (avoids transient double-allocation peak).
        for other in slots where other !== slot {
          other.ready.wait()
          other.ready.signal()
        }
        for lane in slots {
          lane.lightTable=nil
          lane.boundField=nil
          lane.flight.resetAllocator()
        }
        targets=nil
      }
      targets=try autoreleasepool {
        try Targets(device,compiler:compiler,w:w,h:h,mode:mode,cap:capacity[.frame]<<20,low:low)
      }
      for lane in slots {
        guard let table=device.makeBuffer(length:lightEncoder.encodedLength,options:.storageModeShared) else{throw Violation("capacity")}
        let initialField=field.texture ?? lane.waves
        lightEncoder.setArgumentBuffer(table,offset:0);lightEncoder.setTexture(targets?.shadow,index:0)
        lightEncoder.setTexture(targets?.trafficShadow,index:48)
        lightEncoder.setTexture(targets?.blockShadow,index:53)
        lightEncoder.setTexture(targets?.streetShadow,index:54)
        lightEncoder.setTexture(lane.waves,index:49)
        lightEncoder.setTexture(materials.stencil,index:50)
        lightEncoder.setTexture(materials.murals,index:52)
        lightEncoder.setTexture(initialField,index:51)
        for (index,map) in materials.textures.enumerated() {lightEncoder.setTexture(map,index:index+1)}
        lane.lightTable=table
        lane.boundField=initialField
      }
      last=nil;shadowDirty=true;baselineCamera=nil;showingCandidate=false;candidate=nil
    }
    let previousCamera=last
    if sceneVersion != revision || scene==nil {
      scene=try BufferedScene(device,geometry,budget:(capacity[.meshes]<<20)/3,reusing:scene);sceneVersion=revision
      shoreScene=nil;shadowDirty=true;last=nil
    }
    let now=CACurrentMediaTime()
    let changed = (ghost != nil) != showingCandidate || (ghost != nil && previewID != ghostID)
    if let ghost {
      if !showingCandidate {previewStart=now}
      if changed || candidate==nil {
        candidate=try ghost.prepared ?? BufferedScene(device,ghost.world,budget:(capacity[.meshes]<<20)/4,reusing:candidate ?? scene)
        shoreScene=nil;shadowDirty=true
      }
    }else if showingCandidate {candidate=nil;shoreScene=nil;shadowDirty=true;changeTime=now}
    let arriving = !showingCandidate && ghost != nil
    let leaving=showingCandidate && ghost==nil
    showingCandidate=ghost != nil
    guard let t=targets,let s=candidate ?? scene else{return false}
    let flight=slot.flight
    flight.begin("FeliCity / frame")
    flight.keep(t);flight.keep(s);flight.keep(staticResidency);flight.keep(slot.residencyHandle)
    slot.syncResidency(staticIDs:staticIDs,targets:t,scene:s,harborModels:harbor.models)
    let cb=flight.command
    cb.useResidencySet(t.residency)
    cb.useResidencySet(s.residency)
    let layerResidency=(view.layer as? CAMetalLayer).flatMap{$0.device != nil ? $0.residencySet:nil}
    if let layerResidency {flight.keep(layerResidency);cb.useResidencySet(layerResidency)}
    let counts=slot.resetDrawCounts()
    visible=counts.visible;waterInView=counts.wet || slot.region.wetVisible
    var fadeTexture:MTLTexture?
    let captureBase=(leaving || arriving) && previousCamera==city.rig.camera
    let blending=captureBase || (baselineCamera==city.rig.camera &&
                                   (ghost != nil ? now-previewStart<0.16:now-changeTime<0.13))
    let hasMask=ghost.map{!$0.vertices.isEmpty} ?? (site != nil || marine?.platform != nil)
    try t.editSurfaces(mask:hasMask,blend:blending,time:now)
    if captureBase,let held=t.baseline {
      let prior=t.kind == .native ? t.color:t.output
      try flight.copy(prior,to:held)
      fadeTexture=t.baseline;baselineCamera=city.rig.camera;baselineRevision=revision
    }
    let camera=city.rig.camera
    let aspect=Float(w)/Float(h),vp=camera.matrix(aspect:aspect)
    let climate=city.town.environment
    let lightTime=climate.solarClock ? climate.sun(city.town.hour,fraction:city.calendar.fraction):V4(normalize(V3(-cos(sunAngle),0.52+0.36*sin(sunAngle),-sin(sunAngle))),1)
    let art=city.rig.visual ?? VisualSettings()
    let manual=art.manualSun ? art.sun:nil
    if manual != lastManual {shadowDirty=true;lastManual=manual}
    let sun=manual ?? lightTime.xyz3
    // Keep the far cascade and its lookup fixed for 30 civil seconds.
    // Sky shading and the moving-object shadow pass follow full solar time.
    let clock=city.calendar
    let solarKey=climate.solarClock ? Float((city.town.hour%8760)*120+clock.shadowStep+1000):sunAngle
    let farSun=manual ?? (climate.solarClock ? climate.sun(city.town.hour,fraction:clock.shadowFraction).xyz3:sun)
    if distance(lightCenter.plane,camera.focus.plane)>425 {
      lightCenter=xyz(camera.focus.plane,0);shadowDirty=true
    }
    let light=ShadowProjection.matrix(sun:farSun,center:lightCenter,extent:1290,depth:3600,resolution:t.shadow.width)
    let elapsed=now-(previousFrameTime ?? now)
    let stable=last==camera && !changed
    let continuous=stable || (last.map{camera.canReproject(from:$0,aspect:aspect)} ?? false)
    // Moving a construction handle regenerates the preview every frame.
    // Keep history for the unchanged city, but never reuse its occlusion map.
    let motion=ProjectionMotion(camera,from:last)
    let reset=arriving || leaving || elapsed>0.25 || !continuous || motion.jumps(after:previousMotion)
    let previous=(reset ? camera:(last ?? camera)).matrix(aspect:aspect,relativeTo:camera.eye)
    // On a cut there is no history with which to cancel a subpixel offset.
    let jitter=t.temporal==nil || reset ? V2.zero:Self.jitterSequence[frame%Self.jitterSequence.count]
    let extent=clamp(camera.range*0.9,40,580)
    let detail=ShadowProjection.matrix(sun:sun,center:camera.focus,extent:extent,depth:3100,resolution:t.trafficShadow.width)
    var data=FrameData(vp:vp,previous:previous,light:light,localLight:detail,
      eyeTime:V4(camera.eye,Float(city.tick%50000)*0.04),sun:V4(sun,city.town.environment.snow),
      size:V4(Float(t.width),Float(t.height),jitter.x,jitter.y),flags:V4(0,resources ? 2:contours ? 1:0,stable && hierarchyValid ? 1:0,climate.wet),season:V4(lightTime.w,Float((city.town.day+(climate.latitude<0 ? 182:0))%365)/365,climate.temperature,s.datum.manifest.canopy))
    data.focalPoint=V4(camera.focus,camera.range)
    data.current=V4(Float((now-startClock).truncatingRemainder(dividingBy:1024)),s.rockCuts == nil ? 0:1,0,0)
    data.englishSigns=chinese ? 0:1
    data.current.z=reset ? 0:Float(clamp(elapsed,0,0.1))
    // Traffic poses interpolate in simulation seconds. Only submitted frames
    // advance this clock, including when a drawable is skipped or play pauses.
    let trafficTime=city.traffic.simulationTime+(city.traffic.residual ?? 0)
    let travel=trafficTime-(previousTrafficTime ?? trafficTime)
    data.trafficDelta=reset || travel<0 || travel>0.5 ? 0:Float(travel)
    data.applySeason(climate)
    if art.manualSun {data.season.x=smooth(art.sun.y*4)}
    data.atmosphere=V4(low ? min(art.distanceScale,1):art.distanceScale,art.haze,art.air,art.particles)
    data.groundScale=V4(art.meadow,art.stone,art.reflections,Float(t.tileColor.sampleCount))
    try field.encode(device,flight,city:city,graph:streets,version:revision,mode:layer,selection:selection,frame:&data)
    slot.canopy.update(city,revision:revision)
    try slot.fire.arrange(device,city:city,geometry:geometry,version:revision)
    if try slot.fire.prepare(device,sites:climate.fires?.sites ?? [],frame:&data) {shadowDirty=true}
    if let table=slot.lightTable {
      // Each frame owns its table until command-buffer retirement. The
      // indirect city draw requires textures inside this argument buffer; skip
      // re-encoding when the bound field/fallback texture is unchanged.
      let fieldTex=field.texture ?? slot.waves
      if slot.boundField !== fieldTex {
        lightEncoder.setArgumentBuffer(table,offset:0)
        lightEncoder.setTexture(fieldTex,index:51)
        slot.boundField=fieldTex
      }
    }
    try spectrum.encode(flight,output:slot.waves,time:data.current.x)
    regional.prepare(slot.region,scene:s,f:data,land:city.land,surface:ghost?.world.floor ?? geometry.floor,low:low)
    drawnTiles=slot.region.tiles;finePages=slot.region.fine
    try fleet.prepare(city,slot,data,pads:s.urban.pads,dispatch:s.urban.dispatch,launchSites:s.urban.launchSites,platforms:geometry.roadside.stops)
    try harbor.prepare(city,slot,data,s)
    slot.syncResidency(staticIDs:staticIDs,targets:t,scene:s,harborModels:harbor.models)
    cb.useResidencySet(slot.residency)
    data.current.w=Float(slot.hulls)
    if shoreScene !== s || shoreWater != waterRevision {
      let water=try city.land.water.shared(device,flight:flight)
      let wet=try flight.dispatch("Hydraulic surface / shoreline and wet tiles",waterField,
            buffers:[s.terrain,water,banks,wetTiles],wait:[.vertex,.dispatch])
      wet.dispatchThreadgroups(threadgroupsPerGrid:.init(width:32,height:32,depth:1),threadsPerThreadgroup:.init(width:16,height:16,depth:1))
      wet.endEncoding()
      shoreScene=s;shoreWater=waterRevision
    }
    do {
      let pass=slot.localShadowPass
      pass.depthAttachment.texture=t.trafficShadow
      guard let enc=flight.pass(pass) else{pass.depthAttachment.texture=nil;throw Violation("gpu")}
      pass.depthAttachment.texture=nil
      enc.gpu.barrier(afterQueueStages:.fragment,beforeStages:.fragment)
      enc.gpu.label="Local vehicle shadows";enc.gpu.setDepthStencilState(depth)
      var sunData=data;sunData.flags.x=1;sunData.light=detail
      _=flight.cacheFrame(sunData)
      fleet.draw(enc,mobileDepth,roadCarDepth,personDepth,slot,&sunData)
      harbor.draw(enc,sunData,slot,s,shadow:true)
      enc.gpu.endEncoding()
    }
    let staticDirty=shadowDirty || lastSun != solarKey || lastLatitude != climate.latitude
    let drawBlock=blockSun.update(focus:camera.focus,range:camera.range,dirty:staticDirty)
    let drawStreet=streetSun.update(focus:camera.focus,range:camera.range,dirty:staticDirty)
    data.blockLight=ShadowProjection.matrix(sun:farSun,center:blockSun.center ?? camera.focus,
                                           extent:blockSun.extent,depth:3600,resolution:t.blockShadow.width)
    data.streetLight=ShadowProjection.matrix(sun:farSun,center:streetSun.center ?? camera.focus,
                                            extent:streetSun.extent,depth:3600,resolution:t.streetShadow.width)
    data.shadowStep=V4(2580/Float(t.shadow.width),2*blockSun.extent/Float(t.blockShadow.width),
                       2*streetSun.extent/Float(t.streetShadow.width),2*extent/Float(t.trafficShadow.width))
    data.shadowBlend=V4(1/blockSun.extent,blockSun.weight(range:camera.range),
                        1/streetSun.extent,streetSun.weight(range:camera.range))
    func renderShadow(_ target:MTLTexture,_ matrix:simd_float4x4)throws {
      let pass=slot.dirShadowPass
      pass.depthAttachment.texture=target
      guard let enc=flight.pass(pass) else{pass.depthAttachment.texture=nil;throw Violation("gpu")}
      pass.depthAttachment.texture=nil
      enc.gpu.barrier(afterQueueStages:[.dispatch,.fragment],beforeStages:[.vertex,.object,.mesh,.fragment])
      enc.gpu.label=target.label
      var caster=data
      caster.flags.x=1;caster.light=matrix
      _=flight.cacheFrame(caster)
      drawWorld(enc,scene:s,slot:slot,t:t,uniform:&caster,shadow:true)
      enc.gpu.endEncoding()
    }
    if staticDirty {try renderShadow(t.shadow,light)}
    if drawBlock {try renderShadow(t.blockShadow,data.blockLight)}
    if drawStreet {try renderShadow(t.streetShadow,data.streetLight)}
    shadowDirty=false;lastSun=solarKey;lastLatitude=climate.latitude
    let mainFrameAddress=flight.cacheFrame(data)
    let compute=try flight.dispatch("Visibility / mesh and terrain instances",cull,
          buffers:[s.batches,slot.visibleBatches,slot.range,wetTiles],input:mainFrameAddress,textures:[t.hierarchy],wait:.dispatch)
    compute.dispatchThreads(threadsPerGrid:.init(width:s.commands,height:1,depth:1),threadsPerThreadgroup:.init(width:64,height:1,depth:1))
    compute.endEncoding()
    let emit=try flight.dispatch("Encode visible landscape draws",emitLandscape,
          buffers:[slot.landscapeTable,slot.range,regional.grid.indices],wait:.dispatch)
    emit.dispatchThreads(threadsPerGrid:.init(width:3,height:1,depth:1),threadsPerThreadgroup:.init(width:3,height:1,depth:1))
    emit.endEncoding()
    guard let enc=t.worldPass(slot.mainPass,flight:flight) else{throw Violation("gpu")}
    enc.gpu.label="River valley / civil works / forest meshlets"
    enc.gpu.barrier(afterQueueStages:.dispatch,beforeStages:[.vertex,.object,.mesh])
    enc.gpu.barrier(afterQueueStages:[.dispatch,.fragment,.blit,.machineLearning],beforeStages:.fragment)
    drawWorld(enc,scene:s,slot:slot,t:t,uniform:&data,shadow:false)
    signs.draw(ghost?.world.roadside ?? geometry.roadside,city:city,encoder:enc,slot:slot,frame:&data,chinese:chinese)
    fleet.draw(enc,mobile,roadCars,person,slot,&data)
    harbor.draw(enc,data,slot,s,shadow:false)
    firePass.draw(enc,data,slot.fire,depth:precipitation.depth)
    if let plume=fleet.launchPlume {
      enc.gpu.setDepthStencilState(precipitation.depth)
      enc.gpu.setRenderPipelineState(launchScatter)
      enc.uniform(data,0,.vertex)
      enc.uniform(plume,1,.vertex)
      // Reflected pool, 192 rear billows, 16 hot slices, 192 front billows.
      enc.gpu.drawPrimitives(primitiveType:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:401)
    }
    precipitation.draw(enc,data)
    // MetalFX waits and updates the same fence on this untracked heap.
    // Other independent work can run without a queue-wide producer barrier.
    if let fence=t.scalerFence {enc.gpu.updateFence(fence,afterEncoderStages:.fragment)}
    enc.gpu.endEncoding()
    flight.clearCachedFrame()
    let scaled=t.upscale(cb,jitter:jitter,reset:reset)
    if let ghost, !ghost.vertices.isEmpty {
      if previewID != ghostID || previewBuffer==nil {
        previewBuffer=try ghost.vertices.shared(device)
        plantBuffer=ghost.planted.isEmpty ? nil:try ghost.planted.shared(device)
        previewID=ghostID
      }
      let mask=MTL4RenderPassDescriptor()
      mask.colorAttachments[0].texture=t.ghost;mask.colorAttachments[0].loadAction = .clear
      mask.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);mask.colorAttachments[0].storeAction = .store
      mask.depthAttachment.texture=t.ghostDepth;mask.depthAttachment.loadAction = .clear
      mask.depthAttachment.clearDepth=0;mask.depthAttachment.storeAction = .dontCare
      guard let ge=flight.pass(mask) else{throw Violation("gpu")}
      ge.gpu.label="CAD / proposed grading and materials"
      data.size=V4(Float(w),Float(h),0,0)
      ge.gpu.setRenderPipelineState(silhouette);ge.gpu.setDepthStencilState(depth)
      ge.uniform(data,0,.vertex);ge.buffer(previewBuffer,1)
      ge.buffer(s.terrain,2);ge.buffer(banks,3);ge.buffer(slot.visibleBatches,4)
      ge.buffer(slot.lightTable,1,.fragment)
      ge.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:ghost.vertices.count)
      if !ghost.planted.isEmpty {
        let count=ghost.planted.count
        ge.gpu.setRenderPipelineState(planting);ge.uniform(data,0,.object)
        ge.buffer(slot.fire.ground ?? s.terrain,7,.object)
        ge.buffer(plantBuffer,1,.object)
        ge.buffer(slot.canopy.buffer,3,.object)
        ge.buffer(s.coating,8,.object)
        ge.uniform(SIMD4<UInt32>(UInt32(count),0,1,0),2,.object)
        ge.uniform(data,0,.mesh)
        ge.gpu.drawMeshThreadgroups(threadgroupsPerGrid:.init(width:(count+31)/32,height:1,depth:1),threadsPerObjectThreadgroup:.init(width:32,height:1,depth:1),threadsPerMeshThreadgroup:.init(width:64,height:1,depth:1))
      }
      ge.gpu.endEncoding()
    }else{previewBuffer=nil;plantBuffer=nil;previewID=ghostID}
    var placement:(MTLBuffer,Int,LibrarySite)?
    if let site,ghost==nil {
      let key=site.lot.appearance ?? site.lot.adaptedAirAsset ?? BuildingAsset(site.lot.kind,.district)
      let (spec,scale,vertical)=site.lot.adaptedModel(key,site.lot.born+3)
      if placementModel?.0 != spec {
        let mesh=Exterior(spec,art:city.art).vertices
        guard let verts=mesh.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}) else{throw Violation("capacity")}
        placementModel=(spec,verts,mesh.count)
      }
      if let (_,model,length)=placementModel {
        placement=(model,length,LibrarySite(site.lot,site.base,height:0,scale:scale,y:vertical))
      }
    }else if let pier=marine?.platform,ghost==nil {
      if berthModel?.0 != pier.kind {
        let mesh=Exterior(wharf:pier.kind).vertices
        guard let verts=mesh.withUnsafeBytes({device.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}) else{throw Violation("capacity")}
        berthModel=(pier.kind,verts,mesh.count)
      }
      if let (_,model,length)=berthModel {
        placement=(model,length,LibrarySite(at:xyz(pier.center,pier.origin.y),axis:pier.axis,height:0,spans:.zero))
      }
    }else{berthModel=nil}
    if let (model,length,transform)=placement {
        let pass=MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture=t.ghost;pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture=t.ghostDepth;pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth=0;pass.depthAttachment.storeAction = .dontCare
        guard let enc=flight.pass(pass) else{throw Violation("gpu")}
        enc.gpu.label="Building placement"
        data.size=V4(Float(w),Float(h),0,0)
        enc.gpu.setRenderPipelineState(sitePreview);enc.gpu.setDepthStencilState(depth)
        enc.uniform(data,0,.vertex);enc.buffer(model,1)
        enc.uniform(transform,2,.vertex)
        enc.uniform(data,0,.fragment)
        enc.buffer(slot.lightTable,1,.fragment)
    enc.buffer(slot.fire.ground ?? s.terrain,7,.object)
        enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:length)
        enc.gpu.endEncoding()
    }
    let validBefore=t.baseline != nil && baselineCamera==camera && baselineRevision==revision
    var transition:Float=1
    var state:Float=0
    if let ghost,hasMask {
      state=ghost.bad ? 2:(ghost.removal ? 3:1)
      transition=validBefore ? smooth(Float((now-previewStart)/0.16)):1
    }else if let site,placement != nil {state=site.valid ? 4:5
    }else if placement != nil {state=marine?.issue==nil ? 4:5
    }else if (fadeTexture != nil || now-changeTime<0.13) && validBefore {
      state = -1;transition=smooth(Float((now-changeTime)/0.13))
    }else{
      // Retain the previous output in-place until a preview actually starts.
      baselineCamera=nil
    }
    let post=slot.postPass
    let edgeWeight:Float=t.temporal==nil || reset ? 0.76:0.16
    let screen=PresentationData(view:V4(Float(w),Float(h),state,transition),
                                sampling:V4(jitter.x/Float(t.width),jitter.y/Float(t.height),edgeWeight,0))
    do {
      post.colorAttachments[0].texture=drawable.texture
      guard let painter=flight.pass(post,drawableColor:layerResidency != nil) else{post.colorAttachments[0].texture=nil;throw Violation("gpu")}
      post.colorAttachments[0].texture=nil
      if let fence=t.scalerFence {painter.gpu.waitForFence(fence,beforeEncoderStages:.fragment)}
      if t.scalerFence==nil || state != 0 {
        painter.gpu.barrier(afterQueueStages:[.fragment,.blit],beforeStages:.fragment)
      }
      painter.gpu.label="Presentation"
      if art.usesLens {
        if lookupTexture==nil || lookupTable != art.cube {
          lookupTexture=try DisplayCube.texture(art.cube,device);lookupTable=art.cube
        }
        painter.gpu.setRenderPipelineState(lensFinish)
        painter.uniform(art.controls(camera),1,.fragment)
        painter.sample(t.depth,4);painter.sample(lookupTexture!,5)
      }else{
        lookupTexture=nil;lookupTable=nil
        painter.gpu.setRenderPipelineState(finish)
      }
      painter.sample(scaled,0)
      painter.sample(t.ghost ?? scaled,1);painter.sample(t.baseline ?? scaled,2)
      painter.sample(t.color,3);painter.uniform(screen,0,.fragment)
      painter.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:3);painter.gpu.endEncoding()
    }
    // Ordinary frames go straight to the window. Only a photo or an explicit
    // verification request reads back the same drawable we just rendered.
    var buffer:MTLBuffer?
    if capture != nil || probe != nil {
      guard !drawable.texture.isFramebufferOnly,
            let b=probe ?? device.makeBuffer(length:w*h*4,options:.storageModeShared),
            b.length>=w*h*4 else {throw Violation("photoError")}
      try flight.read(drawable.texture,to:b)
      buffer=b
    }
    // Only a matching camera can use last frame's occlusion data. Build
    // once motion stops, and never read a hierarchy from an earlier view.
    let buildHierarchy=stable || last==nil
    if buildHierarchy {
      let hi=try flight.dispatch("Hi-Z reduction",minDepth,buffers:[],textures:[t.depth,t.hierarchy],wait:[.fragment,.dispatch])
      hi.dispatchThreadgroups(threadgroupsPerGrid:.init(width:t.hierarchy.width,height:t.hierarchy.height,depth:1),threadsPerThreadgroup:.init(width:16,height:16,depth:1))
      hi.endEncoding()
    }
    let glassUpdate:HUDGlass.Completion?
    if hudGlass.needsUpdate(at:now) {
      // Moving traffic, ripples and subpixel jitter do not invalidate the glass.
      let lighting=V4(sun,lightTime.w)
      let backdrop=HUDGlass.Scene(camera:camera,revision:revision,layer:layer,viewport:view.bounds.size,
                                  lighting:(lighting*16).rounded(.toNearestOrEven))
      glassUpdate=try? hudGlass.encode(flight,source:drawable.texture,scene:backdrop,time:now,low:low)
    }else{glassUpdate=nil}
    defer {if !submitted {glassUpdate?(false)}}
    let gate=slot.ready,samples=stats,receipt=capture == nil ? nil:MetalReadback(),metrics=feedback
    if !view.isPaused {
      let progress=presentation,number=frame+1
      drawable.addPresentedHandler { _ in
        progress.withLock{$0.presented(number,at:CACurrentMediaTime())}
      }
    }
    let picture=ReadyPicture(drawable,number:frame+1,latest:latestPicture)
    try flight.submit(to:queue,drawable:drawable){ command in
      if command.error==nil {picture.arrive()}
      receipt?.finish(command)
      glassUpdate?(command.error==nil)
      let time=(command.gpuEndTime-command.gpuStartTime)*1000
      let error=command.error?.localizedDescription
      samples?.add(time,ok:error==nil)
      metrics.withLock { state in
        if let error {state.error=error}
        state.gpuMS=state.gpuMS*0.92+time*0.08
      }
      gate.signal()
    }
    picture.arrive()
    submitted=true;frame+=1;last=camera;high=max(high,used)
    previousMotion=motion;previousFrameTime=now;previousTrafficTime=trafficTime;hierarchyValid=buildHierarchy
    if let capture,let b=buffer {
      try receipt?.wait()
      let pixel=Data(bytes:b.contents(),count:w*h*4)
      guard let provider=CGDataProvider(data:pixel as CFData),
        let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
          bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipFirst.rawValue)],provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else{throw Violation("photoError")}
      let final:CGImage
      if let ui {
        guard let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                  else{throw Violation("photoError")}
        let rect=CGRect(x:0,y:0,width:w,height:h)
        context.draw(image,in:rect);context.draw(ui,in:rect)
        guard let result=context.makeImage() else{throw Violation("photoError")}
        final=result
      }else{final=image}
      guard let png=NSBitmapImageRep(cgImage:final).representation(using:.png,properties:[:]) else{throw Violation("photoError")}
      try png.write(to:capture,options:.atomic)
    }
    return true
  }
  private func drawWorld(_ enc:DrawPass,scene s:BufferedScene,slot:FrameSlot,t:Targets,uniform f:inout FrameData,shadow:Bool) {
    enc.gpu.setDepthStencilState(depth)
    
    enc.buffer(slot.lightTable,1,.fragment)
    enc.buffer(slot.fire.ground ?? s.terrain,7,.object)
    enc.buffer(s.lamps,2,.fragment)
    if !shadow {
      enc.buffer(slot.pavement.buffer,3,.fragment)
      enc.buffer(s.rockCuts ?? s.terrain,4,.fragment)
      enc.buffer(slot.wake ?? s.terrain,5,.fragment)
      enc.buffer(slot.fire.ground ?? s.terrain,6,.fragment)
      enc.buffer(s.coating,7,.fragment)
      if let fieldTexture=field.texture {enc.flight.use(fieldTexture)}
      enc.flight.use(slot.waves)
    }
    enc.uniform(f,0,.vertex)
    enc.buffer(s.verts,1);enc.buffer(s.terrain,2);enc.buffer(banks,3);enc.buffer(slot.visibleBatches,4)
    let day = !shadow && f.clearDay
    if shadow {
      enc.gpu.setRenderPipelineState(shadowWorld)
      if s.vertices>0 {enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:s.vertices)}
      enc.indexed(regional.grid.range(cells:16,skirts:false),type:.uint16,indices:regional.grid.indices,instances:1024,baseInstance:1)
      urban.draw(enc,city:s.urban,frame:&f,shadow:true)
    }else{
      enc.uniform(f,0,.fragment);enc.flight.use(t.shadow);enc.flight.use(t.trafficShadow)
      enc.flight.use(t.blockShadow);enc.flight.use(t.streetShadow)
      enc.gpu.setRenderPipelineState(sky)
      enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:3,instanceCount:1,baseInstance:2049)
      enc.gpu.setRenderPipelineState(s.rockCuts == nil ? (day ? worldOpaqueDay:worldOpaque):worldCut)
      // The two opaque commands share the vertex and fragment tables.
      // Water inherits its own pipeline after the building mesh pass.
      enc.gpu.executeCommands(buffer:slot.landscape,range:0..<2)
      urban.draw(enc,city:s.urban,frame:&f,shadow:false)
      enc.gpu.setRenderPipelineState(day ? worldWaterDay:worldWater)
      enc.gpu.executeCommands(buffer:slot.landscape,range:2..<3)
    }
    regional.draw(enc,slot.region,s,data:&f,shadow:shadow)
    enc.buffer(s.coating,8,.object)
    if s.trees>0 {
      enc.gpu.setRenderPipelineState(shadow ? shadowTree:(day ? treeDay:tree))
      enc.uniform(f,0,.object);enc.buffer(s.forest,1,.object)
      enc.uniform(SIMD4<UInt32>(UInt32(s.trees),slot.canopy.count,0,0),2,.object)
      enc.buffer(slot.canopy.buffer,3,.object)
      enc.uniform(f,0,.mesh)
      enc.gpu.drawMeshThreadgroups(threadgroupsPerGrid:MTLSize(width:(s.trees+31)/32,height:1,depth:1),threadsPerObjectThreadgroup:MTLSize(width:32,height:1,depth:1),threadsPerMeshThreadgroup:MTLSize(width:64,height:1,depth:1))
    }
    if s.treeMask.length>=RegionalTreeMask.words*4 && slot.region.treeCount>0 {
      enc.gpu.setRenderPipelineState(shadow ? shadowOuterTree:(day ? outerTreeDay:outerTree))
      enc.uniform(f,0,[.object,.mesh])
      enc.buffer(slot.region.commands,1,.object,offset:slot.region.treeStart*16)
      enc.buffer(s.regionalAtlas,2,.object)
      enc.buffer(s.terrain,3,.object)
      enc.buffer(slot.region.elevations.storage,4,.object)
      enc.buffer(s.treeMask,5,.object)
      enc.buffer(s.patches.storage,6,.object)
      enc.gpu.drawMeshThreadgroups(threadgroupsPerGrid:MTLSize(width:16,height:slot.region.treeCount,depth:1),threadsPerObjectThreadgroup:MTLSize(width:32,height:1,depth:1),threadsPerMeshThreadgroup:MTLSize(width:64,height:1,depth:1))
    }
  }
}
