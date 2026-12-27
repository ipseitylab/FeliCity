import Foundation
import simd

extension Exterior {
    /// All three editions are sized in metres. The inner edge of the
    /// stands is independent of the eaves and leaves room for the run-off.
    mutating func modernStadium() {
        if spec.compactStadium || w < edition.choose(32, 60, 86) || d < edition.choose(22, 40, 66) {
            communityCourt()
            return
        }
        let track = edition == .district
        let rows = edition.choose(7, 9, 19)
        let h = 1.1 + Float(rows)*0.415
        let inset: V2 = edition.choose([23.7, 13.34], [49.8, 25.7], [62.8, 44.2])
        let top = inset + Float(rows)*0.806
        let bowl = top + edition.choose(1.39, 1.92, 3.85)
        let base = top - edition.choose(1.51, 1.92, 3.13)
        slab(0, 0, 0.025, 2*w, 2*d, Finish.concrete)
        let count = edition.choose(32, 40, 48)
        let surface = Loop(count: count) { a in
            let x = cos(a), z = sin(a)
            return V2(x, z)*base/sqrt(sqrt(x*x*x*x+z*z*z*z))
        }
        volume(surface, 0.029, 0.036, Finish.jade, roof: Finish.grass)
        if track { runningTrack(length: 200, radius: 16) }
        footballPitch(edition == .regional ? .adult : .futsal)

        // The long-side canopy lifts over the seats. A fixed minimum
        // clearance above the highest row keeps the open deck walkable.
        func profile(_ i: Int) -> (p: V2, y: Float) {
            let a = Float(i) * 2 * .pi / Float(count)
            let x = cos(a), z = sin(a)
            let q = V2(x, z) / sqrt(sqrt(x*x*x*x + z*z*z*z))
            return (q, h + edition.choose(3.81, 4.46, 6.36) + h*0.421*z*z)
        }
        let fascia = edition.choose(0x26716f, 0xcb5c3e, 0x107f90)
        let cap = inset - edition.choose(0.51, 0.88, 1.74)
        for i in 0..<count {
            let a = profile(i), b = profile(i+1)
            let left = a.p * bowl, right = b.p * bowl
            let low = xyz(a.p * inset, 1.10), lowB = xyz(b.p * inset, 1.10)
            let high = xyz(a.p * top, h), highB = xyz(b.p * top, h)
            let outer = xyz(left, a.y), outerB = xyz(right, b.y)
            let crown = xyz(a.p * cap, a.y + 0.37), crownB = xyz(b.p * cap, b.y + 0.37)
            let lip = V3(0, 0.317, 0)
            tier = 0
            quad(xyz(a.p*base, 0), xyz(b.p*base, 0), highB, high, Finish.lobby)
            quad(xyz(low.plane, 0.035), xyz(lowB.plane, 0.035), lowB, low, Finish.concrete)
            quad(low, lowB, highB, high, i % 5 < 2 ? 0x31516b : 0x256d83)
            quad(high, highB, outerB, outer, Finish.reflective)
            quad(outer, outerB, crownB, crown, i.isMultiple(of: 2) ? Finish.ceramic : Finish.pearl)
            quad(outer, outerB, outerB-lip, outer-lip, fascia)
            quad(crown, crownB, crownB-lip, crown-lip, Finish.steel)
            tier = 1
            let c = xyz(a.p*base*1.009, 0.07)
            tube(c, outer, 0.091, 0.13, Finish.pearl, sides: 4)
            let e = high*V3(1.003,1,1.003), f = highB*V3(1.003,1,1.003)
            quad(e, f, f-lip*2, e-lip*2, fascia)
            let peak = lerp(outer, crown, 0.48) + lip*h*0.59
            beam(outer, peak, 0.104, Finish.pearl, 0.097)
            beam(peak, crown, 0.104, Finish.pearl, 0.097)
            beam(peak, lerp(outerB, crownB, 0.48) + lip*h*0.59, 0.083, Finish.alloy, 0.094)
            quad(low, lowB, lowB+lip*1.4, low+lip*1.4, i%3 == 0 ? 0xf79847 : 0x1d3b54)
            if i.isMultiple(of: 4) {
                beam(low + lip, high + lip, 1.08, Finish.concrete)
                glow(crown.x, crown.z, crown.y-0.25)
            }
            // The riser and tread share a leading edge. Aisles line up
            // with the roof ribs, dividing the bowl into seat blocks.
            let colors = [0x236787, 0x2993a2, 0x164564, 0x2184a6]
            for seat in 0..<rows {
                let t = (Float(seat)+0.05)/Float(rows)
                let u = (Float(seat)+0.94)/Float(rows)
                let p = lerp(low, high, t), q = lerp(lowB, highB, t)
                let r = lerp(low, high, u), s = lerp(lowB, highB, u)
                let edge = lerp(p, q, i%4 == 0 ? 0.126 : 0.015)
                let rise = V3(0, r.y-p.y, 0)
                let color = seat == rows/2 ? Finish.pearl : colors[(i/2+seat/2)%4]
                quad(edge, q, q+rise, edge+rise, color)
                quad(edge+rise, q+rise, s, lerp(r, s, 0.019), 0x5badb9)
                if !seat.isMultiple(of: 4) { continue }
                tier = 2
                for k in 1...2 {
                    let split = lerp(edge, q, Float(k)/3)
                    let gap = unit((q-p).plane)*0.026
                    let a = split+xyz(gap, 0.014), b = split-xyz(gap, -0.014)
                    quad(a, b, b+rise, a+rise, Finish.graphite)
                }
                tier = 1
            }
            tier = 2
            beam(outer+lip*0.36, crown+lip*0.36, 0.067, Finish.alloy)
            tube(peak, lerp(outer,crown,0.35), 0.048, 0.048, Finish.steel, sides: 4)
            tube(peak, lerp(outer,crown,0.67), 0.048, 0.048, Finish.steel, sides: 4)
            beam(crown-lip, crownB-lip, 0.105, Finish.beacon)
        }
        for sign: Float in [-1, 1] {
            for end: Float in [-1, 1] {
                floodlight(sign*w*0.91, end*d*0.839, height: edition.choose(13.6, 17.8, 25.3))
                let x = sign*w*0.649, z = end*(d-2.21)
                let bed = Loop([x,z], [w*0.134, 0.89], 0.86, segments: 3)
                volume(bed, 0.029, 0.37, Finish.pale, roof: Finish.planted)
                let trees = edition.choose(2, 3, 4)
                for j in 0..<trees {
                    let dx = (Float(j)/Float(trees-1)-0.5)*w*0.204
                    tree(x+dx, z, 4.81+1.48*hashF(j), 0.36)
                }
                tier = 1
                block(x, z+end*0.65, 0.483, w*0.209, 0.486, 0.12, Finish.cedar)
                tier = 0
            }
            let x = sign*w*0.423
            block(x, d*0.893, 2.43, 0.37, 0.62, 2.42, Finish.charcoal)
            block(x, d*0.893, 2.81, 0.396, 0.646, 0.38, Finish.beacon)
            glow(x, d*0.9, 2.66)
        }
        tier = 1
        // Multiple banks avoid stretching a door or a turnstile to
        // fill the long street side of a large stadium.
        let gates = edition.choose(1, 3, 5)
        for j in 0..<gates {
            let x = Float(j-gates/2)*11.81
            let z = base.y + 1.13
            block(x, z-1.07, 3.33, 7.31, 2.65, 3.33, Finish.lobby)
            block(x, z+0.82, 3.87, 8.46, 3.69, 0.569, fascia, top: Finish.alloy, soffit: true)
            notice("ARENA", at: [x, 3.58, z+2.686], height: 0.48)
            for i in -2...2 {
                let lane = x+Float(i)*1.26
                block(lane, z+1.19, 1.09, 0.216, 1.175, 1.05, Finish.steel, top: fascia)
                slab(lane, (z+d+1.85)/2, 0.042, 0.061, d-z-1.85, Finish.brass)
            }
            for end: Float in [-1, 1] {
                block(x+end*3.71, z+2.04, 3.33, 0.238, 0.264, 3.32, Finish.alloy)
                glow(x+end*3.18, z+2.07, 3.23)
            }
        }
        tier = 0
        datum = h
    }

