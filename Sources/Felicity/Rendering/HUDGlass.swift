import Foundation
import Combine
import CoreGraphics
import Metal
import FelicityContracts

/// One low-resolution map for all HUD backgrounds. The display callback never
/// waits for Metal, and only this object publishes a changed image to SwiftUI.
@MainActor
final class HUDGlass: ObservableObject {
    struct Scene: Equatable {
        let camera: Camera
        let revision: UInt64
        let layer: ServiceLayer
        let viewport: CGSize
        let lighting: V4
    }

    private struct Storage {
        let pixels: MTLBuffer
        let width, height: Int

        init(_ device: MTLDevice, width: Int, height: Int) throws {
            self.width = width
            self.height = height
            guard let pixels = device.makeBuffer(length: width * height * 4, options: .storageModeShared)
            else { throw Violation("capacity") }
            pixels.label = "HUD / shared backdrop"
            self.pixels = pixels
        }

        func snapshot() -> CGImage? {
            // SwiftUI can retain the previous image after the next GPU update.
            // Copy only the tiny resolved RGBA grid, never the drawable.
            let bytes = Data(bytes: pixels.contents(), count: width * height * 4)
            guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    private let frost: MTLComputePipelineState
    private var storage: Storage?
    private var last: Scene?
    private var pending = false
    private var nextUpdate = 0.0
    @Published private(set) var image: CGImage?
    var enabled = false {
        didSet {
            if !enabled {
                last = nil
                storage = nil
                nextUpdate = 0
                image = nil
            }
        }
    }

    init(_ library: MetalProgram) throws {
        frost = try library.compute("hudGlass")
    }

    func needsUpdate(at time: Double) -> Bool {
        enabled && !pending && time >= nextUpdate
    }

    typealias Completion = @Sendable (Bool) -> Void

    func encode(_ flight: MetalFlight, source: MTLTexture, scene: Scene,
                time: Double, low: Bool) throws -> Completion? {
        guard needsUpdate(at: time), scene != last, !source.isFramebufferOnly,
              scene.viewport.width > 0, scene.viewport.height > 0 else { return nil }
        nextUpdate = time + (low ? 1.0 / 3 : 1.0 / 6)
        // Bound both time and memory on large displays. Round to pairs of cells
        // to avoid reallocating during small resizes.
        let step = max(16, max(scene.viewport.width, scene.viewport.height) / 160)
        let w = Int(ceil(scene.viewport.width / (step * 2))) * 2
        let h = Int(ceil(scene.viewport.height / (step * 2))) * 2
        if storage?.width != w || storage?.height != h {
            storage = try Storage(flight.device, width: w, height: h)
        }
        guard let storage else { return nil }
        let dimensions = flight.uniform(SIMD2(UInt32(w), UInt32(h)))
        let pass = try flight.dispatch("HUD / shared frosted glass", frost, buffers: [storage.pixels],
                                       input: dimensions, textures: [source], wait: .fragment)
        // All 64 lanes participate in loading the halo, including at the viewport edges.
        pass.dispatchThreadgroups(threadgroupsPerGrid: .init(width: (w+7)/8, height: (h+7)/8, depth: 1),
                                  threadsPerThreadgroup: .init(width: 8, height: 8, depth: 1))
        pass.endEncoding()
        last = scene
        pending = true
        return { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                self.pending = false
                guard self.last != nil else { return }
                if ok, let result = self.storage?.snapshot() {
                    self.image = result
                } else {
                    self.last = nil
                }
            }
        }
    }
}
