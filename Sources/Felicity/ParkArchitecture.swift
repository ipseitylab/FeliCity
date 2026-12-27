import simd
import Foundation

/// Park walks, snapping and the rendered foot of the attraction share one
/// parcel frame. Leave both public paths clear, including the gate mouth.
extension Geometry {
    mutating func parkAttraction(_ l: Lot, base: Float, hour: Int) -> Bool {
        guard l.kind == .park, !l.damaged, hour >= l.born + 3, let ride = l.parkRide else { return false }
        let plot = Plot(l)
        let path = ride.anchors(l)
        let x = plot.x, z = plot.z
        func pos(_ p: V2, _ y: Float) -> V3 { xyz(p, base + y) }
        func slab(_ p: V2, _ w: Float, _ d: Float, _ y: Float, _ rgb: Int) {
            let u = x * w, v = z * d
            quad(pos(p-u-v,y),pos(p+u-v,y),pos(p+u+v,y),pos(p-u+v,y),rgb)
        }
        let half = plot.half, c = plot.center
        slab(c,half.x,half.y,0,0x81a46a)
        slab(c,0.94,half.y,0.042,0xe4d1ac)
        for sign: Float in [-1,1] {
            let w = (half.x-0.94)/2
            slab(c+x*(w+0.94)*sign,w,0.88,0.042,0xe4d1ac)
            let gate = c + z * (half.y - 1.2)
            post(gate + x * (1.42 * sign),base,base+3.2,0.16,0x996138)
            for side: Float in [-1,1] {
                let tree = c + (half.x-1.3)*x*sign + (half.y-1.3)*z*side
                if distance_squared(tree,path.pad)>48 { forest.append(V4(pos(tree,0),4.7)) }
            }
        }
        let gate = c + z * (half.y-1.2)
        slab(gate,2.35,0.98,3.21,0x227870)
        stripe(pos(gate-2.18*x,3.01),pos(gate+2.18*x,3.01),1.8,0xf4bc54)
        let center = path.pad
        let link = unit(center-path.entry)
        stripe(pos(path.entry+link*0.92,0.047),pos(center,0.047),1.36,0xd4c2a1)
        let radius = ride.kind.radius
        post(center,base,base+0.13,radius,0xcfb78f)
        let sign = path.entry + link*1.35 + perp(link)*0.92
        post(sign,base,base+1.43,0.063,0x324446)
        post(sign,base+1.43,base+1.54,0.21,0xffcf64)
        lamps.append(pos(sign,1.56))
        switch ride.kind {
        case .balloonTrip:
            post(center,base+0.13,base+0.25,1.45,0x364952)
            for j in 0..<10 {
                let a = Float(j) * 2 * Float.pi / 10
                let point = center + V2(cos(a),sin(a))*(radius-0.38)
                if dot(point-center,link) > -1.9 { post(point,base+0.12,base+0.77,0.087,0xf28c3b) }
            }
        case .parkLookout:
            for i: Float in [-1,1] {
                for j: Float in [-1,1] {
                    post(center + x*i*1.02 + z*j*1.02,base+0.1,base+5.96,0.14,0x955433)
                }
            }
            for step in 0..<20 {
                let a = Float(step)*0.4
                post(center+V2(cos(a),sin(a))*0.91,base+0.13+Float(step)*0.26,
                     base+0.32+Float(step)*0.26,0.42,0xd8b489)
            }
            post(center,base+0.13,base+5.3,0.31,0x50565a)
            post(center,base+5.27,base+5.48,2.12,0xc5966d)
            for i in 0..<12 {
                let a = Float(i)*Float.pi/6
                let b = a+Float.pi/6
                let p = center+V2(cos(a),sin(a))*1.88
                let q = center+V2(cos(b),sin(b))*1.88
                post(p,base+5.48,base+6.43,0.055,0x414952)
                stripe(pos(p,6.43),pos(q,6.43),0.127,0x81451f)
            }
        case .teaGarden:
            for i in 0..<8 {
                let a = Float(i)*Float.pi/4
                let b = a+Float.pi/4
                let p = center+V2(cos(a),sin(a))*2.47
                let q = center+V2(cos(b),sin(b))*2.47
                post(lerp(center,p,0.79),base+0.1,base+3.13,0.109,0x9c583a)
                tri(pos(p,2.94),pos(q,2.94),pos(center,4.49),i%2==0 ? 0x1c6860:0x388474)
            }
            post(center,base+0.13,base+0.89,0.87,0xd9a166)
            for sign: Float in [-1,1] {post(center+perp(link)*1.4*sign,base+0.13,base+0.51,0.34,0x79412b)}
        }
        return true
    }
}
