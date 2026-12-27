import simd
import Foundation

extension Geometry {
    mutating func markOpening(_ r:Road,axis rule:Chainage,edges:V2){
        let half=max(0,(edges.y-edges.x)/2)
        let middle=(edges.x+edges.y)/2
        let reserve=r.section.parts?.contains(where:{$0.kind == .pierReserve})==true
        let top:Float=r.section.custom ? 0.17:0.105
        for cut in r.openings ?? [] {
            guard let node=Junction.atDivider(r,axis:rule,opening:cut,terminal:nil) else{continue}
            if let sign=cut.borrow,let entry=r.section.medianLanes(sign).first,
               let opposing=r.section.medianLanes(-sign).first,!r.section.reversible(opposing) {
                let a=r.section.offset(entry),b=r.section.offset(opposing)
                let span=min(cut.width-2,max(16,abs(b-a)*3.4))
                turnArrow(in:RoadCurve(rule.path),at:cut.station+Float(sign)*(span/2+4.7),
                          lateral:b,sign:sign,actions:ArrowSet(rawValue:Maneuver.leftTurn.bit),size:0.85,lift:0.107)
            }
            for sign:Float in [-1,1] {
                let s=cut.station-sign*cut.width*0.5
                let normal=rule.normal(s),along=rule.tangent(s)*sign
                let origin=rule.point(s)+xyz(normal*middle,0)
                if half>0.12 {
                    roundedMedian(origin,axis:along,side:normal,half:half,long:min(1.23,half),
                        color:reserve ? 0x969c96:0x668050,edge:0xcdcabc,height:top)
                    let base=origin-xyz(along*0.32,-top)
                    post(base.plane,base.y,base.y+0.82,0.112,0x373d3c)
                    post(base.plane,base.y+0.53,base.y+0.73,0.117,0xf2bc46)
                }
            }
            for link in node.links where node.turn(link) == .turnAround && !r.section.reversible(link.from.lane) {
                let sign=Float(-link.from.along)
                let s=cut.station-sign*(cut.width*0.5+5.8)
                let n=rule.normal(s),front=rule.tangent(s)*sign
                let root=rule.point(s)+xyz(n*r.section.offset(link.from.lane),0.122)
                func here(_ f:Float,_ side:Float)->V3 {root+xyz(front*f+n*side*sign,0)}
                let paint=0xeceae1
                stripe(here(-2.45,0.65),here(1.12,0.65),0.25,paint)
                var prev=here(1.12,0.65)
                for k in 1...13 {
                    let angle=Float(k)*Float.pi/13
                    let p=here(1.12+0.65*sin(angle),0.65*cos(angle))
                    stripe(prev,p,0.248,paint);prev=p
                }
                stripe(prev,here(0.18,-0.65),0.25,paint)
                tri(here(-0.67,-0.65),here(0.52,-1.04),here(0.52,-0.26),paint)
            }
        }
    }
}
