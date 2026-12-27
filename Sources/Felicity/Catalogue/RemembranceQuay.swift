import Foundation
import simd

/// Each bank starts at the break in the skyline and folds down towards
/// the street. The inscription surface stays vertical at reading height.
private struct QuaySection {
    let foot, shoulder, lip, ridge, back, heel: V3
    let inward: V2

    init(_ side: Float, _ t: Float) {
        let angle = t * (side < 0 ? 2.12 : 2.34)
        let normal = V2(side * sin(angle), -cos(angle))
        let p = V2(side * (1.6 + 19.6 * sin(angle)), -14.4 * cos(angle))
        let breadth = 3.1 + 2.6 * (1 - t)
        let lift = (side < 0 ? 13.6 : 9.6) * pow(1 - t, 1.72)
        let rise = 2.9 + lift + 0.79 * sin(.pi * t)
        let lean = V2(-side * 0.88 * pow(1 - t, 5), 0)
        inward = -normal
        foot = xyz(p, 0.034)
        shoulder = xyz(p, 2.27)
        lip = xyz(p + lean - normal * (0.23 + lift * 0.085), rise - 0.24)
        ridge = xyz(p + lean + normal * (breadth - 0.42), rise)
        back = xyz(p + normal * (breadth + 0.19), 1.16)
        heel = xyz(p + normal * breadth, 0.034)
    }
}

extension Exterior {
    mutating func remembranceQuay() {
        slab(0, 0, 0.035, 67.6, 53.6, Finish.limestone)
        let pool = Loop(count: 96) { a in V2(16.7 * cos(a), 1.6 + 11.9 * sin(a)) }
        volume(pool, 0.033, 0.133, Finish.graphite, roof: Finish.pool)
        frame(pool.scaled(1.046), pool, 0.035, 0.165, Finish.slate, top: Finish.charcoal)
        tier = 1
        frame(pool.scaled(1.015), pool.scaled(1.009), 0.166, 0.181, Finish.brass, top: Finish.brass)
        // A single inlay crosses the gap and disappears into the water.
        slab(0, -17.35, 0.063, 0.24, 13.65, Finish.brass)
        slab(0, -17.35, 0.079, 0.071, 13.65, Finish.beacon)
        for r: Float in [0.53, 0.99, 1.71, 2.66] {
            ring(0, -7.43, 0.155, r, 0.047, 0x9bbab4, sides: 48)
        }
        tier = 0
        for side: Float in [-1, 1] {
            quayBank(side)
            quayGarden(side)
        }
        // A low stone landing lets visitors stand on the water axis.
        block(0, 16.57, 0.231, 5.6, 15.14, 0.197, Finish.slate, top: Finish.pale)
        post(0, 8.94, 0.034, 0.253, 4.62, Finish.slate, sides: 64, cap: Finish.pale)
        for s: Float in [-1, 1] {
            slab(s * 2.51, 18.47, 0.246, 0.105, 11.34, Finish.brass)
            quad([s*2.8,0.231,24.14], [s*2.8,0.038,26.75],
                 [s*2.8,0.036,26.75], [s*2.8,0.036,24.14], Finish.slate)
        }
        quad([-2.8,0.231,24.14], [2.8,0.231,24.14],
             [2.8,0.038,26.75], [-2.8,0.038,26.75], Finish.pale)
        tier = 1
        ring(0, 8.94, 0.267, 4.29, 0.117, Finish.brass, sides: 64)
        for i in 0..<10 {
            slab(0, 13.63 + 1.08 * Float(i), 0.245, 4.85, 0.035, Finish.concrete)
        }
        for i in 0..<22 {
            let a = Float(i - 10) * 0.066
            let v = V2(sin(a), -cos(a))
            let p = V2(0, 8.94) + v * 4.27
            beam(xyz(p, 0.61), xyz(p + perp(v) * 0.268, 0.61), 0.46, Finish.slate, 0.36)
        }
        tier = 0
        datum = 2.27
    }

