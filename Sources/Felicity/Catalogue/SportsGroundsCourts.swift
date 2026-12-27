import Foundation
import simd

extension Exterior {
    mutating func basketballCourt() {
        block(0, 0, 0.08, 2*w-0.2, 2*d-0.2, 0.08, Finish.pale, top: 0x489c94)
        slab(0, 0, 0.092, 28, 15, 0x254974)
        tier = 1
        ring(0, 0, 0.135, 1.8, 0.05, Finish.white)
        ring(0, 0, 0.143, 0.89, 0.68, 0xf39b4f)
        slab(0, 0, 0.162, 0.05, 15, Finish.white)
        for sign: Float in [-1, 1] {
            slab(0, 10.42*sign, 0.085, 2*w-0.24, 2.97, Finish.deck)
            tier = 0
            slab(0, 7.5*sign, 0.128, 28, 0.05, Finish.white)
            hoop(baseline: [14*sign, 0], inward: [-sign, 0])
            endScreen(x: (w-0.84)*sign, half: 8.84)
            for side: Float in [-1, 1] {
                floodlight(12.86*sign, side*10.58, height: 8.64)
                tree((w-2)*sign, side*10.4, 4.1)
                courtSeat(6*sign, 10.15*side)
            }
        }
        tier = 0
        datum = 3.95
    }

    mutating func practiceHoop(at x: Float, center z: Float = 42.25) {
        tier = 0
        block(x, z, 0.08, 17, 13.12, 0.08, Finish.concrete, top: 0x489c94)
        slab(x, z, 0.092, 15, 11, 0x254974)
        for side: Float in [-1, 1] {
            slab(x+side*7.5, z, 0.128, 0.05, 11, Finish.white)
        }
        slab(x, z+5.5, 0.128, 15, 0.05, Finish.white)
        hoop(baseline: [x, z-5.5], inward: [0, 1])
    }

    /// Rotate the paint and the entire stanchion together, including its
    /// offset backboard, shooter's square, regulation rim and tapered net.
    private mutating func hoop(baseline p: V2, inward u: V2) {
        let v = perp(u)
        func point(_ x: Float, _ z: Float, _ y: Float = 0.14) -> V3 {
            xyz(p + x*u + z*v, y)
        }
        let line: Float = 0.05
        tier = 0
        beam(point(0, 0, 0.106), point(5.8, 0, 0.106), 4.9, 0xdf6b42)
        beam(point(0, -7.5), point(0, 7.5), line, Finish.white)
        tier = 1
        let r: Float = 6.75, z: Float = 6.6
        let x = sqrt(r*r-z*z) + 1.575
        for sign: Float in [-1, 1] {
            beam(point(0, sign*z), point(x, sign*z), line, Finish.white)
            beam(point(0, sign*2.45), point(5.8, sign*2.45), line, Finish.white)
        }
        let arc = asin(z/r)
        arcLine(p+u*1.575, radius: r, from: -arc, to: arc, axis: u, width: line, y: 0.14, steps: 32)
        arcLine(p+u*1.575, radius: 1.3, from: -.pi/2, to: .pi/2, axis: u, width: line, y: 0.14, steps: 18)
        beam(point(5.8, -2.45), point(5.8, 2.45), line, Finish.white)
        let foul = p + u*5.8
        ring(foul.x, foul.y, 0.14, 1.8, line, Finish.white, sides: 36)
        tier = 0
        tube(point(-0.98, 0, 0.07), point(-0.43, 0, 3.48), 0.16, 0.113, Finish.steel, sides: 6)
        beam(point(-0.44, 0, 3.56), point(1.19, 0, 3.56), 0.163, Finish.alloy, 0.154)
        beam(point(1.2, -0.9, 4.04), point(1.2, 0.9, 4.04), 0.072, Finish.guardGlass, 1.05)
        tier = 1
        let rim = p + u*1.575
        beam(point(1.22, 0, 3.157), point(1.42, 0, 3.157), 0.13, 0xe35228, 0.082)
        ring(rim.x, rim.y, 3.142, 0.24, 0.047, 0xdc421b, sides: 20)
        for sign: Float in [-1, 1] {
            let offset = sign*0.29
            beam(point(1.26, offset, 3.607), point(1.27, offset, 3.607), 0.042, Finish.white, 0.45)
            beam(point(1.262, -0.29, 3.382+sign*0.225), point(1.262, 0.29, 3.382+sign*0.225), 0.033, Finish.white, 0.037)
        }
        tier = 2
        ring(rim.x, rim.y, 2.73, 0.146, 0.021, Finish.white, sides: 12)
        for j in 0..<12 {
            let a = Float(j)*Float.pi/6
            let top = xyz(rim+V2(cos(a), sin(a))*0.22, 3.14)
            for end: Float in [-0.48, 0.48] {
                let b = a+end
                beam(top, xyz(rim+V2(cos(b), sin(b))*0.145, 2.73), 0.014, Finish.white)
            }
        }
        tier = 0
    }

