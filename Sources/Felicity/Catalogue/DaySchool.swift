import Foundation
import simd

extension Exterior {
    /// A single address, with a rear teaching bar, end staircases and a
    /// recessed court. The west bay aligns with the property's service ramp.
    mutating func daySchool() {
        let high=type.secondary
        let paint:Int=type == .seniorHigh ? 0x374954:high ? edition.choose(0x446574,0x357b84,0x366373):edition.choose(0xc9964e,0x618f90,0xd29b4f)
        let levels=spec.floors
        let h:Float=high ? 3.94:3.66, roof=Float(levels)*h+0.46
        let x=w*0.011, z = -d*0.415
        let rx=w*0.834,rz=d*0.405
        let r:Float=high ? 0.21:edition.choose(1.62,2.68,3.83)
        let classroom=Loop([x,z],[rx,rz],r,segments:high ? 1:6)
        let cladding=high ? Finish.ceramic:Finish.limestone
        block(0,0,0.067,w*1.84,d*1.83,0.06,Finish.concrete,top:Finish.pale)
        slab(0,d*0.906,0.079,w*0.74,d*0.188,Finish.deck)
        volume(classroom,0.058,roof,cladding,roof:Finish.seam)
        let edge=Loop([x,z],[rx+0.33,rz+0.36],r+0.34,segments:high ? 1:6)
        volume(edge,roof-0.31,roof+0.072,Finish.white,roof:Finish.roof,bottom:Finish.pale)
        // Recessed strip windows. Each teaching bay has a high-level light,
        // deep reveal and sill casting a real shadow across the lower sash.
        for i in 0..<levels {
            let floor=Float(i)*h+0.12
            tier=1
            volume(classroom.scaled(1.005),floor+0.84,floor+h-0.52,Finish.glass)
            volume(classroom.scaled(1.012),floor+0.76,floor+0.91,Finish.alloy)
            windowBays(x,z-rz,rx-r,floor,h,reverse:true,finish:cladding)
            windowBays(x,z+rz,rx-r,floor,h,reverse:false,finish:cladding)
            tier=1
            if !high {
                let overhang=Loop([x,z],[rx+0.29,rz+0.83],r+0.32,segments:6)
                frame(overhang,classroom.scaled(0.989),floor+h-0.39,floor+h-0.05,Finish.white,top:Finish.ceramic,bottom:Finish.pale)
            }
        }

        // West vertical circulation, with a covered drop-off under the
        // reading room. The delivery gate below is part of the road system.
        tier=0
        let l = -w*0.626, ew=w*0.214
        let west=Loop([l,d*0.211],[ew,d*0.383],high ? 0.24:1.36,segments:high ? 1:5)
        let top=roof+edition.choose(1.22,0.36,1.07)
        volume(west,3.53,top,cladding,roof:Finish.roof,bottom:Finish.cedar)
        tier=1
        for sign:Float in [-1,1] {
            let px=l+sign*(ew-0.43)
            block(px,d*0.24,3.62,0.47,d*0.61,3.62,Finish.concrete)
        }
        volume(west.scaled(1.011),3.54,4.23,paint)
        volume(west.scaled(1.008),4.24,top-0.56,high ? Finish.curtain:Finish.glass)
        fins(west.scaled(1.009),from:4.2,to:top-0.41,spacing:high ? 1.25:0.88,width:0.14,depth:high ? 0.58:0.36,material:high ? cladding:Finish.cedar,slant:high ? -0.29:0.06)
        for i in 2..<levels {
            let floor=Float(i)*h
            volume(west.scaled(1.019),floor-0.38,floor+0.31,cladding)
        }

        schoolLibrary(west,l,ew,top,paint)
        schoolStair(x+rx,z,rz,roof,h,paint)
        if type == .seniorHigh {scienceHall(roof,h)}
        else if high {learningCommons(roof,h,paint)}
        else {rotunda(roof,h,paint)}
        if edition == .local {
            teachingDeck(x,z,roof,rx,rz,paint)
        } else {
            tier=1
            let base=roof+0.104
            for s:Float in [-1,1] {
                panels([x+rx*0.53*s,z],base,Int(rx*0.295),rows:Int(rz*0.514))
            }
            let atrium=Loop([x,z],[rx*0.166,rz*0.477],high ? 0.19:1.41)
            loft(atrium,base-0.04,atrium.scaled(0.809),base+1.3,Finish.alloy,top:Finish.skylight)
            frame(edge,edge.scaled(0.979),base-0.138,base+0.597,Finish.pearl,top:Finish.pale)
        }
        schoolEntrance(roof,h,paint)
        datum=roof+0.43;tier=0
    }

