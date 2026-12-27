import simd
import Foundation

/// A closed, consistently oriented plan. Curves are evaluated per feature, so
/// parapets, glazing, reveals, soffits and terraces share the same boundary.
struct Loop {
    var v:[V2]
    init(_ v:[V2]) {self.v=v}
    init(_ center:V2,_ radii:V2,_ radius:Float,rotation:Float=0,segments:Int=5) {
        v=[];v.reserveCapacity(4*(segments+1))
        let r=min(max(0.025,radius),min(radii.x,radii.y)*0.998)
        let right=V2(cos(rotation),sin(rotation))
        for i in 0..<4 {
            let q=V2(i==0 || i==3 ? 1:-1,i<2 ? 1:-1)*(radii-r)
            for j in 0...segments {
                let theta=(Float(i)+Float(j)/Float(segments))*(Float.pi/2)
                let local=q+V2(cos(theta),sin(theta))*r
                v.append(center+right*local.x+perp(right)*local.y)
            }
        }
    }
    init(count:Int,_ point:(Float)->V2){v=(0..<count).map{point(Float($0)/Float(count)*2*Float.pi)}}
    var center:V2 {v.reduce(.zero,+)/Float(v.count)}
    func scaled(_ factor:Float)->Loop {
        let c=center
        return Loop(v.map{c+($0-c)*factor})
    }
    func shifted(_ delta:V2)->Loop {Loop(v.map{$0+delta})}
    func along(_ spacing:Float,_ f:(V2,V2)->Void) {
        var next:Float=0
        for (i,a) in v.enumerated() {
            let b=v[(i+1)%v.count],d=distance(a,b)
            if d<0.002 {continue}
            let axis=(b-a)/d
            while next<d {
                f(a+axis*next,axis)
                next+=spacing
            }
            next-=d
        }
    }
}
extension Exterior {
    mutating func loft(_ base:Loop,_ y:Float,_ top:Loop,_ z:Float,_ finish:Int,top upper:Int?=nil,bottom:Int?=nil) {
        precondition(base.v.count==top.v.count)
        let n=base.v.count
        let a=xyz(base.center,y),b=xyz(top.center,z)
        for i in 0..<n {
            let j=(i+1)%n
            let p=xyz(base.v[i],y),q=xyz(base.v[j],y)
            let r=xyz(top.v[j],z),s=xyz(top.v[i],z)
            quad(p,q,r,s,finish)
            if let upper {tri(b,s,r,upper)}
            if let bottom {tri(a,q,p,bottom)}
        }
    }
    mutating func volume(_ plan:Loop,_ lo:Float,_ hi:Float,_ wall:Int,roof:Int?=nil,bottom:Int?=nil) {
        loft(plan,lo,plan,hi,wall,top:roof,bottom:bottom)
    }
    mutating func frame(_ outer:Loop,_ inner:Loop,_ base:Float,_ y:Float,_ wall:Int,top:Int,bottom:Int?=nil){
        precondition(outer.v.count==inner.v.count)
        volume(outer,base,y,wall)
        volume(inner,base,y,wall)
        for i in outer.v.indices {
            let j=(i+1)%outer.v.count
            let a=xyz(outer.v[i],y),b=xyz(outer.v[j],y),c=xyz(inner.v[j],y),d=xyz(inner.v[i],y)
            quad(a,b,c,d,top)
            if let bottom {
                let f=V3(0,base-y,0)
                quad(a+f,b+f,c+f,d+f,bottom)
            }
        }
    }
    mutating func fins(_ plan:Loop,from low:Float,to high:Float,spacing:Float,width:Float=0.115,depth:Float=0.43,
                       material:Int=Finish.white,slant:Float=0) {
        let old=tier;tier=2
        plan.along(spacing) {p,u in
            let n = -perp(u)
            let s=u*width*0.5
            let a=xyz(p-s,low),b=xyz(p+s,low)
            let delta=xyz(n*depth+u*slant,0),rise=V3(0,high-low,0)
            quad(a,b,a+delta+2*xyz(s,0),a+delta,material)
            quad(a,a+delta,a+delta+rise,a+rise,material)
            quad(b,b+delta,b+delta+rise,b+rise,material)
            quad(a+delta,b+delta,b+delta+rise,a+delta+rise,material)
            quad(a+rise,b+rise,b+rise+delta,a+delta+rise,material)
        }
        tier=old
    }
    mutating func balcony(_ plan:Loop,_ y:Float,lip:Float=1.065,finish:Int=Finish.white,glass:Bool=true) {
        let old=tier
        tier=min(1,old)
        frame(plan,plan.scaled(0.865),y,y+0.27,finish,top:Finish.deck,bottom:Finish.pale)
        tier=1
        if glass {
            volume(plan.scaled(0.987),y+0.27,y+lip,type.primary == .residential ? Finish.guardGlass:Finish.jade)
            tier=2
            volume(plan.scaled(0.99),y+lip,y+lip+0.066,Finish.alloy)
        }
        tier=old
    }
    mutating func gardenEdge(_ plan:Loop,_ y:Float,ratio:Float=0.84,trees grow:Bool=false) {
        let old=tier;tier=1
        frame(plan,plan.scaled(ratio),y,y+0.37,Finish.limestone,top:Finish.planted)
        tier=2
        let inset=1-(1-ratio)*0.44
        plan.scaled(inset).along(1.43) {p,u in
            // Leave gaps between low hedges, and keep them inside the coping.
            let rise=0.22+0.24*abs(sin(dot(p,[0.94,1.37])))
            beam(xyz(p-u*0.575,y+0.36+rise),xyz(p+u*0.575,y+0.36+rise),0.56,Finish.canopy,rise)
        }
        tier=1
        if grow {
            plan.scaled(0.91).along(6.44) {p,_ in tree(p.x,p.y,2.44,y+0.35)}
        }
        tier=old
    }
    mutating func colonnade(_ plan:Loop,_ height:Float,_ spacing:Float,offset:V2 = .zero) {
        let old=tier;tier=1
        plan.along(spacing){p,n in
            let root=p+offset
            tube(xyz(root,0),xyz(p,height),0.17,0.24,Finish.white,sides:6)
        }
        tier=old
    }
    mutating func lantern(_ anchor:V2,_ base:Float,_ eave:Float,_ half:V2,_ inset:Float=1) {
        let loop=Loop(anchor,half,min(half.x,half.y)*0.35)
        volume(loop,base,eave,Finish.curtain,roof:Finish.glass)
        let rim=loop.scaled(1.026)
        frame(rim,loop.scaled(inset*0.84),eave,eave+0.25,Finish.white,top:Finish.white)
        fins(loop,from:base,to:eave,spacing:1.41,width:0.083,depth:0.25,material:Finish.alloy)
    }
}
