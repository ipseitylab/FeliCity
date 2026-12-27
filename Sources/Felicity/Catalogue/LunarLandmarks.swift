import Foundation
import simd

extension Exterior {
    /// The lunar module is a gilded outdoor sculpture. Eleven bays of the
    /// low exhibition crescent frame it without closing the view from the road.
    mutating func apolloPlaza() {
        let center = V2(0,-1)
        slab(0, 0, 0.04, 2*w, 2*d, Finish.limestone)
        post(0, -1, 0.04, 0.16, 19.4, Finish.slate, sides: 64, cap: Finish.graphite)
        post(0, -1, 0.16, 0.29, 16.6, Finish.pale, sides: 64, cap: Finish.concrete)
        ring(0, -1, 0.174, 18.86, 0.19, Finish.brass, sides: 64)
        ring(0, -1, 0.174, 16.92, 0.109, Finish.beacon, sides: 64)
        for i in 0..<33 {
            func point(_ step: Int, _ r: Float, _ y: Float) -> V3 {
                let a = (Float(step)/33-0.5)*3.29
                return xyz(center + V2(sin(a), -cos(a))*r, y)
            }
            let j = i+1
            tier = 0
            let a = point(i, 19.49, 4.93), b = point(j, 19.49, 4.93)
            let c = point(j, 24.13, 4.93), e = point(i, 24.13, 4.93)
            quad(point(i, 19.49, 0.04), point(j, 19.49, 0.04), b, a, Finish.lobby)
            quad(point(i, 24.13, 0.04), point(j, 24.13, 0.04), c, e, Finish.louvers)
            if i==0 { quad(a, e, point(i, 24.13, 0.04), point(i, 19.49, 0.04), Finish.curtain) }
            if j==33 { quad(b, c, point(j, 24.13, 0.04), point(j, 19.49, 0.04), Finish.curtain) }
            let f = point(i, 17.98, 5.38), g = point(j, 17.98, 5.38)
            quad(f, g, c, e, Finish.pearl)
            let dy = V3(0, 0.382, 0)
            quad(f, g, g-dy, f-dy, Finish.brass)
            quad(f-dy, g-dy, b, a, Finish.cedar)
            tier = 1
            if i % 3 == 0 {
                let root = point(i, 19.06, 0.10)
                tube(root, f-dy, 0.127, 0.192, Finish.brass, sides: 6)
                glow(root.x, root.z, 4.67)
            }
            beam(f+dy*0.1, e+dy*0.1, 0.124, Finish.steel)
            tier = 2
            tube(point(i, 19.45, 0.08), a, 0.059, 0.068, Finish.alloy, sides: 4)
        }
        for sign: Float in [-1, 1] {
            tier = 0
            let garden = Loop([sign*27.24, 3.3], [2.72, 17], 2.67)
            volume(garden, 0.041, 0.60, Finish.slate, roof: Finish.planted)
            for j in 0..<5 { tree(sign*27.24, Float(j)*6.72-10.15, 5.57+1.1*hashF(j), 0.59) }
            let pool = Loop([sign*16.15, 20.47], [7.2, 3.4], 2.4)
            volume(pool, 0.041, 0.36, Finish.slate, roof: Finish.pool)
            glow(sign*9.84, 21, 0.5)
        }
        tier = 1
        for c: V3 in [[-8, 7, 2.44], [9, 4, 3.17], [-11,-6, 1.78], [4,-12, 2.1], [12,-2, 1.18], [-5, 11, 1.01]] {
            lunarCrater([c.x,c.y], radius: c.z, base: 0.293)
        }
        // Inlaid boot treads lead away from the foot of the ladder.
        for i in 0..<10 {
            let t = Float(i)/9, side: Float = i%2 == 0 ? -1 : 1
            let p = V2(2.91*t*t+side*0.31, 8.12+7.031*t)
            let u = unit(V2(0.46*t+side*0.178, 1))
            let sole = Loop(p, [0.243, 0.451], 0.21, rotation: -atan2(u.x, u.y), segments: 3)
            volume(sole, 0.292, 0.316, Finish.steel, roof: Finish.slate)
            tier = 2
            for k in -3...3 {
                let q = p + Float(k)*0.093*u
                beam(xyz(q-perp(u)*0.187, 0.326), xyz(q+perp(u)*0.187, 0.326), 0.036, Finish.pale)
            }
            tier = 1
        }
        eagleSculpture()
        block(0, 18.93, 1.25, 9.1, 0.79, 1.24, Finish.graphite, top: Finish.brass)
        notice("APOLLO 11", at: [0, 0.694, 19.346], height: 0.726)
        datum = 5.38
        tier = 0
    }