    mutating func windowBays(_ x:Float,_ z:Float,_ span:Float,_ y:Float,_ h:Float,reverse:Bool,finish:Int) {
        let n=max(3,Int(span*2/3.64)), step=2*span/Float(n)
        let s:Float=reverse ? -1:1
        tier=1
        for i in 0...n {
            let xx=x-span+Float(i)*step
            block(xx,z+s*0.137,y+h-0.34,0.31,0.35,h-0.37,finish)
        }
        // Deep sunshades on the exposed elevations, with a continuous
        // shadow line under the lintel and staggered ventilation panels.
        if type.secondary {
            block(x,z+s*0.28,y+h-0.34,span*2+0.32,0.84,0.19,Finish.pearl,soffit:true)
        }
        tier=2
        block(x,z+s*0.096,y+h-1.14,span*2,0.17,0.068,Finish.alloy)
        for i in 0..<n {
            let xx=x-span+(Float(i)+0.5)*step
            block(xx,z+s*0.094,y+h-0.49,0.071,0.14,h-1.36,Finish.graphite)
            if i%3==0 {
                let edge=xx+step*0.5-0.44
                block(edge,z+s*0.123,y+h-0.57,0.57,0.18,h-1.47,Finish.louvers)
                block(edge-0.29,z+s*0.22,y+h-0.52,0.09,0.45,h-1.41,Finish.cedar)
            } else if !type.secondary {
                let palette=[0xbf704c,0xd3a656,0x60948a]
                block(xx,z+s*0.097,y+0.73,step-0.33,0.16,0.47,palette[i%3])
            }
        }
    }
    /// A stepped, curved primary library. Vary the setback, screen rhythm
    /// and roof lantern between the pocket, neighbourhood and large school.
    private mutating func rotunda(_ roof:Float,_ h:Float,_ paint:Int) {
        let cx=w*0.584,cz=d*0.201
        let a=w*0.286,b=d*0.424
        let delta:Float=edition.choose(-0.22,0,0.11)
        let height=roof-h*(edition == .regional ? 1:0)
        let radius:Float=edition.choose(3.4,2.1,6.1)
        let shape=Loop([cx,cz],[a-0.43,b-0.37],radius,rotation:delta,segments:7)
        tier=0
        volume(shape,0.06,height,Finish.curtain,roof:Finish.roof)
        let levels=Int(round((height-0.46)/h))
        for i in 0..<levels {
            let floor=Float(i)*h+0.13
            let reach=Float(i%2==0 ? 0.99:1.06)
            tier=i==levels-1 ? 0:1
            let out=shape.scaled(reach*1.125)
            frame(out,shape.scaled(0.958),floor+h-0.44,floor+h+0.02,Finish.ceramic,top:Finish.pale,bottom:Finish.cedar)
            tier=1
            volume(shape.scaled(1.026),floor+0.13,floor+0.94,i==0 ? Finish.pale:paint)
            if i>0 {
                fins(shape.scaled(1.032),from:floor+0.22,to:floor+h-0.43,spacing:edition.choose(1.64,1.35,1.18),width:0.085,depth:0.37,material:Finish.pearl,slant:0.15)
            }
        }
        tier=1
        let lantern=Loop([cx,cz],[a*0.55,b*0.52],radius*0.66,rotation:delta,segments:6)
        loft(lantern,height,lantern.scaled(0.85),height+0.98,Finish.jade,top:Finish.skylight)
        frame(lantern.scaled(0.9),lantern.scaled(0.77),height+0.91,height+1.085,Finish.white,top:Finish.pearl)
        if edition == .regional {
            let bridgeX=cx*0.265
            block(-0.036*w,d*0.281,h+0.27,0.36,d*0.228,h+0.27,Finish.pale)
            block(bridgeX,d*0.282,h*2,0.455*w,0.22*d,h-0.21,Finish.curtain,top:Finish.seam,soffit:true)
            block(bridgeX,d*0.282,h+0.41,0.477*w,0.244*d,0.61,Finish.ceramic,soffit:true)
            block(bridgeX,d*0.282,h*2+0.22,0.5*w,0.276*d,0.39,Finish.ceramic,top:Finish.roof,soffit:true)
        }
    }

