import simd
import Foundation

extension Exterior {
    mutating func bayMarkings(x:Float,z:Float,slots:Int){
        let old=tier;tier=1
        let width=Float(slots)*2.62
        slab(x,z,0.03,width+0.33,4.81,Finish.asphalt)
        for i in 0...slots {
            slab(x-width*0.5+Float(i)*2.62,z,0.04,0.127,4.78,0xdeddd3)
            if i==slots {continue}
            block(x-width*0.5+Float(i)*2.62+1.31,z-2.01,0.192,1.89,0.15,0.163,0xdaa337)
        }
        tier=old
    }
    mutating func depot() {
        let station=type == .fire || type == .disasterResponse
        let shed=type == .warehouse || type == .works || type == .garbage
        let large=edition == .regional
        let x:Float=station ? 0.63:-0.22
        let z = -d*0.205
        let width=w*1.7,depth=d*1.27
        let front=z+depth*0.5
        let height:Float=station ? 6.2:shed ? 7.2:5.12
        let bays=edition.choose(2,3,5)
        let room=width/Float(bays+1)
        let dx=x-width/2+room*0.5
        let wall=station ? Finish.ceramic:type == .postHub ? Finish.terra:Finish.alloy
        let loop=Loop([x+room*0.41,z],[width*0.5-room*0.39,depth/2],station ? 1.43:0.34)
        volume(loop,0,height,wall,roof:Finish.roof)
        let towerHeight=station ? height*1.44:height+1.3
        let tower=Loop([dx,z+depth*0.065],[room*0.66,depth*0.51],room*0.18)
        volume(tower,0,towerHeight,Finish.curtain,roof:Finish.roof)
        fins(tower,from:0.33,to:towerHeight,spacing:1.38,depth:0.273,material:wall)
        volume(tower.scaled(1.04),towerHeight,towerHeight+0.39,accent,roof:Finish.roof)
        door(dx,z+depth*0.575,room*0.61)
        awning(dx,z+depth*0.573,3.46,room*1.18,1.29,accent)
        let bar=Loop([x+room*0.48,front+0.137],[(width-room)*0.504,0.44],0.421)
        volume(bar,height-0.63,height-0.074,accent,roof:Finish.steel)
        for i in 1...bays {
            let c=dx+Float(i)*room
            let y=height-1.54
            block(c,front+0.065,y,room*0.84,0.149,y,station ? accent:Finish.charcoal)
            block(c,front+0.179,y-0.25,room*0.737,0.116,y-0.25,Finish.shutter)
            tier=1
            block(c,front+0.265,y-1.18,room*0.73,0.12,0.64,Finish.glass)
            block(c,front+0.235,y+0.16,0.89,0.087,0.047,Finish.beacon)
            for s:Float in [-1,1] {
                slab(c+s*room*0.39,(front+d)/2,0.085,0.134,d-front,station ? 0xf4d586:0xdddcd3)
                post(c+s*room*0.41,front+0.53,0,0.864,0.081,0xe0ab40,sides:5)
            }
            tier=0
        }
        if type == .works || (shed && edition == .district) {
            let delta=depth/Float(bays)
            for i in 0..<bays {
                let p=z-depth*0.5+delta*Float(i),q=p+delta
                let l=x-width*0.5+room+0.82,r=x+width*0.5-0.76
                quad([l,height,p],[l,height+1.35,q],[r,height+1.35,q],[r,height,p],Finish.seam)
                quad([l,height,q],[l,height+1.35,q],[r,height+1.35,q],[r,height,q],Finish.jade)
                for u in [l,r] {tri([u,height,p],[u,height,q],[u,height+1.35,q],Finish.pale)}
            }
        }else if large || !shed {
            panels([room*0.67,z-0.45],height+0.1,bays+1,rows:large ? 4:2)
        }
        if large || station {
            let x=dx,z=z-depth*0.326
            let h=station ? towerHeight+5.21:towerHeight+3.15
            block(x,z,h,room*1.1,3.63,h,station ? accent:Finish.louvers,top:Finish.roof)
            block(x,z+1.86,h-0.59,room*1.124,0.11,1.26,Finish.glass)
            post(x,z,h,h+2.34,0.124,Finish.steel,cap:Finish.beacon)
            glow(x,z,h+2.36)
        }
        datum=height
    }

