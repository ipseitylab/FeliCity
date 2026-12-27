import Foundation
import simd

struct PortalSeat:Sendable {
    let far:V3
    let deck:V3
    let depth:Float
    let primary:Bool
}

extension PierSolver {
    /// A ramp peeling away from a stacked expressway can still be right
    /// above the feeder's footway. Set the column outside the entire apron
    /// and check the swept space below the inclined cap, not just its base.
    func cantilever(_ line:[V3],_ index:Int,road:Road,net:Network,land:Land)->Pier? {
        let r:Float=1.08
        for delta in [0,-3,3,-6,6] {
            let i=index+delta
            guard i>0,i+1<line.count,road.onBridge(i,line[i],land) else{continue}
            let p=line[i],axis=unit((line[i+1]-line[i-1]).plane)
            let height=p.y-land.h(p.plane)
            guard height>8.8 else{continue}
            for side:Float in [-1,1] {
                let dir=perp(axis)*side
                for step in 3...14 {
                    let q=p+xyz(dir*Float(step),0)
                    let rise=q.y-land.h(q.plane)
                    guard rise>9,Float(step)<rise*0.94,land.territory.owns(q.plane,margin:2) else{continue}
                    guard !net.piers.contains(where:{distance_squared($0.top.plane,q.plane)<pow($0.radius+r+1,2)}) else{continue}
                    let head=q.y-0.97-clamp(rise*0.092,0.47,1.35)
                    let haunch=min(rise*0.215,4.35)
                    var clear=true
                    for k in (0...step).reversed() {
                        let at=p.plane+dir*Float(k)
                        let bottom=head-haunch*Float(k)/Float(step)-1.22
                        net.around(at){s in
                            if !clear || s.road==road.id || s.covered {return}
                            let v=(s.b-s.a).plane
                            let t=clamp(dot(at-s.a.plane,v)/max(0.00001,length_squared(v)),0,1)
                            let hit=lerp(s.a,s.b,t)
                            if hit.y>q.y+1 {return}
                            let apron=net.extraWidth(s.road,s.i,sign:cross2(v,at-s.a.plane))
                            guard distance_squared(hit.plane,at)<pow(s.half+apron+r+0.82,2) else{return}
                            if k==step || bottom-hit.y<(s.rail ? 6.54:4.94) {clear=false}
                        }
                        if !clear {break}
                    }
                    if clear {
                        return Pier(road:road.id,top:q,shift:distance(q,line[index]),radius:r,axis:axis,
                                    half:road.section.half,deckCenter:p)
                    }
                }
            }
        }
        return nil
    }
    /// When a single column cannot clear the streets, try a pair of legs
    /// with a transverse box girder. Check both footprints and every metre
    /// below the beam. Columns never sit on another deck or in a ramp flare.
    func spanOver(_ axis:[V3],_ at:Int,road:Road,map:[Int:Road],net:Network,land:Land)->[Pier]? {
        let origin=axis[at]
        let radius:Float=1.09
        func pad(_ foot:V3)->Bool {
            guard foot.y-land.h(foot.plane)>4,land.territory.owns(foot.plane,margin:2) else{return false}
            var clear=true
            net.around(foot.plane){e in
                if !clear || e.covered || e.road==road.id {return}
                let d=(e.b-e.a).plane
                let s=clamp(dot(foot.plane-e.a.plane,d)/max(length_squared(d),0.00001),0,1)
                let p=lerp(e.a,e.b,s)
                if p.y>foot.y+1 {return}
                let extra=net.extraWidth(e.road,e.i,sign:cross2(d,foot.plane-e.a.plane))
                let space=e.half+radius+0.98+extra
                if distance_squared(p.plane,foot.plane)<space*space {clear=false}
            }
            if !clear {return false}
            for other in net.piers where distance_squared(foot.plane,other.top.plane)<pow(radius+other.radius+1,2) {return false}
            return true
        }
        func headroom(_ point:V3,_ below:Float)->Bool {
            var clear=true
            net.around(point.plane){e in
                if !clear || e.covered || e.road==road.id {return}
                let d=(e.b-e.a).plane
                let t=clamp(dot(point.plane-e.a.plane,d)/max(length_squared(d),0.00001),0,1)
                let p=lerp(e.a,e.b,t)
                if p.y>point.y+1 || distance_squared(point.plane,p.plane)>pow(e.half+1.64,2) {return}
                let required:Float=map[e.road]?.section.kind == .rail ? 6.54:4.94
                if below-p.y<required {clear=false}
            }
            return clear
        }
        for step in 0...16 {
            let index=at+(step%2==0 ? step/2:-(step+1)/2)
            guard index>0,index<axis.count-1 else{continue}
            let center=axis[index]
            if distance_squared(origin,center)>320 || !road.onBridge(index,center,land){continue}
            let tangent=unit((axis[index+1]-axis[index-1]).plane)
            var side=perp(tangent),gap=Float.infinity
            net.around(center.plane){line in
                guard line.road != road.id,!line.covered else{return}
                let u=(line.b-line.a).plane
                let t=clamp(dot(center.plane-line.a.plane,u)/max(0.00001,length_squared(u)),0,1)
                let p=lerp(line.a,line.b,t)
                let range=distance_squared(center.plane,p.plane)
                if p.y<center.y-1.5 && range<gap {gap=range;side=perp(unit(u))}
            }
            let normal=perp(tangent)
            if dot(side,normal)<0 {side = -side}
            for v in [side,unit(side+normal),normal,unit(side*1.55-normal)] where length_squared(v)>0.95 {
                if abs(dot(v,tangent))>0.88 {continue}
                func leg(_ dir:Float)->V3? {
                    for k in 0...31 {
                        let p=center+xyz(v*((Float(k)+3.2)*dir),0)
                        if pad(p){return p}
                    }
                    return nil
                }
                guard let a=leg(-1),let b=leg(1) else{continue}
                let span=distance(a,b)
                if span>49 {continue}
                let depth=clamp(span*0.034,0.86,1.71)
                let bottom=center.y-1.08-depth
                var allowed=true
                for k in 0...Int(ceil(span)) {
                    let p=lerp(a,b,min(1,Float(k)/span))
                    if !headroom(p,bottom){allowed=false;break}
                }
                if !allowed {continue}
                let seats=[a,b].enumerated().map{i,q in
                    let portal=PortalSeat(far:i==0 ? b:a,deck:center,depth:depth,primary:i==0)
                    return Pier(road:road.id,top:q,shift:distance(q,origin),radius:radius,axis:perp(v),
                                half:road.section.half,deckCenter:center,portal:portal)
                }
                return seats
            }
        }
        return nil
    }
}