    /// Clerestory roofs read as a sequence of north lights from above.
    /// Opaque sloping planes, glazed returns and fascia share each ridge.
    private mutating func learningCommons(_ roof:Float,_ h:Float,_ paint:Int) {
        let x=w*0.555,z=d*0.198
        let a=w*0.279,b=d*0.405
        let top=roof-edition.choose(h,0,h*2)
        tier=0
        block(x,z,top,2*a,2*b,top,Finish.ceramic,top:Finish.roof)
        block(x-a+0.24,z-0.3,top-0.16,0.73,2*b,top-0.25,paint)
        let n=edition.choose(3,4,5), span=(2*a+0.9)/Float(n)
        let depth=b+0.39
        let front=z+b
        for i in 0..<n {
            let start=x-a-0.45+Float(i)*span
            let lift:Float=edition == .regional ? 1.96:1.24
            let u=V3(start,top+0.35,z-depth)
            let v=u+V3(span,lift,0)
            let end=u+V3(span,0,0)
            let f=V3(0,0,2*depth)
            let t=V3(0,0.19,0)
            tier=0
            quad(u+t,v+t,v+f+t,u+f+t,Finish.seam)
            quad(v,v+t,v+f+t,v+f,Finish.alloy)
            quad(v,v+f,end+f,end,Finish.skylight)
            tri(u,v,end,Finish.pale)
            quad(u,u+t,v+t,v,Finish.pearl)
            tri(u+f,v+f,end+f,Finish.jade)
            tier=1
            quad(u+f,u+f+t,v+f+t,v+f,Finish.pearl)
            quad(u,v,v+f,u+f,Finish.white)
            quad(u,u+f,u+f+t,u+t,Finish.alloy)
            block(start+0.5*span,z,top+0.35,span,2*b+0.23,0.35,Finish.ceramic)
            tier=2
            for j in 1..<4 {
                let q=v+f*Float(j)/4
                block(q.x,q.z,q.y+0.12,0.076,0.077,lift+0.19,Finish.alloy)
            }
        }
        tier=1
        block(x,front+0.041,top-0.41,2*a-0.59,0.12,top-1.07,Finish.curtain)
        block(x+a+0.032,z,top-0.33,0.12,1.8*b,top-1.12,Finish.jade)
        for i in 1..<Int((top-0.05)/h)+1 {
            let y=Float(i)*h
            block(x,front+0.18,y+0.285,2*a+0.24,0.61,0.64,Finish.pearl,soffit:true)
            block(x+a+0.14,z-0.06,y+0.285,0.56,2*b+0.3,0.64,Finish.pearl)
        }
        let cols=n*2
        for i in 0...cols {
            let pos=Float(i)/Float(cols)
            let p=x-a+(2*a)*pos
            let rise:Float=0.6+sin(pos*Float.pi)*0.69
            block(p,front+rise*0.5,top+0.12,0.157,rise,top, i%2==0 ? Finish.ceramic:paint)
            block(x+a+0.31,z-b+(2*b)*pos,top+0.12,0.76,0.131,top,Finish.ceramic)
        }
        // A separate section of the same building spans the planted court
        // on the largest variant. A staggered V truss supports the library.
        if edition == .regional {
            tier=0
            let width=w*0.923,pz=d*0.419,depth=d*0.187,xx = -w*0.071
            let low=h*2-0.15
            block(xx,pz,low+h,width,depth,h,Finish.curtain,top:Finish.seam,soffit:true)
            for y in [low,low+h] {block(xx,pz,y+0.22,width+0.29,depth+0.5,0.48,Finish.white,top:Finish.roof,soffit:true)}
            tier=1
            var last=V3(xx-width*0.5,low,pz+depth*0.5+0.18)
            for i in 1...8 {
                let end=V3(xx-width*0.5+Float(i)*width/8,low+(i%2==0 ? 0:h),last.z)
                tube(last,end,0.159,0.159,Finish.ceramic,sides:5);last=end
            }
        }
    }
    
