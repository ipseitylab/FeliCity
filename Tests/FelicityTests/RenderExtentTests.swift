import Foundation
import Testing
import Metal
import MetalFX
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct RenderExtentTests {
    @Test func deviceLimitIsMagnificationNotInputFraction()throws {
        let cases=[(1920,1080,1248,702),(3840,2160,1920,1080),(5120,2880,1920,1080),(2880,5120,1080,1920)]
        for (w,h,x,y) in cases {
            let src=try RenderExtent(width:w,height:h,mode:.temporal,low:false,minimum:1,maximum:3)
            #expect(src.width==x && src.height==y)
            #expect(src.width*h==w*src.height)
        }
    }
    @Test func integerEdgesRespectBothDeviceLimits()throws {
        for (w,h) in [(33,49),(1511,941),(3024,1910),(3840,2160),(4979,3017),(8192,4608)] {
            for upper in [1.0,1.5,2.0,3.0] {
                for low in [true,false] {
                    let src=try RenderExtent(width:w,height:h,mode:.temporal,low:low,minimum:1,maximum:upper)
                    #expect(Double(w)/Double(src.width)<=upper && src.width<=w)
                    #expect(Double(h)/Double(src.height)<=upper && src.height<=h)
                }
            }
        }
        let low=try RenderExtent(width:5120,height:2880,mode:.temporal,low:true,minimum:1,maximum:3)
        #expect(low.width==1707 && low.height==960)
        let native=try RenderExtent(width:3024,height:1910,mode:.native,low:true,minimum:1,maximum:3)
        #expect(native.width==3024 && native.height==1910)
        let bounded=try RenderExtent(width:1920,height:1080,mode:.temporal,low:false,minimum:2,maximum:3)
        #expect(bounded.width==960 && bounded.height==540)
        #expect(throws:Violation.self) {try RenderExtent(width:Int.max,height:512,mode:.temporal,low:false,minimum:1,maximum:3)}
        #expect(throws:Violation.self) {try RenderExtent(width:512,height:512,mode:.temporal,low:false,minimum:1,maximum:.nan)}
    }
    @Test func metal4TemporalUsesReducedAttachmentsAndFullSizePreview()throws {
        let d=try #require(MTLCreateSystemDefaultDevice())
        let compiler=try GPU.library(d).compiler
        let maxScale=MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device:d)
        try autoreleasepool {
            let t=try Targets(d,compiler:compiler,w:1920,h:1080,mode:.temporal,cap:768<<20,low:false)
            let scaler=try #require(t.temporal)
            #expect(maxScale<1.01 || t.reconstructing)
            #expect(scaler.inputWidth==t.width && scaler.inputHeight==t.height)
            #expect(t.depth.width==t.width && t.motion.height==t.height)
            let samples=d.supportsTextureSampleCount(4) ? 4:1
            for (target,resolved) in [(t.tileColor,t.color),(t.tileMotion,t.motion),(t.tileDepth,t.depth)] {
                #expect(target.sampleCount==samples && resolved.sampleCount==1)
                #expect(target.pixelFormat==resolved.pixelFormat)
                #expect(target.width==t.width && target.height==t.height)
                #expect(samples==1 || target.storageMode == .memoryless)
            }
            #expect(t.output.width==1920 && t.output.height==1080)
            #expect(t.editBytes==0)
            try t.editSurfaces(mask:true,blend:true,time:1)
            #expect(t.ghost?.width==1920 && t.baseline?.height==1080)
            #expect(t.editBytes>0 && t.editBytes<=t.editBudget)
            try t.editSurfaces(mask:false,blend:false,time:1.5)
            #expect(t.editBytes==0 && t.ghostDepth==nil)
            print("MTL4FX scaler • \(scaler.inputWidth) × \(scaler.inputHeight) to \(scaler.outputWidth) × \(scaler.outputHeight) • MetalFX limit \(maxScale)×")
        }
    }
}

/// A single nonfinite green sample from history must not turn a neutral
/// surface magenta. Valid violet pixels must survive without a hue filter.
@Test func temporalOutputRejectsOnlyBrokenHistory()throws {
    let d=try #require(MTLCreateSystemDefaultDevice())
    let flight=try MetalFlight(d)
    let queue=try #require(d.makeMTL4CommandQueue())
    let finish=try GPU.library(d).render("screen",fragment:"finish",output:.display)
    func texture(_ format:MTLPixelFormat,_ usage:MTLTextureUsage)throws->MTLTexture {
        let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:4,height:1,mipmapped:false)
        spec.storageMode = .shared;spec.usage=usage
        return try #require(d.makeTexture(descriptor:spec))
    }
    let source=try texture(.rgba16Float,.shaderRead)
    let history=try texture(.rgba16Float,.shaderRead)
    let result=try texture(.bgra8Unorm,.renderTarget)
    let neutral=SIMD4<Float16>(0.5,0.5,0.5,1)
    let purple=SIMD4<Float16>(0.5,0,0.5,1)
    let region=MTLRegionMake2D(0,0,4,1)
    func upload(_ target:MTLTexture,_ colors:[SIMD4<Float16>]) {
        colors.withUnsafeBytes {
            target.replace(region:region,mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:$0.count)
        }
    }
    upload(source,[neutral,neutral,neutral,neutral])
    upload(history,[[0.5,.nan,0.5,1],[.infinity,0.5,0.5,1],neutral,purple])
    flight.begin("Check temporal RGB recovery")
    let pass=MTL4RenderPassDescriptor()
    pass.colorAttachments[0].texture=result
    pass.colorAttachments[0].storeAction = .store
    let encoder=try #require(flight.pass(pass))
    encoder.gpu.setRenderPipelineState(finish)
    for i in 0...2 {encoder.sample(history,i)}
    encoder.sample(source,3)
    encoder.uniform(PresentationData(view:V4(4,1,0,1)),0,.fragment)
    encoder.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:3)
    encoder.gpu.endEncoding()
    let receipt=MetalReadback()
    try flight.submit(to:queue){receipt.finish($0)}
    try receipt.wait()
    var pixels=[UInt8](repeating:0,count:16)
    pixels.withUnsafeMutableBytes {
        result.getBytes($0.baseAddress!,bytesPerRow:16,from:region,mipmapLevel:0)
    }
    for i in [0,4,8] {
        #expect(pixels[i]>100)
        #expect(pixels[i]==pixels[i+1] && pixels[i]==pixels[i+2])
    }
    #expect(Int(min(pixels[12],pixels[14]))>Int(pixels[13])+48)
}
