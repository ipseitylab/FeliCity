import Metal
import simd
import FelicityContracts

/// One reusable RGBA16F surface, shared between command buffers on the
/// same Metal 4 queue. Changing the camera inside the window costs no
/// raster work. There is no persistent surface while the overlay is off.
@MainActor final class FieldPass {
    private let pipeline:MTLComputePipelineState
    private var previous:DistrictWindow?
    private(set) var texture:MTLTexture?
    private(set) var builds=0
    init(_ lib:MetalProgram)throws {
        pipeline=try lib.compute("serviceField")
    }
    func encode(_ device:MTLDevice,_ flight:MetalFlight,city:City,graph:StreetGraph?,version:UInt64,
                mode:ServiceLayer,selection:V2?=nil,frame:inout FrameData)throws {
        guard mode != .normal else {
            previous=nil;texture=nil;return
        }
        let window=DistrictWindow(mode,city,revision:version,selection:selection)
        frame.district=window.transform
        guard previous != window || texture==nil else{return}
        var field=FieldSamples(window)
        if mode.roads {
            if let graph {field.roads(city.town,graph,traffic:city.traffic,flow:city.roadFlow)}
        }else if mode.survey {field.survey(city,graph:graph)}
        else if mode == .geology {field.resources(city.land)}
        else if mode.economic {field.assessments(city.town)}
        else{
            field.buildings(city.town)
        }
        let n=FieldSamples.pixels
        if texture==nil {
            let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:n,height:n,mipmapped:false)
            spec.storageMode = .private;spec.usage = [.shaderWrite,.shaderRead]
            texture=device.makeTexture(descriptor:spec)
            texture?.label="Civic coverage and stacked road speeds"
        }
        guard let texture else{throw Violation("capacity")}
        func upload<T>(_ items:[T])throws->MTLBuffer{
            let size=max(32,items.count*MemoryLayout<T>.stride)
            guard let copy=device.makeBuffer(length:size,options:.storageModeShared) else{throw Violation("capacity")}
            if !items.isEmpty {copy.put(items)}
            return copy
        }
        let buffers=try [upload(field.slots),upload(field.cells.flatMap{$0}),upload(field.shapes)]
        let input=flight.uniform(SIMD4<UInt32>(UInt32(FieldSamples.divisions),UInt32(mode.rawValue),window.breeze.x.bitPattern,window.breeze.y.bitPattern))
        let pass=try flight.dispatch("Map coverage and lane speeds",pipeline,buffers:buffers,input:input,
                                     textures:[texture],wait:[.fragment,.dispatch])
        pass.dispatchThreads(threadsPerGrid:MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
        pass.endEncoding()
        previous=window;builds+=1
    }
}
