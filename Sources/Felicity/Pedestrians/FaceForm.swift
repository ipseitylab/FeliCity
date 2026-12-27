import simd
import Foundation

/// Facial relief is evaluated once when building the shared rest mesh.
/// The skin, brows, lips and the visible part of each eyelid sample the
/// same profile in metres. There are no hidden eyeballs or mouth cavity.
private struct FaceForm {
    let slim,young,old:Bool
    let variation:Float
    let sections:[V4]
    let eyeLine:Float
    init(_ shape:StreetMesh) {
        slim=shape.baseStyle==1 || shape.baseStyle==3
        young=shape.play || shape.student
        old=shape.elder
        variation=hashF(shape.rawValue*823+143)*2-1
        eyeLine=young ? 1.617:old ? 1.619:1.621
        let jaw:Float=slim ? 0.91:old ? 1.03:1
        let cheek:Float=young ? 1.042:slim ? 0.958:1
        // Height, half width, sagittal radius and fore/aft correction.
        sections=[
            [1.502,0.011,0.012,0.071],[1.507,0.03*jaw,0.037,0.055],
            [1.516,0.044*jaw,0.063,0.038],[1.529,0.056*jaw,0.082,0.02],
            [1.546,0.066*jaw,0.09,0.015],[1.567,0.071*cheek,0.094,0.012],
            [1.586,0.074*cheek,0.098,0.009],[1.601,0.077*cheek,0.1,0.008],
            [1.62,0.078*cheek,0.099,0.007],[1.637,0.078*cheek,0.103,0.006],
            [1.654,0.079,0.103,0.005],[1.68,0.077,0.099,0.003],
            [1.701,0.07,0.09,0.001],[1.724,0.051,0.07,-0.005],
            [1.739,0.007,0.009,-0.008]]
    }
    func row(_ y:Float)->V4 {
        var i=0
        while i+2<sections.count && sections[i+1].x<y {i+=1}
        let lo=sections[i],hi=sections[i+1]
        let before=sections[max(0,i-1)],after=sections[min(sections.count-1,i+2)]
        let t=clamp((y-lo.x)/(hi.x-lo.x),0,1)
        let a=(hi-before)*((hi.x-lo.x)/(hi.x-before.x))
        let b=(after-lo)*((hi.x-lo.x)/(after.x-lo.x))
        return lerp(lo,hi,smooth(t))+(a*(1-t)-b*t)*(t*(1-t))
    }
    func relief(_ x:Float,_ y:Float)->Float {
        let w=abs(x)
        func bell(_ cx:Float,_ cy:Float,_ rx:Float,_ ry:Float)->Float {
            let d=V2((w-cx)/rx,(y-cy)/ry)
            return exp(-length_squared(d))
        }
        let bridge:Float=young ? 0.71:slim ? 0.88:1.0
        let cheek=(young ? Float(0.014):0.011)*bell(0.042,1.593,0.022,0.021)
        let socket=0.0042*bell(0.032,eyeLine,0.023,0.012)
        let brow=0.0045*bell(0.031,eyeLine+0.016,0.024,0.009)
        let nasal=0.0138*bell(0,1.604,0.0093,0.028)+0.0184*bell(0,1.586,0.011,0.0106)
        let side=0.0104*bell(0.012,1.581,0.0064,0.0069)
        let base=0.0028*bell(0.005,1.568,0.0048,0.009)
        let chin=0.0053*bell(0,1.521,0.022,0.011)-0.0017*bell(0,1.536,0.017,0.004)
        let cheeks=0.005*bell(0.018,1.556,0.017,0.02)
        let line:Float=old ? 0.0032:young ? 0:0.0011
        let crease=line*bell(0.017+(1.578-y)*0.44,1.566,0.003,0.022)
        let lip=0.004*bell(0,1.551,0.021,0.007)
        return cheek-socket+brow+bridge*(nasal+side)+base+chin+cheeks+lip-crease
    }
    func surface(_ r:V4,_ x:Float,_ forward:Float)->V3 {
        let stand=forward>0 ? relief(x,r.x)*smooth(forward*1.5):0
        return [x,r.x,r.w+r.z*forward+stand]
    }
    func point(_ x:Float,_ y:Float,_ above:Float=0)->V3 {
        let r=row(y)
        let w=x/r.y
        return surface(r,x,sqrt(max(0,1-w*w)))+[0,0,above]
    }
    /// Occlusion in the orbit and beneath the nose and chin, baked in
    /// the spare six exact bits of the packed skinning word.
    func cavity(_ p:V3)->Float {
        let w=abs(p.x),y=p.y
        if p.z<0.054 {return 0}
        func band(_ a:Float,_ b:Float,_ h:Float,_ r:Float)->Float {
            let d=V2((w-a)/h,(y-b)/r)
            return exp(-length_squared(d))
        }
        let orbit=0.21*band(0.032,eyeLine+0.002,0.024,0.012)
        let temple=0.075*band(0.059,1.644,0.016,0.03)
        let nose=0.22*band(0.007,1.576,0.011,0.004)
        let mouth=0.076*band(0,1.541,0.019,0.004)
        let jaw=0.13*band(0,1.502,0.055,0.012)
        return (orbit+temple+nose+mouth+jaw)*smooth((p.z-0.054)/0.028)
    }
}

