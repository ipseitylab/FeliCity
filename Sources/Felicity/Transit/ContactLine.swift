import Foundation
import simd

extension Geometry {
    /// The contact wire follows the running rail. The stagger and hangers
    /// use metres, so resampling a curve cannot create extra masts.
    mutating func contactLine(_ road:Road,_ line:Chainage,_ net:Network) {
        let s=road.section
        guard s.kind == .rail,road.path.count>1,line.length>4 else{return}
        let nodes=(net.byRoad[road.id] ?? []).map{net.junctions[$0]}
        let gaps=net.crossings.filter{$0.bottom==road.id}
        let span:Float=46
        let dense=reduced || cityMesh.active
        let count=max(1,Int(ceil((line.length-4)/span)))
        let pitch=(line.length-4)/Float(count)
        let grey=0x646f74,mast=0x818d90
        func portal(_ m:Float)->Bool {
            let edge=line.index(m)
            return road.span(at:edge) == .tunnel || road.span(at:edge-2) == .tunnel || road.span(at:edge+2) == .tunnel
        }
        func clearance(_ point:V3)->Bool {
            !gaps.contains{distance_squared($0.center.plane,point.plane)<24*24 && $0.clearance<7.4}
        }
        for k in 0...count {
            let m=2+pitch*Float(k),p=line.point(m)
            let n=line.normal(m),t=line.tangent(m),side=s.half-0.32
            let erect = !portal(m) && clearance(p) && !nodes.contains{distance_squared($0.center.plane,p.plane)<pow($0.span+8,2)}
            if erect {
                for sign:Float in [-1,1] {
                    let q=p+xyz(n*(side*sign),0)
                    let base=q-V3(0,0.25,0),top=q+V3(0,6.86,0)
                    civilBeam(base,top,0.175,0.229,mast,axis:n,end:[0.118,0.18])
                    if !dense {
                        civilBeam(base,q+V3(0,0.54,0),0.488,0.568,0x91938e,axis:n)
                        civilBeam(top-V3(0,1.43,0),top-xyz(n*(sign*1.33),0.059),0.09,0.115,grey)
                    }
                }
                let a=p+xyz(n*(side+0.25),6.81),b=p+xyz(n*(-side-0.25),6.81)
                civilBeam(a,b,0.21,0.24,grey)
                if !dense {
                    civilBeam(a+[0,0.387,0],b+[0,0.387,0],0.111,0.103,mast)
                    let pieces=max(3,Int(side*1.89))
                    for j in 0..<pieces {
                        let q=lerp(a,b,Float(j)/Float(pieces)),w=lerp(a,b,Float(j+1)/Float(pieces))
                        civilBeam(q,w+[0,0.387,0],0.061,0.07,mast)
                    }
                }
            }
            for i in 0..<s.count where s.role(i) == .railTrack {
                let center=s.offset(i)
                let contact:Float=5.54
                let shift:Float=k%2==0 ? -0.18:0.18
                let head=p+xyz(n*(center+shift),contact)
                if erect {
                    civilBeam(head+V3(0,0.016,0),head+V3(0,1.251,0),0.088,0.057,0x383a37,axis:t)
                    if !dense {
                        for j in 0...4 {
                            let point=head+V3(0,0.795+Float(j)*0.063,0)
                            civilBeam(point,point+V3(0,0.041,0),0.239,0.206,0x6d4642,axis:t)
                        }
                    }
                }
                if k==count {continue}
                let steps=dense ? 4:8
                var previous=head,support=head+V3(0,0.74,0)
                for j in 1...steps {
                    let f=Float(j)/Float(steps),s=m+f*pitch
                    let pos=line.point(s)
                    let wire=pos+xyz(line.normal(s)*(center+shift*(1-2*f)),contact)
                    let depth:Float=clearance(pos) && !portal(s) ? 0.74-1.36*f*(1-f):0.062
                    let above=wire+V3(0,depth,0)
                    let dx=xyz(line.normal(s)*0.025,0.012)
                    quad(previous-dx,previous+dx,wire+dx,wire-dx,0x333933)
                    if !dense {
                        let dy=V3(0,0.024,0)
                        quad(previous-dy,previous+dy,wire+dy,wire-dy,0x363832)
                        quad(support-dy,support+dy,above+dy,above-dy,0x4a4e4a)
                        if j<steps && depth>0.17 {
                            let u=xyz(t*0.014,0)
                            quad(wire-u,wire+u,above+u,above-u,0x4c4e45)
                        }
                    }
                    previous=wire;support=above
                }
            }
        }
    }
}
