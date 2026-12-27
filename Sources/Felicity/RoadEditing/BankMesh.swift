import simd
import Foundation

extension Geometry {
    /// Seat a dry bridge end on the fill and taper its parapets back onto
    /// the shoulders. Leave open water, ramps and crossing roads unobstructed.
    mutating func bridgeApproaches(_ road:Road,_ net:Network,_ land:Land) {
        guard road.connector==nil,road.section.kind != .slip,let spans=road.works,
              spans.contains(where:{$0.form == .bridge && ($0.start>0 || $0.end<road.path.count-1)}) else{return}
        let axis=Chainage(net.fitted(road)),half=road.section.half
        for span in spans where span.form == .bridge {
            for (i,step) in [(span.start,-1),(span.end,1)] {
                let edge=step<0 ? i-1:i
                guard i>0,i<axis.path.count-1,road.span(at:edge)==nil,road.bank(edge) == .natural else{continue}
                let origin=axis.path[i],at=axis.stations[i],sign=Float(step)
                let rise=origin.y-land.h(origin.plane)
                guard (1.6...6).contains(rise),land.wetStage(origin.plane)==nil,
                      !net.occupied(origin.plane,except:road.id,extra:half+5) else{continue}
                let end=clamp(at+sign*min(8,2*rise),0,axis.length)
                let n=axis.normal(at),m=axis.normal(end),toe=axis.point(end)
                let seat=xyz(n*(half+0.3),0),center=origin-V3(0,1.05,0)
                civilBeam(center-seat,center+seat,1.34,0.46,0x858a83,topColor:0xacafa4)
                for side:Float in [-1,1] {
                    let a=origin+xyz(n*((half+0.1)*side),0.19)
                    let b=toe+xyz(m*((half+0.86)*side),0.03)
                    let foot=xyz(a.plane,land.h(a.plane)-0.24)
                    quad(a,foot,b-V3(0,0.53,0),b,0x90938a)
                    civilBeam(a,b,0.46,0.25,0xa2a69c,topColor:0xc7cabe)
                    civilBeam(a+V3(0,0.43,0),b+V3(0,0.11,0),0.32,0.78,0x989e97,end:[0.32,0.12],topColor:0xc9cec4)
                }
            }
        }
    }

    /// Sample the crest at shared edge vertices. A single wall height per
    /// segment would put a step in the coping on every descending approach.
    mutating func cutWall(_ a:V3,_ b:V3,_ na:V2,_ nb:V2,_ land:Land) {
        let ca=xyz(a.plane,max(a.y+0.22,land.h(a.plane+na*4)+0.34))
        let cb=xyz(b.plane,max(b.y+0.22,land.h(b.plane+nb*4)+0.34))
        let lip=V3(0,0.16,0)
        quad(a,b,cb-lip,ca-lip,0x858a80)
        quad(ca-lip,cb-lip,cb,ca,0x9b9d90)
        quad(ca,cb,cb+xyz(nb*0.53,0),ca+xyz(na*0.53,0),0xbcb9a7)
    }

    /// Intersect the bank with the *graded* ground on each edge. A wall
    /// follows the natural crest for a cutting and the road for a fill.
    mutating func buildBank(_ form:BankTreatment,_ a:V3,_ b:V3,_ outwardA:V2,_ outwardB:V2,
                            land:Land,phase:Float) {
        let dropA=a.y-land.h(a.plane+outwardA*3.8)
        let dropB=b.y-land.h(b.plane+outwardB*3.8)
        let relief=max(abs(dropA),abs(dropB))
        if relief<0.46 {return}
        let run=distance(a.plane,b.plane)
        wallLength+=run
        if form == .wall {
            let bottomA=min(a.y-0.46,a.y-dropA-0.72)
            let bottomB=min(b.y-0.46,b.y-dropB-0.72)
            let footA=xyz(a.plane+outwardA*0.48,bottomA)
            let footB=xyz(b.plane+outwardB*0.48,bottomB)
            let crestA=xyz(a.plane+outwardA*0.11,a.y+max(0,-dropA)+0.37)
            let crestB=xyz(b.plane+outwardB*0.11,b.y+max(0,-dropB)+0.37)
            let rows=clamp(Int(ceil(relief/1.92)),1,18)
            for i in 0..<rows {
                let low=Float(i)/Float(rows),high=Float(i+1)/Float(rows)
                let x=lerp(footA,crestA,low),y=lerp(footB,crestB,low)
                let v=lerp(footA,crestA,high),w=lerp(footB,crestB,high)
                quad(x,y,w,v,i%2==0 ? 0x969489:0x99988c)
                if !reduced {
                    if i>0 {civilBeam(x,y,0.045,0.045,0x535854,cap:false)}
                    if Int(phase/5) != Int((phase-run)/5) {civilBeam(x,v,0.042,0.042,0x66685f,cap:false)}
                    if i%2==0 && Int(phase/3) != Int((phase-run)/3) {
                        let c=lerp(lerp(x,y,0.42),lerp(v,w,0.42),0.6)
                        civilBeam(c-xyz(outwardB*0.095,0),c+xyz(outwardB*0.11,0),0.115,0.115,0x383d39)
                    }
                }
            }
            civilBeam(crestA,crestB,0.58,0.17,0xb6b4a8,cap:false,topColor:0xd2cfc1)
            if dropA>0.8 && dropB>0.8 {
                let v=V3(0,0.61,0)
                civilBeam(crestA+v,crestB+v,0.095,0.085,0x858989,cap:false)
                if Int(phase/2) != Int((phase-run)/2) {civilBeam(crestA,crestA+v,0.085,0.085,0x696f6c)}
            }
        }else{
            func toe(_ p:V3,_ n:V2,_ h:Float)->V3 {
                let q=p.plane+n*clamp(abs(h)*1.45+2.5,4.8,46)
                return xyz(q,floor.height(q)-0.08)
            }
            let x=toe(a,outwardA,dropA),y=toe(b,outwardB,dropB)
            func face(_ p:V3,_ q:V3,_ t:Float)->V3 {
                var v=lerp(p,q,t)
                if t>0 && t<1 {v.y=max(v.y,floor.height(v.plane)+0.17)}
                return v
            }
            if reduced {quad(a,b,y,x,dropA>0 ? 0x7b895c:0x878061)}
            civilBeam(a,b,0.32,0.17,0xbab7a4,cap:false)
            if !reduced {
                let steps=clamp(Int(ceil(max(distance(a,x),distance(b,y))/3.7)),1,14)
                for j in 0..<steps {
                    let f=Float(j)/Float(steps),g=Float(j+1)/Float(steps)
                    let v=face(a,x,f),w=face(b,y,f),p=face(a,x,g),q=face(b,y,g)
                    quad(v,w,q,p,dropA>0 ? 0x7b895c:0x878061)
                    if j>0 {civilBeam(v,w,0.17,0.16,0xaaa999,cap:false)}
                    civilBeam(v,q,0.16,0.13,0xaaa999,cap:false)
                    civilBeam(w,p,0.16,0.13,0xadac9e,cap:false)
                }
            }
        }
    }
}