extension PersonMesh {
    mutating func features() {
        let f=FaceForm(wardrobe),bone=BindingPair(2)
        let levels=close ? 42:14
        let rings=(0...levels).map{i->V4 in
            let t=Float(i)/Float(levels)
            let y:Float
            // Retain every facial band and finish the patch under the
            // hairline. The crown is already covered by hair or headgear.
            if t<0.167 {y=mixF(1.502,1.544,t/0.167)}
            else if t<0.881 {y=mixF(1.544,1.649,(t-0.167)/0.714)}
            else {y=mixF(1.649,1.703,(t-0.881)/0.119)}
            return f.row(y)
        }
        let begin=vertices.count
        grid(close ? 54:18,levels,Cloth.skin,bone){u,v in
            // Densest along the bridge of the nose and around the eyes.
            // The covered rear of the skull needs only its silhouette.
            let a=(2*u-1)*Float.pi
            let w=abs(a)/Float.pi
            let theta=a*(0.242+0.22*w*w+0.538*pow(w,6))
            let r=rings[Int((v*Float(levels)).rounded())]
            return f.surface(r,r.y*sin(theta),cos(theta))
        }
        for i in begin..<vertices.count {
            let shade=Int(clamp(f.cavity(vertices[i].p.xyz3)*126,0,63).rounded())
            vertices[i].n.w+=Float(shade<<18)
        }
        for side:Float in [-1,1] {
            eye(f,side)
            let ear=f.young ? Float(0.075):0.077
            oval([ear*side,1.593,0.005],[0.0116,0.027,0.016],Cloth.skin,2,close ? 12:6,roll:-side*0.16)
            guard close else{continue}
            oval([(ear+0.008)*side,1.594,0.007],[0.0043,0.017,0.0101],Cloth.blush,2,9)
            oval([(ear+0.01)*side,1.592,0.004],[0.003,0.012,0.004],Cloth.skin,2,8)
            if style==1 && !f.young {oval([(ear+0.008)*side,1.572,0.012],[0.003,0.003,0.003],0xc7ad7a,2,8)}
            grid(10,3,0x593629,bone,closed:false){u,v in
                let t=2*u-1
                return f.point((0.008+0.0036*t)*side,1.5789+0.0011*t+(v-0.5)*0.0026*(1-t*t),0.00085)
            }
        }
        lips(f)
    }
}

