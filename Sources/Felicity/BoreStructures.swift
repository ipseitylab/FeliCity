import Foundation
import simd

extension Geometry {
    /// A horseshoe liner and a projecting concrete hood. The hood runs into
    /// the undisturbed hillside past the rounded end of the approach grading.
    mutating func bore(_ r:Road,_ path:[V3],_ frames:[V2],_ nodes:[Junction]) {
        guard let works=r.works else{return}
        let s=r.section,half=s.half+0.12,top=s.tunnelRoof
        let shoulder=top-1.35,rad=min(half*0.32,2.35)
        let count=reduced ? 3:7
        func arch(_ f:Float,_ thickness:Float)->V2 {
            let u=abs(f)
            if u<0.5 {
                return V2((half-rad)*2*f,top+thickness+(1-4*f*f)*0.29)
            }
            let a=(u-0.5)*Float.pi
            return V2((f>0 ? 1:-1)*(half-rad+(rad+thickness)*sin(a)),shoulder+(top-shoulder+thickness)*cos(a))
        }
        func section(_ i:Int,_ x:Float,_ y:Float)->V3 {
            path[i]+xyz(frames[i]*x,y)
        }
        for span in works where span.form == .tunnel {
            let lower=span.start,upper=span.end
            var run:Float=0
            for i in lower..<upper {
                let j=i+1
                let portal=min(distance(path[lower],path[i]),distance(path[upper],path[j]))<half+15
                let visible=portal || !reduced
                if !visible{continue}
                let spacing=distance(path[i],path[j])
                run+=spacing
                let fixture=run>10
                if fixture {run=0}
                let shade=portal ? 0x545854:0x393c3d
                let pieces=portal ? count*2:4
                var prev=arch(-1,0),lip=arch(-1,0.78)
                for k in 1...pieces {
                    let t=2*Float(k)/Float(pieces)-1
                    let q=arch(t,0)
                    quad(section(i,prev.x,prev.y),section(j,prev.x,prev.y),section(j,q.x,q.y),section(i,q.x,q.y),shade)
                    if portal {
                        let p=arch(t,0.78)
                        quad(section(i,lip.x,lip.y),section(i,p.x,p.y),section(j,p.x,p.y),section(j,lip.x,lip.y),0x747b73)
                        lip=p
                    }
                    prev=q
                }
                for sign:Float in [-1,1] {
                    let x=half*sign
                    func wall(_ h:Float,_ y:Float,_ inset:Float,_ color:Int) {
                        let side=x+inset*sign
                        quad(section(i,side,h),section(i,side,y),section(j,side,y),section(j,side,h),color)
                    }
                    wall(-0.62,shoulder,0,portal ? 0x727978:0x484f51)
                    if portal {wall(-0.95,shoulder,0.78,0x838883)}
                    wall(0.17,0.94,-0.11,0x373e40)
                    wall(1.18,1.39,-0.03,0x99988b)
                    if fixture {
                        let a=section(i,x*0.73,top-0.24),b=lerp(a,section(j,x*0.73,top-0.24),min(1,1.7/max(spacing,0.1)))
                        let side=xyz(frames[i]*0.13,0)
                        quad(a-side,a+side,b+side,b-side,0xffedbc)
                        if portal {lamps.append((a+b)/2)}
                    }
                }
            }
            for isNear in [true,false] {
                let index=isNear ? lower:upper
                // A seam between two strokes of the same bore needs only
                // the continuous liner, without a second pair of portals.
                if (index==0 || index==path.count-1) && nodes.contains(where:{node in
                    node.throughBore && node.arms.contains{$0.road==r.id && $0.along==(isNear ? 1:-1)}
                }) {continue}
                let o=path[index],normal=unit(frames[index])
                let out=unit((o-path[isNear ? index+1:index-1]).plane)
                func p(_ x:Float,_ y:Float,_ run:Float)->V3 {o+xyz(normal*x+out*run,y)}
                func point(_ v:V2,_ run:Float)->V3 {p(v.x,v.y,run)}
                var a=arch(-1,0),b=arch(-1,0.78),bevel=arch(-1,0.16)
                for i in 1...(count*4) {
                    let t=Float(i)/Float(count*2)-1
                    let c=arch(t,0),d=arch(t,0.78),edge=arch(t,0.16)
                    quad(point(a,0),point(c,0),point(c,1.45),point(a,1.45),0x343a3d)
                    quad(point(a,1.45),point(c,1.45),point(edge,1.66),point(bevel,1.66),0x6e736f)
                    quad(point(bevel,1.66),point(edge,1.66),point(d,1.66),point(b,1.66),0xb0b3a9)
                    quad(point(b,0),point(b,1.66),point(d,1.66),point(d,0),0x90958c)
                    a=c;b=d;bevel=edge
                }
                for sign:Float in [-1,1] {
                    let x=half*sign,y=x+sign*0.78
                    let z=y+sign*2.4
                    quad(p(x,-0.36,0),p(x,shoulder,0),p(x,shoulder,1.68),p(x,-0.36,1.68),0x616763)
                    quad(p(x,-0.36,1.68),p(x,shoulder,1.68),p(y,shoulder,1.68),p(y,-0.36,1.68),0xa2a79f)
                    quad(p(y,0,0),p(y,shoulder,0),p(z,1.08,9.7),p(z,-0.62,9.7),0x777f7b)
                    quad(p(y,0,1.68),p(y,shoulder,1.68),p(z,1.08,10),p(z,-0.62,10),0x929991)
                    quad(p(y,shoulder,0),p(y,shoulder,1.68),p(z,1.08,10),p(z,1.08,9.7),0xc1c2b9)
                    for k in 0..<5 {
                        let h=0.29+Float(k)*0.31
                        quad(p(x,h,1.7),p(y,h+0.35,1.7),p(y,h+0.62,1.7),p(x,h+0.27,1.7),k%2==0 ? 0xe2b449:0x424844)
                    }
                }
            }
        }
    }
}