    /// Roof play space sits on the long rear wing. Perforated screen and
    /// warm-up markings are only drawn at closer scales.
    private mutating func teachingDeck(_ x:Float,_ z:Float,_ roof:Float,_ rx:Float,_ rz:Float,_ paint:Int) {
        let high=type.secondary, ground=roof+0.115
        tier=1
        let a=rx*0.631,b=rz*0.86
        let center=V2(x-0.073*rx,z)
        let round:Float=high ? 0.29:b*0.837
        let play=Loop(center,[a,b],round,segments:high ? 1:7)
        volume(play,ground-0.04,ground+0.075,Finish.concrete,roof:high ? 0x588683:0xbc8461)
        let y=ground+0.092
        if high {
            frame(play.scaled(0.934),play.scaled(0.915),y-0.004,y,Finish.white,top:Finish.white)
            slab(center.x,z,y+0.003,0.084,1.86*b,Finish.white)
            ring(center.x,z,y+0.003,min(1.58,b*0.35),0.077,Finish.white,sides:28)
            tier=2
            for side:Float in [-1,1] {
                let hx=center.x+(a*0.90-0.47)*side
                let free=hx-min(3.78,a*0.44)*side
                slab((hx+free)/2,z,y+0.008,abs(hx-free),min(3.51,b*0.91),0x426962)
                ring(free,z,y+0.017,min(1.37,b*0.32),0.061,Finish.white,sides:24)
                post(hx+side*0.427,z,y,y+3.29,0.069,Finish.graphite)
                block(hx,z,y+3.73,0.085,1.68,1.06,Finish.pearl)
                ring(hx-0.314*side,z,y+2.91,0.225,0.047,0xbc543c,sides:14)
            }
        } else {
            volume(play.scaled(0.621),y-0.013,y,paint,roof:0x6b9481)
            for v:Float in [0.69,0.816,0.935] {
                frame(play.scaled(v),play.scaled(v-0.012),y-0.005,y+0.01,Finish.white,top:Finish.white)
            }
            for i in 0..<4 {slab(center.x+Float(i)*0.39,z+b*0.815,y+0.016,0.042,b*0.29,Finish.white)}
        }

        tier=1
        let surround=play.scaled(1.04)
        let screen=ground+(high ? 3.88:2.13)
        let band=surround.scaled(1.007)
        frame(band,surround,ground-0.04,ground+0.31,Finish.pale,top:Finish.pale)
        volume(surround,screen-0.077,screen,Finish.steel)
        tier=2
        surround.along(2.64){p,_ in
            block(p.x,p.y,screen,0.078,0.078,screen-ground,Finish.steel)
        }
        // Open metal guarding. Use thin strips, never a solid glass box.
        for i in 2..<9 {
            let level=ground+(screen-ground)*(Float(i)/9)
            volume(surround,level-0.027,level,Finish.graphite)
        }
        let utility=x+rx*0.787
        tier=1
        block(utility,z,ground+1.39,rx*0.255,rz*1.05,1.47,Finish.louvers,top:Finish.roof)
        block(utility,z,ground+1.56,rx*0.28,rz*1.09,0.18,Finish.pearl)
        panels([x-rx*0.851,z],ground,rx<16 ? 1:2,rows:rz>6 ? 3:2)
    }

