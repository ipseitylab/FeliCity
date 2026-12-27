import Foundation
import Metal
import Testing
import simd
@testable import Felicity

struct VisualStudioTests {
    private func table() throws -> DisplayCube {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).cube")
        defer{try? FileManager.default.removeItem(at:url)}
        let header="TITLE \"Sunlight\"\nLUT_3D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
        for bad in ["LUT_3D_SIZE 99",header+"0 1 0\n",header+String(repeating:"nan 0 0\n",count:8),
                    header+String(repeating:"0 1 0\n",count:9)] {
            try Data(bad.utf8).write(to:url)
            #expect(throws:(any Error).self){try DisplayCube(url)}
        }
        try Data((header+String(repeating:"0.25 0.5 1  # cool\n",count:8)).utf8).write(to:url)
        return try DisplayCube(url)
    }
    @Test func visualSaveRoundTrip()throws{
        var look=VisualSettings()
        #expect(!look.usesLens && look.valid)
        look.manualSun=true;look.elevation=60;look.azimuth=90
        #expect(abs(look.sun.x-0.5)<0.0001 && abs(length(look.sun)-1)<0.0001)
        look.cube=try table();look.aperture=0.6;look.exposure=1
        #expect(look.usesLens && look.valid)
        let save=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:save)}
        var c=try City.start(sample:false)
        c.rig.visual=look
        try WorldFile.write(c,to:save)
        let loaded=try WorldFile.read(save)
        #expect(loaded.rig.visual==look)
        look.cube?.maximum.x=0
        #expect(!look.valid)
        c.rig.visual=look
        #expect(throws:(any Error).self){try WorldFile.write(c,to:save)}
        #expect(try WorldFile.read(save).rig==loaded.rig)
    }
    @Test func lensUsesLoadedTableOnMetal()throws{
        let d=try #require(MTLCreateSystemDefaultDevice())
        let flight=try MetalFlight(d),queue=try #require(d.makeMTL4CommandQueue())
        let pipeline=try GPU.library(d).render("screen",fragment:"lensFinish",output:.display)
        let side=8
        func texture(_ format:MTLPixelFormat)throws->MTLTexture{
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:side,height:side,mipmapped:false)
            desc.storageMode = .shared;desc.usage=[.shaderRead,.renderTarget]
            return try #require(d.makeTexture(descriptor:desc))
        }
        let hdr=try texture(.rgba16Float),depth=try texture(.depth32Float),target=try texture(.bgra8Unorm)
        let region=MTLRegionMake2D(0,0,side,side)
        let gray=SIMD4<Float16>(0.05,0.05,0.05,1)
        [SIMD4<Float16>](repeating:gray,count:side*side).withUnsafeBytes{
            hdr.replace(region:region,mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:8*side)
        }
        [Float](repeating:0.1,count:side*side).withUnsafeBytes{
            depth.replace(region:region,mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:4*side)
        }
        var v=VisualSettings()
        v.cube=try table();v.bloom=0.6;v.tilt=0.4;v.aperture=0.7
        let lut=try DisplayCube.texture(v.cube,d)
        flight.begin("Colour transform")
        let pass=MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture=target;pass.colorAttachments[0].storeAction = .store
        let encoder=try #require(flight.pass(pass))
        encoder.gpu.setRenderPipelineState(pipeline)
        for i in 0..<4 {encoder.sample(hdr,i)}
        encoder.sample(depth,4);encoder.sample(lut,5)
        encoder.uniform(PresentationData(view:V4(Float(side),Float(side),0,1)),0,.fragment)
        encoder.uniform(v.controls(Camera()),1,.fragment)
        encoder.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:3)
        encoder.gpu.endEncoding()
        let done=MetalReadback()
        try flight.submit(to:queue){done.finish($0)}
        try done.wait()
        var bytes=[UInt8](repeating:0,count:side*side*4)
        bytes.withUnsafeMutableBytes{target.getBytes($0.baseAddress!,bytesPerRow:4*side,from:region,mipmapLevel:0)}
        for i in stride(from:0,to:bytes.count,by:4) {
            #expect(bytes[i]==255 && abs(Int(bytes[i+1])-128)<=1 && abs(Int(bytes[i+2])-64)<=1)
        }
    }
}