    mutating func footballGround() {
        slab(0, 0, 0.027, 2*w, 2*d, Finish.deck)
        slab(0, 0, 0.05, 112, 74, 0x367a58)
        footballPitch(.adult)
        grandstand(z: -36.2, bays: 9, rows: 5)
        scoreTower(x: -34.8, z: -38.3)
        teamLodge(x: 34.7, z: -38.37, depth: 4.22)
        for sign: Float in [-1, 1] {
            let x = sign*56.76 as Float
            tier = 1
            for k in -5...5 {
                let z = Float(k)*6
                block(x, z, 0.98, 0.147, 5.95, 0.94, k%3==0 ? 0x24485c : 0x148479, top: Finish.pale)
                block(x+0.3*sign, z, 0.91, 0.48, 0.15, 0.89, Finish.alloy)
            }
            for k in 0...6 {
                let z = Float(k-3)*4
                block(x, z, 5.92, 0.123, 0.134, 5.9, Finish.steel)
            }
            for k in 0...9 {
                block(x, 0, 5.96-Float(k)*0.51, 0.032, 24, 0.039, Finish.alloy)
            }
            for k in 0...4 {
                let x = sign*(21+Float(k)*6.92)
                block(x, 36.96, 0.99, 6.78, 0.226, 0.94, k==1 ? 0xec9552 : 0x29687b, top: Finish.white)
                if k<3 {
                    tree(x, 39, 5.54+0.71*Float(k))
                    block(x, 38.89, 0.32, 5.98, 2.26, 0.294, Finish.pale, top: Finish.planted)
                }
            }
            for side: Float in [-1, 1] {
                floodlight(55.7*sign, 36.6*side, height: 18)
                tree(50*sign, 39*side, 5.4)
                tree(44*sign, 39*side, 6.5)
            }
            // Dugouts with a translucent rear wind screen and open front.
            let dugout = sign*12 as Float
            tier = 0
            block(dugout, 38.6, 2.39, 9, 0.145, 2.39, Finish.guardGlass)
            block(dugout, 37.75, 2.51, 9.18, 2, 0.15, 0x1b6373, top: Finish.seam, soffit: true)
            tier = 1
            for end: Float in [-1, 1] {
                block(dugout+4.43*end, 37.8, 2.39, 0.14, 1.61, 2.39, Finish.alloy)
            }
            block(dugout, 37.84, 0.55, 8.7, 0.57, 0.42, Finish.cedar)
            for i in -4...4 { block(dugout+Float(i)*0.93, 38.07, 1.04, 0.72, 0.094, 0.67, 0x146674) }
        }
        playerEntrance(38.42)
        tier = 0
        datum = 2.51
    }

