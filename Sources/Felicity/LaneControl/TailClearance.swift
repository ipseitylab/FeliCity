import simd

/// The conflict raster is conservative at wide junctions: the last cell
/// can cover both carriageways. When a vehicle is already leaving, refine
/// that overlap against its remaining swept centreline and the two widths.
enum TailClearance {
    @inline(__always) static func distance2(_ p:V2,_ a:V2,_ b:V2)->Float{
        let edge=b-a
        let t=clamp(dot(p-a,edge)/max(0.000001,length_squared(edge)),0,1)
        return distance_squared(a+edge*t,p)
    }
    @inline(__always) static func overlap(_ a:V2,_ b:V2,_ c:V2,_ d:V2,radius:Float)->Bool {
        if any(simd_min(a,b)-radius .> simd_max(c,d)) || any(simd_min(c,d)-radius .> simd_max(a,b)){return false}
        if cross2(b-a,c-a)*cross2(b-a,d-a)<0 && cross2(d-c,a-c)*cross2(d-c,b-c)<0 {return true}
        let r2=radius*radius
        return distance2(c,a,b)<r2 || distance2(d,a,b)<r2 || distance2(a,c,d)<r2 || distance2(b,c,d)<r2
    }
    static func overlap(_ path:[V3],_ leaving:[V3],remaining:Float,radius:Float)->Bool {
        guard path.count>=2,leaving.count>=2 else{return true}
        var left=remaining
        for k in stride(from:leaving.count-1,through:1,by:-1) {
            if left<=0 {break}
            let run=distance(leaving[k-1],leaving[k])
            let b=leaving[k].plane
            let a=lerp(b,leaving[k-1].plane,min(1,left/max(0.0001,run)))
            for i in 1..<path.count where overlap(a,b,path[i-1].plane,path[i].plane,radius:radius){return true}
            left-=run
        }
        return false
    }
}