    private mutating func schoolEntrance(_ roof:Float,_ h:Float,_ paint:Int) {
        let high=type.secondary
        let lead=d*0.247
        tier=0
        block(0,lead*0.313,h+0.09,w*0.739,lead*1.38,h+0.01,Finish.curtain,top:Finish.seam)
        door(0,lead+0.04,min(5.3,w*0.252),0.09)
        let canopy:Float=high ? h-0.155:h-0.043
        let face=d*0.619
        let width=w*0.71
        let span=face-lead+0.14
        tier=1
        if high {
            block(0,face-span*0.5,canopy+0.378,width,span,0.52,paint,top:Finish.cedar,soffit:true)
        } else {
            let loop=Loop([0,face-span*0.5],[width*0.5,span*0.5],1.38)
            volume(loop,canopy-0.23,canopy+0.39,paint,roof:Finish.pearl,bottom:Finish.cedar)
        }
        let cap=canopy+(high ? 0.378:0.39)
        let length=span-0.84
        block(0,face-span*0.5,cap+0.095,width*0.648,length,0.115,Finish.alloy,top:Finish.skylight)
        for i in -2...2 {
            block(Float(i)*width*0.119,face-span*0.5,cap+0.137,0.088,length,0.065,Finish.pearl)
        }
        let size:Float=min(0.498,width*0.049)
        notice(type == .seniorHigh ? "SENIOR":high ? "JUNIOR":"PRIMARY",at:[0,canopy+0.105,face+0.012],height:size)
        for sign:Float in [-1,1] {
            tier=1
            let px=sign*(width*0.5-1.14)
            let foot=V3(px,0.07,face-1.19)
            for dx:Float in [-0.87,0.87] {
                tube(foot,[px+dx,canopy-0.15,face-0.89],0.12,0.095,Finish.pearl,sides:6)
            }
            tier=2
            block(sign*width*0.204,face-span*0.5,canopy-0.233,0.089,span*0.86,0.053,Finish.beacon)
            for i in 0..<5 {
                let pos=sign*(1.59+Float(i)*0.66)
                post(pos,d*0.928,0.09,0.744,0.064,Finish.steel,cap:Finish.alloy)
            }
        }
        tier=1
        let tx=w*0.622,tz=d*0.828
        block(tx,tz,0.463,w*0.517,d*0.212,0.41,Finish.pale,top:Finish.planted)
        block(tx-0.25,tz+0.092*d,0.518,w*0.422,0.453,0.095,Finish.cedar)
        for i in 0...edition.index {
            let dx=(Float(i)-Float(edition.index)*0.5)*w*0.179
            tree(tx+dx,tz-0.325,high ? 5.77:4.84,0.451)
        }
        tier=2
        let pole=w*0.336, flagTop=min(13.5,roof+1.36)
        post(pole,d*0.817,0.08,flagTop,0.067,Finish.alloy,cap:Finish.brass)
        func flag(_ i:Int)->V3 {
            let t=Float(i)/12
            return [pole-2.21*t,flagTop-0.17-0.39*t*t,d*0.817+0.186*sin(t*9)]
        }
        for i in 0..<12 {
            let a=flag(i), b=flag(i+1), drop=V3(0,1.318,0)
            quad(a,b,b-drop,a-drop,0xbf3c33)
        }
        glow(0,face-0.8,canopy-0.83)
        tier=0
    }
}