extension Geometry {
    mutating func portalBent(_ pier:Pier,_ end:PortalSeat,_ ground:Float) {
        let p=pier.top,v=unit((end.far-p).plane)
        let r=pier.radius
        let foundation=xyz(p.plane,ground-0.55)
        let cap=p-V3(0,1.08+end.depth,0)
        let root=cap-V3(0,2.04,0)
        civilBeam(foundation,root,2.06*r,2.35*r,0x898985,axis:v,end:V2(1.84*r,1.95*r),cap:false)
        civilBeam(foundation,xyz(p.plane,ground+0.33),2.86*r,2.8*r,0x696966,axis:v)
        civilBeam(root,cap,1.84*r,1.95*r,0xa9a9a2,axis:v,end:[3.16,2.46])
        guard end.primary else{return}
        let height=V3(0,1.08+end.depth/2,0),bar=xyz(v*1.44,0)
        let a=p-height-bar,b=end.far-height+bar
        civilBeam(a,b,2.21,end.depth,0x707d82,topColor:0xa8ada9)
        let edge=V3(0,end.depth*0.46,0)
        for y in [-edge,edge] {civilBeam(a+y,b+y,2.43,0.13,0xa4a9a7)}
        let shoe=end.deck-V3(0,1.11,0)
        civilBeam(shoe,end.deck-V3(0,0.66,0),2.35,2.18,0x484e51,axis:v)
        if !reduced {
            let n=max(2,Int(distance(a,b)/3.8))
            for i in 0...n {
                let center=lerp(a,b,Float(i)/Float(n))
                civilBeam(center-edge,center+edge,0.152,2.4,0x878f90,axis:v)
            }
        }
    }
}
