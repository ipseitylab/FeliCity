import CoreGraphics
import Foundation
import simd
import CivicCore
import FelicityContracts

/// World metres for the two views in the new-city picker. Keep the same
/// transform for the raster, vector routes, annotations and pointer input.
struct SurveyFrame: Equatable, Sendable {
    let corner: V2
    let span: Float
    static let region = Self(corner: V2(repeating: -WorldScale.half), span: WorldScale.half * 2)

    static func neighbourhood(_ start: V2, hub: V2?, district: Float) -> Self {
        let delta = (hub ?? start) - start
        let radius = max(840, district * 0.74)
        let extent = simd_max(V2(repeating: radius), abs(delta) + 480)
        let span = min(region.span, max(2100, (radius + simd_reduce_max(extent)) * 1.16))
        let center = start + sign(delta) * (extent - radius) * 0.5
        let origin = simd_clamp(center - span / 2, region.corner, -region.corner - span)
        return Self(corner: origin, span: span)
    }

    func project(_ p: V2, side: CGFloat) -> CGPoint {
        let q = (p - corner) / span
        return CGPoint(x: CGFloat(q.x) * side, y: CGFloat(q.y) * side)
    }

    func position(_ p: CGPoint, side: CGFloat) -> V2 {
        let unit = V2(Float(p.x / side), Float(p.y / side))
        return simd_clamp(corner + simd_clamp(unit, .zero, .one) * span,
                          V2(repeating: -RegionalApproach.edge), V2(repeating: RegionalApproach.edge))
    }
}

/// Shaded relief for the player-facing picker. The in-game survey and its
/// engineering contours use a separate palette.
enum LandscapePreview {
    struct Palette {
        let plain, forest, rock, peak: V3
        init(_ zone: ClimateZone) {
            switch zone.group {
            case .B:
                (plain, forest, rock, peak) = (V3(237,194,124), V3(211,123,74), V3(161,84,61), V3(254,222,173))
            case .E:
                (plain, forest, rock, peak) = (V3(171,195,169), V3(99,143,151), V3(194,216,228), V3(248,253,255))
            case .A:
                (plain, forest, rock, peak) = (V3(169,213,115), V3(40,144,95), V3(75,121,84), V3(229,216,173))
            case .C, .D:
                (plain, forest, rock, peak) = (V3(177,210,140), V3(86,154,111), V3(107,134,111), V3(233,224,192))
            }
        }

        func color(_ h: Float, slope: V2) -> V3 {
            if h < 0 {
                let blue = lerp(V3(79,211,217), V3(31,144,205), smooth(-h / 9))
                return lerp(blue, V3(21,84,151), smooth((-h - 7) / 28))
            }
            let foot = lerp(plain, forest, smooth((h - 6) / 43))
            let upland = lerp(rock, peak, smooth((h - 96) / 83))
            let dry = lerp(foot, upland, smooth((h - 54) / 47))
            let cover = lerp(V3(251,231,171), dry, smooth(h / 5))
            // Northwest sunlight, with a cool fill on the unlit slopes.
            let light = dot(slope, V2(0.6, 0.8)) / sqrt(1 + length_squared(slope))
            return cover + (light < 0 ? V3(66,69,43) : V3(69,62,48)) * light
        }
    }

    /// The generator accepts any resolution. Sample each preset directly at
    /// gallery size instead of allocating seven full 4097² height grids.
    static func thumbnail(_ spec: MapManifest) -> CGImage? {
        guard spec.form != .heightfield, let index = Landform.allCases.firstIndex(of: spec.form) else { return nil }
        let size: Int32 = 257
        var samples = [Float](repeating: 0, count: Int(size * size))
        fel_map_rows(&samples, size, 0, size, Int32(index), spec.seed, spec.relief, spec.seaLevel,
                     nil, 0, spec.minimum, spec.maximum)
        return shade(samples, side: Int(size), step: SurveyFrame.region.span / Float(size - 1), zone: spec.effectiveClimate)
    }

