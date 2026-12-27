import CoreGraphics
import Metal
import Testing
@testable import Felicity

struct HUDGlassTests {
    @Test @MainActor func sharedBackdropThrottlesAndUsesLogicalPixels() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let glass = try HUDGlass(GPU.library(device))
        let flight = try MetalFlight(device)
        let queue = try #require(device.makeMTL4CommandQueue())
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
            width: 1024, height: 512, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = .shaderRead
        let source = try #require(device.makeTexture(descriptor: desc))
        // Black and white halves meet at a sharp edge. The filter should
        // contribute to a soft transition without washing out the controls.
        var row = [UInt32](repeating: 0xff000000, count: 512)
        row += [UInt32](repeating: 0xffffffff, count: 512)
        row.withUnsafeBytes { bytes in
            for y in 0..<512 {
                source.replace(region: MTLRegionMake2D(0,y,1024,1), mipmapLevel: 0,
                               withBytes: bytes.baseAddress!, bytesPerRow: bytes.count)
            }
        }
        let scene = HUDGlass.Scene(camera: Camera(), revision: 1, layer: .normal,
                                   viewport: CGSize(width: 512, height: 256), lighting: .zero)
        #expect(!glass.needsUpdate(at: 0))
        glass.enabled = true
        flight.begin("Test HUD filter")
        let done = try #require(try glass.encode(flight, source: source, scene: scene, time: 0, low: false))
        #expect(!glass.needsUpdate(at: 1)) // Still in flight.
        let receipt = MetalReadback()
        try flight.submit(to: queue) { feedback in
            done(feedback.error == nil)
            receipt.finish(feedback)
        }
        try receipt.wait()
        for _ in 0..<100 where glass.image == nil { try await Task.sleep(for: .milliseconds(5)) }
        let image = try #require(glass.image)
        #expect(image.width == 32 && image.height == 16)
        let data = try #require(image.dataProvider?.data)
        let pixels = try #require(CFDataGetBytePtr(data))
        #expect(pixels[0] < pixels[15 * 4])
        #expect(pixels[15 * 4] < pixels[16 * 4])
        #expect(pixels[16 * 4] < pixels[31 * 4])
        #expect(pixels[31 * 4] < 128)
        #expect(!glass.needsUpdate(at: 0.15))
        #expect(glass.needsUpdate(at: 0.17))

        flight.begin("Test HUD cache")
        let duplicate = try glass.encode(flight, source: source, scene: scene, time: 1, low: false)
        #expect(duplicate == nil)
        let changed = HUDGlass.Scene(camera: Camera(), revision: 1, layer: .congestion,
                                     viewport: CGSize(width: 5120, height: 2880), lighting: .zero)
        let finish = try #require(try glass.encode(flight, source: source, scene: changed, time: 1, low: true))
        let next = MetalReadback()
        try flight.submit(to: queue) { feedback in
            finish(feedback.error == nil)
            next.finish(feedback)
        }
        try next.wait()
        for _ in 0..<100 where glass.image === image { try await Task.sleep(for: .milliseconds(5)) }
        #expect(glass.image?.width == 160 && glass.image?.height == 90)
        #expect(!glass.needsUpdate(at: 1.30))
        #expect(glass.needsUpdate(at: 1.34))
        glass.enabled = false
        #expect(glass.image == nil && !glass.needsUpdate(at: 2))
    }
}
