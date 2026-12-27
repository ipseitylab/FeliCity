import FelicityContracts
import Metal
import MetalFX

struct Probe {
  let device: MTLDevice
  let grid = MTLSize(width: 257, height: 129, depth: 1)
  let group = MTLSize(width: 16, height: 8, depth: 1)

  func run(library: MTLLibrary, compiler: MTL4Compiler) throws {
    let function = MTL4LibraryFunctionDescriptor()
    function.name = "exchange_depth"
    function.library = library
    let compute = MTL4ComputePipelineDescriptor()
    compute.computeFunctionDescriptor = function
    let pipeline = try compiler.makeComputePipelineState(descriptor: compute)
    let count = grid.width * grid.height
    var size = SIMD2(UInt32(grid.width), UInt32(grid.height))
    let values = (0..<count).map { i in
      i % 11 == 0 ? UInt32.max : (i % 7 == 0 ? 0 : UInt32(i) &* 2_654_435_761)
    }
    guard let a = device.makeBuffer(bytes: values, length: count * 4, options: .storageModeShared),
      let b = device.makeBuffer(length: count * 4, options: .storageModeShared),
      let c = device.makeBuffer(bytes: &size, length: 8, options: .storageModeShared)
    else { throw Violation("UMA allocation failed") }
    let buffers = [a, b, c]
    let expected = try Rules.exchange(values, width: grid.width)
    try dispatch4(pipeline, buffers)
    let actual = UnsafeBufferPointer(
      start: b.contents().assumingMemoryBound(to: UInt32.self), count: count)
    let sum = values.reduce(UInt64(0)) { $0 + UInt64($1) }
    let after = actual.reduce(UInt64(0)) { $0 + UInt64($1) }
    guard actual.elementsEqual(expected), sum == after else { throw Violation("GPU mismatch") }
    print("Metal 4.1 | \(count) cells | CPU = GPU | sum \(sum) -> \(after)")
  }

  private func dispatch4(_ state: MTLComputePipelineState, _ buffers: [MTLBuffer]) throws {
    guard let queue = device.makeMTL4CommandQueue(), let allocator = device.makeCommandAllocator(),
      let command = device.makeCommandBuffer(), let done = device.makeSharedEvent()
    else { throw Violation("Metal 4 submission unavailable") }
    let desc = MTL4ArgumentTableDescriptor()
    desc.maxBufferBindCount = buffers.count
    let table = try device.makeArgumentTable(descriptor: desc)
    let residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
    for (i, buffer) in buffers.enumerated() {
      residency.addAllocation(buffer)
      table.setAddress(buffer.gpuAddress, index: i)
    }
    residency.commit()
    command.beginCommandBuffer(allocator: allocator)
    command.useResidencySet(residency)
    guard let encoder = command.makeComputeCommandEncoder() else {
      throw Violation("No Metal 4 encoder")
    }
    encoder.setComputePipelineState(state)
    encoder.setArgumentTable(table)
    encoder.dispatchThreads(threadsPerGrid: grid, threadsPerThreadgroup: group)
    encoder.endEncoding()
    command.endCommandBuffer()
    try withExtendedLifetime((buffers, allocator, command, table, residency, state, queue)) {
      queue.commit([command])
      queue.signalEvent(done, value: 1)
      guard done.wait(untilSignaledValue: 1, timeoutMS: 10000) else {
        throw Violation("Metal 4 timeout")
      }
    }
  }

  func verify(libraries: [String]) throws {
    let physical = ProcessInfo.processInfo.physicalMemory
    let working = device.recommendedMaxWorkingSetSize
    let capacity = try Capacity(physicalBytes: physical, workingSetBytes: working)
    print(
      "\(device.name) | UMA \(device.hasUnifiedMemory) | RAM \(physical) | recommended \(working) B"
    )
    print(
      "MetalFX temporal \(MTLFXTemporalScalerDescriptor.supportsDevice(device)) | spatial \(MTLFXSpatialScalerDescriptor.supportsDevice(device)) | RT \(device.supportsRaytracing) | tier2 \(device.argumentBuffersSupport == .tier2)"
    )
    print(
      "Design cap \(capacity.limitMiB) MiB | "
        + Pool.allCases.map { "\($0.rawValue)=\(capacity[$0])" }.joined(separator: " "))
    guard device.hasUnifiedMemory, device.supportsFamily(.metal4),
      libraries.count<=1
    else {throw Violation("Requires Metal 4.1 on Apple Silicon and at most one metallib path")}
    let compiler=try device.makeCompiler(descriptor:MTL4CompilerDescriptor())
    func load()throws->MTLLibrary {
      if let path=libraries.first {return try device.makeLibrary(URL:URL(fileURLWithPath:path))}
      let code = try String(contentsOfFile: "Shaders/Contract.metal", encoding: .utf8)
      let opts = MTLCompileOptions()
      opts.mathMode = .safe
      opts.languageVersion = .version4_1
      let desc=MTL4LibraryDescriptor()
      desc.name="Contract41";desc.source=code;desc.options=opts
      return try compiler.makeLibrary(descriptor:desc)
    }
    try run(library:load(),compiler:compiler)
  }
}
