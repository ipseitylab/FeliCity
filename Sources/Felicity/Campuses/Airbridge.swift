import Foundation
import simd

extension Geometry {
    /// Apron pavement and passenger bridges are inferred from the nearest
    /// compatible face of an operating terminal. No map coordinates are used.
    mutating func serviceApron(_ gate:Airside,sites:[Lot],land:Land,footprint:inout Set<Int>) {
        let cargo=gate.kind.freight
        let p=gate.b.plane,axis=gate.axis
        var target:Lot?,best:Float=182,foot=V2.zero
        for l in sites {
            guard let part=l.wing?.unit,cargo ? part == .cargoTerminal || part == .hangarBay:
                part.headhouse || part.concourse else{continue}
            let form=Plot(l)
            let x=clamp(dot(p-l.center,form.x),-form.half.x*0.78,form.half.x*0.78)
            let q=l.center+form.x*x-form.z*form.half.y
            let d=distance(p,q)
            if d<best && dot(q-p,axis) > -2 && dot(axis,form.z)>0.28 {
                best=d;target=l;foot=q
            }
        }
        guard let terminal=target else{return}
        let h=terminal.buildingGrade(land.h(terminal.center),street:land.h(terminal.center))+0.249
        let dir=unit(foot-p)
        if best>1.1 && dot(axis,dir)<0.66 {return}
        let tangent=perp(axis)
        let span=min(gate.kind.width/2,terminal.footprint.x*0.41)
        let start=gate.b+[0,0.063,0],end=xyz(foot,h)
        let heading=best>1.1 ? dir:axis
        let shape=Plot(center:(foot+p)*0.5,axis:heading,half:[best*0.5,span])
        guard !sites.contains(where:{$0.id != terminal.id && shape.overlaps(Plot($0),clearance:0.1)}) else{return}
        cache.estates.clearPath(shape)
        let u=xyz(tangent*span,0),v=xyz(-terminal.tangent*span,0)
        let side=dot(u,v)>0 ? v:-v
        if best>1 {
            let count=max(2,Int(ceil(best/6)))
            for i in 0..<count {
                let s=Float(i)/Float(count),t=Float(i+1)/Float(count)
                let a=lerp(start,end,s),b=lerp(start,end,t)
                let x=lerp(u,side,s),y=lerp(u,side,t)
                let rise=V3(0,0.018,0)
                quad(a-x+rise,a+x+rise,b+y+rise-[0,0.008,0],b-y+rise-[0,0.008,0],0x9e9f9a)
                for sign:Float in [-1,1] {
                    let c=a+sign*x,d=b+sign*y
                    quad(c,d,d-[0,1,0],c-[0,1,0],0x808280)
                    quad(c+rise,c+rise-sign*0.24*xyz(tangent,0),d+rise-sign*0.24*xyz(tangent,0),d+rise,0xe5e4da)
                }
            }
        }
        Land.box(p,foot,span+5){i,q in
            if shape.contains(q,extra:3.7) {
                footprint.insert(i)
                let value=clamp(dot(q-p,heading)/max(1,best),0,1)
                floor[i]=min(floor[i],mixF(start.y,end.y,value)-0.079)
            }
        }
        if cargo || terminal.damaged {return}
        let pivot=end+xyz(-perp(terminal.tangent)*3.76,5.41)
        let door=lerp(gate.a,gate.b,0.65)+xyz(tangent*2.34,4.19)
        let bend=door+xyz(tangent*6.46,0.23)
        var last=pivot
        for node in [bend,door] {
            let delta=node-last,m=length(delta.plane),n=xyz(perp(unit(delta.plane)),0)
            let count=max(1,Int(ceil(m/3.07)))
            for j in 0..<count {
                let a=lerp(last,node,Float(j)/Float(count)),b=lerp(last,node,Float(j+1)/Float(count))
                let h=V3(0,2.61,0),rise=V3(0,0.51,0)
                quad(a-n*1.37,a+n*1.37,b+n*1.37,b-n*1.37,0xced3d3)
                for sign:Float in [-1,1] {
                    let c=a+n*sign*1.337,d=b+n*sign*1.337
                    quad(c,d,d-h,c-h,0x30515b)
                    quad(c+sign*n*0.02,d+sign*n*0.02,d-rise+sign*n*0.02,c-rise+sign*n*0.02,0xd3d7d8)
                    quad(c-h+sign*n*0.02,c+rise-h+sign*n*0.02,d+rise-h+sign*n*0.02,d-h+sign*n*0.02,0xa8b1b4)
                    post(c.plane,c.y-2.62,c.y,0.077,0x737e82)
                }
                if j%4==0 {post(a.plane,floor.height(a.plane)-0.36,a.y-2.45,0.386,0x979e9c)}
            }
            post(node.plane,node.y-2.69,node.y+0.13,1.41,0x919da0)
            last=node
        }
    }
}
