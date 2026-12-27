import Foundation
import simd

extension Exterior {
    /// The reading wing projects over the vehicle portal. Keep even the
    /// bottom of its fascia above the service clearance.
    mutating func schoolLibrary(_ plan:Loop,_ x:Float,_ radius:Float,_ top:Float,_ paint:Int) {
        let primary=type == .school
        let face=d*0.594, front=face+0.79
        let width=radius*1.96
        let finish=primary ? Finish.cedar:type == .middleSchool ? 0x387885:Finish.clinker
        tier=0
        let eaves=plan.scaled(1.108)
        volume(eaves,top-0.28,top+0.18,Finish.ceramic,roof:Finish.deck,bottom:Finish.cedar)
        tier=1
        let rim=eaves.scaled(0.965)
        frame(rim,rim.scaled(0.854),top+0.18,top+0.64,Finish.pale,top:Finish.planted)
        let light=Loop([x,d*0.18],[radius*0.632,d*0.22],primary ? 1.27:0.11)
        loft(light,top+0.18,light.scaled(0.83),top+1.19,Finish.alloy,top:Finish.skylight)
        for i in -1...1 {
            block(x,d*0.18+Float(i)*d*0.081,top+1.26,radius*1.05,0.095,0.095,Finish.pearl)
        }
        // Recessed clock panel between two banks of vertical sunbreaks.
        let r=min(1.29,width*0.174)
        let cy=top-r-0.39
        block(x,face+0.28,top+0.14,2*r+0.63,1.02,2*r+0.88,finish)
        block(x,face+0.32,top+0.233,2*r+0.87,1.14,0.125,Finish.pearl)
        block(x,face+0.28,4.36,width,1.11,0.79,paint,soffit:true)
        notice("LIBRARY",at:[x,3.974,face+0.856],height:0.66,width:width-0.21)
        for side:Float in [-1,1] {
            let px=x+side*(width*0.5-0.14)
            block(px,face+0.29,top+0.14,0.28,1.07,top-4.15,Finish.ceramic)
        }
        tier=2
        let a=V3(x,cy,front+0.012), b=a+V3(0,0,0.093)
        tube(a,b,r,r,Finish.brass,sides:36,cap:Finish.pearl)
        for j in 0..<12 {
            let t=Float(j)*Float.pi/6
            let v=V3(sin(t),cos(t),0)
            tube(b+v*(r*0.78),b+v*(r*0.94),0.032,0.032,Finish.steel,sides:4)
        }
        for dir:V3 in [[0.69,0.41,0],[-0.52,0.28,0]] {
            tube(b,b+dir*r,0.059,0.041,Finish.graphite,sides:6)
        }
        glow(x,front,3.48)
        tier=0
    }

    /// Daylit end stair with half-landings behind the vertical screen.
    mutating func schoolStair(_ edge:Float,_ z:Float,_ depth:Float,_ roof:Float,_ h:Float,_ paint:Int) {
        let span=min(depth*1.05,6.13)
        let outside=edge+min(1.68,w*0.093)
        let x=outside-1.47, y=roof+1.89
        let wall=type == .seniorHigh ? Finish.clinker:paint
        tier=0
        block(x,z,y,2.94,span,y,wall,top:Finish.roof)
        block(x,z,y+0.24,3.56,span+0.58,0.32,Finish.ceramic,top:Finish.seam,soffit:true)
        tier=1
        block(outside+0.03,z,y-0.16,0.11,span-0.93,y-0.79,Finish.jade)
        for i in 0..<spec.floors {
            block(outside+0.116,z,(Float(i)+0.5)*h,0.26,span-0.83,0.31,Finish.pale)
        }
        for i in -2...2 {
            let dz=Float(i)*(span-1.02)*0.25
            block(outside+0.18,z+dz,y,0.431,0.126,y-0.39,Finish.pearl)
        }
        tier=2
        for sign:Float in [-1,1] {
            block(outside-0.34,z+sign*(span*0.5+0.065),y,0.121,0.15,y-0.24,Finish.alloy)
        }
        tier=0
    }
}