    private mutating func eagleSculpture() {
        tier = 0
        let gold = 0xe9a53a
        // Four articulated legs are connected at the descent stage by
        // double braces. The forward leg carries a separate ladder.
        for axis: V2 in [[1,0], [0,1], [-1,0], [0,-1]] {
            func point(_ r: Float, _ y: Float, _ s: Float = 0) -> V3 {
                xyz(axis*r + perp(axis)*s, y)
            }
            let foot = point(6.91, 0.47)
            post(foot.x, foot.z, 0.29, 0.52, 0.867, Finish.brass, sides: 12, cap: gold)
            tube(foot, point(3.34, 6.1), 0.143, 0.253, Finish.brass, sides: 7)
            tube(point(6.31, 1.39), point(4.4, 4.4), 0.257, 0.312, gold, sides: 7)
            tier = 1
            for side: Float in [-1, 1] {
                tube(point(5.35, 2.89), point(3.08, 3.77, 1.72*side), 0.144, 0.145, Finish.steel, sides: 5)
                tube(point(4.06, 4.87), point(3.08, 6.55, 1.51*side), 0.098, 0.098, Finish.pale, sides: 5)
            }
            glow(foot.x, foot.z, 0.64)
            tier = 0
        }
        tube([0, 1.47, 0], [0, 3.71, 0], 1.32, 0.79, Finish.graphite, sides: 16)
        let stage = Loop(count: 8) { t in V2(cos(t+0.393), sin(t+0.393))*3.81 }
        volume(stage, 3.43, 6.82, gold, roof: Finish.brass, bottom: Finish.graphite)
        for k in stage.v.indices {
            let a = stage.v[k], b = stage.v[(k+1)%8]
            let v = xyz((a+b)*0.536, 4.99)
            let u = xyz(a, 3.43), p = xyz(b, 3.43), q = xyz(b, 6.82), r = xyz(a, 6.82)
            tri(v, u, p, Finish.brass)
            tri(v, p, q, 0xf1bb57)
            tri(v, q, r, 0xe8a42e)
            tri(v, r, u, 0xc98329)
        }
        let cabin = Loop([0, 0.15], [2.91, 2.73], 1.41, segments: 1)
        loft(cabin.scaled(0.814), 6.83, cabin, 8.27, Finish.alloy)
        loft(cabin, 8.27, cabin.scaled(0.864), 10.67, Finish.pearl, top: Finish.alloy)
        block(0, -2.58, 10.47, 4.16, 2.17, 3.67, Finish.graphite, top: Finish.steel)
        post(0, 0, 10.62, 11.03, 1.23, Finish.alloy, sides: 12, cap: Finish.graphite)
        block(0, 3.66, 6.97, 2.09, 1.72, 0.19, Finish.alloy, soffit: true)
        block(0, 2.81, 8.57, 1.48, 0.43, 1.58, Finish.graphite, top: Finish.pale)
        for side: Float in [-1, 1] {
            let window = V3(0.71*side, 10.21, 2.736)
            tri(window, [side*2.29, 8.65, 2.78], [0.67*side, 8.65, 2.916], 0x182538)
            block(side*3.19, -0.29, 9.37, 1.09, 1.59, 1.86, Finish.steel, top: Finish.pale)
            tier = 1
            tube([side*2.84, 9.29, 0.25], [side*4.8, 9.76, 0.25], 0.119, 0.152, Finish.graphite)
            tube([side*0.56, 0.64, 7.28], [side*0.56, 6.97, 4.41], 0.068, 0.069, Finish.pale, sides: 5)
            tier = 0
        }
        tier = 1
        for i in 0..<11 {
            let t = Float(i)/11
            block(0, 7.28-2.87*t, 0.64+6.33*t, 1.16, 0.105, 0.105, Finish.steel)
        }
        post(-1.56, 0.29, 10.46, 12.22, 0.094, Finish.alloy)
        reflector([-1.56, 12.18, 0.29], axis: [0.12, 0.57, 0.82], radius: 1.304, sectors: 12)
        tier = 0
    }

