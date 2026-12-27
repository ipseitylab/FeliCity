import Foundation
import simd
import FelicityContracts

/// Trim the built road *including its markings* into fixed and movable faces.
/// This is done once per structural edit. Per-frame motion is a GPU transform.
struct SpanMesh:Sendable {
    var dynamic=[V4]()
    var ranges=[Int:Range<Int>]()
    static func clip(_ input:[V4],at x:Float,keepLeft:Bool)->[V4] {
        guard var a=input.last else{return []}
        var out=[V4]()
        for b in input {
            let da=a.x-x,db=b.x-x
            if da*db<0 {
                var m=lerp(a,b,da/(da-db))
                m.x=x;m.w=a.w;out.append(m)
            }
            if keepLeft ? db<=0:db>=0 {out.append(b)}
            a=b
        }
        return out
    }
    static func triangles(_ polygon:[V4],_ output:inout [V4],leaf:Float=0){
        guard polygon.count>=3 else{return}
        for j in 2..<polygon.count {
            for k in [0,j-1,j] {
                var vert=polygon[k]
                if leaf != 0 && abs(vert.x)<0.00012 {vert.x=leaf*0.00012}
                output.append(vert)
            }
        }
    }
    mutating func cut(_ b:OpeningBridge,from road:inout VertexSlab,at start:Int)throws {
        let r=b.radius,first=dynamic.count
        var fixed=[V4]()
        func local(_ v:V4)->V4 {
            let d=b.local(v.xyz3)
            return V4(d.x,v.y-b.center.y,d.y,v.w)
        }
        for k in stride(from:start,to:road.count,by:3){
            let a=local(road[k]),c=local(road[k+1]),d=local(road[k+2])
            if min(a.x,c.x,d.x)>=r || max(a.x,c.x,d.x) <= -r {
                fixed.append(road[k]);fixed.append(road[k+1]);fixed.append(road[k+2]);continue
            }
            let face=[a,c,d]
            for side:Float in [-1,1] {
                let cut=Self.clip(face,at:r*side,keepLeft:side<0)
                let world=cut.map{v in V4(b.center+xyz(b.axis*v.x+perp(b.axis)*v.z,v.y),v.w)}
                Self.triangles(world,&fixed)
            }
            let panel=Self.clip(Self.clip(face,at:r,keepLeft:true),at:-r,keepLeft:false)
            if b.design == .doubleBascule {
                Self.triangles(Self.clip(panel,at:0,keepLeft:true),&dynamic,leaf:-1)
                Self.triangles(Self.clip(panel,at:0,keepLeft:false),&dynamic,leaf:1)
            }else{Self.triangles(panel,&dynamic)}
        }
        guard dynamic.count>first else{throw Violation("spanTooShort")}
        ranges[b.id]=first..<dynamic.count
        road.replaceSubrange(start...,with:fixed)
    }
}

extension Geometry {
    mutating func spanTowers(_ span:OpeningBridge) {
        let axis=span.axis,side=perp(axis)
        let r=span.radius,z=span.halfWidth
        func p(_ x:Float,_ h:Float,_ across:Float)->V3 {span.center+xyz(axis*x+side*across,h)}
        let lift=span.design == .verticalLift
        for end:Float in [-1,1] {
            let x=end*(r+1.63)
            let beam=span.design == .doubleBascule || end<0 || lift
            let h=lift ? span.raise+5.4:beam ? 4.78:1.62
            for sign:Float in [-1,1] {
                let t=p(x,0,sign*(z+1.62)),foot=Land.sample(floor,t.plane)-1
                post(t.plane,foot,t.y+0.69,1.52,0x888882)
                post(t.plane,t.y+0.53,t.y+h,1.22,0x50616a)
                post(t.plane,t.y+h-0.68,t.y+h+0.11,1.34,0xe7a547)
                if lift {
                    for j in 1...6 {
                        let height=t.y+Float(j)*4.44
                        post(t.plane,height-0.24,height,1.32,0xabb4b0)
                    }
                }
                let rod=p(end*span.stopLine,0,sign*(z+0.5))
                post(rod.plane,rod.y-0.64,rod.y+2.98,0.124,0x40484e)
                post(rod.plane,rod.y+2.3,rod.y+3.47,0.294,0x272c30)
            }
            if lift {
                let a=p(x-1.22,h-2,-z-2),b=p(x+1.22,h-2,-z-2),v=xyz(side*(2*z+4),0),up=V3(0,1.61,0)
                quad(a,a+up,a+v+up,a+v,0x5c737b);quad(b,b+up,b+v+up,b+v,0x536973)
                quad(a+up,b+up,b+v+up,a+v+up,0xb1b9ba)
                quad(a,b,b+v,a+v,0x303a41)
            }
        }
    }
}
