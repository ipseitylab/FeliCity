import Foundation
import simd

struct WalkVertex {
    var p,n:V4
}
struct BindingPair {
    var a,b:Int
    var weight:Float
    init(_ from:Int,_ to:Int=0,_ t:Float=0){a=from;b=to;weight=t}
    var code:Float {Float(a+32*b+1024*Int((clamp(weight,0,1)*255).rounded()))}
}
enum Cloth {
    static let shell = -1,trouser = -2,skin = -3,hair = -4,lapel = -5,blush = -6
    static let seam = -7,fold = -8,strand = -9,brow = -10
    static let belt = 0x302d29,knit = 0xe5e1d9,sole = 0xbdbbb1,boot = 0x282725
    static let bag = 0x393f3e,metal = 0x8f9187
}

/// Hand-built exterior surfaces in a common rest pose. Every detail level is
/// skinned with the same joints. No per-frame vertex stream is generated.
struct PersonMesh {
    var vertices=[WalkVertex]()
    var indices=[UInt32]()
    var style=0,lod=0
    var wardrobe:StreetMesh = .coat
    var slim:Bool {style==1 || style==3}
    var close:Bool {lod==0}
    var middle:Bool {lod<2}
    var radial:Int {switch lod {case 0:16;case 1:10;case 2:7;default:5}}
    mutating func grid(_ n:Int,_ m:Int,_ dye:Int,_ fixed:BindingPair,
                       weights:((V3)->BindingPair)?=nil,closed:Bool=true,
                       _ point:(Float,Float)->V3) {
        let first=UInt32(vertices.count)
        let columns=closed ? n:n+1
        for j in 0...m {
            let v=Float(j)/Float(m)
            for i in 0..<columns {
                let u=Float(i)/Float(n)
                let p=point(u,v)
                let joint=weights?(p) ?? fixed
                vertices.append(WalkVertex(p:V4(p,Float(dye)),n:V4(0,0,1,joint.code)))
            }
        }
        for j in 0...m {
            let offset=Int(first)+j*columns
            for i in 0..<columns {
                let from=closed ? (i+n-1)%n:max(0,i-1),to=closed ? (i+1)%n:min(i+1,n)
                let index=offset+i
                let tangent=(vertices[offset+to].p-vertices[offset+from].p).xyz3
                let rise=(vertices[j<m ? index+columns:index].p-vertices[j>0 ? index-columns:index].p).xyz3
                let raw=cross(tangent,rise)
                let normal=length_squared(raw)>1e-19 ? normalize(raw):V3(0,j==0 ? -1:1,0)
                vertices[index].n=V4(normal,vertices[index].n.w)
                if j<m && i<n {
                    let a=UInt32(index),b=UInt32(offset+to),c=b+UInt32(columns),d=a+UInt32(columns)
                    indices.append(contentsOf:[a,b,c,a,c,d])
                }
            }
        }
    }
    /// Horizontal sections (height, half-width, half-depth, sagittal shift).
    mutating func loft(_ sections:[V4],_ x:Float,_ dye:Int,_ joint:BindingPair,_ n:Int,
                       power:Float=1,texture:Float=0,weights:((V3)->BindingPair)?=nil) {
        let m=sections.count-1
        grid(n,m,dye,joint,weights:weights){u,v in
            let a=u*2*Float.pi,p=sections[Int((v*Float(m)).rounded())]
            let ripple=1+texture*(sin(5*a+2*p.x)+sin(3*a+31*p.x)*0.63+cos(9*a-12*p.x)*0.35)
            func warp(_ value:Float)->Float {
                if power==1{return value}
                return copysign(pow(abs(value),power),value)
            }
            return [x+warp(sin(a))*p.y*ripple,p.x,p.w+warp(cos(a))*p.z*ripple]
        }
    }
    mutating func oval(_ center:V3,_ radius:V3,_ dye:Int,_ bone:Int,_ n:Int=10,roll:Float=0) {
        grid(n,max(4,n/2),dye,BindingPair(bone)){u,v in
            let a=u*2*Float.pi,b=Float.pi*(v-0.5),r=max(0.002,cos(b))
            let p=radius*V3(r*sin(a),sin(b),r*cos(a))
            if roll==0 {return center+p}
            return center+V3(p.x*cos(roll)-p.y*sin(roll),p.x*sin(roll)+p.y*cos(roll),p.z)
        }
    }
    mutating func cord(_ a:V3,_ b:V3,_ radius:Float,_ dye:Int,_ bone:Int,sides:Int=5) {
        let axis=normalize(b-a)
        let r=normalize(cross(axis,abs(axis.z)>0.9 ? V3(0,1,0):V3(0,0,1)))
        let s=cross(r,axis)
        grid(sides,1,dye,BindingPair(bone)){u,v in
            let t=u*Float.pi*2
            return lerp(a,b,v)+radius*(cos(t)*s+sin(t)*r)
        }
    }
    mutating func panel(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ shade:Int,_ bone:Int){
        grid(1,1,shade,BindingPair(bone),closed:false){u,v in lerp(lerp(a,b,u),lerp(d,c,u),v)}
    }
    mutating func body(_ design:Int,_ detail:Int) {
        style=design;lod=detail
        if detail >= 2 { distantBody(); return }
        let size=radial
        let vest=design==1,hood=design==2
        let height:Float=wardrobe.play ? 0.908:wardrobe.helmet ? 0.966:vest ? 0.921:slim ? 0.957:0.939
        let broad:Float=slim ? 0.91:1.03
        let thick:Float=wardrobe.play ? 1.059:hood ? 1.086:1
        let waist:Float=wardrobe.play ? 0.179:slim ? 0.147:0.165
        let noise:Float=close ? 0.017:0
        let hip:Float=slim ? 0.171:0.166
        var profiles:[V4]=[
            [0.84,0.125,0.081,-0.007],[0.888,hip,0.111,-0.006],[0.925,hip,0.129,-0.013],
            [1.022,waist,0.109,-0.011],[1.08,waist-0.008,0.089,-0.008]]
        loft(profiles,0,Cloth.trouser,BindingPair(0),size,power:0.79)
        profiles=[
            [height,hip+0.015,0.153,-0.004],[height+0.021,hip+0.016,0.15,-0.004],
            [height+0.077,hip+0.006,0.14,0],[1.115,waist,0.124,0.002],
            [1.209,0.169*broad,0.126,0.001],[1.298,0.183*broad,0.137,0.004],
            [1.364,0.209*broad,0.126,-0.002],[1.416,0.204*broad,0.112,-0.006],
            [1.448,0.128,0.086,0.001],[1.471,0.066,0.075,0.007]]
        if detail>=2 {profiles=[profiles[0],profiles[3],profiles[6],profiles[8],profiles[9]]}
        let upper=profiles.map{V4($0.x,$0.y*thick,$0.z*thick,$0.w)}
        let seam=upper.firstIndex{$0.x>=1.29} ?? (upper.count-1)
        let contrast=wardrobe.training
        let main=contrast ? Array(upper[...seam]):upper
        loft(main,0,Cloth.shell,BindingPair(1),close ? 28:size,power:0.89,texture:noise,weights:{p in
            BindingPair(0,1,smooth((p.y-0.93)/0.26))
        })
        if contrast {
            let hue=wardrobe.student ? 0xd9e1e2:0x283039
            loft(Array(upper[seam...]),0,hue,BindingPair(1),close ? 28:size,power:0.89,texture:noise)
        }
        loft([[1.411,0.089,0.081,0.004],[1.465,0.054,0.061,0.01],[1.50,0.045,0.051,0.019],[1.554,0.05,0.055,0.024]],
             0,Cloth.skin,BindingPair(1),size,weights:{p in BindingPair(1,2,smooth((p.y-1.424)*10))})
        for k in 0...1 {limbs(k)}
        head()
        if wardrobe.training {
            sportsSuit(upper)
        } else if wardrobe.active {streetwear(upper,height)}
        else if middle {tailoring(upper,height)}
        if wardrobe.helmet {headgear()}
        if wardrobe.elder {seniorFeatures()}
        if hasPack {equipment()}
    }
    var hasPack: Bool { wardrobe.student || (!wardrobe.elder && (style == 2 || style == 3)) }