    static func make(_ land: Land, zone: ClimateZone, frame: SurveyFrame = .region, side: Int = 1280) -> CGImage? {
        guard (64...2048).contains(side) else { return nil }
        let step = frame.span / Float(side)
        var samples = [Float](repeating: 0, count: side * side)
        let valley = land.region.sheet.manifest.form == .valley
        let edited = !land.region.detail.isEmpty || !land.outerWater.blocks.isEmpty
        land.region.sheet.heights.withValues { grid in
            nonisolated(unsafe) let heights = grid
            samples.withUnsafeMutableBufferPointer { buffer in
                nonisolated(unsafe) let output = buffer.baseAddress!
                DispatchQueue.concurrentPerform(iterations: 32) { job in
                    for j in (job * side / 32)..<((job + 1) * side / 32) {
                        let y = frame.corner.y + (Float(j) + 0.5) * step
                        let row = Int(((y + WorldScale.half) / RegionalGrid.pitch).rounded()) * RegionalGrid.width
                        for i in 0..<side {
                            let x = frame.corner.x + (Float(i) + 0.5) * step
                            let p = V2(x, y)
                            let h: Float
                            if RegionalGrid.inCore(p) || (edited && land.outerWater.blocks[RegionalGrid.page(p)] != nil) {
                                let water = land.depth(p)
                                h = water > 0.2 ? -water : max(0, land.h(p))
                            } else if step < RegionalGrid.pitch || (edited && land.region.detail[RegionalGrid.page(p)] != nil)
                                        || max(abs(x), abs(y)) < Land.half + 140 {
                                h = land.h(p)
                            } else {
                                h = heights[row + Int(((x + WorldScale.half) / RegionalGrid.pitch).rounded())]
                            }
                            // The legacy valley switches from a 4 m river survey to the
                            // surrounding 8 m sheet at a square boundary. Feather only
                            // the upland tint and lighting, never shorelines or edits.
                            if valley && !edited && h > 2 && max(abs(x), abs(y)) < Land.half + 140 {
                                let coarse = RegionalGrid.height(heights, RegionalGrid.width, (p + WorldScale.half) / RegionalGrid.pitch)
                                let fade = smooth((length(p) - 380) / 640) * smooth((h - 2) / 2)
                                output[j * side + i] = mixF(h, max(2, coarse), fade)
                            } else {
                                output[j * side + i] = h
                            }
                        }
                    }
                }
            }
        }
        if Task.isCancelled { return nil }
        return shade(samples, side: side, step: step, zone: zone)
    }

    private static func shade(_ heights: [Float], side: Int, step: Float, zone: ClimateZone) -> CGImage? {
        let palette = Palette(zone)
        var pixels = [UInt32](repeating: 0, count: side * side)
        pixels.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let output = buffer.baseAddress!
            DispatchQueue.concurrentPerform(iterations: 32) { job in
                for j in (job * side / 32)..<((job + 1) * side / 32) {
                    let row = clamp(j, 1, side - 2) * side
                    for i in 0..<side {
                        let k = row + clamp(i, 1, side - 2)
                        let h = heights[j * side + i]
                        let dx = heights[k + 1] - heights[k - 1]
                        let dy = heights[k + side] - heights[k - side]
                        var c = palette.color(h, slope: V2(dx, dy) * (1.9 / step))
                        if h >= 0 && min(heights[k + 1], heights[k - 1], heights[k + side], heights[k - side]) < 0 {
                            c = lerp(c, V3(255, 245, 192), 0.68)
                        }
                        c = simd_clamp(c, .zero, V3(repeating: 255))
                        output[j * side + i] = UInt32(c.x) | (UInt32(c.y) << 8) | (UInt32(c.z) << 16) | 0xff000000
                    }
                }
            }
        }
        let bytes = pixels.withUnsafeBytes { Data($0) }
        guard let data = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
