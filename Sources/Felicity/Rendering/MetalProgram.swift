import Foundation
import Metal
import os
import FelicityContracts

/// One immutable shader library and Metal 4 compiler for the renderer, the
/// solvers and the catalogue studio. The cache keys come solely from engine
/// entry points and the small set of attachment layouts below.
final class MetalProgram:@unchecked Sendable {
    // The world is resolved in tile memory before MetalFX. UI, thumbnails,
    // depth-only passes and construction overlays remain single-sample.
    static func worldSamples(_ device:MTLDevice)->Int {
        device.supportsTextureSampleCount(4) ? 4:1
    }
    enum Output:Hashable,Sendable {
        case depth,lit,mask,portrait,display,particles
        var formats:[MTLPixelFormat] {
            switch self {
            case .depth:[]
            case .lit,.particles:[.rgba16Float,.rg16Float]
            case .mask,.portrait:[.rgba8Unorm]
            case .display:[.bgra8Unorm]
            }
        }
    }
    struct RenderSpec:Hashable,Sendable {
        let vertex:String
        let mesh,fragment:String?
        let output:Output
        let indirect:Bool
        init(_ vertex:String,mesh:String?=nil,fragment:String?=nil,output:Output,indirect:Bool=false) {
            self.vertex=vertex;self.mesh=mesh;self.fragment=fragment;self.output=output;self.indirect=indirect
        }
    }
    let compiler:MTL4Compiler
    let shaders:MTLLibrary
    private let lock=NSLock()
    private var kernels=[String:MTLComputePipelineState]()
    private var pipelines=[RenderSpec:MTLRenderPipelineState]()
    init(_ d:MTLDevice)throws {
        guard d.hasUnifiedMemory,d.supportsFamily(.metal4) else{throw Violation("metal41Required")}
        let configuration=MTL4CompilerDescriptor()
        configuration.label="FeliCity • MSL 4.1"
        compiler=try d.makeCompiler(descriptor:configuration)
        if let url=Bundle.main.url(forResource:"World41",withExtension:"metallib") {
            shaders=try d.makeLibrary(URL:url)
        }else{
            #if FELICITY_PLAYER
            throw Violation("shader")
            #else
            guard let file=Bundle.module.url(forResource:"World",withExtension:"metal",subdirectory:"Resources") else{throw Violation("shader")}
            let options=MTLCompileOptions();options.languageVersion = .version4_1;options.mathMode = .safe
            let world=MTL4LibraryDescriptor()
            world.name="World41";world.source=try String(contentsOf:file,encoding:.utf8);world.options=options
            shaders=try compiler.makeLibrary(descriptor:world)
            #endif
        }
    }
    private func stage(_ name:String)->MTL4LibraryFunctionDescriptor {
        let function=MTL4LibraryFunctionDescriptor()
        function.library=shaders;function.name=name
        return function
    }
    func arguments(_ name:String,at index:Int)throws->MTLArgumentEncoder {
        guard let fn=shaders.makeFunction(name:name) else{throw Violation("shader")}
        return fn.makeArgumentEncoder(bufferIndex:index)
    }
    func compute(_ name:String)throws->MTLComputePipelineState {
        if let state=lock.withLock({kernels[name]}) {return state}
        let desc=MTL4ComputePipelineDescriptor()
        desc.label=name;desc.computeFunctionDescriptor=stage(name)
        let state=try compiler.makeComputePipelineState(descriptor:desc)
        return lock.withLock {
            if let existing=kernels[name] {return existing}
            kernels[name]=state
            return state
        }
    }
    func render(_ vertex:String,mesh:String?=nil,fragment:String?=nil,
                output:Output,indirect:Bool=false)throws->MTLRenderPipelineState {
        let key=RenderSpec(vertex,mesh:mesh,fragment:fragment,output:output,indirect:indirect)
        if let state=lock.withLock({pipelines[key]}) {return state}
        let descriptor:MTL4PipelineDescriptor
        let samples=output == .lit || output == .particles ? Self.worldSamples(compiler.device):1
        if let mesh {
            let d=MTL4MeshRenderPipelineDescriptor()
            d.rasterSampleCount=samples
            d.objectFunctionDescriptor=stage(vertex)
            d.meshFunctionDescriptor=stage(mesh)
            if let fragment {d.fragmentFunctionDescriptor=stage(fragment)}
            d.supportIndirectCommandBuffers=indirect ? .enabled:.disabled
            for (i,format) in output.formats.enumerated(){d.colorAttachments[i].pixelFormat=format}
            descriptor=d
        }else{
            let d=MTL4RenderPipelineDescriptor()
            d.rasterSampleCount=samples
            d.vertexFunctionDescriptor=stage(vertex)
            if let fragment {d.fragmentFunctionDescriptor=stage(fragment)}
            d.supportIndirectCommandBuffers=indirect ? .enabled:.disabled
            for (i,format) in output.formats.enumerated(){d.colorAttachments[i].pixelFormat=format}
            if output == .particles {
                // Premultiplied scattering, with scene motion preserved for MetalFX.
                d.colorAttachments[0].blendingState = .enabled
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[1].writeMask=[]
            }
            descriptor=d
        }
        descriptor.label=vertex+" / "+(fragment ?? "depth")
        let state=try compiler.makeRenderPipelineState(descriptor:descriptor)
        return lock.withLock {
            if let existing=pipelines[key] {return existing}
            pipelines[key]=state
            return state
        }
    }
    /// Compile all requested pipelines concurrently via MTL4Compiler without
    /// serializing on the cache lock.
    func precompile(compute names:[String],render specs:[RenderSpec])throws {
        let total=names.count+specs.count
        guard total>0 else{return}
        let workers=min(6,max(2,ProcessInfo.processInfo.activeProcessorCount/2),total)
        let cursor=OSAllocatedUnfairLock(initialState:(next:0,error:(any Error)?.none))
        DispatchQueue.concurrentPerform(iterations:workers) { _ in
            while true {
                let index:Int?=cursor.withLock { state in
                    if state.error != nil || state.next>=total {return nil}
                    let i=state.next;state.next+=1;return i
                }
                guard let i=index else{return}
                do {
                    if i<names.count {
                        _=try compute(names[i])
                    }else{
                        let s=specs[i-names.count]
                        _=try render(s.vertex,mesh:s.mesh,fragment:s.fragment,output:s.output,indirect:s.indirect)
                    }
                }catch{
                    cursor.withLock { state in if state.error==nil {state.error=error} }
                    return
                }
            }
        }
        if let err=cursor.withLock({$0.error}) {throw err}
    }
}

enum GPU {
    private final class Repository:@unchecked Sendable {
        private var current:MetalProgram?
        private let lock=NSLock()
        func library(_ d:MTLDevice)throws->MetalProgram {
            try lock.withLock {
                if let current,current.compiler.device.registryID==d.registryID {return current}
                let program=try MetalProgram(d)
                current=program
                return program
            }
        }
    }
    private static let shared=Repository()
    static func library(_ d:MTLDevice)throws->MetalProgram {try shared.library(d)}
}
