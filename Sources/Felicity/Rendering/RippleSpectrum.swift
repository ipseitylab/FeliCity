import Foundation
import simd
import Metal
import FelicityContracts

/// A periodic 24 m patch of directional gravity-capillary waves. Integer
/// harmonics keep both the spatial seam and the clock rollover continuous.
/// Steepness, rather than displacement, is accumulated for specular shading.
struct RippleSpectrum {
    static let count=80
    static let pixels=256
    static func modes()->[V4] {
        var waves=[V4]()
        var used=Set<SIMD2<Int>>()
        let tau=Float.pi*2
        for i in 0..<count {
            let r=Float(i)/Float(count)
            let scale=3.7*powf(25.6,r)
            let spread=hashF(i+333)+hashF(179*i+39)-1
            var phi=1.03+spread*2.03+(i%9==3 ? .pi:0)
            var frequency=SIMD2<Int>.zero
            repeat {
                frequency=SIMD2(Int((cos(phi)*scale).rounded()),Int((sin(phi)*scale).rounded()))
                phi+=0.859
            }while used.contains(frequency)
            used.insert(frequency)
            let axis=V2(Float(frequency.x),Float(frequency.y))
            let k=length(axis)*tau/24
            let omega=sqrt(9.81*k+0.000074*k*k*k)
            let speed=(omega/tau*1024).rounded()/1024
            let steepness=(0.009+0.011*sin(r*3.11))*(0.57+0.8*hashF(i+502))
            let d=unit(axis)*steepness
            waves += [V4(axis.x,axis.y,speed,hashF(i+31860)),V4(d.x,d.y,steepness*(0.6+r*0.5),0)]
        }
        return waves
    }
    let pipeline:MTLComputePipelineState
    let modesBuffer:MTLBuffer
    init(_ device:MTLDevice,_ lib:MetalProgram)throws {
        pipeline=try lib.compute("riverSpectrum")
        let coefficients=Self.modes()
        guard let b=device.makeBuffer(length:coefficients.count*16,options:.storageModeShared) else{throw Violation("capacity")}
        b.put(coefficients);b.label="Directional wave components";modesBuffer=b
    }
    static func texture(_ device:MTLDevice)throws->MTLTexture {
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:pixels,height:pixels,mipmapped:true)
        desc.storageMode = .private;desc.usage = [.shaderRead,.shaderWrite]
        guard let t=device.makeTexture(descriptor:desc) else{throw Violation("capacity")}
        t.label="Current • filtered slope moments"
        return t
    }
    func encode(_ flight:MetalFlight,output:MTLTexture,time:Float)throws {
        let input=flight.uniform(V2(time,Float(Self.count)))
        let compute=try flight.dispatch("Surface slope / directional spectrum",pipeline,buffers:[modesBuffer],textures:[output])
        flight.compute.setAddress(input,index:1)
        compute.dispatchThreads(threadsPerGrid:MTLSize(width:Self.pixels,height:Self.pixels,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
        compute.barrier(afterEncoderStages:.dispatch,beforeEncoderStages:.blit)
        compute.generateMipmaps(texture:output)
        compute.endEncoding()
    }
}