    mutating func sportsComplex() {
        slab(0, 0, 0.027, 2*w, 2*d, Finish.deck)
        runningTrack(length: 300, radius: 27)
        footballPitch(.youth)
        grandstand(z: -36.6, bays: 11, rows: 10)
        scoreTower(x: -54.6, z: -31.46)
        teamLodge(x: 55.18, z: -33.16, depth: 6.8)
        playerEntrance(45.8)
        for sign: Float in [-1, 1] {
            for side: Float in [-1, 1] {
                floodlight(43*sign, 35.6*side, height: 20)
                tree(60*sign, side*39, 6.8)
                tree(54*sign, side*42, 7.3)
                tree(48*sign, side*40, 6.2)
                let bed = Loop([sign*54, side*40.97], [11.85, 4.144], 3.88, segments: 3)
                volume(bed, 0.04, 0.429, Finish.pale, roof: Finish.planted)
                let sideBed = Loop([sign*63.8, side*26.54], [2.728, 7.17], 2.65, segments: 3)
                volume(sideBed, 0.04, 0.359, Finish.pale, roof: Finish.canopy)
                tree(63.81*sign, side*25.13, 6.152, 0.358)
                tree(63.81*sign, side*30.37, 5.51, 0.358)
            }
            // Sand pit and jump runway across each end of the infield.
            tier = 1
            let x = sign*45 as Float
            slab(x, 0, 0.119, 2.28, 36, 0xaa5542)
            slab(x, sign*14, 0.125, 3.47, 8.2, Finish.pale)
            slab(x, sign*14, 0.137, 3.14, 7.82, 0xe5c896)
            slab(x, sign*8.8, 0.132, 2.17, 0.24, Finish.white)
            let circle = 52*sign
            post(circle, 0, 0.079, 0.151, 2.55, Finish.pale, sides: 24, cap: Finish.concrete)
            ring(circle, 0, 0.163, 1.28, 0.133, Finish.white, sides: 18)
            for s: Float in [-1, 1] {
                beam([circle+s*1.25, 0.147, 0], [circle+s*3.85, 0.147, sign*11.27], 0.119, Finish.white)
            }
            // Two 3x3 courts face the outer promenade.
            practiceHoop(at: sign*20)
            courtSeat(sign*35.9, 43.86)
            courtSeat(sign*50.16, 31.24)
        }
        tier = 0
        datum = 6.7
    }