extension PersonMesh {
    private mutating func eye(_ f:FaceForm,_ side:Float) {
        let bone=BindingPair(2)
        let rad:Float=f.young ? 0.014:0.0133
        let x:Float=0.0314+f.variation*0.00083
        let level=f.eyeLine
        let width:Float=f.old ? 0.88:f.young ? 1.04:0.97
        func line(_ t:Float)->Float {level+t*(f.old ? -0.00097:0.00117)}
        func upper(_ t:Float)->Float {line(t)+0.00436*(1-t*t)*(1-0.19*t)*width}
        func lower(_ t:Float)->Float {line(t)-0.00321*(1-t*t)*width}
        func cornea(_ t:Float,_ y:Float,_ extra:Float=0)->V3 {
            let v=(y-line(t))*98
            let swell=0.0036*(1-t*t)-0.0027*v*v
            return f.point(side*(x+t*rad),y,0.00114+swell+extra)
        }
        let detail=close
        grid(detail ? 18:7,detail ? 4:2,0xb5a698,bone,closed:false){u,v in
            let t=2*u-1,y=mixF(lower(t),upper(t),v)
            return cornea(t,y)
        }
        // Clip the iris and pupil at the lid margins.
        func disc(_ mesh:inout PersonMesh,_ r:Float,_ pigment:Int,_ offset:Float) {
            mesh.grid(detail ? 12:6,detail ? 4:2,pigment,bone,closed:false){u,v in
                let a=u*2-1,t=(r*a-0.00086)/rad
                let center=line(t)+0.00074,h=r*sqrt(max(0,1-a*a))
                let y=clamp(center+h*(2*v-1),lower(t),upper(t))
                return cornea(t,y,offset)
            }
        }
        disc(&self,0.00523,0x271c17,0.00024)
        if detail {
            disc(&self,0.00454,0x503829,0.00047)
            disc(&self,0.00233,0x140f0e,0.00071)
            oval(cornea(-0.076-side*0.12,level+0.00164,0.00084),[0.00088,0.00063,0.00029],0xd2c2af,2,6)
            for top in [true,false] {
                grid(18,4,Cloth.skin,bone,closed:false){u,v in
                    let t=2*u-1,w=1-t*t
                    let y=top ? upper(t):lower(t)
                    let rim=cornea(t,y,0.00068)
                    let outer=f.point(rim.x,y+w*(top ? 0.0075:-0.0056),0.00035)
                    return lerp(rim,outer,v)+V3(0,0,w*0.00164*sin(v*Float.pi))
                }
                grid(21,1,top ? 0x422c25:Cloth.blush,bone,closed:false){u,v in
                    let t=2*u-1
                    let y=top ? upper(t):lower(t)
                    let lift=(top ? Float(0.0013):-0.00089)*(1-t*t)*(v-0.41)
                    return cornea(t,y+lift,0.00121)
                }
            }
        }
        grid(detail ? 18:6,detail ? 3:1,Cloth.brow,bone,closed:false){u,v in
            let t=2*u-1
            let a=side*(x+0.0195*t+0.0016)
            let arch=0.0044*(1-t*t)+0.0014*t-0.002*smooth((t-0.43)*1.93)
            let depth=(0.0014+0.0034*sqrt(1-t*t))*(1-0.44*t)
            return f.point(a,level+0.0127+arch+depth*(v-0.5),0.00145)
        }
        if detail && f.old {
            for k in 0..<2 {
                grid(14,1,Cloth.blush,bone,closed:false){u,v in
                    let y=level-0.0096-0.0034*Float(k)+0.004*pow(u*2-1,2)+v*0.00051
                    return f.point(side*(0.021+u*0.025),y,0.00066)
                }
            }
        }
    }
    private mutating func lips(_ f:FaceForm) {
        let rad:Float=f.young ? 0.0198:0.0234
        let bone=BindingPair(2)
        func line(_ t:Float)->Float {
            let philtrum=0.00061*cos(t*7)
            return 1.552+0.00124*t*t+0.00057*t+philtrum
        }
        let steps=close ? 26:9
        for top in [false,true] {
            grid(steps,close ? 6:2,top ? -24:-25,bone,closed:false){u,v in
                let t=2*u-1,h=1-t*t
                let cupid=0.002*exp(-pow((abs(t)-0.33)*4,2))
                let height=top ? Float(0.0033)+cupid:-0.0056
                let y=line(t)+v*height*h
                let protrusion=h*(0.0016+0.0029*sin(v*2.93)-0.0013*v)
                return f.point(t*rad,y,protrusion+0.00093)
            }
        }
        if close {
            grid(steps,1,0x653b32,bone,closed:false){u,v in
                let t=2*u-1
                return f.point(t*rad,line(t)+(v-0.5)*0.00123*(1-t*t),0.00147+(1-t*t)*0.00215)
            }
        }
    }
}
