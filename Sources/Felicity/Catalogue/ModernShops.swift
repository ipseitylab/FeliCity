import Foundation
import simd

extension Exterior {
    /// Projecting aluminium fascia with a folded return, recessed light and
    /// an inset maker's mark. The board and the glyphs use the same enamel.
    mutating func nameplate(_ name:String,_ paint:SignPaint,at p:V3,width:Float,height:Float) {
        let old=tier
        defer{tier=old}
        let t=height
        tier=1
        block(p.x,p.z-0.08,p.y+t*0.5+0.035,width+0.085,0.21,t+0.07,Finish.steel,soffit:true)
        block(p.x,p.z+0.042,p.y+t*0.5,width,0.057,t,paint.face)
        tier=2
        let metrics=name.utf16.reduce(Float.zero){$0+($1>127 ? 1.19:$1==32 ? 0.62:0.931)}
        let h=min(t*0.57,(width-t*1.72)/max(1,metrics))
        notice(name,at:[p.x+t*0.39,p.y,p.z+0.082],height:h,paint:paint)
        let x=p.x-h*metrics/2-t*0.29
        for i in -1...1 {
            let cx=x+Float(i)*t*0.177,r=t*0.169
            let u=V3(cx-r*0.4,p.y-r,p.z+0.085),v=V3(cx+r*0.4,p.y+r,p.z+0.085)
            let delta=V3(t*0.119,0,0)
            quad(u,v,v+delta,u+delta,paint == .porcelain || paint == .ochre ? 0x822f1a:Finish.beacon)
        }
        block(p.x,p.z-0.052,p.y-t*0.5-0.027,width-0.18,0.079,0.027,Finish.beacon)
    }

    mutating func streetPlanter(_ x:Float,_ z:Float,_ width:Float,base:Float=0.04) {
        let old=tier;tier=1
        let lip=Loop([x,z],[width/2,0.45],0.23,segments:3)
        volume(lip,base,base+0.48,Finish.limestone,roof:Finish.planted)
        let count=max(3,Int(width/0.35))
        tier=2
        for j in 0..<count {
            let u=(Float(j)+0.5)/Float(count)
            let cx=x+(u-0.5)*(width-0.37),rise=0.77+0.21*sin(Float(j)*1.62)
            tube([cx,base+0.441,z],[cx,base+rise,z],0.32,0.23,j%3==0 ? 0x56713e:0x435933,sides:6,cap:Finish.canopy)
        }
        tier=old
    }

    mutating func streetWorkshop(_ branch:SpecialUse) {
        if branch == .autoRepair {serviceStudio();return}
        let bakery=branch == .bakery,ev=branch == .evDealer,food=branch == .mealCounter
        let warm=bakery || food
        let enamel:SignPaint=bakery ? .vermilion:food ? .jade:ev ? .turquoise:.cobalt
        let body=warm ? Finish.cedar:Finish.pearl
        let edge=warm ? Finish.brass:Finish.alloy
        let caption=bakery ? "GRAIN   烘焙":food ? "FRESH   配餐":ev ? "VOLT   EV":"PIXEL"
        let glass=warm ? Finish.display:Finish.lobby
        let a=w*0.82,b=d*0.533,z = -d*0.229-(ev ? 1.25:0),front=z+b
        let radius=min(2.82,a*0.31)
        let wall=Loop([0,z],[a,b],radius,segments:8)
        let eave=Loop([0,z+0.56],[a+0.64,b+0.97],radius+0.47,segments:8)
        let top:Float=ev ? 5.92:4.38
        let roof:Float=bakery ? 7.78:ev ? 7.24:food ? 5.16:5.85
        // A clear corner, slim mullions and an inset paired entrance under
        // a continuous canopy. Keep the projecting slab off the glazing.
        volume(wall,0,0.23,Finish.terra)
        volume(wall,0.23,top-0.49,glass)
        fins(wall,from:0.22,to:top-0.48,spacing:1.48,width:0.063,depth:0.093,material:Finish.steel)
        volume(wall,top-0.49,top,body,roof:Finish.pale)
        let entry=a*0.29
        door(entry,front+0.032,2.72,0.09)
        block(entry,front+0.17,3.31,3.17,0.37,0.242,edge,soffit:true)
        for s:Float in [-1,1] {block(entry+s*1.5,front+0.168,3.16,0.152,0.37,3.13,edge)}
        volume(eave,top-0.54,top-0.38,body,bottom:body)
        volume(eave,top-0.38,top-0.31,edge)
        volume(eave,top-0.31,top,Finish.limestone,roof:Finish.seam)
        frame(eave.scaled(0.987),eave.scaled(0.972),top-0.566,top-0.534,Finish.beacon,top:edge,bottom:Finish.beacon)
        if bakery {
            let second=Loop([-a*0.06,z],[a*0.89,b*0.93],1.43)
            volume(second,top,roof-0.32,Finish.curtain)
            fins(second,from:top,to:roof-0.3,spacing:1.23,width:0.067,depth:0.138,material:Finish.alloy)
            let brow=second.scaled(1.044)
            volume(brow,roof-0.33,roof,Finish.limestone,roof:Finish.roof,bottom:Finish.cedar)
            frame(brow,brow.scaled(0.977),roof,roof+0.29,Finish.limestone,top:Finish.alloy)
            gardenEdge(eave,top,ratio:0.94)
            for i in 0..<Int(a*1.76) {
                block(-a*0.69+Float(i)*0.283,z+b*0.937,roof-0.31,0.089,0.338,roof-top-0.31,Finish.timber)
            }
        }else{
            volume(eave.scaled(0.991),top,roof,food ? Finish.terra:Finish.ceramic,roof:Finish.roof)
            frame(eave,eave.scaled(0.963),roof,roof+0.19,edge,top:Finish.alloy)
        }
        let screenWidth=min(7.32,a*0.91)
        let plant=Loop([a*0.14,z-b*0.25],[screenWidth/2,1.637],0.34)
        frame(plant,plant.scaled(0.937),roof,roof+1.17,Finish.louvers,top:Finish.alloy)
        chiller(a*0.14,z-b*0.25,roof)
        // The service core, wayfinding and seating occupy the shop edge,
        // leaving the central approach and both driveways open.
        let pier = -a*0.612
        block(pier,front+0.094,top-0.53,a*0.285,0.36,top-0.54,body)
        tier=1
        for i in 0..<Int(a*1.37) {
            block(pier-a*0.136+Float(i)*0.196,front+0.328,top-0.61,0.082,0.162,top-0.71,edge)
        }
        let lampY=top-0.17
        nameplate(caption,enamel,at:[0,lampY,front+1.621],width:min(8.78,1.08*a),height:0.922)
        streetPlanter(pier,front+1.04,2.78)
        let side=a*0.71
        if ev {
            let display=DispatchYard(showroom:half*2)
            for i in 0..<display.capacity {
                let spot=display.spot(i),x=spot.x
                slab(x,spot.z,0.031,DispatchYard.pitch-0.06,DispatchYard.depth,0x536566)
                slab(x,spot.z-2.35,0.043,2.23,0.18,0x21afa3)
                for side:Float in [-1,1] {
                    slab(x+side*1.22,spot.z,0.043,0.06,5.18,Finish.stripe)
                    block(x+side*0.69,spot.z-1.98,0.128,0.51,0.153,0.09,Finish.charcoal)
                }
                block(x,front+1.41,1.465,0.516,0.397,1.465,Finish.pearl)
                block(x,front+1.62,1.33,0.42,0.07,0.42,Finish.graphite)
                block(x,front+1.67,1.268,0.34,0.021,0.061,0x38b5a2)
                tube([x+0.29,1.28,front+1.46],[x+0.38,0.43,front+1.56],0.036,0.036,Finish.rubber)
            }
        }else{
            for i in -2...2 {block(side,front+1.13+Float(i)*0.103,0.547,2.48,0.088,0.083,Finish.cedar)}
            for dx:Float in [-0.94,0.94] {block(side+dx,front+1.13,0.47,0.093,0.48,0.47,Finish.steel)}
        }
        for s:Float in [-1,1] {
            glow(s*a*0.446,front+1.13,top-0.6)
            tree(s*(w-0.89),-d*0.73,3.6)
        }
        tier=0;datum=roof
    }