    private mutating func quayBank(_ side: Float) {
        let count = 36
        var a = QuaySection(side, 0)
        // The two inner reveals catch daylight. A recessed light picks out
        // the open seam below the overhanging stone after dark.
        quad(a.foot, a.shoulder, a.back, a.heel, Finish.slate)
        quad(a.shoulder, a.lip, a.ridge, a.back, Finish.brass)
        let inset = V3(-side * 0.04, 0, -0.11)
        tube(a.shoulder + inset, a.lip + inset, 0.082, 0.082, Finish.beacon, sides: 6)
        glow(a.foot.x, a.foot.z, 2.43)
        for i in 1...count {
            let b = QuaySection(side, Float(i) / Float(count))
            quad(a.foot, b.foot, b.shoulder, a.shoulder, Finish.slate)
            quad(a.shoulder, b.shoulder, b.lip, a.lip, Finish.limestone)
            quad(a.lip, b.lip, b.ridge, a.ridge, 0x966848)
            quad(a.ridge, b.ridge, b.back, a.back, Finish.pale)
            quad(a.back, b.back, b.heel, a.heel, Finish.graphite)
            tier = 1
            beam(a.lip, b.lip, 0.19, Finish.brass, 0.17)
            let left = a.foot.plane + a.inward * 0.055
            let right = b.foot.plane + b.inward * 0.055
            beam(xyz(left, 2.29), xyz(right, 2.29), 0.23, Finish.brass, 0.085)
            beam(xyz(left, 0.27), xyz(right, 0.27), 0.29, Finish.charcoal, 0.235)
            if i.isMultiple(of: 3) {
                tube(b.lip, b.ridge, 0.041, 0.041, Finish.brass, sides: 4)
                tube(xyz(right, 0.26), xyz(right, 2.24), 0.034, 0.034, Finish.brass, sides: 4)
            }
            if i.isMultiple(of: 6) {
                let p = right + b.inward * 0.36
                post(p.x, p.y, 0.035, 0.087, 0.146, Finish.graphite, cap: Finish.beacon)
                glow(p.x, p.y, 0.27)
            }
            // Short incised lines suggest inscriptions without inventing names.
            tier = 2
            let span = right - left
            for row in 0..<9 {
                let y = 0.64 + Float(row) * 0.149
                let length = 0.42 + 0.47 * hashF(i * 127 + row * 17)
                let p = xyz(left + span * 0.1, y)
                let q = xyz(left + span * length, y)
                let up = V3(0, row == 8 ? 0.067 : 0.032, 0)
                quad(p, q, q + up, p + up, row == 8 ? Finish.brass : 0xa7a397)
            }
            tier = 0
            a = b
        }
        quad(a.foot, a.shoulder, a.back, a.heel, Finish.slate)
        quad(a.shoulder, a.lip, a.ridge, a.back, Finish.brass)
    }

    private mutating func quayGarden(_ side: Float) {
        let x = side * 30.18
        let bed = Loop([x, -2], [2.62, 21.75], 2.57)
        volume(bed, 0.034, 0.36, Finish.limestone, roof: Finish.planted)
        for i in 0..<7 {
            let z = -20.8 + Float(i) * 6.1
            tree(x, z, 5.6 + hashF(i * 173) * 1.63, 0.36)
        }
        let grove = Loop([side * 15.35, 19.85], [8.46, 2.83], 2.75)
        volume(grove, 0.034, 0.37, Finish.limestone, roof: Finish.planted)
        for i in 0..<3 { tree(side * (10.1 + Float(i) * 5.26), 19.92, 5.73, 0.37) }
        tier = 1
        for i in 0..<2 {
            let mid = side * (12.29 + Float(i) * 6.38)
            for foot: Float in [-1.6, 1.6] {
                block(mid + foot, 16.65, 0.425, 0.26, 0.66, 0.39, Finish.graphite)
            }
            for slat in 0..<4 {
                block(mid, 16.36 + Float(slat) * 0.18, 0.509, 4.45, 0.15, 0.09, Finish.cedar)
            }
        }
        for z: Float in [-19.63, -10.9, 0, 10.7, 20.28] {
            post(side * 26.91, z, 0.035, 0.82, 0.128, Finish.graphite)
            post(side * 26.91, z, 0.82, 0.96, 0.126, Finish.beacon, cap: Finish.brass)
            glow(side * 26.91, z, 0.89)
        }
        tier = 0
    }
}
