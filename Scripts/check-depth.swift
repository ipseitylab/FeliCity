import Foundation
import Metal

// Exercise the very same reversed-Z reduction used by the indirect draw pass.
// Run with xcrun swift Scripts/check-depth.swift <path to World41.metallib>.
struct DepthFailure: Error, CustomStringConvertible {
    let description: String
    init(_ detail: String) { description = detail }
}

func validate(_ d: MTLDevice, _ state: MTLComputePipelineState, w: Int, h: Int) throws {
    let cols = (w + 15) / 16, rows = (h + 15) / 16
    let pitch = ((w + 63) / 64) * 64
    let src = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
    src.storageMode = .private
    src.usage = [.renderTarget, .shaderRead]
    let dst = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: cols, height: rows, mipmapped: false)
    dst.storageMode = .shared
    dst.usage = [.shaderWrite, .shaderRead]
    guard let first = d.makeTexture(descriptor: src), let last = d.makeTexture(descriptor: dst),
          let staging = d.makeBuffer(length: pitch * 4 * h, options: .storageModeShared),
          let allocator = d.makeCommandAllocator(), let queue = d.makeMTL4CommandQueue(),
          let command = d.makeCommandBuffer(), let done = d.makeSharedEvent()
    else { throw DepthFailure("Metal 4 allocation") }

    let source = staging.contents().bindMemory(to: Float.self, capacity: pitch * h)
    var expected = [Float](repeating: 1, count: rows * cols)
    for y in 0..<h {
        for x in 0..<w {
            let k = (y / 16) * cols + x / 16
            let tid = (y % 16) * 16 + x % 16
            // Sweep the minimum through all lanes. Keep one entire tile at one.
            let tiny: Float = k.isMultiple(of: 17) ? 0 : Float(1 + k % 511) / 4096
            let z: Float = k == 256 ? 1 : (tid == k % 256 ? tiny : Float(512 + tid) / 1024)
            source[y * pitch + x] = z
            expected[k] = min(expected[k], z)
        }
    }
    for y in 0..<rows {
        for x in 0..<cols where (x+1)*16 > w || (y+1)*16 > h {
            expected[y * cols + x] = 0
        }
    }
    let descriptor = MTL4ArgumentTableDescriptor()
    descriptor.maxTextureBindCount = 2
    let table = try d.makeArgumentTable(descriptor: descriptor)
    table.setTexture(first.gpuResourceID, index: 0)
    table.setTexture(last.gpuResourceID, index: 1)
    let set = try d.makeResidencySet(descriptor: MTLResidencySetDescriptor())
    set.addAllocation(staging)
    set.addAllocation(first)
    set.addAllocation(last)
    set.commit()
    command.beginCommandBuffer(allocator: allocator)
    command.useResidencySet(set)
    guard let enc = command.makeComputeCommandEncoder() else { throw DepthFailure("Missing encoder") }
    enc.copy(sourceBuffer: staging, sourceOffset: 0, sourceBytesPerRow: pitch * 4, sourceBytesPerImage: pitch * 4 * h,
             sourceSize: MTLSize(width: w, height: h, depth: 1), destinationTexture: first,
             destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
    enc.barrier(afterStages: .blit, beforeQueueStages: .dispatch)
    enc.endEncoding()
    guard let compute = command.makeComputeCommandEncoder() else { throw DepthFailure("Missing dispatch") }
    compute.setComputePipelineState(state)
    compute.setArgumentTable(table)
    compute.dispatchThreadgroups(threadgroupsPerGrid: MTLSize(width: cols, height: rows, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    compute.endEncoding()
    command.endCommandBuffer()
    try withExtendedLifetime((queue, first, last, staging, set, allocator, command, table, state)) {
        queue.commit([command])
        queue.signalEvent(done, value: 1)
        guard done.wait(untilSignaledValue: 1, timeoutMS: 10000) else { throw DepthFailure("Timeout") }
    }
    var actual = [Float](repeating: -1, count: expected.count)
    last.getBytes(&actual, bytesPerRow: cols * 4, from: MTLRegionMake2D(0, 0, cols, rows), mipmapLevel: 0)
    for i in expected.indices where actual[i].bitPattern != expected[i].bitPattern {
        throw DepthFailure("Reversed depth \(w) × \(h), tile \(i), got \(actual[i]), expected \(expected[i])")
    }
    print("Hi-Z \(w) × \(h) • \(actual.count) tile minima • exact")
}

guard CommandLine.arguments.count == 2, let d = MTLCreateSystemDefaultDevice(), d.supportsFamily(.metal4) else {
    throw DepthFailure("Expected World41.metallib and Metal 4")
}
let compiler = try d.makeCompiler(descriptor: MTL4CompilerDescriptor())
let entry = MTL4LibraryFunctionDescriptor()
entry.library = try d.makeLibrary(URL: URL(fileURLWithPath: CommandLine.arguments[1]))
entry.name = "minDepth"
let config = MTL4ComputePipelineDescriptor()
config.computeFunctionDescriptor = entry
let pipeline = try compiler.makeComputePipelineState(descriptor: config)
for (w,h) in [(1,1), (256,272), (257,129), (1693,1070), (1920,1080)] {
    try autoreleasepool { try validate(d, pipeline, w: w, h: h) }
}
