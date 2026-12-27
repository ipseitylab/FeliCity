import Foundation
import Metal
import FelicityContracts

extension MTLBuffer {
  func put<T>(_ data:[T]) {
    data.withUnsafeBytes{bytes in if let p=bytes.baseAddress {precondition(bytes.count<=self.length);memcpy(contents(),p,bytes.count)}}
  }
  func array<T>(_ type:T.Type,count:Int)->[T] {
    Array(UnsafeBufferPointer(start:contents().assumingMemoryBound(to:T.self),count:count))
  }
}
/// Only one executor owns these buffers. A completion never exposes a partially integrated step.
actor Solver {
  let device:MTLDevice
  let hydro,sculpt,regionalHydro:MTLComputePipelineState
  let bed,front,params:MTLBuffer
  nonisolated let pool:WaterPool
  private var hasBed=false
  nonisolated let memory:Int
  private let backend:Queue4
  var regionalPool:RegionalPool?
  init(_ device:MTLDevice)throws {
    self.device=device
    let lib=try GPU.library(device)
    hydro=try lib.compute("shallowWater")
    sculpt=try lib.compute("sculpt")
    regionalHydro=try lib.compute("regionalHydro")
    guard let a=device.makeBuffer(length:Land.count*4,options:.storageModeShared),
          let b=device.makeBuffer(length:Land.count*16,options:.storageModeShared),
          let p=device.makeBuffer(length:256,options:.storageModeShared) else {throw Violation("capacity")}
    bed=a;front=b;params=p;memory=a.allocatedSize+b.allocatedSize+p.allocatedSize
    pool=WaterPool(device)
    backend=try Queue4(device,resources:[a,b,p])
  }
  func paint(_ land:Land,brush:Brush,a:V2,b:V2,radius:Float,strength:Float)throws->Land{
    var copy=land
    if brush == .flood || brush == .drain {
      copy.paint(brush,from:a,to:b,radius:radius,strength:strength)
    }else {
      copy.regionalPaint(brush,from:a,to:b,radius:radius,strength:strength)
      updateBed(land.bed)
      params.put([V4(a.x,a.y,b.x,b.y),V4(radius,strength,Float(Brush.allCases.firstIndex(of:brush)!),0),V4(land.h(a),land.h(b),0,0)])
      try submit(sculpt,[[bed,front,params]])
      copy.bed=front.array(Float.self,count:Land.count)
    }
    return copy
  }
  func step(_ floor:[Float],_ water:WaterColumns,steps:Int)throws->WaterColumns {
    guard (1...25).contains(steps),floor.count==Land.count else{throw Violation("capacity")}
    updateBed(floor)
    // CFL bound including the 12 m/s discharge limiter. Subdivide, never discard time.
    let deepest=water.maximumDepth
    guard deepest.isFinite,deepest>=0,deepest<=1000 else{throw Violation("depth")}
    let sub=max(1,Int(ceil(0.04*2*(12+sqrt(9.81*max(deepest*1.2,1)))/(4*0.45))))
    guard sub<=16 else {throw Violation("depth")}
    params.contents().storeBytes(of:Float(0.04)/Float(sub),as:Float.self)
    let count=steps*sub
    let output=try pool.checkout()
    let input=try water.shared(device),target=try output.shared(device)
    // Keep source data read-only across all substeps. Choose parity once so
    // both even and odd step counts always finish in the leased destination.
    // Encode all substeps in one MTL4 command buffer (single residency update
    // and single CPU-GPU handshake) with dispatch-to-dispatch barriers between steps.
    let bedAddr=bed.gpuAddress,frontAddr=front.gpuAddress,paramsAddr=params.gpuAddress
    let inputAddr=input.gpuAddress,targetAddr=target.gpuAddress
    let grid=MTLSize(width:Land.n,height:Land.n,depth:1),group=MTLSize(width:16,height:8,depth:1)
    try withExtendedLifetime((water,output)){
      try backend.run(hydro,count:count,grid,group,extra:[input,target]) { k,table in
        let final=(count-k)%2==1
        let source=k==0 ? inputAddr:(final ? frontAddr:targetAddr)
        table.setAddress(bedAddr,index:0)
        table.setAddress(source,index:1)
        table.setAddress(final ? targetAddr:frontAddr,index:2)
        table.setAddress(paramsAddr,index:3)
      }
    }
    return output
  }
  private func updateBed(_ floor:[Float]) {
    let bytes=floor.count*MemoryLayout<Float>.stride
    let unchanged=hasBed && floor.withUnsafeBytes{raw in
      guard let p=raw.baseAddress else{return true}
      return bytes<=bed.length && memcmp(bed.contents(),p,bytes)==0
    }
    if !unchanged {bed.put(floor);hasBed=true}
  }
  private func submit(_ pipeline:MTLComputePipelineState,_ sets:[[MTLBuffer]],extra:[MTLBuffer]=[])throws{
    let grid=MTLSize(width:Land.n,height:Land.n,depth:1),group=MTLSize(width:16,height:8,depth:1)
    try backend.run(pipeline,sets,grid,group,extra:extra)
  }
}
final class Queue4 {
  let device:MTLDevice
  let queue:MTL4CommandQueue
  let cb:MTL4CommandBuffer
  let allocator:MTL4CommandAllocator
  let table:MTL4ArgumentTable
  let set:MTLResidencySet
  let event:MTLSharedEvent
  private let permanent:Set<ObjectIdentifier>
  private var cachedExtra=[ObjectIdentifier:(buffer:MTLBuffer,stamp:UInt64)]()
  private var accessClock:UInt64=0
  private let extraCacheLimit=8
  var epoch:UInt64=0
  init(_ d:MTLDevice,resources:[MTLBuffer])throws {
    guard let cb=d.makeCommandBuffer(),let q=d.makeMTL4CommandQueue(),let a=d.makeCommandAllocator(),let e=d.makeSharedEvent() else{throw Violation("gpu")}
    device=d;self.cb=cb;queue=q;allocator=a;event=e
    let desc=MTL4ArgumentTableDescriptor();desc.maxBufferBindCount=max(4,resources.count);desc.initializeBindings=true
    table=try d.makeArgumentTable(descriptor:desc)
    set=try d.makeResidencySet(descriptor:MTLResidencySetDescriptor())
    var ids=Set<ObjectIdentifier>();ids.reserveCapacity(resources.count)
    for r in resources {set.addAllocation(r);ids.insert(ObjectIdentifier(r))}
    permanent=ids
    set.commit()
  }
  func run(_ pipeline:MTLComputePipelineState,_ sets:[[MTLBuffer]],_ grid:MTLSize,_ group:MTLSize,extra:[MTLBuffer]=[])throws {
    try run(pipeline,count:sets.count,grid,group,extra:extra) { n,table in
      for (i,b) in sets[n].enumerated(){table.setAddress(b.gpuAddress,index:i)}
    }
  }
  private func ensureResident(_ extra:[MTLBuffer])->[MTLBuffer] {
    guard !extra.isEmpty else{return []}
    accessClock &+= 1
    var toAdd=[MTLBuffer]()
    var active=Set<ObjectIdentifier>();active.reserveCapacity(extra.count)
    for b in extra {
      let id=ObjectIdentifier(b)
      if permanent.contains(id) {continue}
      active.insert(id)
      if cachedExtra[id] != nil {
        cachedExtra[id]!.stamp=accessClock
      } else if !toAdd.contains(where:{ObjectIdentifier($0)==id}) {
        toAdd.append(b)
      }
    }
    guard !toAdd.isEmpty else{return []}
    var toRemove=[MTLBuffer]()
    let projected=cachedExtra.count+toAdd.count
    if projected>extraCacheLimit {
      let need=projected-extraCacheLimit
      let evictable=cachedExtra.filter{!active.contains($0.key)}.sorted{$0.value.stamp<$1.value.stamp}
      for entry in evictable.prefix(need) {
        toRemove.append(entry.value.buffer)
        cachedExtra.removeValue(forKey:entry.key)
      }
    }
    if !toRemove.isEmpty {set.removeAllocations(toRemove)}
    set.addAllocations(toAdd)
    set.commit()
    var overflow=[MTLBuffer]()
    for b in toAdd {
      let id=ObjectIdentifier(b)
      if cachedExtra.count<extraCacheLimit {
        cachedExtra[id]=(b,accessClock)
      } else {
        overflow.append(b)
      }
    }
    return overflow
  }
  func run(_ pipeline:MTLComputePipelineState,count:Int,_ grid:MTLSize,_ group:MTLSize,extra:[MTLBuffer]=[],
           bind:(Int,MTL4ArgumentTable)->Void)throws {
    guard event.signaledValue>=epoch else{throw Violation("gpu")}
    let overflow=ensureResident(extra)
    defer {if !overflow.isEmpty {set.removeAllocations(overflow);set.commit()}}
    allocator.reset()
    cb.beginCommandBuffer(allocator:allocator);cb.useResidencySet(set)
    guard let enc=cb.makeComputeCommandEncoder() else {cb.endCommandBuffer();throw Violation("gpu")}
    enc.label=pipeline.label ?? "Compute"
    enc.setComputePipelineState(pipeline)
    enc.setArgumentTable(table)
    for n in 0..<count {
      if n>0 {enc.barrier(afterEncoderStages:.dispatch,beforeEncoderStages:.dispatch)}
      bind(n,table)
      enc.dispatchThreads(threadsPerGrid:grid,threadsPerThreadgroup:group)
    }
    enc.endEncoding();cb.endCommandBuffer()
    epoch+=1
    try withExtendedLifetime(cb) {
      queue.commit([cb]);queue.signalEvent(event,value:epoch)
      guard event.wait(untilSignaledValue:epoch,timeoutMS:8000) else{throw Violation("gpu")}
    }
  }
}
