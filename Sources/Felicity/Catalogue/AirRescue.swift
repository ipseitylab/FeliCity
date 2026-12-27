import simd
import Foundation

struct LandingCircle:Sendable {
    let p:V3,radius:Float
}
extension BuildingAsset {
    fileprivate var rescuePads:[LandingCircle] {
        switch edition {
        case .local:return [.init(p:[0,8.08,-0.8],radius:7.78)]
        case .district:return [.init(p:[-10.1,0.14,6.2],radius:7.37),.init(p:[10.1,0.14,6.2],radius:7.37)]
        case .regional:
            return [.init(p:[-10.6,0.16,10.2],radius:7.78),.init(p:[10.6,0.16,10.2],radius:7.78),
                    .init(p:[-9.3,Float(floors)*3.36+1.2,-10.4],radius:8.26)]
        }
    }
}
extension Exterior {
    mutating func pad(_ circle:LandingCircle) {
        stands.append(circle)
        let p=circle.p,x=p.x,z=p.z,y=p.y,r=circle.radius
        let before=tier
        tier=0
        if y>1 {
            post(x,z,y-0.63,y-0.14,r+0.18,Finish.charcoal,sides:36)
        }
        post(x,z,max(0,y-0.17),y,r,Finish.limestone,sides:48,cap:Finish.pad)
        ring(x,z,y+0.02,r*0.747,0.26,0xf2ce68,sides:48)
        ring(x,z,y+0.027,r-0.21,0.15,0xd2d6cf,sides:48)
        for sign:Float in [-1,1] {slab(x+sign*1.22,z,y+0.035,0.65,4.62,0xf2f2e6)}
        slab(x,z,y+0.036,2.12,0.68,0xf2f2e6)
        tier=1
        for i in 0..<20 {
            let a=Float(i)*Float.pi*0.1
            let axis=V2(cos(a),sin(a)),u=V2(x,z)+axis*(r-0.39)
            post(u.x,u.y,y,y+0.069,0.102,Finish.charcoal,sides:5,cap:Finish.beacon)
            if i%5==0 {
                let b=V2(x,z)+axis*r*0.80
                beam(xyz(b,y+0.03),xyz(b+axis*0.79,y+0.03),0.126,0xf2ce68)
            }
            if y>1 {
                let v=V2(x,z)+axis*(r-0.4)
                let q=V2(x,z)+axis*(r+0.57)
                tube(xyz(v,y-0.63),xyz(q,y-0.15),0.072,0.048,Finish.steel,sides:4)
            }
        }
        if y>1 {
            ring(x,z,y-0.18,r+0.4,0.76,Finish.screen,sides:48)
            ring(x,z,y-0.16,r+0.78,0.084,Finish.steel,sides:48)
        }
        tier=before
    }
    mutating func windsock(_ x:Float,_ z:Float,_ y:Float){
        let old=tier;tier=1
        post(x,z,y,y+5.45,0.076,Finish.steel,cap:0xf57641)
        let p=V3(x,y+5.13,z)
        for i in 0..<6 {
            let t=Float(i)/6,u=Float(i+1)/6
            let shift=V3(-2.33,-0.88,0.48)
            tube(p+shift*t,p+shift*u,0.343-0.18*t,0.343-0.18*u,i%2==0 ? 0xe7542a:0xf1eee2)
        }
        tier=old
    }
    mutating func rescueMark(_ x:Float,_ z:Float,_ h:Float,_ radius:Float) {
        // Six-spoke emergency medical emblem on the public elevation.
        let before=tier;tier=1
        let p=V3(x,h,z)
        for j in 0..<3 {
            let a=Float(j)*Float.pi/3
            let u=V3(sin(a),cos(a),0)*radius,v=V3(cos(a),-sin(a),0)*radius*0.244
            quad(p-u-v,p-u+v,p+u+v,p+u-v,0xeaece5)
        }
        block(x,z+0.027,h+radius*0.68,0.088,0.041,radius*1.36,accent)
        tier=before
    }
    mutating func hangar(_ x:Float,_ z:Float,_ width:Float,_ depth:Float,_ h:Float,open:Bool) {
        let hw=width/2,face=z+depth/2
        block(x,z,h,width,depth,h,Finish.alloy,top:0)
        let old=tier
        var left=x-hw
        var previous=h
        for i in 1...14 {
            let t=Float(i)/14
            let right=x+width*(t-0.5),rise=h+width*0.096*sin(Float.pi*t)
            quad([left,previous,z-depth/2],[left,previous,face],[right,rise,face],[right,rise,z-depth/2],Finish.seam)
            for f in [face,z-depth/2] {
                quad([left,h,f],[left,previous,f],[right,rise,f],[right,h,f],Finish.louvers)
            }
            left=right;previous=rise
        }
        block(x,face+0.12,h-0.12,width+0.28,0.53,0.63,accent)
        block(x,face+0.05,h-1.02,width-1.1,0.135,h-1.02,open ? Finish.charcoal:Finish.shutter)
        tier=1
        let count=max(4,Int(width/2.42))
        for i in 0...count {
            let q=x+(width-1.16)*(Float(i)/Float(count)-0.5)
            if open && abs(q-x)<width*0.24 {continue}
            block(q,face+0.19,h-0.86,0.115,0.20,h-0.86,Finish.alloy)
            if i<count {slab(q,face+0.23,0.04,0.07,0.43,0xdaa536)}
        }
        block(x,face+0.18,h-1.53,width-1.32,0.064,0.71,Finish.glass)
        for side:Float in [-1,1] {
            block(x+side*(hw-0.25),face+0.27,h,0.44,0.58,h,Finish.white)
            for j in 0...3 {
                let q=z+(Float(j)/3-0.5)*(depth-0.2)
                block(x+side*(hw+0.067),q,h,0.23,0.26,h,Finish.white)
            }
        }
        tier=old
    }
    mutating func airStation() {
        let clinic=type == .traumaBase
        let roof=Float(spec.floors)*3.36
        switch edition {
        case .local:
            let low=Loop([0,-0.85],[8.1,8.1],2.37)
            volume(low,0,3.52,Finish.curtain)
            let high=Loop([0,-0.85],[8.54,8.54],2.84)
            volume(high,3.52,7.09,Finish.jade,roof:Finish.roof)
            volume(high.scaled(1.021),7.09,7.48,accent,roof:Finish.pale)
            fins(high,from:3.52,to:7.09,spacing:1.36,width:0.138,depth:0.34)
            for side:Float in [-1,1] {
                block(side*8.19,-0.98,4.37,0.71,11.12,0.87,Finish.white)
                block(side*7.55,2.4,3.66,1.6,10.58,3.66,Finish.white)
            }
            block(4.88,7.53,7.62,2.88,2.01,7.62,accent,top:Finish.alloy)
            if clinic {rescueMark(4.88,8.56,5.62,1.12)}
            door(-3.72,7.26,3.7)
            awning(-2.22,7.39,3.51,10.17,2.64,accent)
            block(0.74,7.36,3.04,3.68,0.26,2.89,Finish.shutter)
            tier=2
            for i in -5...5 {
                let x=Float(i)*1.52
                block(x,7.78,7.06,0.087,0.26,3.48,Finish.alloy)
            }
            tier=0
            windsock(-9.41,-9.52,0)
            treesAtFront(2)
        case .district:
            slab(0,0,0.035,w*2-0.92,d*2-0.87,Finish.asphalt)
            hangar(-10.11,-9.42,16.47,12.6,7.2,open:false)
            hangar(10.11,-9.42,16.47,12.6,7.2,open:true)
            block(0,-8.46,8.74,4.24,11.63,8.74,Finish.white,top:Finish.roof)
            block(0,-2.62,6.53,4.31,0.21,6.5,accent)
            block(0,-2.55,8.19,4.37,0.4,1.74,Finish.jade)
            if clinic {rescueMark(0,-2.41,4.77,1.05)}
            door(0,-2.42,2.6)
            awning(0,-2.4,3.25,4.32,1.27,Finish.white)
            windsock(1.65,-4.29,8.74)
            tier=1
            for s:Float in [-1,1] {
                let u=s*10.11
                slab(u,-1.76,0.05,0.17,2.4,0xf2d177)
                chiller(s*19.92,-10.54,0,2.5)
                for i in 0..<6 {
                    let z=Float(i)*2.63-1.17
                    slab(19.79*s,z,0.06,3.58,0.105,0xe5e7dd)
                }
                slab(19.79*s,6.18,0.06,0.11,14.9,0xf0d38e)
                panels([s*10.1,-11.98],8.92,6)
            }
            tier=0
            glow(0,-2.2,7.6)
        case .regional:
            slab(0,10.25,0.045,2*w-1.12,19.8,Finish.asphalt)
            let front:Float = -1.4,center:Float = -10.65
            let lower=Loop([-7.22,center],[15.34,9.25],3.11)
            volume(lower,0,5.08,Finish.curtain,roof:Finish.planted)
            fins(lower,from:0.12,to:4.83,spacing:1.55,depth:0.27,material:Finish.alloy)
            volume(lower.scaled(1.02),4.83,5.22,Finish.white,roof:Finish.planted)
            let shaft=Loop([-9.3,center],[9.56,8.96],3.43,segments:6)
            ward(shaft,5.24,roof,glaze:Finish.jade,fin:Finish.white,group:2)
            let tower=Loop([4.12,-10.36],[3.2,8.11],2.74)
            volume(tower,0,roof*0.79,Finish.curtain,roof:Finish.roof)
            fins(tower,from:0.16,to:roof*0.79,spacing:1.82,material:Finish.white)
            let core=Loop([3.84,-1.91],[2.33,1.57],1.382)
            volume(core,0,roof*0.82,accent,roof:Finish.steel)
            rescueMark(3.84,-0.28,roof*0.82-2.97,1.69)
            frame(tower.scaled(1.046),tower,roof*0.79-0.33,roof*0.79+0.124,Finish.pale,top:Finish.pale)
            gardenEdge(lower.scaled(0.952),5.24,ratio:0.917)
            hangar(15.56,-11.68,13.95,16.18,8.39,open:true)
            awning(-3.82,front,4.85,22.88,2.6,accent)
            door(-9.3,front,5.11);door(3.2,-0.19)
            tier=1
            for sign:Float in [-1,1] {
                let x:Float=sign*19.16
                for i in 0..<3 {tree(x,Float(i)*3.52+2.72,3.1)}
            }
            chiller(3.45,-7.4,roof*0.79)
            panels([14.94,-13.99],9.87,5)
            windsock(20.1,-18.74,9.41)
            for side:Float in [-1,1] {
                slab(20.85*side,10.24,0.065,0.115,18.94,0xf2d177)
                for i in 0..<4 {
                    slab(20.85*side,Float(i)*3.6+4.34,0.064,3.88,0.12,0xd8d7cb)
                }
            }
            tier=0
        }
        for k in 0..<asset.drones {
            let x:Float=edition == .local ? -7.89:edition == .district ? -3.42:3.88+Float(k)*4.15
            let y:Float=edition == .local ? 7.91:edition == .district ? 9.18:roof*0.79+0.59
            let z:Float=edition == .local ? 6.12:edition == .district ? -6.88:-11.85
            block(x,z,y-0.13,3.52,3.52,0.85,Finish.charcoal,top:Finish.steel)
            pad(LandingCircle(p:[x,y,z],radius:1.72))
            for sign:Float in [-1,1]{
                block(x+sign*1.51,z-1.49,y+0.17,0.21,0.35,0.42,accent,top:Finish.pale)
                glow(x+sign*1.51,z-1.48,y+0.2)
            }
        }
        for spot in asset.rescuePads {pad(spot)}
        datum=edition.choose(7.5,8.74,roof)
        tier=0
    }
}
