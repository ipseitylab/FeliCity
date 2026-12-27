import simd

/// Provide space for a taper *inside* the service lanes. Moving their entire
/// cross-section preserves the footway, bus lane and cycle path widths.
struct RampVerge:Sendable {
    let side:Int
    let at,limit,travel,inset,far,amount:Float
    init?(_ tie:RampTie,_ road:Road) {
        let s=road.section
        guard tie.lower || tie.link.upperEdge != nil,tie.host==road.id,let lane=s.driveSide(tie.sign).last else{return nil}
        side=tie.sign;travel=Float(tie.away);at=tie.station
        limit=s.offset(lane)*Float(side)+s.widthOfLane(lane)*0.5
        inset=tie.link.taper
        far=max(inset,tie.lower ? tie.link.shelter:tie.link.upperShelter ?? 0)+14
        amount=max(0,(tie.lower ? tie.link.edge:tie.link.upperEdge ?? 0)-limit)
    }
    func shift(_ m:Float)->Float {
        let d=(m-at)*travel
        if d < -31 || d>far+95 {return 0}
        let rise=((d+31)/(inset+21)).quinticEase
        let fall=((far+95-d)/95).quinticEase
        return amount*rise*fall
    }
    struct Deviation:Sendable {
        var left:Float=0,right:Float=0
        var minimum:Float=0,maximum:Float=0
        var active:Bool {left>0 || right>0}
        func delta(_ x:Float)->Float {
            if right>0 && x>=maximum-0.007 {return right}
            if left>0 && x<=minimum+0.007 {return -left}
            return 0
        }
    }
}
extension Geometry {
    /// The outer rail must follow the envelope of the two decks up to the
    /// tangent point. The triangular nose has its own inner protection.
    mutating func mergeRails(_ link:StackRamp,_ road:Road,_ path:[V3],_ s:[Float],_ normals:[V2],_ net:Network) {
        let total=s.last ?? 0
        let host=link.upper
        var previous:V3?
        for k in path.indices {
            let i=link.climbing ? path.count-1-k:k
            let m=link.climbing ? total-s[i]:s[i]
            if m>link.taper*0.485+1.1 {break}
            let p=path[i]
            var closest=Float.infinity
            var curb:V3?
            net.around(p.plane){row in
                if row.road != host {return}
                let v=(row.b-row.a).plane
                let f=clamp(dot(p.plane-row.a.plane,v)/max(1e-5,length_squared(v)),0,1)
                let point=lerp(row.a,row.b,f),dist=distance_squared(point.plane,p.plane)
                guard dist<closest else{return}
                closest=dist
                let outward=perp(unit(v))*Float(link.upperSign)
                let edge=point+xyz(outward*row.half,0)
                let ramp=p+xyz(normals[i]*road.section.half,0)
                curb=dot(ramp.plane-edge.plane,outward)>0 ? ramp:edge
            }
            guard let q=curb else{continue}
            if let a=previous,distance_squared(a,q)>0.001 {
                civilBeam(a+V3(0,0.05,0),q+V3(0,0.05,0),0.41,0.37,0xa8aba2)
                for y:Float in [0.44,0.78,1.14] {
                    civilBeam(a+V3(0,y,0),q+V3(0,y,0),0.11,0.074,0xa5a9a7)
                }
                post(q.plane,q.y+0.18,q.y+1.17,0.095,0x777e7b)
            }
            previous=q
        }
    }
}
