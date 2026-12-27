import Foundation
import Metal
import FelicityContracts

/// One flight per in-flight frame. The only owner encodes on its serial
/// executor. The completion handler retains the flight until the GPU retires.
/// No address, allocator or residency list is recycled before that handshake.
final class MetalFlight:@unchecked Sendable {
    let device:MTLDevice
    let command:MTL4CommandBuffer
    let allocator:MTL4CommandAllocator
    private let workingSet:MTLResidencySet
    let vertex,fragment,object,mesh,compute:MTL4ArgumentTable
    private var constants:[MTLBuffer]=[]
    private var page=0,offset=0
    private var submitting=false,failed=false
    private static let bytes=65536
    private var referenced=Set<ObjectIdentifier>()
    private var persistentIDs=Set<ObjectIdentifier>()
    private var workingSetDirty=false
    private var owners=[AnyObject]()
    var cachedFrameAddress:MTLGPUAddress=0
    var constantBuffers:[MTLBuffer] {constants}
    init(_ d:MTLDevice)throws {
        guard let cmd=d.makeCommandBuffer(),let allocator=d.makeCommandAllocator(),
              let block=d.makeBuffer(length:Self.bytes,options:.storageModeShared) else{throw Violation("gpu")}
        device=d;command=cmd;self.allocator=allocator
        constants=[block]
        let residency=MTLResidencySetDescriptor();residency.initialCapacity=128
        workingSet=try d.makeResidencySet(descriptor:residency)
        let layout=MTL4ArgumentTableDescriptor()
        layout.maxBufferBindCount=9;layout.maxTextureBindCount=6;layout.initializeBindings=true
        vertex=try d.makeArgumentTable(descriptor:layout)
        fragment=try d.makeArgumentTable(descriptor:layout)
        object=try d.makeArgumentTable(descriptor:layout)
        mesh=try d.makeArgumentTable(descriptor:layout)
        compute=try d.makeArgumentTable(descriptor:layout)
    }
    func setPersistent(_ ids:Set<ObjectIdentifier>) {
        persistentIDs=ids
    }
    func cacheFrame(_ data:FrameData)->MTLGPUAddress {
        let addr=uniform(data)
        cachedFrameAddress=addr
        return addr
    }
    func clearCachedFrame() {cachedFrameAddress=0}
    func resetAllocator() {
        if submitting {command.endCommandBuffer();submitting=false}
        allocator.reset()
        if !owners.isEmpty {owners.removeAll(keepingCapacity:true)}
    }
    func begin(_ label:String) {
        if submitting {command.endCommandBuffer()}
        allocator.reset()
        if workingSetDirty {
            workingSet.removeAllAllocations()
            workingSetDirty=false
        }
        if !referenced.isEmpty {referenced.removeAll(keepingCapacity:true)}
        if !owners.isEmpty {owners.removeAll(keepingCapacity:true)}
        offset=0;page=0;failed=false;cachedFrameAddress=0
        command.beginCommandBuffer(allocator:allocator)
        command.label=label;submitting=true
        use(constants[0])
    }
    func keep(_ owner:AnyObject) {owners.append(owner)}
    func use(_ allocation:MTLAllocation) {
        let id=ObjectIdentifier(allocation)
        if persistentIDs.contains(id) {return}
        guard referenced.insert(id).inserted else{return}
        owners.append(allocation)
        if let resource=allocation as? MTLResource {
            if resource.storageMode == .memoryless {return}
            if let heap=resource.heap {use(heap);return}
        }
        workingSet.addAllocation(allocation)
        workingSetDirty=true
    }
    /// A block can be passed to any number of stages, including the indirect
    /// terrain draws. Uniform offsets are aligned and immutable until completion.
    func uniform<T>(_ value:T)->MTLGPUAddress {
        let count=MemoryLayout<T>.stride
        guard count<=Self.bytes else{failed=true;return constants[0].gpuAddress}
        if offset+count>Self.bytes {
            if page+1>=constants.count {
                guard let block=device.makeBuffer(length:Self.bytes,options:.storageModeShared)
                else {failed=true;return constants[0].gpuAddress}
                constants.append(block)
            }
            page+=1;offset=0;use(constants[page])
        }
        let b=constants[page],p=offset
        withUnsafeBytes(of:value){raw in
            if let bytes=raw.baseAddress {memcpy(b.contents().advanced(by:p),bytes,raw.count)}
        }
        offset=(offset+count+255) & ~255
        return b.gpuAddress+UInt64(p)
    }
    func pass(_ desc:MTL4RenderPassDescriptor,drawableColor:Bool=false)->DrawPass? {
        var size=desc.depthAttachment?.texture
        if let size {use(size)}
        if let depth=desc.depthAttachment?.resolveTexture {use(depth)}
        for i in 0..<4 {
            if let texture=desc.colorAttachments[i]?.texture {
                size=texture
                if !(drawableColor && i==0) {use(texture)}
            }
            if let output=desc.colorAttachments[i]?.resolveTexture {use(output)}
        }
        guard let size else{return nil}
        desc.renderTargetWidth=size.width;desc.renderTargetHeight=size.height
        desc.defaultRasterSampleCount=size.sampleCount
        guard let e=command.makeRenderCommandEncoder(descriptor:desc) else{return nil}
        e.label="Render pass"
        // MTL4 snapshots argument tables at draw/execute time, so binding once
        // per render encoder avoids redundant per-binding encoder calls.
        e.setArgumentTable(vertex,stages:.vertex)
        e.setArgumentTable(fragment,stages:.fragment)
        e.setArgumentTable(object,stages:.object)
        e.setArgumentTable(mesh,stages:.mesh)
        return DrawPass(gpu:e,flight:self)
    }
    func dispatch(_ label:String,_ state:MTLComputePipelineState,buffers:[MTLBuffer],input:MTLGPUAddress?=nil,
                  textures:[MTLTexture]=[],wait:MTLStages=[])throws->MTL4ComputeCommandEncoder {
        guard let e=command.makeComputeCommandEncoder() else{throw Violation("gpu")}
        e.label=label
        if !wait.isEmpty {e.barrier(afterQueueStages:wait,beforeStages:.dispatch)}
        e.setComputePipelineState(state)
        if let input {compute.setAddress(input,index:0)}
        for (i,b) in buffers.enumerated() {
            use(b);compute.setAddress(b.gpuAddress,index:i+(input==nil ? 0:1))
        }
        for (i,t) in textures.enumerated() {use(t);compute.setTexture(t.gpuResourceID,index:i)}
        e.setArgumentTable(compute)
        return e
    }
    func copy(_ src:MTLTexture,to dst:MTLTexture)throws {
        use(src);use(dst)
        guard let e=command.makeComputeCommandEncoder() else{throw Violation("gpu")}
        e.label="Road preview • hold previous composite"
        e.barrier(afterQueueStages:[.fragment,.dispatch,.machineLearning],beforeStages:.blit)
        e.copy(sourceTexture:src,destinationTexture:dst)
        e.barrier(afterStages:.blit,beforeQueueStages:[.fragment,.dispatch])
        e.endEncoding()
    }
    func read(_ src:MTLTexture,to dst:MTLBuffer)throws {
        use(src);use(dst)
        guard let e=command.makeComputeCommandEncoder() else{throw Violation("photoError")}
        e.label="Metal frame • readback"
        e.barrier(afterQueueStages:.fragment,beforeStages:.blit)
        e.copy(sourceTexture:src,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),
               sourceSize:MTLSize(width:src.width,height:src.height,depth:1),destinationBuffer:dst,
               destinationOffset:0,destinationBytesPerRow:src.width*4,destinationBytesPerImage:src.width*src.height*4)
        e.endEncoding()
    }
    func submit(to queue:MTL4CommandQueue,drawable:MTLDrawable?=nil,
                completion:@escaping @Sendable (MTL4CommitFeedback)->Void)throws {
        if failed {
            command.endCommandBuffer();submitting=false
            if workingSetDirty {workingSet.removeAllAllocations();workingSetDirty=false}
            throw Violation("capacity")
        }
        let usedTransient=workingSetDirty
        if usedTransient {
            workingSet.commit()
            command.useResidencySet(workingSet)
        }
        command.endCommandBuffer();submitting=false
        let options=MTL4CommitOptions()
        options.addFeedbackHandler{ [self] result in
            // Only the feedback callback releases these references. Do this
            // before waking the slot so a paused frame cannot pin a discarded
            // map, a large photo readback, or a superseded preview.
            if usedTransient {
                workingSet.removeAllAllocations()
                workingSet.commit()
                workingSetDirty=false
            }
            if !owners.isEmpty {owners.removeAll(keepingCapacity:true)}
            if constants.count>2 {constants.removeLast(constants.count-2)}
            completion(result)
        }
        if let drawable {queue.waitForDrawable(drawable)}
        queue.commit([command],options:options)
        if let drawable {queue.signalDrawable(drawable)}
    }
}
/// Synchronous only for the explicit readback workflows (photographs,
/// asset baking and test captures). Normal gameplay never waits for feedback.
final class MetalReadback:@unchecked Sendable {
    private let gate=DispatchSemaphore(value:0)
    private var failure:Error?
    func finish(_ result:MTL4CommitFeedback){failure=result.error;gate.signal()}
    func wait()throws {
        guard gate.wait(timeout:.now()+20) == .success else{throw Violation("GPU readback timeout")}
        if let failure {throw failure}
    }
}

