import Foundation
import simd

extension Geometry {
    /// Continue the actual surface from the last sampled section to the stop
    /// line. This also fills asymmetric approaches with a long, straight lead.
    mutating func approachApron(_ arm:Arm,at y:Float) {
        guard let m=arm.mouth else{return}
        let s=arm.style,sign=Float(arm.along),wide=perp(m.tangent)*sign
        func p(_ x:Float,_ end:Float,_ height:Float)->V3{xyz(m.center+wide*x-m.tangent*end,y+height)}
        func band(_ lo:Float,_ hi:Float,_ height:Float,_ color:Int) {
            quad(p(lo,0,height),p(hi,0,height),p(hi,m.lead,height),p(lo,m.lead,height),color)
        }
        func edge(_ x:Float,_ width:Float,_ color:Int,_ height:Float=0.081) {
            if !reduced {band(x-width*0.5,x+width*0.5,height,color)}
        }
        let white=0xe5e3d8
        if s.custom {
            let list=s.layout
            for (i,item) in list.enumerated() {
                let part=item.strip.kind
                let l=item.left,r=item.right
                if part.busway {band(l,r,0.045,item.strip.paint ?? (part == .brtLane ? 0x9e493b:0x8e4838))}
                if part.cycleFacility {band(l,r,0.045,item.strip.paint ?? 0x38666a)}
                if part == .drive,let paint=item.strip.paint {band(l,r,0.031,paint)}
                if part == .railTrack {
                    band(l,r,0.036,0x787269)
                    for d:Float in [-0.76,0.76] {edge(item.center+d,0.18,0xbdbfbe,0.12)}
                }
                if i>0,part.active || list[i-1].strip.kind.active {
                    let prev=list[i-1].strip
                    if part.active && prev.kind.active {
                        edge(l,0.17,prev.direction==item.strip.direction ? white:0xeaca79)
                    }else{edge(l+(part.active ? 0.12:-0.12),0.14,white)}
                }
            }
        }else{
            for sign:Float in [-1,1] {edge(sign*(s.asphalt*0.5-0.335),0.21,white)}
            for i in 1..<s.lanes {
                if s.median && i==s.lanes/2 {continue}
                let opposing=s.sign(i) != s.sign(i-1)
                edge(s.offset(i)-s.lane/2,opposing ? 0.27:0.16,opposing ? 0xf4ce75:white)
            }
        }
        for item in s.islands {
            let h:Float=s.custom ? 0.17:0.105
            let l=item.middle-item.half,r=item.middle+item.half
            band(l,r,h,s.custom ? 0x638249:0x6c8144)
            for x in [l,r] {
                quad(p(x,0,0),p(x,m.lead,0),p(x,m.lead,h+0.03),p(x,0,h+0.03),0x95988c)
                edge(x,0.17,0xc7c6b6,h+0.04)
            }
        }
    }

    /// Rail steel follows the actual routed track. Motor, bus and cycle
    /// pavement boundaries end at the approach, including at forks. The
    /// director can still request a transient overlay of selected movements.
    mutating func embeddedRails(_ n:Junction) {
        guard n.arms.contains(where:{$0.style.kind == .rail || $0.style.parts?.contains(where:{$0.kind == .railTrack}) == true}) else{return}
        for link in n.links {
            guard let a=n.arms.first(where:{$0.id==link.from.arm}),
                  let b=n.arms.first(where:{$0.id==link.to.arm}),
                  a.style.role(link.from.lane) == .railTrack,b.style.role(link.to.lane) == .railTrack,
                  link.points.count>1 else{continue}
            let p=link.points
            func rail(_ i:Int,_ dx:Float)->V3 {
                let tangent=unit((p[min(i+1,p.count-1)]-p[max(0,i-1)]).plane)
                return p[i]+xyz(perp(tangent)*dx,0.08)
            }
            for center:Float in [-0.76,0.76] {
                var left=rail(0,center-0.078),right=rail(0,center+0.078)
                for i in 1..<p.count {
                    let u=rail(i,center-0.078),v=rail(i,center+0.078)
                    quad(left,right,v,u,0xabacab)
                    left=u;right=v
                }
            }
        }
    }
}
