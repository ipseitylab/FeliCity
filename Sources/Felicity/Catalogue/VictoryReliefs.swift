import simd

extension Exterior {
    /// Four wordless silver-grey prints in recessed bronze frames. Image
    /// indices follow the same left-to-right order as the SVG originals.
    mutating func victoryRelief(_ index:Int,_ center:V3) {
        let old=tier
        defer { tier=old }
        tier=0
        block(center.x,center.z,center.y+2.018,9.77,0.106,4.036,0x253032)
        let x=V3(4.785,0,0), y=V3(0,1.974,0)
        let front=center+V3(0,0,0.075)
        let a=front-x+y, b=front+x+y, c=front+x-y, d=front-x-y
        // Reuse the label UV corner encoding. Layout 3 is language-neutral
        // artwork. No label vertices are present on these four walls.
        let code=Float(-512-(3<<16)-(index<<2))
        let tl=V4(a,code),tr=V4(b,code-1),bl=V4(d,code-2),br=V4(c,code-3)
        envelope += [tl,tr,br,tl,br,bl]
        tier=1
        for s:Float in [-1,1] {
            block(center.x+4.808*s,center.z+0.081,center.y+2.009,0.046,0.079,4.018,0x65746c)
            block(center.x,center.z+0.081,center.y+1.996*s+0.022,9.582,0.081,0.044,0x85908a)
        }
    }
}