    private mutating func runningTrack(length: Float, radius: Float) {
        // The lap distance follows the measuring line 30 cm from the
        // inside curb. Outer lanes use a 20 cm offset for staggered starts.
        let lane: Float = 1.22, count = 6
        let straight = (length - 2 * Float.pi * (radius+0.30)) / 4
        func orbit(_ radius: Float) -> Loop {
            var p = [V2]()
            let steps = 24
            for side: Float in [-1, 1] {
                for i in 0...steps {
                    let a = Float(i) * .pi / Float(steps) - .pi/2
                    p.append(V2(straight + radius*cos(a), radius*sin(a)) * side)
                }
            }
            return Loop(p)
        }
        tier = 0
        let outer = radius + lane*Float(count)
        volume(orbit(outer+0.11), 0.041, 0.067, Finish.concrete, roof: 0xb15644)
        volume(orbit(radius), 0.067, 0.079, 0x477d59, roof: 0x4b855c)
        for i in 0...count {
            tier = i == 0 || i == count ? 0 : 1
            let r = radius + Float(i)*lane
            let inside = orbit(r-0.04).v, outside = orbit(r+0.04).v
            for j in inside.indices {
                let k = (j+1) % inside.count
                quad(xyz(inside[j], 0.092), xyz(inside[k], 0.092), xyz(outside[k], 0.092), xyz(outside[j], 0.092), Finish.white)
            }
            guard i < count else { continue }
            tier = 2
            slab(straight - 0.18, r+lane*0.5, 0.095, 0.082, lane, Finish.white)
            let a: Float = i == 0 ? 0 : 2 * Float.pi * (Float(i)*lane-0.10) / (r+0.20)
            let direction = V2(sin(a), cos(a))
            let start = V2(straight, 0) + direction*r
            beam(xyz(start, 0.095), xyz(start + direction*lane, 0.095), 0.084, Finish.white)
        }
        tier = 0
    }

    /// Old saves retain the original small parcels. Select a complete
    /// court that fits instead of shrinking the players' equipment.
    private mutating func communityCourt() {
        slab(0, 0, 0.028, 2*w, 2*d, Finish.concrete)
        if w>=22 && d>=13 {
            slab(0, 0, 0.056, 43.6, 23.6, 0x387653)
            footballPitch(.futsal)
            if d>=16 { grandstand(z: -12.5, bays: 5, rows: 4) }
            for side: Float in [-1, 1] {
                for end: Float in [-1, 1] {
                    floodlight(side*(w-1.69), end*(d-1.83), height: 11)
                    tree(side*(w-4.94), end*(d-1.745), 5.61)
                }
                if d>=16 { courtSeat(side*7.4, d-1.67) }
            }
        } else if w>=16 && d>=12 {
            basketballCourt()
        } else {
            practiceHoop(at: 0, center: 0)
            for side: Float in [-1, 1] {
                floodlight(side*8.04, 7.62, height: 8.33)
                tree(side*8.34, -8.62, 4.81)
                courtSeat(side*4.47, 8.31)
            }
        }
        tier = 0
        datum = 3.95
    }