struct DrawPass {
    let gpu:MTL4RenderCommandEncoder
    let flight:MetalFlight
    @inline(__always) func address(_ addr:MTLGPUAddress,_ index:Int,_ stages:MTLRenderStages) {
        if stages.contains(.vertex){flight.vertex.setAddress(addr,index:index)}
        if stages.contains(.fragment){flight.fragment.setAddress(addr,index:index)}
        if stages.contains(.object){flight.object.setAddress(addr,index:index)}
        if stages.contains(.mesh){flight.mesh.setAddress(addr,index:index)}
    }
    func buffer(_ b:MTLBuffer?,_ index:Int,_ stage:MTLRenderStages = .vertex,offset:Int=0) {
        if let b {flight.use(b)}
        let table=stage == .fragment ? flight.fragment:stage == .object ? flight.object:stage == .mesh ? flight.mesh:flight.vertex
        table.setAddress((b?.gpuAddress ?? 0)+UInt64(offset),index:index)
    }
    func uniform<T>(_ data:T,_ index:Int,_ stages:MTLRenderStages) {
        let addr:MTLGPUAddress
        if index==0,T.self==FrameData.self,flight.cachedFrameAddress != 0 {
            addr=flight.cachedFrameAddress
        }else{
            addr=flight.uniform(data)
        }
        address(addr,index,stages)
    }
    func sample(_ texture:MTLTexture,_ index:Int) {
        flight.use(texture)
        flight.fragment.setTexture(texture.gpuResourceID,index:index)
    }
    func indexed(_ range:Range<Int>,type:MTLIndexType,indices:MTLBuffer,instances:Int,base:Int=0,baseInstance:Int=0) {
        let stride=type == .uint16 ? 2:4
        flight.use(indices)
        gpu.drawIndexedPrimitives(primitiveType:.triangle,indexCount:range.count,indexType:type,
            indexBuffer:indices.gpuAddress+UInt64(range.lowerBound*stride),indexBufferLength:range.count*stride,
            instanceCount:instances,baseVertex:base,baseInstance:baseInstance)
    }
}
