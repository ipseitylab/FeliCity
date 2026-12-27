import simd
import Foundation

extension Section {
    var islands:[(middle:Float,half:Float)] {
        if custom {
            return layout.compactMap { p in
                p.strip.kind == .green ? (p.center,p.strip.width/2):nil
            }
        }
        return divide>0 ? [(Float(0),divide*0.5)]:[]
    }
    func widthOfLane(_ i:Int)->Float {custom ? traveling[i].strip.width:lane}
}
extension Junction {
    /// A slip may be crossed where it meets the street, but its outside
    /// edge must never become a continuous footway up to the expressway.
    func landing(_ a:Arm)->Float {
        guard surfaceTerminal,a.style.kind == .slip else{return 0}
        return arms.contains{$0.style.pedestrian} ? 1.95:0
    }
    func hasCrossing(_ a:Arm)->Bool {
        guard paved,let m=a.mouth,!m.ring,m.reach>4.8 else{return false}
        return entry(a.id).crosswalk && (a.style.pedestrian || landing(a)>0)
    }
}

/// A kerb is specified at two stop-line sections, including both pavement
/// widths. Construct tangent leads and a true radius around the centre of the
/// return. Nearly parallel or skewed approaches use a limited Hermite curve.
struct KerbReturn {
    struct Sample {
        let edge,normal:V2
        let width:Float
        var back:V2 {edge+normal*width}
        var middle:V2 {edge+normal*(width*0.54)}
    }
    var points=[Sample]()
    var startLead:Float=0,endLead:Float=0
    init(_ a:Arm,_ b:Arm,node:Junction,quality:Int=2) {
        guard let m=a.mouth,let next=b.mouth else{return}
        let u=m.tangent,v=next.tangent
        let na=perp(u),nb=perp(v)
        let sideA=a.style.sidewalk(a.along),sideB=b.style.sidewalk(-b.along)
        let w0=sideA+node.landing(a),w1=sideB+node.landing(b)
        let p=m.center+na*(a.style.half-sideA)
        let q=next.center-nb*(b.style.half-sideB)
        let chord=distance(p,q)
        points.append(Sample(edge:p,normal:na,width:w0))
        let sine=cross2(u,v),cosine=clamp(dot(u,v),-1,1)
        let reserveA:Float=node.hasCrossing(a) ? 4.18:0.42
        let reserveB:Float=node.hasCrossing(b) ? 4.18:0.42
        if sine>0.042 && cosine > -0.97 && !m.ring && !next.ring {
            let x=cross2(p-q,v)/sine,z=cross2(p-q,u)/sine
            let halfAngle=sqrt(max(0.0001,(1+cosine)/(1-cosine)))
            let desired=node.active?.shape?.radius ?? a.style.corners ?? b.style.corners ?? (a.style.kind == .freeway ? 13:7)
            let available=min(x-reserveA,z-reserveB)
            let radius=min(available/halfAngle,desired)
            if radius>=max(w0,w1)+0.24 && x+z<max(60,chord*4) {
                let leadA=x-radius*halfAngle,leadB=z-radius*halfAngle
                startLead=leadA;endLead=leadB
                let first=p-u*leadA,last=q-v*leadB
                let center=first+na*radius
                let turn=Float.pi-acos(cosine)
                let steps=quality==2 ? clamp(Int(ceil(turn*max(12,radius/0.56))),12,48):quality==1 ? 6:3
                points.append(Sample(edge:first,normal:na,width:w0))
                for i in 1..<steps {
                    let t=Float(i)/Float(steps)
                    let n=na*cos(turn*t)+u*sin(turn*t)
                    points.append(Sample(edge:center-n*radius,normal:n,width:mixF(w0,w1,smooth(t))))
                }
                points.append(Sample(edge:last,normal:-nb,width:w1))
                points.append(Sample(edge:q,normal:-nb,width:w1))
                return
            }
        }
        if cosine < -0.97 && dot(unit(q-p),-u)>0.992 && !m.ring && !next.ring {
            let reach=chord*0.43
            startLead=reach;endLead=reach
            points.append(Sample(edge:p-u*reach,normal:na,width:w0))
            points.append(Sample(edge:q-v*reach,normal:-nb,width:w1))
            points.append(Sample(edge:q,normal:-nb,width:w1))
            return
        }
        // No intersection of the inward rays. Bound each handle separately
        // so a very short chord cannot fold back across one of the mouths.
        let direction=unit(q-p)
        let k:Float=clamp((1-cosine)*0.15+0.12,0.18,0.41)
        let h0=p-u*(chord*k*clamp(1+dot(-u,direction),0.18,1))
        let h1=q-v*(chord*k*clamp(1+dot(v,direction),0.18,1))
        let steps=quality==2 ? clamp(Int(ceil(chord/1.03)),10,52):quality==1 ? 6:3
        for i in 1..<steps {
            let t=Float(i)/Float(steps),s=1-t
            let xy=Alignment.cubic(p,h0,h1,q,t)
            let derivative=(h0-p)*(s*s)+(h1-h0)*(2*s*t)+(q-h1)*(t*t)
            let normal = -perp(unit(derivative))
            points.append(Sample(edge:xy,normal:normal,width:mixF(w0,w1,smooth(t))))
        }
        points.append(Sample(edge:q,normal:-nb,width:w1))
    }
}