    private enum Pitch { case adult, youth, futsal }

    private mutating func footballPitch(_ size: Pitch) {
        let x: Float, z: Float, goal: V2, netDepth: Float, circle: Float, width: Float
        switch size {
        case .adult:
            x = 52.5; z = 34; goal = [7.32, 2.44]; netDepth = 2; circle = 9.15; width = 0.12
        case .youth:
            x = 36.5; z = 23; goal = [4.88, 2.13]; netDepth = 1.74; circle = 6.4; width = 0.10
        case .futsal:
            x = 20; z = 10; goal = [3, 2]; netDepth = 1.08; circle = 3; width = 0.08
        }
        let paint = Finish.white
        let y: Float = 0.119
        let stripe = x / 9
        tier = 0
        for i in 0..<18 {
            slab((Float(i)-8.5)*stripe, 0, 0.098, stripe, z*2, i%2 == 0 ? 0x438352 : 0x579557)
        }
        slab(0, 0, y, width, z*2, paint)
        ring(0, 0, y, circle, width, paint, sides: 32)
        for end: Float in [-1, 1] {
            tier = 0
            slab(x*end, 0, y, width, z*2, paint)
            slab(0, z*end, y, x*2, width, paint)
            tier = 1
            if size == .futsal {
                // Two quarter circles centred on the outsides of the posts.
                slab(14*end, 0, y, width, 3.16, paint)
                for side: Float in [-1, 1] {
                    arcLine([x*end, 1.58*side], radius: 6, from: 0, to: -end*side*Float.pi/2,
                            axis: [-end, 0], width: width, y: y, steps: 16)
                }
                for dx: Float in [6, 10] { slab((x-dx)*end, 0, y, 0.16, 0.16, paint) }
            } else {
                let boxes: [V2] = size == .adult ? [[16.5, 20.16], [5.5, 9.16]] : [[11.89, 14.63], [3.66, 6.40]]
                for box in boxes {
                    slab((x-box.x)*end, 0, y, width, box.y*2, paint)
                    for side: Float in [-1, 1] {
                        slab((x-box.x/2)*end, box.y*side, y, box.x, width, paint)
                    }
                }
                let depth: Float = size == .adult ? 11 : 8.23
                let spot = (x-depth)*end
                slab(spot, 0, y, width*2, width*2, paint)
                let da = acos((boxes[0].x-depth)/circle)
                arcLine([spot, 0], radius: circle, from: -da, to: da, axis: [-end, 0], width: width, y: y, steps: 12)
            }
            // Goal dimensions describe clear width and headroom.
            let top = 0.098 + goal.y + width/2, back = (x+netDepth)*end, half = (goal.x+width)/2
            for side: Float in [-1, 1] {
                let p = V3(x*end, top, side*half)
                let q = V3(back, 0.104, side*half)
                tube([p.x, 0.104, p.z], p, width/2, width/2, paint, sides: 6)
                tube(q, p, width*0.37, width*0.37, Finish.alloy, sides: 4)
            }
            block(x*end, 0, top+width/2, width, 2*half+width, width, paint)
            block(back, 0, 0.1+width, width, 2*half, width, Finish.steel)
            tier = 2
            let step = size == .futsal ? 13 : 24
            for j in 1..<step {
                let goalZ = (2 * Float(j)/Float(step) - 1)*half
                beam([back, 0.11, goalZ], [end*x, top, goalZ], width*0.155, Finish.white)
            }
            for i in 1...6 {
                let t = Float(i)/7
                slab(back-end*t*netDepth, 0, 0.104+t*(top-0.104), width*0.22, 2*half, Finish.white)
            }
            for side: Float in [-1, 1] {
                let corner = V2(end*x, side*z)
                arcLine(corner, radius: size == .futsal ? 0.25 : 1, from: 0, to: end*side*Float.pi/2, axis: [-end, 0], width: width, y: y, steps: 8)
                if size != .futsal {
                    post(corner.x, corner.y, 0.108, 1.66, 0.027, Finish.pale, sides: 5)
                    tri(xyz(corner, 1.65), xyz(corner, 1.28), xyz(corner + [0.44*end, 0.12], 1.47), 0xf2a929)
                }
            }
        }
        tier = 0
    }

