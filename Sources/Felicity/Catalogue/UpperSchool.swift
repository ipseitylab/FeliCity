import simd
import Foundation

extension Exterior {
    /// Senior science wing. The atrium is enclosed by a bronze lattice,
    /// with a true through-space under the bridge to the teaching block.
    mutating func scienceHall(_ roof:Float,_ h:Float) {
        let x=w*0.566,z=d*0.176
        let a=w*0.314,b=d*0.463
        let height=roof-h,top=height+0.87
        let plan=Loop([x,z],[a,b],min(a,b)*0.567,rotation:-0.102,segments:7)
        tier=0
        volume(plan,0.054,top,Finish.curtain,roof:Finish.seam)
        let outer=plan.scaled(1.06)
        frame(outer,plan.scaled(0.94),height,top+0.301,Finish.limestone,top:Finish.pearl,bottom:Finish.cedar)
        let drum=Loop([x,z],[a*0.736,b*0.615],a*0.536)
        volume(drum,top,top+1.66,Finish.jade,roof:Finish.roof)
        loft(drum.scaled(1.14),top+1.59,drum.scaled(0.496),top+2.14,Finish.pearl,top:Finish.skylight,bottom:Finish.cedar)
        tier=1
        for i in 0..<(spec.floors-1) {
            let floor=Float(i)*h+0.051
            let ring=plan.scaled(i==0 ? 1.042:1.029)
            volume(ring,floor+0.066,floor+0.808,Finish.ceramic)
            frame(outer,plan.scaled(0.989),floor+h-0.279,floor+h+0.053,Finish.white,top:Finish.pale,bottom:Finish.cedar)
        }
        let rim=plan.scaled(1.084)
        let sections=max(1,(spec.floors-2)/2)
        let lo=h-0.179,rise=(height-lo)/Float(sections)
        let pitch:Float=edition == .local ? 2.27:2.81
        rim.along(pitch){p,u in
            let bottom=p-u*0.912
            let cap=p+u*0.912
            var q=xyz(bottom,lo)
            for j in 0..<sections {
                let p=xyz(j%2==0 ? cap:bottom,lo+rise*Float(j+1))
                tube(q,p,0.116,0.116,Finish.brass,sides:5)
                q=p
            }
        }
        fins(drum.scaled(1.013),from:top+0.091,to:top+1.65,spacing:1.248,depth:0.24,material:Finish.steel)
        let low=h*1.92,span=w*0.914
        let px = -w*0.082,pz=d*0.252
        tier=0
        block(px,pz,low+h,span,3.46,h,Finish.jade,top:Finish.pale,soffit:true)
        for y in [low,low+h] {
            block(px,pz,y+0.262,span+0.036,4.34,0.565,Finish.ceramic,top:Finish.pale,soffit:true)
        }
        tier=1
        let n=Int(span/1.24)
        for i in 0...n {
            block(px-span*0.5+span*Float(i)/Float(n),pz+1.805,low+h,0.076,0.134,h,Finish.steel)
        }
        // V-shaped struts spring from the lobby piers, leaving the entrance open.
        for sign:Float in [-1,1] {
            let foot=V3(sign*w*0.223,h+0.07,pz-0.74)
            for offset:Float in [-1.86,1.86] {
                tube(foot,[foot.x+offset,low-0.24,pz+0.63],0.177,0.129,Finish.brass,sides:7)
            }
        }
        tier=0
    }
}