    /// A pleated white shell around the galleries, with a roof-mounted
    /// antenna and a rover on a moon garden beside the entrance.
    mutating func farSideHall() {
        let center = V2(0, -6.4)
        let span = V2(30.81, 18.94)
        slab(0, 0, 0.037, 2*w, 2*d, Finish.slate)
        let base = Loop(count: 56) { t in center + span*V2(cos(t),sin(t)) }
        volume(base.scaled(1.056), 0.037, 0.504, Finish.pale, roof: Finish.limestone)
        volume(base.scaled(0.854), 0.511, 4.36, Finish.lobby, roof: Finish.alloy)
        for level: Float in [4.38, 8.42] {
            frame(base.scaled(0.892), base.scaled(0.817), level, level+0.29, Finish.pearl, top: Finish.pale, bottom: Finish.cedar)
        }
        let count = 56
        func section(_ i: Int, _ t: Float) -> V3 {
            let a = Float(i)*2*Float.pi/Float(count)
            let u = V2(cos(a), sin(a))
            let flare = 1.049 - 0.694*t
            let p = center + span*u*flare
            let edge = 11.48 - 2.63*cos(2*a)
            let seam = i%2 == 0 ? 0.0 as Float : 0.733
            let y = 16.28 - (16.28-edge)*(1-t)*(1-t) + seam*(1-t)
            return xyz(p, y)
        }
        for i in 0..<count {
            tier = 0
            // Match the curtain wall to the actual faceted roof. Its height
            // varies continuously from the end galleries to the foyer.
            let left = lerp(section(i, 0.2), section(i, 0.4), 0.5)
            let right = lerp(section(i+1, 0.2), section(i+1, 0.4), 0.5)
            quad(xyz(left.plane, 4.36), xyz(right.plane, 4.36), right, left, Finish.curtain)
            for j in 0..<5 {
                let t = Float(j)/5, s = Float(j+1)/5
                let a = section(i, t), b = section(i+1, t)
                let c = section(i+1, s), e = section(i, s)
                quad(a, b, c, e, i%2 == 0 ? Finish.ceramic : Finish.pearl)
                if j==0 {
                    let offset = V3(0, 0.45, 0)
                    quad(a-offset, b-offset, b, a, Finish.alloy)
                    quad(a-offset, b-offset, c-offset, e-offset, Finish.cedar)
                }
                if i%2==0 {
                    tier = 2
                    let lip = V3(0, 0.057, 0)
                    beam(a+lip, e+lip, 0.103, Finish.steel)
                    tier = 0
                }
            }
            let p = section(i, 1), q = section(i+1, 1)
            tri(p, q, xyz(center, 17.09), Finish.skylight)
            if i%4==0 {
                let foot = center+(section(i, 0).plane-center)*0.876
                tier = 1
                tube(xyz(foot, 0.504), section(i, 0), 0.224, 0.318, Finish.pearl, sides: 6)
                glow(foot.x, foot.y, 3.53)
            }
        }
        tier = 0
        let pedestal = V3(-12.6, 19.131, -5.7)
        tube([-12.6, 13.42, -5.7], pedestal, 2.8, 1.18, Finish.alloy, sides: 16)
        reflector(pedestal, axis: [0.53, 0.717, 0.476], radius: 7.26, sectors: 32)
        block(0, 13.3, 0.50, 13, 3.31, 0.47, Finish.limestone)
        for i in 0...2 {
            let h = 0.478-Float(i)*0.152
            block(0, 15.32+0.69*Float(i), h, 13.4, 0.71, h, Finish.pale)
        }
        door(0, 9.764, 6.43, 0.51)
        block(0, 12.44, 4.76, 14.72, 6.42, 0.758, 0x176b75, top: Finish.pearl, soffit: true)
        tier = 1
        notice("嫦娥四号纪念馆", at: [0, 4.382, 15.676], height: 0.627)
        for sign: Float in [-1, 1] {
            post(6.38*sign, 14.937, 0.35, 4.34, 0.128, Finish.steel)
            glow(5.76*sign, 14.52, 4.03)
            for j in 0...4 {
                let z = Float(j)*10-21.12
                post(32.82*sign, z, 0.053, 0.49, 1.37, Finish.concrete, sides: 10, cap: Finish.planted)
                tree(32.82*sign, z, 5.53+hashF(j)*1.29, 0.48)
            }
        }
        tier = 0
        let pool = Loop([-18.16, 18.72], [10.57, 5.83], 4.07)
        volume(pool, 0.039, 0.425, Finish.steel, roof: Finish.pool)
        ring(-18.16, 18.72, 0.459, 3.85, 0.164, Finish.pearl)
        ring(-18.16, 18.72, 0.469, 2.84, 0.12, Finish.beacon)
        post(18.45, 17.1, 0.039, 0.695, 9.49, Finish.pearl, sides: 40, cap: Finish.concrete)
        ring(18.45, 17.1, 0.713, 9.09, 0.147, Finish.beacon)
        lunarCrater([13.76, 21.68], radius: 1.757, base: 0.70)
        lunarCrater([23.75, 13.78], radius: 1.59, base: 0.70)
        lunarRover()
        tier = 0
        datum = 16.28
    }