    /// The same tangential construction is used for three point lines,
    /// corner quadrants and the arc outside the penalty box.
    mutating func arcLine(_ p: V2, radius: Float, from: Float, to: Float, axis: V2, width: Float, y: Float, steps: Int) {
        func point(_ i: Int) -> V2 {
            let a = from + (to-from)*Float(i)/Float(steps)
            return axis*cos(a) + perp(axis)*sin(a)
        }
        let inner = radius-width/2, outer = radius+width/2
        for i in 0..<steps {
            let u = point(i), v = point(i+1)
            quad(xyz(p+u*inner, y), xyz(p+v*inner, y), xyz(p+v*outer, y), xyz(p+u*outer, y), Finish.white)
        }
    }

    mutating func floodlight(_ x: Float, _ z: Float, height h: Float) {
        let old = tier, sign: Float = z > 0 ? -1 : 1
        let scale: Float = h > 12 ? 1.48 : 0.79
        tier = 0
        tube([x, 0, z], [x, h, z], scale*0.153, scale*0.089, Finish.alloy, sides: 6)
        block(x, z, h+0.43*scale, 2.54*scale, 0.34, scale, Finish.graphite)
        tier = 1
        post(x, z, 0.03, 0.78, 0.362*scale, Finish.concrete, sides: 6)
        for end: Float in [-1, 1] {
            let foot = V3(x, h-scale*1.72, z)
            let mount = V3(x+scale*end*1.02, h, z-sign*0.226)
            tube(foot, mount, 0.062*scale, 0.069*scale, Finish.steel, sides: 5)
        }
        block(x, z-sign*0.182, h-0.51*scale, 2.59*scale, 0.29, 0.086, Finish.alloy)
        for j in -2...2 {
            let p = x+Float(j)*0.487*scale
            for offset: Float in [-0.282, 0.162] {
                block(p, z+0.173*sign, h+(offset+0.194)*scale, scale*0.41, 0.096, scale*0.36, Finish.beacon)
            }
        }
        glow(x, z+0.32*sign, h-0.18)
        tier = old
    }

    private mutating func grandstand(z: Float, bays: Int, rows: Int) {
        let width = Float(bays)*6, depth = Float(rows)*0.78, h = 4.27+Float(rows)*0.41
        tier = 0
        for j in 0..<rows {
            let p = z-(Float(j)+0.5)*0.78
            let y = Float(j+1)*0.41
            block(0, p, y, width, 0.78, y, Finish.pale)
            tier = 1
            for i in 0..<bays {
                let x = (Float(i)+0.5)*6-width/2
                let finish = (i+j/2)%3 == 0 ? 0x4c9fa6 : 0x216086
                block(x, p, y+0.433, 4.94, 0.445, 0.367, finish)
                tier = 2
                block(x, p-0.225, y+0.748, 4.94, 0.077, 0.371, finish)
                tier = 1
            }
            tier = 0
        }
        let back = z-depth+0.14
        for i in 0...bays {
            let x = Float(i)*6-width/2
            block(x, back, h, 0.23, 0.27, h, Finish.steel)
            let tip = V3(x, h+0.75, z+0.52)
            tube([x, h-1.63, back], tip, 0.126, 0.087, Finish.alloy, sides: 5)
            if i == bays { break }
            let a = V3(x, h, back-0.46)
            let delta = V3(3, 0.415, 0), span = V3(6, 0, 0)
            quad(a, a+delta, tip+delta, tip, Finish.pearl)
            quad(a+delta, a+span, tip+span, tip+delta, Finish.ceramic)
            tier = 1
            beam(tip, tip+delta, 0.18, 0x16706e, 0.17)
            beam(tip+delta, tip+span, 0.18, 0x16706e, 0.17)
            if i%2 == 0 { glow(x+3, back+1.6, h-0.49) }
            tier = 0
        }
    }
}

