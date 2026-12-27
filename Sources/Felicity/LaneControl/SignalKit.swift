import simd
import Foundation

/// All coordinates are in metres relative to the kerb. Static meshes are
/// shared by every intersection. d.w in each mast instance is its span.
enum SignalKit {
    static func shapes()->[[V4]] {
        var verts=[V4]()
        func face(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ tint:Int) {
            for q in [a,b,c,a,c,d] {verts.append(V4(q,Float(tint)))}
        }
        func box(_ l:V3,_ h:V3,_ tint:Int,cap:Bool=true) {
            for side in 0..<3 {
                let u=(side+1)%3,v=(side+2)%3
                for t in [l[side],h[side]] {
                    if side==1 && !cap {continue}
                    var a=l;a[side]=t
                    var b=a;b[u]=h[u]
                    var c=b;c[v]=h[v]
                    var d=a;d[v]=h[v]
                    face(a,b,c,d,tint)
                }
            }
        }
        let graphite=0x242e35,steel=0x656f76
        box([-0.13,0,-0.13],[0.13,6.62,0.13],steel,cap:false)
        box([-0.09,6.29,-0.12],[1,6.59,0.12],steel)
        let mast=verts;verts=[]
        box([0.275,2.72,-0.126],[0.865,4.15,0.126],graphite)
        for k in 0...2 {
            let y=3.85-Float(k)*0.395
            face([0.38,y-0.187,0.134],[0.76,y-0.187,0.134],
                 [0.76,y+0.187,0.134],[0.38,y+0.187,0.134],-1-k)
        }
        let far=verts;verts=[]
        box([-0.107,0,-0.1],[0.107,0.32,0.1],0x485259)
        box([-0.057,0.32,-0.056],[0.057,2.18,0.056],steel,cap:false)
        box([-0.21,2.04,-0.108],[0.21,2.81,0.11],graphite)
        for k in 0...1 {
            let y=2.61-Float(k)*0.37
            box([-0.195,y+0.15,0.108],[0.195,y+0.18,0.26],0x141b20)
            face([-0.165,y-0.165,0.114],[0.165,y-0.165,0.114],[0.165,y+0.165,0.114],[-0.165,y+0.165,0.114],-20-k)
        }
        box([-0.071,1.01,0.057],[0.071,1.215,0.13],0xe0a333)
        box([-0.044,1.076,0.131],[0.044,1.165,0.139],0x27303a)
        let foot=verts;verts=[]
        // Two-digit repeater below the protected head, connected by clips.
        for x:Float in [0.384,0.746] {
            box([x,5.086,-0.08],[x+0.056,5.27,0.015],steel,cap:false)
        }
        box([0.228,4.72,-0.091],[0.912,5.149,0.094],graphite)
        box([0.209,5.141,-0.007],[0.931,5.18,0.235],0x141e23)
        face([0.257,4.752,0.096],[0.883,4.752,0.096],[0.883,5.117,0.096],[0.257,5.117,0.096],-25)
        return [mast,far,foot,verts]
    }
}

extension Junction {
    /// The bearing is the direction a driver sees looking back from the lens.
    /// Keep the light over the incoming lanes even on an asymmetric section.
    func lightOffset(_ arm:Arm,span:Float,control:Control?)->Float? {
        var lo=Float.infinity,hi = -Float.infinity
        for i in 0..<arm.style.count where arm.style.flow(i,rule:control) == -arm.along {
            let k=arm.style.role(i)
            if !k.busway && k != .drive {continue}
            let x=span+0.46+arm.style.offset(i)*Float(arm.along)
            lo=min(lo,x);hi=max(hi,x)
        }
        if hi<lo {return nil}
        return max(1.25,(lo+hi)*0.5)
    }
}