    mutating func transport() {
        let large=edition == .regional
        switch type {
        case .port:
            let count=edition.choose(3,5,7)
            for j in 0..<count {
                let x=Float(j)*2.62-Float(count)*1.31
                for k in 0..<(1+(j+1)%3) {
                    let palette=[0x975038,0x39647a,0xaeaba2,0x928048]
                    block(x,-d*0.36,2.61*Float(k+1),2.49,d*0.895,2.55,palette[(j+k)%4])
                    tier=1
                    for i in -3...3 {block(x+Float(i)*0.32,d*0.088,2.61*Float(k+1),0.048,0.11,2.55,Finish.charcoal)}
                    tier=0
                }
            }
            let countC=large ? 2:1
            for i in 0..<countC {
                let z=4-Float(i)*12
                let hi:Float=large ? 18:13
                for sign:Float in [-1,1] {
                    let x=sign*w*0.794
                    block(x,z,hi,0.88,1.28,hi,0xd29842)
                    tube([x,hi-4,z],[x*0.61,hi,z],0.35,0.35,0xdcaa4f,sides:4)
                }
                block(0,z,hi+1.14,w*1.85,1.29,1.17,0xe5a745)
                block(3,z,hi,2.52,1.71,1.94,Finish.glass)
            }
            datum=13
        case .garage:motorCourt()
        case .station:metroHall(multi:edition != .local)
        case .airport:cityTerminal()
        case .taxiStand:taxiRank()
        default:break
        }
    }

    private mutating func taxiRank() {
        let count=edition.choose(2,3,5)
        let pitch=(2*w-1.6)/Float(count)
        let curb=d*0.16
        block(0,(curb-d)/2,0.15,2*w-0.42,d+curb,0.15,Finish.concrete,top:Finish.tile)
        slab(0,curb-0.29,0.17,2*w-0.57,0.28,0xe8b745)
        for i in 0..<count {
            let x=(Float(i)-Float(count-1)*0.5)*pitch
            let z = -d*0.46
            let width=pitch-0.12
            let back=V3(x,3.21,z-0.83)
            let delta=V3(width/2,0,0)
            tier=0
            block(x,z,2.91,width-0.42,0.11,2.73,Finish.guardGlass)
            for j in 0..<5 {
                func rib(_ k:Int)->V3 {
                    let t=Float(k)/5
                    return back+V3(0,0.87*t*t, t*(curb-z+0.74))
                }
                let a=rib(j),b=rib(j+1),drop=V3(0,0.16,0)
                quad(a-delta,a+delta,b+delta,b-delta,j==3 ? Finish.skylight:Finish.pearl)
                tier=1
                quad(a-delta-drop,b-delta-drop,b+delta-drop,a+delta-drop,j==3 ? Finish.skylight:Finish.cedar)
                for sign:Float in [-1,1] {
                    let offset=delta*sign
                    quad(a+offset,b+offset,b+offset-drop,a+offset-drop,Finish.alloy)
                }
                tier=0
            }
            block(x,curb-0.09,4.09,width,0.28,0.67,SignPaint.ochre.face)
            tier=1
            notice("TAXI",at:[x,3.76,curb+0.065],height:0.56,paint:.ochre)
            block(x,curb-0.09,3.43,width,0.29,0.06,Finish.beacon)
            glow(x,curb-0.46,3.29)
            for sign:Float in [-1,1] {
                let u=x+sign*(width/2-0.23)
                block(u,z,3.17,0.16,0.33,3.02,Finish.alloy)
                tube([u,2.14,z],[u,3.81,curb-0.82],0.096,0.079,Finish.white,sides:5)
                block(x+sign*1.08,z+0.52,0.54,0.15,0.54,0.39,Finish.steel)
            }
            tier=2
            for k in 0..<4 {
                block(x,z+0.31+Float(k)*0.14,0.628,3.04,0.126,0.092,Finish.cedar)
            }
            block(x,z+0.23,1.07,3.04,0.09,0.36,Finish.cedar)
            let sign=x-width/2+0.52
            block(sign,curb-1.05,2.32,0.68,0.38,2.17,Finish.graphite)
            block(sign,curb-0.84,2.22,0.59,0.06,0.62,SignPaint.ochre.face)
            notice(String(i+1),at:[sign,1.91,curb-0.79],height:0.47,paint:.ochre)
            block(sign,curb-0.84,1.53,0.52,0.06,0.59,Finish.display)
            for s:Float in [-1,1] {
                let u=x+width*0.262*s
                block(u,-d*0.81,0.65,width*0.48,d*0.24,0.51,Finish.concrete,top:Finish.planted)
                tree(u,-d*0.81,3.65,0.65)
            }
            for j in -3...3 {
                slab(x+Float(j)*0.59,curb+0.37,0.02,0.41,0.18,0xe8b745)
            }
            slab(x,curb+3.76,0.02,4.36,0.12,Finish.stripe)
            if i==0 {slab(x-pitch/2,curb+1.98,0.025,0.12,3.39,Finish.stripe)}
            slab(x+pitch/2,curb+1.98,0.025,0.12,3.39,Finish.stripe)
        }
        tier=0
        datum=4.09
    }
}