    /// All tiers use the same rest-space joints, including on a bicycle.
    static func legBinding(_ p: V3, _ base: Int) -> BindingPair {
        if p.y>0.834 {return BindingPair(base,0,0.84*smooth((p.y-0.834)/0.127))}
        if p.y<0.144 {return BindingPair(base+2,base+1,smooth((p.y-0.073)/0.062))}
        return BindingPair(base+1,base,smooth((p.y-0.432)/0.126))
    }

    static func armBinding(_ p: V3, _ base: Int) -> BindingPair {
        if p.y>1.29 {return BindingPair(base+3,1,smooth((p.y-1.29)*7.66))}
        return BindingPair(base+4,base+3,smooth((p.y-1.021)*9.24))
    }
    private mutating func limbs(_ k:Int) {
        let q:Float=k==0 ? -1:1
        let x=q*0.092,base=3+6*k
        let r:Float=slim ? 0.88:1
        var outline:[V4]=[
            [0.104,0.050,0.054,0.002],[0.123,0.052,0.055,0.002],[0.139,0.054,0.057,-0.004],
            [0.186,0.049,0.052,-0.008],[0.289,0.057,0.069,-0.022],[0.36,0.063,0.071,-0.022],
            [0.44,0.062,0.062,0.003],[0.476,0.061,0.066,0.007],[0.502,0.062,0.07,0.008],
            [0.548,0.061,0.068,0.005],[0.654,0.073,0.087,-0.001],[0.802,0.088,0.101,-0.004],
            [0.883,0.089,0.109,-0.012],[0.94,0.074,0.099,-0.008]]
        if lod==1 {outline=[0,3,5,6,8,9,11,12,13].map{outline[$0]}}
        loft(outline.map{V4($0.x,$0.y*r,$0.z*r,$0.w)},x,Cloth.trouser,BindingPair(base),radial,
             texture:close ? 0.026:0,weights:{Self.legBinding($0,base)})
        var sleeve:[V4]=[
            [0.806,0.035,0.033,0],[0.826,0.036,0.035,0],[0.859,0.042,0.044,0],
            [0.984,0.048,0.055,0],[1.031,0.047,0.049,0],[1.076,0.049,0.052,-0.002],
            [1.117,0.053,0.055,0],[1.216,0.059,0.064,0],[1.311,0.061,0.068,0],
            [1.369,0.064,0.071,-0.003],[1.398,0.052,0.059,0],[1.414,0.009,0.018,0]]
        if lod==1{sleeve=[0,2,4,5,6,8,9,11].map{sleeve[$0]}}
        let cx=q*0.193
        loft(sleeve.map{V4($0.x,$0.y*r,$0.z*r,$0.w)},cx,Cloth.shell,BindingPair(base+3),max(5,radial-3),
             texture:close ? 0.042:0,weights:{Self.armBinding($0,base)})
        if middle {
            loft([[0.8,0.033,0.034,0],[0.834,0.038,0.038,0]],cx,Cloth.lapel,BindingPair(base+4),10)
        }
        if lod<3 {
            oval([cx,0.776,0.003],[0.024,0.058,0.039],Cloth.skin,base+5,close ? 12:6)
            if close {
                for j in 0...3 {
                    let off:Float=Float(j-1)*0.014-0.006
                    let span:Float=j==0 ? 0.025:j==2 ? 0.038:0.033
                    oval([cx-0.006*q,0.739,off],[0.011,span,0.009],Cloth.skin,base+5,8,roll:-0.34*q)
                }
                oval([cx-q*0.019,0.77,0.036],[0.014,0.031,0.013],Cloth.skin,base+5,8,roll:-q*0.37)
            }
        }
        shoe(q,base+2)
    }
    private mutating func shoe(_ side:Float,_ bone:Int) {
        let x=side*0.092
        let r=radial
        let light=style==1 || style==2 || wardrobe.active
        let sole=light ? 0xd5d1c5:0x262527
        let body=wardrobe.active ? (wardrobe.play ? 0x835544:0x343c47):light ? 0xb7b2a6:style==3 ? 0x564335:0x312b27
        var shoe:[V4]=[
            [0.003,0.046,0.121,0.048],[0.012,0.053,0.134,0.047],
            [0.031,0.054,0.133,0.047],[0.048,0.052,0.125,0.045],
            [0.056,0.05,0.119,0.04],[0.071,0.049,0.108,0.026],
            [0.091,0.048,0.086,0.008],[0.118,0.045,0.057,-0.007],[0.13,0.04,0.053,-0.007]]
        if !middle {shoe=[shoe[0],shoe[3],shoe[7]]}
        if middle {
            loft(Array(shoe.prefix(3)),x,sole,BindingPair(bone),r,power:0.698)
            shoe.removeFirst(2)
        }
        loft(shoe,x,body,BindingPair(bone),r,power:0.743)
        let y:Float=0.003
        panel([x-0.04,y,-0.054],[x+0.04,y,-0.054],[x+0.04,y,0.15],[x-0.04,y,0.15],sole,bone)
        if close {
            for j in 0..<4 {
                let v=Float(j),z:Float=0.075+v*0.011
                let top:Float=0.103-v*0.0053
                cord([x-0.027,top,z],[x+0.027,top,z-0.003],0.00275,light ? Cloth.knit:Cloth.boot,bone)
            }
            oval([x,0.057,-0.08],[0.035,0.023,0.006],Cloth.lapel,bone,8)
        }
    }
}
