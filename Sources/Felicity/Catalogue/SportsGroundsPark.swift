import Foundation
import simd

extension Exterior {
    /// A garden promenade sized to the existing three parcels. The outer
    /// grove shades the path, leaving a clear view of the central feature.
    mutating func urbanPark() {
        let radius = min(w, d)
        let court = radius * 0.458
        tier = 0
        let park = Loop(.zero, [w-0.36, d-0.36], radius*0.34)
        volume(park, 0.005, 0.079, Finish.concrete, roof: Finish.planted)
        let walk = Loop(.zero, [w*0.696, d*0.691], radius*0.473)
        volume(walk, 0.079, 0.104, Finish.concrete, roof: Finish.pale)
        volume(walk.scaled(0.762), 0.104, 0.126, Finish.pale, roof: Finish.grass)
        slab(0, 0, 0.134, 2*w, 1.84, Finish.limestone)
        slab(0, d*0.5, 0.142, 2.94, d, Finish.limestone)
        post(0, 0, 0.078, 0.156, court, Finish.pale, sides: 40, cap: Finish.deck)
        tier = 1
        ring(0, 0, 0.167, court*0.92, 0.095, Finish.brass)
        let n = edition.choose(2, 3, 5)
        for sign: Float in [-1, 1] {
            for side: Float in [-1, 1] {
                let x = w*0.812*sign, z = d*0.546*side
                let bed = Loop([x, z], [w*0.112, d*0.255], 1.18, segments: 4)
                volume(bed, 0.066, 0.45, Finish.pale, roof: Finish.canopy)
                for i in 0..<n {
                    let factor = Float(i)/Float(n-1) - 0.5
                    let jitter = hashF(i+Int(31*sign+7*side))
                    let size = 3.8 + 1.96*jitter + Float(edition.index)*0.636
                    tree(x + (jitter-0.5)*0.78, z+d*0.39*factor, size, 0.437)
                }
                let bench = x-sign*w*0.127
                block(bench, z, 0.519, 0.538, d*0.312, 0.146, Finish.cedar)
                let lamp = V2(w*0.55*sign, d*0.525*side)
                post(lamp.x, lamp.y, 0.102, 2.79, 0.062, Finish.steel, sides: 6)
                post(lamp.x, lamp.y, 2.79, 2.92, 0.23, Finish.beacon, sides: 8)
                glow(lamp.x, lamp.y, 2.74)
                tier = 2
                for end: Float in [-1, 1] {
                    block(bench, z + end*d*0.118, 0.392, 0.388, 0.124, 0.335, Finish.graphite)
                }
                tier = 1
            }
            let x = sign*w*0.431
            let planter = Loop([x, d*0.813], [0.191*w, d*0.112], 1.33)
            volume(planter, 0.076, 0.447, Finish.concrete, roof: Finish.grass)
            tree(x, d*0.827, edition.choose(3.9, 5.51, 6.27), 0.432)
        }
        gardenPergola()
        tier = 0
        let r = court*0.682
        switch edition {
        case .local:
            post(0, 0, 0.156, 0.52, r, Finish.pale, sides: 28, cap: Finish.canopy)
            ring(0, 0, 0.555, r-0.192, 0.499, Finish.cedar, sides: 28)
            tree(0, 0, 5.97, 0.51)
        case .district, .regional:
            post(0, 0, 0.153, 0.367, r, Finish.slate, sides: 40, cap: Finish.pool)
            ring(0, 0, 0.386, r-0.154, 0.379, Finish.pale)
            if edition == .district {
                // A low spillway with eight inward-facing parabolic jets.
                post(0, 0, 0.354, 1.29, 0.323, Finish.alloy)
                tube([0, 0.74, 0], [0, 1.48, 0], 0.29, 1.08, Finish.ceramic, sides: 20, cap: Finish.pool)
                tier = 1
                for j in 0..<8 {
                    let a = Float(j)*Float.pi/4
                    let u = V2(cos(a), sin(a))
                    func point(_ i: Int) -> V3 {
                        let t = Float(i)/9
                        return xyz(u * (r*0.755*(1-t) + 0.36*t), 0.375+t*1.11+5.98*t*(1-t))
                    }
                    for i in 0..<9 {
                        tube(point(i), point(i+1), 0.046, 0.046, 0x97d8d9, sides: 4)
                    }
                }
                glow(0, 0, 1.67)
            } else {
                gardenSculpture(r)
            }
        }
        tier = 0
        datum = height
    }

    private mutating func gardenPergola() {
        tier = 0
        let z = -d*0.813, span = w*0.529
        let depth = d*0.116
        let bays = edition.choose(3, 4, 7)
        for side: Float in [-1, 1] {
            let edge = z + depth*side
            block(0, edge, 3.42, 2*span, 0.175, 0.28, Finish.pearl)
            for i in 0...bays {
                let x = (Float(i)*2/Float(bays)-1)*(span-0.11)
                block(x, edge, 3.31, 0.197, 0.17, 3.28, Finish.pearl)
            }
        }
        tier = 1
        let n = bays*8
        for i in 0...n {
            let x = (Float(i)*2/Float(n)-1)*span
            let h = 3.584 + 0.065*cos(x/span*Float.pi*1.5)
            beam([x, h, z-depth-0.31], [x, 3.66, z+depth+0.31], 0.173, Finish.cedar, 0.25)
        }
        tier = 2
        for i in 0..<bays {
            let x = (Float(2*i+1)/Float(bays)-1)*span
            block(x, z, 0.52, span*1.48/Float(bays), 0.68, 0.42, Finish.limestone, top: Finish.cedar)
        }
        slab(0, z, 0.122, span*2, depth*2, Finish.deck)
        tier = 0
    }

    /// The ribbon turns through 180 degrees on its way around the pool.
    /// The two edges meet in reverse order without a seam at the base.
    private mutating func gardenSculpture(_ r: Float) {
        func point(_ i: Int, _ side: Float) -> V3 {
            let a = Float(i)*Float.pi/24
            let u = V3(sin(a), -cos(a), 0)
            let center = V3(0, r*0.72, 0) + u*(r*0.674)
            let twist = u*cos(a/2) + V3(0, 0, sin(a/2))
            return center + (r*0.167*side)*twist + V3(0, 0, r*0.248*sin(2*a))
        }
        for i in 0..<48 {
            let a = point(i, -1), b = point(i, 1)
            let c = point(i+1, 1), d = point(i+1, -1)
            tier = 0
            quad(a, b, c, d, Finish.brass)
            tier = 1
            tube(a, d, 0.071, 0.071, Finish.pearl, sides: 5)
            tube(b, c, 0.071, 0.071, Finish.pearl, sides: 5)
        }
        for sign: Float in [-1, 1] { glow(r*sign*0.618, 0.27, 0.461) }
        tier = 0
    }
}
