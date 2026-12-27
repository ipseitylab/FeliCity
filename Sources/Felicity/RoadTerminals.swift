import simd
import Foundation

enum RoadEnd:String,CaseIterable,Codable,Sendable {
    case automaticEnd,turningHead,temporaryEnd
}

struct RoadTerminal {
    let origin:V3,axis:V2,normal:V2
    let section:Section
    let last:Bool
    let round:Bool
    init?(_ road:Road,_ path:[V3],last:Bool,network:Network) {
        let s=road.section
        guard !road.ring,s.kind != .slip,s.kind != .rail else{return nil}
        let index=last ? path.count-1:0
        for j in network.byRoad[road.id] ?? [] {
            let node=network.junctions[j]
            if node.arms.contains(where:{$0.road==road.id && abs($0.pos-Float(index))<0.03}) {return nil}
        }
        let both=(0..<s.count).contains{s.sign($0)==1} && (0..<s.count).contains{s.sign($0) == -1}
        let canTurn=s.profile != .bridge && s.kind != .freeway
        self.origin=path[index]
        self.axis=unit(origin.plane-path[last ? index-1:1].plane)
        self.normal=perp(axis);self.last=last;section=s
        round=s.ending == .turningHead || (s.ending != .temporaryEnd && both && canTurn)
    }
}

extension Geometry {
    /// The cap is owned by a free end, independent of the surveyed alignment.
    /// Extending that road through the same end removes it automatically.
    mutating func finishEnds(_ r:Road,_ path:[V3],_ net:Network,_ land:Land){
        if r.ring || r.section.kind == .slip || r.section.kind == .rail {return}
        for end in [false,true] {
            if r.isGate(tail:end) {continue}
            guard let tip=RoadTerminal(r,path,last:end,network:net) else{continue}
            let s=r.section,o=tip.origin,n=tip.normal,u=tip.axis,sign=end ? 1:-1
            let w0=s.sidewalk(sign),w1=s.sidewalk(-sign)
            let h=s.half
            let wide=max(0.4,h-0.5*(w0+w1))
            let center=o+xyz(n*((w1-w0)*0.5),0)
            let bridge=r.onBridge(distance(o,path[0])<1 ? 1:path.count-1,o,land)
            let depth:Float=tip.round && !bridge ? wide:min(wide,2.6)
            let steps=cityMesh.active ? (reduced ? 8:18):clamp(Int(ceil(.pi*wide/0.5)),28,112)
            let work:Float=bridge ? -1.0:-0.75
            let walk=w0+w1>0.2
            func frame(_ i:Int)->(inset:V3,edge:V3,back:V3,base:V3) {
                let t=Float(i)/Float(steps),a=t*Float.pi
                let x=cos(a),z=sin(a)
                let radius=unit(n*(x*depth)+u*(z*wide))
                let sidewalk=walk ? mixF(w0,w1,smooth(t)):0.17
                let p=center+xyz(n*(x*wide)+u*(z*depth),0)
                let edge=p+xyz(radius*sidewalk,0)
                let toe=bridge ? o.y+work:min(o.y+work,Land.sample(floor,edge.plane)-0.1)
                return (p-xyz(radius*0.235,-0.042),p,edge,xyz(edge.plane,toe))
            }
            let lift=V3(0,walk ? 0.18:0.128,0)
            var prev=frame(0)
            for i in 1...steps {
                let p=frame(i)
                tri(center,prev.edge,p.edge,0x474e53)
                quad(prev.edge,p.edge,p.edge+lift,prev.edge+lift,0x858982)
                quad(prev.edge+lift,p.edge+lift,p.back+lift,prev.back+lift,0xc3bfae)
                quad(prev.back+lift,p.back+lift,p.base,prev.base,0x878883)
                if !reduced {
                    let t=V3(0,0.018,0)
                    stripe(prev.edge+lift+t,p.edge+lift+t,0.172,0xd4d2c4)
                    stripe(prev.inset,p.inset,0.155,0xe1dfd1)
                    if !cityMesh.active && walk && i%4==0 {
                        stripe(p.edge+lift+t,p.back+lift+t,0.02,0x8c8c87)
                    }
                }
                if bridge {tri(center+V3(0,work,0),prev.base,p.base,0x717678)}
                prev=p
            }
            for island in s.islands {
                let p=o+xyz(n*Float(sign)*island.middle,0)
                roundedMedian(p,axis:u,side:n,half:island.half,long:min(depth*0.59,island.half*1.35),
                              color:s.custom ? 0x638249:0x6c8144,edge:0xc6c4b4,height:s.custom ? 0.17:0.105)
            }
            if reduced {continue}
            // The outside arc has short reflector bollards, spaced by metres.
            if tip.round && !bridge {
                let count=clamp(Int(wide/2.55),3,12)
                for i in 0..<count {
                    let k=Float(i+1)/Float(count+1)
                    let f=frame(Int(k*Float(steps)))
                    let p=lerp(f.edge,f.back,0.36)
                    post(p.plane,p.y+0.125,p.y+0.81,0.101,0x383f40)
                    post(p.plane,p.y+0.68,p.y+0.78,0.108,0xe2d982)
                }
                if !cityMesh.active && wide>8 {
                    let d=wide*0.665
                    let outer=d+0.70,inner=d-0.70
                    let tipAngle=Float.pi*0.70
                    var prev=center+xyz((u*sin(0.84)+n*cos(0.84))*d,0.055)
                    for i in 1...22 {
                        let a=mixF(0.84,tipAngle,Float(i)/22)
                        let p=center+xyz((u*sin(a)+n*cos(a))*d,0.055)
                        stripe(prev,p,0.28,0xe2e0cf);prev=p
                    }
                    let normal=u*sin(tipAngle)+n*cos(tipAngle)
                    let tang=u*cos(tipAngle)-n*sin(tipAngle)
                    let root=center+V3(0,0.055,0)
                    tri(root+xyz(normal*inner,0),root+xyz(normal*outer,0),prev+xyz(tang*1.85,0),0xe2e0cf)
                }
            }else{
                // A temporary stub has an explicit end-of-work barricade.
                let c=center+xyz(u*(depth*0.75),0)
                let w=min(3.1,wide*0.6)
                for k:Float in [-1,1] {post(c.plane+n*(k*w*0.82),c.y,c.y+1.18,0.086,0x7e7f7d)}
                for i in 0..<12 {
                    let a=Float(i)*w/6-w,b=a+w/6
                    func panel(_ v:Float,_ t:Float)->V3 {c+xyz(n*(v+0.16*t),0.68+0.44*t)}
                    quad(panel(a,0),panel(b,0),panel(b,1),panel(a,1),i%2==0 ? 0xe3e4d7:0xb73629)
                }
            }
        }
    }
}
