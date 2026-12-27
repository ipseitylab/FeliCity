import simd

extension PersonMesh {
    /// Below 39 pixels per metre keep the joint rings, footwear, hair or
    /// helmet and the jacket silhouette. Even the smallest figure moves
    /// with both feet on the ground and hands at its actual grip points.
    mutating func distantBody() {
        let near = lod == 2
        let sides = near ? 6 : 4
        let hip: Float = slim ? 0.178 : 0.188
        let width: Float = slim ? 0.191 : 0.216
        let shoulder = V4(1.367, width, 0.136, 0)
        let neck = V4(1.486, 0.066, 0.078, 0.012)
        let hem = V4(0.86, hip, 0.137, -0.008)
        var torso = near ? [hem, V4(1.115, hip * 0.92, 0.14, 0), shoulder] : [hem, shoulder]
        if !wardrobe.training { torso.append(neck) }
        loft(torso, 0, Cloth.shell, BindingPair(1), sides,
             weights: { BindingPair(0, 1, smooth(($0.y - 0.93) / 0.26)) })
        if wardrobe.training {
            loft([shoulder, neck], 0, wardrobe.student ? 0xd9e1e2 : 0x283039, BindingPair(1), sides)
        }

        let head = BindingPair(2)
        let brow = V4(1.651, 0.093, 0.108, 0.019)
        let chin = V4(1.469, 0.056, 0.066, 0.02)
        let face = near ? [chin, V4(1.573, 0.088, 0.104, 0.026), brow] : [chin, brow]
        loft(face, 0, Cloth.skin, head, sides)
        let cap = wardrobe.helmet
        let brim = cap ? V4(1.632, 0.114, 0.14, 0.009) : brow
        let crown = V4(cap ? 1.773 : 1.756, 0.051, 0.06, 0)
        let paint = cap ? wardrobe.helmetPaint : Cloth.hair
        loft([brim, crown], 0, paint, head, sides)
        closeRing(sides)

        if near && hasPack {
            let bag = wardrobe.student ? 0x324e6d : style == 3 ? 0x744833 : Cloth.bag
            loft([[1.011,0.097,0.051,-0.164], [1.161,0.149,0.097,-0.177],
                  [1.374,0.108,0.06,-0.148]], 0, bag, BindingPair(15), 4)
            closeRing(4)
        }
        for k in 0...1 { distantLimbs(k, near: near) }
    }

    private mutating func closeRing(_ n: Int) {
        let first = UInt32(vertices.count - n)
        for i in 1..<(n - 1) {
            let b = first + UInt32(i)
            indices.append(contentsOf: [first, b, b + 1])
        }
    }

    private mutating func distantLimbs(_ k: Int, near: Bool) {
        let sign: Float = k == 0 ? -1 : 1
        let base = 3 + 6 * k
        let n = near ? 4 : 3
        let x = 0.092 * sign
        let ankle = V4(0.086, 0.053, 0.054, 0)
        let knee = V4(0.502, 0.068, 0.075, 0.008)
        let thigh = V4(0.932, slim ? 0.077 : 0.091, 0.106, -0.009)
        let leg = near ? [ankle, V4(0.323, 0.062, 0.069, -0.023), knee, thigh] : [ankle, knee, thigh]
        loft(leg, x, Cloth.trouser, BindingPair(base), n, weights: { Self.legBinding($0, base) })
        let shoe = wardrobe.active || style == 1 || style == 2 ? 0xb7b2a6 : Cloth.boot
        loft([[0.003,0.056,0.137,0.047], [0.124,0.047,0.069,0.003]],
             x, shoe, BindingPair(base + 2), n)

        let cx = 0.193 * sign
        let wrist = V4(near ? 0.806 : 0.759, 0.039, 0.037, 0)
        let elbow = V4(1.077, 0.054, 0.056, 0)
        let shoulder = V4(1.391, 0.057, 0.061, 0)
        let sleeve = near ? [wrist, elbow, V4(1.321,0.066,0.071,0), shoulder] : [wrist, elbow, shoulder]
        loft(sleeve, cx, Cloth.shell, BindingPair(base + 3), n, weights: { Self.armBinding($0, base) })
        closeRing(n)
        if near {
            loft([[0.721,0.023,0.033,0.003], wrist], cx, Cloth.skin, BindingPair(base + 5), n,
                 weights: { BindingPair(base + 5, base + 4, $0.y > 0.78 ? 1 : 0) })
        }
    }
}
