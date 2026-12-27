import simd

extension Airfield {
    /// Continuous mown clear zones, aligned with the user's pavement.
    /// Apply these same strips to the core and the regional tree mask.
    var clearZones:[Plot] {
        let slots=stands
        let wings=max(20,slots.map{$0.kind.width/2}.max() ?? 0)
        return pavements.map {line in
            let dx=line.axis,dz=perp(dx),p=line.plot.center
            let apron=line.kind.stand
            let runway=line.kind == .runwayStrip
            let margin:Float=runway ? 98:apron ? line.kind.width/2+11:wings+11
            var lo = -margin,hi=margin
            if line.kind == .taxiStrip && line.span>135 {
                // Extend the terminal-side verge through the depth of its
                // attached stands, not across the whole airport boundary.
                for gate in slots {
                    let start=gate.a.plane-p
                    guard abs(dot(start,dx))<line.span/2+4,abs(dot(start,dz))<11 else{continue}
                    let end=dot(gate.b.plane-p,dz)
                    lo=min(lo,end-26);hi=max(hi,end+26)
                }
            }
            let length=line.span/2+(runway ? 118:apron ? 35:15)
            return Plot(center:p+dz*((hi+lo)/2),axis:dx,half:[length,(hi-lo)/2])
        }
    }
}
