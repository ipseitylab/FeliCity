import Foundation
import simd

/// Geometry vertices retain one Float of material data. RGB occupies 24
/// bits. The high byte distinguishes an explicit coating from legacy RGB
/// colours, including when the player happens to choose turf or lamp RGB.
/// All encodings below are finite, positive, integral and exactly
/// representable by the Int -> Float conversion in the mesh builder.
enum PavementFinish {
    static let lane: UInt32 = 0x4c00_0000
    static let slab: UInt32 = 0x4d00_0000
    static let planted: UInt32 = 0x4e00_0000
    static let surface: UInt32 = 0x4f00_0000

    static func coating(_ part: Strip, _ fallback: Int) -> Int {
        let base: UInt32
        switch part.kind {
        case .green: base=planted
        case .sidewalk, .brtPlatform, .pierReserve: base=slab
        default: base=lane
        }
        return Int(Float(bitPattern:base | (UInt32(clamping:part.paint ?? fallback) & 0xff_ffff)))
    }
    static func swatch(_ value: Float) -> Int {
        let type=value.bitPattern & 0xff00_0000
        if type==surface {return 0x474e53}
        return type==lane || type==slab || type==planted ? Int(value.bitPattern & 0xff_ffff):Int(value)
    }

    /// Signed lateral distance at 1/128 metre resolution. The interpolant
    /// runs across a strip and follows the road around curves. An urban GPU
    /// strip instead stores the offset of the section origin.
    static func asphalt(_ x: Float, width: Float, median: Bool = false, centered: Bool = true) -> Int {
        let signed=UInt32(clamp(Int((x*128).rounded())+8192,0,16383))
        let spacing=UInt32(clamp(Int((width*16).rounded()),1,255))
        let flags:UInt32=(median ? 0x4000:0) | (centered ? 0x8000:0)
        return Int(Float(bitPattern:surface | spacing<<16 | flags | signed))
    }
}

extension Geometry {
    mutating func asphalt(_ a: V3, _ b: V3, _ c: V3, _ d: V3, left: Int, right: Int) {
        guard verts.count+6<Self.limit else {clipped=true;return}
        let l=Float(left),r=Float(right)
        verts.append(V4(a,l));verts.append(V4(b,r));verts.append(V4(c,r))
        verts.append(V4(a,l));verts.append(V4(c,r));verts.append(V4(d,l))
    }
}