extension Geometry {
    mutating func roundedMedian(_ p:V3,axis:V2,side:V2,half:Float,long:Float,color:Int,edge:Int,height:Float,detail:Int=16) {
        let top=p+V3(0,height,0)
        let radius=max(0.01,half)
        let depth=max(0.05,long)
        let lip=min(0.125,radius*0.25)
        var point=top+xyz(side*radius,0)
        var kerb=point-xyz(side*lip,0)
        for i in 1...detail {
            let theta=Float(i)*Float.pi/Float(detail)
            let v=side*cos(theta),u=axis*sin(theta)
            let end=top+xyz(v*radius+u*depth,0)
            let near=end-xyz((v+u)*lip,0)
            tri(top,point,end,color)
            let sill=V3(0,height,0),raise=V3(0,0.027,0)
            quad(point-sill,end-sill,end+raise,point+raise,0x8b8d85)
            quad(point+raise,end+raise,near+raise,kerb+raise,edge)
            point=end;kerb=near
        }
    }
    mutating func pedestrianReturn(_ corner:KerbReturn,_ node:Junction,from:Arm,to:Arm) {
        let y=node.center.y
        guard corner.points.count>1 else{return}
        let start=node.hasCrossing(from),end=node.hasCrossing(to)
        let elevation:Float=0.18
        for (index,pair) in zip(corner.points,corner.points.dropFirst()).enumerated() {
            let (a,b)=pair
            let len=distance(a.edge,b.edge)
            if len<0.0001 {continue}
            tri(node.center,xyz(a.edge,y),xyz(b.edge,y),0x474e53)
            if a.width+b.width<=0.0001 {continue}
            let leadA=start && index==0 && corner.startLead>3.8
            let leadB=end && index==corner.points.count-2 && corner.endLead>3.8
            let ramp=(leadA || leadB) && !cityMesh.active
            let inset:Float=(leadA ? from.mouth?.lead:to.mouth?.lead) ?? 0
            let cuts:[Float]=ramp ? [0,inset+0.62,inset+0.98,inset+3.28,inset+3.78,len]:[0,len]
            func curb(_ d:Float)->(inner:V3,outer:V3,cap:V3) {
                let t=(leadB && ramp ? len-d:d)/len
                let h:Float=ramp && d>=inset+0.95 && d<=inset+3.32 ? 0.025:elevation
                let normal=unit(lerp(a.normal,b.normal,t))
                let p=lerp(a.edge,b.edge,t)
                return (xyz(p,y+h),xyz(lerp(a.back,b.back,t),y+elevation),xyz(p+normal*min(0.22,mixF(a.width,b.width,t)),y+h+0.016))
            }
            for (lo,hi) in zip(cuts,cuts.dropFirst()) {
                let p=curb(lo),q=curb(hi),rise=V3(0,0.016,0)
                if !reduced {quad(xyz(p.inner.plane,y-0.015),xyz(q.inner.plane,y-0.015),q.inner,p.inner,0x8c8c84)}
                quad(p.inner,q.inner,q.outer,p.outer,0xc3bfae)
                if !cityMesh.active {
                    quad(p.inner+rise,q.inner+rise,q.cap,p.cap,0xdcd9cd)
                    if ramp && lo>inset+0.9 && hi<inset+3.31 {
                        let u=lerp(p.inner,p.outer,0.14)+rise
                        let v=lerp(q.inner,q.outer,0.14)+rise
                        let c=lerp(p.inner,p.outer,0.43)+rise
                        let d=lerp(q.inner,q.outer,0.43)+rise
                        quad(u,v,d,c,0xc9a060)
                        for i in 0..<9 {
                            let t=(Float(i)+0.5)/9
                            stripe(lerp(u,v,t)+rise,lerp(c,d,t)+rise,0.026,0xe4c486)
                        }
                    }
                }
            }
        }
    }
}