    private mutating func serviceStudio() {
        let half=w*0.864,front=d*0.267
        let width=min(8.8,half*0.697)
        let x = -half+width/2
        let shell=Loop([x,-d*0.16],[width/2,d*0.572],min(1.41,width*0.26))
        volume(shell,0,3.86,Finish.lobby)
        volume(shell.scaled(1.026),3.86,4.27,Finish.alloy,bottom:Finish.charcoal)
        volume(shell,4.27,7.26,Finish.curtain)
        fins(shell,from:4.24,to:7.25,spacing:0.83,width:0.094,depth:0.21,material:Finish.alloy)
        volume(shell.scaled(1.035),7.26,7.63,Finish.ceramic,roof:Finish.roof,bottom:Finish.steel)
        door(x,d*0.415,min(2.77,width*0.51))
        let span=half*2-width
        let n=max(2,Int(span/4.18)),pitch=span/Float(n)
        let z=(front-d*0.714)*0.5,depth=front+d*0.714
        block(width/2,z,5.97,span,depth,5.97,Finish.seam,top:Finish.roof)
        screen(width/2,z,5.97,span,depth,0.339,Finish.alloy)
        block(width/2,front+0.058,5.92,span,0.24,0.91,Finish.louvers)
        block(width/2,front+0.82,4.82,span,1.91,0.225,0xc55128,top:Finish.seam,soffit:true)
        for i in 0..<n {
            let u=half-(Float(i)+0.5)*pitch,bay=min(4.05,pitch-0.81)
            tier=1
            block(u,front+0.097,4.57,bay+0.36,0.247,4.57,Finish.alloy)
            block(u,front+0.238,4.42,bay,0.104,4.42,Finish.graphite)
            for j in 0..<5 {
                let y=Float(j)*0.791+0.977
                block(u,front+0.319,y,bay-0.11,0.083,0.704,j==0 ? Finish.shutter:Finish.curtain)
                block(u,front+0.383,y+0.052,bay,0.077,0.064,Finish.steel)
                block(u,front+0.397,y,0.064,0.076,0.775,Finish.steel)
            }
            nameplate(String(format:"%02d",n-i),.ochre,at:[u,5.47,front+0.312],width:1.46,height:0.52)
            for s:Float in [-1,1] {
                post(u+s*bay/2,front+0.826,0.03,0.874,0.089,Finish.steel,sides:8)
                post(u+s*bay/2,front+0.826,0.681,0.791,0.09,0xffb625,sides:8)
                slab(u+s*pitch*0.455,front+d*0.28,0.037,0.087,d*0.451,Finish.stripe)
            }
            block(u,front+1.47,4.615,bay-0.21,0.081,0.069,Finish.beacon)
            if i%2==0 {glow(u,front+1.38,4.45)}
        }
        tier=0
        nameplate("ARC   AUTO",.ochre,at:[x,3.857,d*0.438],width:width*0.941,height:0.871)
        chiller(x,-d*0.33,7.63)
        panels([width/2,z],6.05,Int(span/2)-1,rows:2)
        datum=7.63
    }
}
