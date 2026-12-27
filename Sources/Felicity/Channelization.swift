import simd
import Foundation

/// Empty strips of asphalt in a skewed three-way junction. Intersect planes
/// perpendicular to the fork with *permitted trajectories*, allowing for the
/// swept width of a vehicle. Never place an island over a turning movement.
struct ForkChannels {
    struct Run {
        var samples=[(V2,V2)]()
        var raised:Bool {
            samples.count>7 && samples.contains{distance($0.0,$0.1)>3.2}
        }
    }
    var runs=[Run]()
    init(_ node:Junction) {
        let arms=node.arms
        guard arms.count==3,node.paved,!node.isCircle else{return}
        guard let fork=arms.indices.first(where:{i in
            let a=arms[i].outward,b=arms[(i+1)%3].outward,c=arms[(i+2)%3].outward
            return dot(a,b)>0.46 && dot(a,c) < -0.37 && dot(b,c) < -0.37
        }) else{return}
        let a=arms[fork],b=arms[(fork+1)%3],c=arms[(fork+2)%3]
        let start=a.mouth!.stop,other=b.mouth!.stop,end=c.mouth!.stop
        let origin=(start+other)*0.5
        let axis=unit(end-origin),side=perp(axis)
        let left=dot(start-origin,side)<0 ? a:b,right=left.id==a.id ? b:a
        let curb=KerbReturn(a,b,node:node)
        let h=(curb.points.map{dot($0.edge-origin,axis)}.max() ?? 3)+1.28
        let last=distance(end,origin)-5.2
        guard last>h+1,last<290 else{return}
        let count=Int((last-h)/1.15)
        var lo=[Float](repeating:-.infinity,count:count)
        var hi=[Float](repeating:.infinity,count:count)
        var blocked=[Bool](repeating:false,count:count)
        for link in node.links {
            let connected=link.from.arm==c.id || link.to.arm==c.id
            let foot=link.from.arm==c.id ? link.to.arm:link.from.arm
            let negative=foot==left.id
            let r=negative ? left:right
            if !connected && link.from.arm==link.to.arm {continue}
            let lane=link.from.arm==c.id ? link.to.lane:link.from.lane
            let span=connected ? clamp(r.style.widthOfLane(lane)*0.49,1.2,2.32):1.85
            for (p,q) in zip(link.points,link.points.dropFirst()) {
                let s=dot(p.plane-origin,axis),t=dot(q.plane-origin,axis)
                let k0=max(0,Int(ceil((min(s,t)-h)/1.15)))
                let k1=min(count-1,Int(floor((max(s,t)-h)/1.15)))
                guard k0<=k1,abs(t-s)>0.00001 else{continue}
                let width=span/max(0.62,abs(dot(unit((q-p).plane),axis)))+0.51
                for k in k0...k1 {
                    let d=Float(k)*1.15+h
                    let pos=dot(lerp(p.plane,q.plane,(d-s)/(t-s))-origin,side)
                    if !connected {blocked[k]=true}
                    else if negative {lo[k]=max(lo[k],pos+width)}
                    else {hi[k]=min(hi[k],pos-width)}
                }
            }
        }
        var run=Run()
        for k in 0..<count {
            let p=origin+axis*(h+Float(k)*1.15)
            if !blocked[k] && hi[k]-lo[k]>0.36 && hi[k]-lo[k]<30 {
                run.samples.append((p+side*lo[k],p+side*hi[k]))
            }else{
                if run.samples.count>=6 {runs.append(run)}
                run=Run()
            }
        }
        if run.samples.count>=6 {runs.append(run)}
    }
}

extension Geometry {
    mutating func channelize(_ node:Junction) {
        let fork=ForkChannels(node)
        let y=node.center.y
        for run in fork.runs {
            let pairs=run.samples,m=pairs.count
            let paint=0xebe6d9
            var old:(V3,V3)?
            for (i,pair) in pairs.enumerated() {
                let span=min(Float(i),Float(m-1-i))
                let weight=0.49*(1-smooth(span/min(3,Float(m)*0.39)))
                let a=xyz(lerp(pair.0,pair.1,weight),y+0.067)
                let b=xyz(lerp(pair.1,pair.0,weight),y+0.067)
                defer{old=(a,b)}
                guard let (p,q)=old else{continue}
                stripe(p,a,0.215,paint);stripe(q,b,0.215,paint)
                if run.raised {
                    let up=V3(0,0.115,0),lift=V3(0,0.012,0)
                    func kerb(_ x:V3,_ z:V3){quad(x,z,z+up,x+up,0x888781);stripe(x+up+lift,z+up+lift,0.22,0xc9c8bd)}
                    let x=lerp(p,q,0.13),z=lerp(q,p,0.13),u=lerp(a,b,0.13),v=lerp(b,a,0.13)
                    kerb(x,u);kerb(z,v)
                    quad(x+up,z+up,v+up,u+up,0x638249)
                }else if i%2==1 {
                    let tip=(p+q)*0.5
                    stripe(tip,a,0.25,paint);stripe(tip,b,0.25,paint)
                }
            }
        }
    }
}