    mutating func tennisClub() {
        block(0, 0, 0.073, 2*w-0.18, 2*d-0.18, 0.073, Finish.pale, top: 0x409481)
        for sign: Float in [-1, 1] {
            slab(0, 17.552*sign, 0.082, 41.75, 2.668, Finish.deck)
            let x = sign*19.765
            let bed = Loop([x, 0], [0.893, 14.62], 0.776, segments: 3)
            volume(bed, 0.075, 0.328, Finish.pale, roof: Finish.planted)
            for i in -2...2 { tree(x, Float(i)*6.39, 4.325+hashF(i)*0.866, 0.317) }
            let z = sign*8.34
            tier = 0
            slab(0, z, 0.088, 23.77, 10.97, 0x2b6ca6)
            let line: Float = 0.05
            for side: Float in [-1, 1] {
                slab(side*11.845, z, 0.113, 0.08, 10.97, Finish.white)
                slab(0, z+side*5.46, 0.113, 23.77, line, Finish.white)
                slab(0, z+side*4.09, 0.113, 23.77, line, Finish.white)
                slab(side*6.375, z, 0.113, line, 8.23, Finish.white)
                post(0, z+side*6.4, 0.08, 1.24, 0.057, Finish.steel)
                floodlight(13.6*side, sign*17.36, height: 9.4)
                tree(19*side, sign*17.5, 4.6)
                courtSeat(6.9*side, sign*17.72)
            }
            slab(0, z, 0.113, 12.8, line, Finish.white)
            // Double court net stands slightly higher at each post.
            for j in -8..<8 {
                let u = Float(j)/8, v = Float(j+1)/8
                let a = V3(0, 1.002+0.156*u*u, z+6.4*u)
                let b = V3(0, 1.002+0.156*v*v, z+6.4*v)
                tier = 0
                beam(a, b, 0.053, Finish.white, 0.069)
                tier = 2
                for row in 1...7 {
                    let drop = V3(0, Float(row)*0.116, 0)
                    beam(a-drop, b-drop, 0.021, Finish.graphite, 0.024)
                }
                for col in 0..<4 {
                    let top = a + (b-a)*(Float(col)/4)
                    quad(top, top+[0, 0, 0.021], [0, 0.095, top.z+0.021], [0, 0.095, top.z], Finish.graphite)
                }
            }
            tier = 1
            let chair = z+sign*7.08
            for end: Float in [-1, 1] {
                for side: Float in [-1, 1] {
                    tube([end*0.56, 0.08, chair+0.42*side], [end*0.33, 1.92, chair+0.32*side], 0.048, 0.048, Finish.alloy, sides: 5)
                }
            }
            block(0, chair, 1.99, 0.87, 0.72, 0.11, Finish.white)
            block(0, chair+0.32*sign, 2.52, 0.85, 0.12, 0.53, 0x234671)
            endScreen(x: sign*18.43, half: 16.24)
        }
        tier = 0
        datum = 3.7
    }

    private mutating func endScreen(x: Float, half: Float) {
        let n = Int(ceil(2*half/3.2))
        tier = 1
        block(x, 0, 0.79, 0.096, 2*half, 0.76, 0x1b5054)
        for j in 0...n {
            let z = half * (2*Float(j)/Float(n)-1)
            block(x, z, 3.62, 0.096, 0.091, 3.61, Finish.steel)
        }
        block(x, 0, 3.68, 0.096, 2*half, 0.097, Finish.steel)
        tier = 2
        for j in 1...10 {
            block(x, 0, 0.76+Float(j)*0.257, 0.023, 2*half, 0.022, Finish.graphite)
        }
        tier = 0
    }

    mutating func courtSeat(_ x: Float, _ z: Float) {
        tier = 1
        for side: Float in [-1, 1] {
            block(x+side*1.4, z, 0.45, 0.17, 0.5, 0.4, Finish.alloy)
        }
        block(x, z, 0.549, 3.81, 0.53, 0.117, Finish.cedar)
        let side: Float = z>0 ? 1 : -1
        block(x, z+0.23*side, 1.012, 3.81, 0.073, 0.29, Finish.cedar)
        // Folded textile shade on a cantilever. The free edge is raised
        // above the spectators' eye line and beyond the seat platform.
        let back = z+0.674*side
        for end: Float in [-1, 1] {
            let a = V3(x+2.189*end, 2.54, back)
            let b = V3(a.x, 2.88, z-1.244*side)
            block(a.x, back, 2.54, 0.121, 0.119, 2.494, Finish.steel)
            tube(a-[0,0.635,0], b, 0.059, 0.059, Finish.alloy, sides: 5)
            let peak = V3(x, 3.112, z-1.144*side)
            let ridge = V3(x, 2.369, back)
            quad(a, b, peak, ridge, end>0 ? Finish.ceramic : Finish.pearl)
            beam(b, peak, 0.107, side<0 ? 0xed8e43 : 0x296574, 0.17)
        }
        let planter = x+(x>0 ? 2.911 : -2.911)
        block(planter, z, 0.771, 1.088, 1.27, 0.704, Finish.slate, top: Finish.planted)
        block(planter, z, 1.199, 0.885, 0.979, 0.451, Finish.canopy)
        glow(x, z, 2.492)
        tier = 0
    }
}