    private mutating func lunarRover() {
        let x: Float = 18.45, z: Float = 17.1
        tier = 0
        block(x, z, 3.59, 4.31, 5.56, 1.32, Finish.brass, top: Finish.pale, soffit: true)
        post(x, z+1.63, 3.58, 6.28, 0.152, Finish.steel)
        block(x, z+1.63, 6.64, 1.632, 0.656, 0.852, Finish.alloy)
        for side: Float in [-1, 1] {
            let edge = x+side*2.79
            for j in -1...1 {
                let p = V3(edge, 1.544, z+Float(j)*2.413)
                let dx = V3(0.48, 0, 0)*side
                tube(p-dx, p+dx, 0.853, 0.853, Finish.graphite, sides: 14, cap: Finish.steel)
                tier = 1
                tube([x+side*1.73, 2.75, z+Float(j)*1.38], p, 0.185, 0.185, Finish.alloy)
                tube(p+dx, p+dx*1.29, 0.431, 0.431, Finish.pale, sides: 10, cap: Finish.brass)
                tier = 2
                for k in 0..<14 {
                    let a = Float(k)*Float.pi/7
                    let v = p+V3(0, cos(a), sin(a))*0.84
                    tube(v-dx, v+dx, 0.052, 0.054, Finish.steel, sides: 4)
                }
                tier = 0
            }
            let p = V3(x+side*1.89, 3.675, z-0.23)
            let rise = V3(side*4.18, 0.79, 0), dz = V3(0, 0, 2.05)
            quad(p-dz, p+dz, p+rise+dz, p+rise-dz, Finish.solar)
            tier = 1
            for sign: Float in [-1, 1] {
                tube(p+sign*dz, p+sign*dz+rise, 0.104, 0.103, Finish.pale, sides: 5)
            }
            tube(p+rise, [edge, 3.01, z-0.23], 0.098, 0.098, Finish.steel, sides: 5)
            tube([x+side*0.451, 6.25, z+1.89], [x+side*0.451, 6.25, z+2.19], 0.223, 0.223, Finish.graphite, sides: 8, cap: Finish.glass)
            tier = 2
            for k in 0...4 {
                let a = p + rise*Float(k)/4
                tube(a-dz, a+dz, 0.044, 0.044, Finish.pale, sides: 4)
            }
            tier = 0
        }
        post(x, z-1.51, 3.51, 4.93, 0.129, Finish.steel)
        reflector([x, 4.93, z-1.51], axis: [-0.38, 0.836, 0.39], radius: 1.17, sectors: 12)
    }

    private mutating func lunarCrater(_ c: V2, radius r: Float, base y: Float) {
        let old = tier
        tier = 1
        let rim = Loop(count: 14) { a in c+V2(cos(a), sin(a))*r*(1+0.064*sin(5*a)) }
        loft(rim, y, rim.scaled(0.78), y+0.24*r, 0xb5b3ae)
        loft(rim.scaled(0.78), y+0.24*r, rim.scaled(0.44), y+0.012, 0x898889, top: 0x777777)
        tier = old
    }

    private mutating func reflector(_ p: V3, axis: V3, radius r: Float, sectors: Int) {
        let old = tier, n = normalize(axis)
        let u = normalize(cross(n, V3(0, 1, 0))), v = cross(n, u)
        func point(_ i: Int, _ f: Float) -> V3 {
            let a = Float(i)*2*Float.pi/Float(sectors)
            return p + (u*cos(a)+v*sin(a))*r*f + n*(r*0.297*f*f)
        }
        let focus = p+n*r*0.842
        for i in 0..<sectors {
            tri(p, point(i, 0.25), point(i+1, 0.25), Finish.pearl)
            for j in 1...3 {
                let f = Float(j)*0.25
                quad(point(i, f), point(i+1, f), point(i+1, f+0.25), point(i, f+0.25), Finish.pearl)
            }
            tier = 1
            let a = point(i, 1), b = point(i+1, 1)
            tube(a, b, r*0.017, r*0.017, Finish.steel, sides: 5)
            if i%4==0 { tube(a, focus, r*0.012, r*0.012, Finish.graphite, sides: 4) }
            tier = old
        }
        tube(focus, focus+n*r*0.135, 0.075*r, 0.063*r, Finish.steel, sides: 8, cap: Finish.graphite)
        tier = old
    }
}
