import Foundation
import simd

extension CoachMesh {
    mutating func transportWing(_ f:TransportShape,side s:Float) {
        let count=[25,14,9,4][lod]
        let hinge:Float=(f.type.standSpan/2-f.radius*0.756)/(f.span-f.radius*0.756)
        var stations=(0...count).map{Float($0)/Float(count)}
        if f.type.folding {stations.append(hinge);stations.sort()}
        let coords:[Float]=detail ? [0,0.019,0.061,0.143,0.3,0.49,0.62,0.738,0.919,1]:middle ? [0,0.068,0.21,0.51,0.736,1]:[0,0.185,0.63,1]
        let grey=0xd0d5d8,metal=AutoFinish.alloy
        let chord=coords.count-1
        for i in 1..<stations.count {
            let a=stations[i-1],b=stations[i]
            let folding=f.type.folding && a>=hinge
            if folding {joint=13}
            for k in 0..<chord {
                let u=coords[k],v=coords[k+1]
                let steel=u<0.063
                let top=steel ? metal:folding && i==stations.count-1 ? AutoFinish.transitLine:k==chord-1 ? 0xbac2c8:grey
                let bottom=steel ? metal:AutoFinish.ceramic
                quad(f.wing(a,u,s),f.wing(b,u,s),f.wing(b,v,s),f.wing(a,v,s),top)
                quad(f.wing(a,u,s,under:true),f.wing(a,v,s,under:true),f.wing(b,v,s,under:true),f.wing(b,u,s,under:true),bottom)
                if i==stations.count-1 {
                    quad(f.wing(b,u,s),f.wing(b,v,s),f.wing(b,v,s,under:true),f.wing(b,u,s,under:true),AutoFinish.transitLine)
                }
            }
            for edge:Float in [0,1] {
                quad(f.wing(a,edge,s),f.wing(a,edge,s,under:true),f.wing(b,edge,s,under:true),f.wing(b,edge,s),edge==0 ? metal:0x8f949a)
            }
            if middle {
                for part:Float in [0.141,0.641,0.743] {
                    tube(f.wing(a,part,s,gap:0.012),f.wing(b,part,s,gap:0.012),0.0135,0x677684,sides:4)
                }
                if i%3==0 && a<0.89 {
                    edge(coords.filter{$0>=0.49}.map{f.wing(a,$0,s,gap:0.014)},0.009,0x626c76,sides:3)
                }
                if f.type.folding && a==hinge {
                    edge(coords.map{f.wing(hinge,$0,s,gap:0.023)},0.077,AutoFinish.trim,sides:7)
                }
            }
        }
        joint=f.type.folding ? 13:0
        let head=f.wing(1,0,s),end=f.wing(1,1,s)
        if f.short || f.twin {
            let height:Float=f.twin ? 1.48:2.31
            let lip=V3(s*(f.twin ? 0.238:0.682),height,-1.169)
            let pivot=f.twin ? end-0.54*lip: end
            let point=f.twin ? head-0.54*lip: head
            quad(point,pivot,end+lip,head+lip-[0,0,0.562],AutoFinish.transitLine)
            if medium {
                tube(point,head+lip-[0,0,0.562],0.049,metal,sides:6)
                tube(head+lip-[0,0,0.562],end+lip,0.036,0xeaeaea,sides:5)
            }
        }
        if medium {
            bead(head,[0.118,0.084,0.278],s>0 ? 0x139863:AutoFinish.tail,steps:8)
            bead(end,[0.054,0.037,0.181],AutoFinish.led,steps:7)
        }
        joint=0
        if !medium {return}
        for i in 0..<(f.short ? 3:5) {
            let r=0.121+Float(i)*(f.short ? 0.251:0.154)
            let p=f.wing(r,0.817,s,under:true)
            let size=f.size*(0.027-0.009*r)
            bead(p-[0,size*0.041,0],[size*0.15,size*0.173,size*1.59],AutoFinish.ceramic,steps:middle ? 9:5)
            if detail {
                tube(p-[0,0,0.031],p+[0,0.21,size*1.77],size*0.087,metal,sides:6)
                tube(p-[0,0,size*1.553],p-[0,0,size*0.761],size*0.038,AutoFinish.transitLine,sides:7)
            }
        }
        let root=f.wing(0.016,0.48,s,under:true)
        bead(root,[f.radius*0.491,f.vertical*0.377,f.size*0.141],AutoFinish.ceramic,steps:middle ? 20:9)
    }
    mutating func transportTail(_ f:TransportShape,side s:Float) {
        let tail=f.body(0.132,s*1.288)
        let mid=f.size*0.019
        let rear=f.size*0.492
        let span:Float=f.twin ? 15.29:f.short ? 6.38:11.47
        let y=f.axis+f.vertical*0.639
        let a=V3(s*f.radius*0.328,y,-rear+mid)
        let b=V3(s*f.radius*0.409,y,-rear+f.size*0.271)
        let c=V3(s*0.085,f.fin,-rear+f.size*0.077),d=V3(s*0.071,f.fin,-rear-mid*0.308)
        let tailPaint=AutoFinish.transitLine
        let n=middle ? 12:4
        func fin(_ t:Float,_ h:Float)->V3 {
            let p=lerp(lerp(a,d,h),lerp(b,c,h),t)
            var q=p
            q.x*=0.167+0.833*sin(Float.pi*t)
            q.z+=f.size*0.035*pow(1-h,6)*t
            return q
        }
        skin(n,n,tailPaint){u,v in fin(u,v)}
        if medium {
            for k:Float in [0,1] {
                skin(n,1,k==0 ? AutoFinish.ceramic:0xf9b250){u,v in
                    let h=0.332+u*0.514+k*0.083+v*(k==0 ? 0.063:0.03)
                    return fin(u,h)+[s*0.041,0,0]
                }
            }
            edge((0...n).map{fin(0.207,Float($0)/Float(n))+[s*0.025,0,0]},0.022,0x83929c,sides:4)
            tube(c,d,0.082,AutoFinish.alloy,sides:7)
        }
        let start=V3(s*0.376,tail.y,-f.size*0.359)
        let tip=V3(s*span,tail.y+span*0.129,-f.size*0.451)
        let front=V3(0,0,f.size*0.061)
        let root=start+front,outer=tip+front*0.39
        let aft=start-front*1.218,lip=tip-front*0.47
        let h=V3(0,f.size*0.004,0)
        quad(root,outer,lip,aft,AutoFinish.ceramic)
        quad(root-h,aft-h,lip-h*0.48,outer-h*0.48,0xb5bfc4)
        quad(root,root-h,outer-h*0.48,outer,AutoFinish.alloy)
        if medium {tube(lerp(root,aft,0.69),lerp(outer,lip,0.71),0.042,AutoFinish.satin,sides:5)}
    }
}