extension Exterior {
    private mutating func playerEntrance(_ z: Float) {
        tier = 0
        block(0, z, 4.61, 12.11, 3.56, 0.84, 0x205065, top: Finish.pearl, soffit: true)
        for side: Float in [-1, 1] {
            block(5.16*side, z, 4.19, 1.19, 2.26, 4.17, Finish.louvers)
            block(5.16*side, z+1.14, 3.11, 0.923, 0.06, 2.84, 0xe98942)
            glow(4.51*side, z, 3.81)
        }
        tier = 1
        notice("PLAYERS", at: [0, 4.19, z+1.806], height: 0.72)
        for i in -2...2 {
            let x = Float(i)*1.78
            block(x, z, 1.04, 0.31, 2.27, 1, Finish.steel, top: Finish.jade)
            block(x, z+0.84, 1.24, 0.295, 0.242, 0.2, Finish.beacon)
        }
        tier = 0
    }

    private mutating func scoreTower(x: Float, z: Float) {
        tier = 0
        for side: Float in [-1, 1] {
            block(x+side*3.66, z, 6.25, 0.437, 0.67, 6.21, Finish.alloy)
        }
        block(x, z, 9.41, 11.48, 0.73, 5.76, Finish.graphite, top: Finish.alloy, soffit: true)
        tier = 1
        block(x, z+0.376, 9.05, 10.87, 0.084, 5.05, 0x112533)
        for sign: Float in [-1, 1] {
            let offset = x+sign*3.56
            let color = sign<0 ? 0x107f91 : 0xd96435
            block(offset, z+0.437, 8.82, 3.17, 0.058, 0.957, color)
            notice(sign<0 ? "HOME" : "AWAY", at: [offset, 8.351, z+0.499], height: 0.751)
            notice("0", at: [offset, 6.04, z+0.481], height: 2.257)
        }
        notice("00-00", at: [x, 7.224, z+0.483], height: 0.698)
        block(x, z+0.448, 5.904, 3.37, 0.052, 0.173, Finish.beacon)
        tier = 0
    }

    private mutating func teamLodge(x: Float, z: Float, depth: Float) {
        let face = z+depth/2
        tier = 0
        block(x, z, 3.47, 12.073, depth, 3.45, Finish.curtain, top: Finish.seam)
        block(x, z, 3.89, 13.46, depth+0.752, 0.432, Finish.ceramic, top: Finish.pale, soffit: true)
        tier = 1
        block(x, z, 0.742, 12.188, depth+0.053, 0.71, Finish.slate)
        block(x, face+0.12, 3.111, 3.033, 0.315, 3.068, Finish.lobby)
        for sign: Float in [-1, 1] {
            for i in 0...4 {
                block(x+sign*(1.725+Float(i)*1.021), face+0.141, 3.45, 0.122, 0.411, 3.41, Finish.cedar)
            }
        }
        for i in -2...2 {
            let a = x+Float(i)*2.245
            let p = V3(a-1.059, 4.046, z+1.548)
            let q = V3(a-1.059, 4.542, z-1.548)
            let run = V3(2.118, 0, 0)
            quad(p, q, q+run, p+run, Finish.solar)
            block(a, z, 4.312, 0.162, 1.475, 0.441, Finish.steel)
        }
        glow(x, face+0.398, 3.33)
        tier = 0
    }
}
