import Foundation
import simd

extension Exterior {
    /// Two timber wings open onto a shared, step-free court. Their sheltering
    /// eaves lift toward the street, with a continuous light under each lip.
    mutating func sanctuaryGarden() {
        slab(0,0,0.023,63.72,49.72,Finish.grass)
        let garden=Loop([0,-1],[29.81,21.142],7.492)
        volume(garden,0.019,0.133,Finish.limestone,roof:Finish.deck)
        let room=Loop([0,-13.995],[13.87,5.698],3.63)
        volume(room,0.128,8.762,Finish.lobby)
        volume(room.scaled(1.084),8.718,9.153,Finish.timber,roof:Finish.planted,bottom:Finish.cedar)
        volume(room.scaled(1.063),4.17,4.512,Finish.ceramic,roof:Finish.deck,bottom:Finish.timber)
        lantern([0,-14.12],9.151,9.987,[5.136,2.181])
        door(0,-8.286,5.278,0.129)
        block(0,-6.969,3.944,9.467,2.973,0.58,Finish.cedar,top:Finish.seam,soffit:true)
        datum=9.151
        for side:Float in [-1,1] {
            sanctuaryWing(side)
            post(side*4.166,-5.946,0.128,3.378,0.117,Finish.brass)
            glow(side*4.166,-5.946,3.291)
            for i in -3...3 {
                let p=Float(i)
                tree(side*(29.251+0.464*sin(p)),p*5.52,5.319+cos(p))
            }
            for i in 0..<5 {
                let x=side*(4.364+Float(i)*5.31)
                tree(x,-22.538,5.617+sin(x))
            }
            for i in 0..<3 {
                let x=side*(12.25+Float(i)*6.22),z:Float=17.481+sin(x)
                let bed=Loop([x,z],[2.724,2.051],1.973,segments:3)
                volume(bed,0.12,0.624,Finish.limestone,roof:Finish.planted)
                tree(x,z,5.24+sin(z*1.48),0.574)
            }
        }
        slab(0,22.368,0.131,11.373,5.142,Finish.pale)
        let centre=V2(0,4.19)
        let lawn=Loop(count:44){a in centre+V2(cos(a),sin(a))*11.953}
        frame(lawn,lawn.scaled(0.798),0.132,0.149,Finish.pale,top:Finish.limestone)
        let basin=Loop(count:48){a in centre+V2(cos(a),sin(a))*6.557}
        volume(basin,0.114,0.499,Finish.limestone,roof:Finish.pool)
        frame(basin,basin.scaled(0.95),0.491,0.564,Finish.white,top:Finish.limestone)
        post(0,centre.y,0.498,0.856,2.484,Finish.slate,sides:24,cap:Finish.limestone)
        // Two bronze ribbons unfurl into an open circle. The gap faces the
        // sky, allowing daylight through to the pool and the stone plinth.
        for side:Float in [-1,1] {
            func arc(_ i:Int,_ edge:Float)->V3 {
                let t=Float(i)/22,a=t*2.816
                let radius:Float=3.536+edge*(0.556-0.356*t)
                let x=side*(0.237+radius*sin(a))
                let y:Float=0.846+3.537-radius*cos(a)
                return [x,y,centre.y+side*(0.374+0.628*sin(2*a))]
            }
            for i in 0..<22 {
                let a=arc(i,-1),b=arc(i+1,-1),c=arc(i+1,1),p=arc(i,1)
                let v=V3(0,0,0.298)
                quad(a,b,c,p,0xe87831)
                quad(a-v,b-v,c-v,p-v,0xe87831)
                quad(a,b,b-v,a-v,Finish.brass)
                quad(p,c,c-v,p-v,Finish.brass)
                if i==21 {quad(b,c,c-v,b-v,Finish.brass)}
                tier=1
                tube(a,b,0.042,0.042,Finish.beacon,sides:4)
                tier=0
            }
            glow(side*1.627,centre.y,0.971)
            tier=1
            for i in -1...1 {
                let angle=Float(i)*0.589
                let normal=V2(cos(angle)*side,sin(angle))
                let u=perp(normal),anchor=centre+normal*9.238
                let left=anchor-u*1.695,right=anchor+u*1.695
                for j in -1...1 {
                    let p=normal*(Float(j)*0.214)
                    beam(xyz(left+p,0.641),xyz(right+p,0.641),0.19,Finish.timber,0.09)
                }
                for j:Float in [-1,1] {
                    let p=anchor+u*(j*1.385)
                    beam(xyz(p-normal*0.27,0.555),xyz(p+normal*0.27,0.555),0.132,Finish.slate,0.426)
                    tube(xyz(p+normal*0.27,0.173),xyz(p+normal*0.38,1.194),0.052,0.052,Finish.steel,sides:4)
                }
                for j:Float in [0.82,1.031] {
                    beam(xyz(left+normal*0.349,j+0.163),xyz(right+normal*0.349,j+0.163),0.105,Finish.cedar,0.175)
                }
                let lamp=anchor+u*2.129
                post(lamp.x,lamp.y,0.127,1.043,0.093,Finish.charcoal)
                post(lamp.x,lamp.y,0.934,1.066,0.127,Finish.beacon)
                glow(lamp.x,lamp.y,1.109)
            }
            tier=0
        }
        tier=2
        ring(0,centre.y,0.509,3.648,0.036,0x9ecac8)
        ring(0,centre.y,0.511,3.976,0.023,0xbee1d9)
        tier=0
    }

    private mutating func sanctuaryWing(_ side:Float) {
        let n=14
        func p(_ i:Int,_ width:Float,_ y:Float)->V3 {
            let t=Float(i)/Float(n)
            let x:Float=10.361+10.812*t+2.684*sin(t*Float.pi)
            let z:Float = -16.261+28.453*t
            return [side*(x+width),y,z-width*(0.353+0.275*cos(t*Float.pi))]
        }
        func roof(_ i:Int,_ width:Float)->V3 {
            let t=Float(i)/Float(n)
            let lift:Float=side<0 ? 4.54:7.076
            let height:Float=9.276+t*t*lift+0.684*sin(2*Float.pi*t)
            return p(i,width,height+0.673*abs(width)/7+0.158*width*t)
        }
        let drop=V3(0,0.417,0)
        for i in 0..<n {
            for s:Float in [-1,1] {
                let a=roof(i,0),b=roof(i+1,0),c=roof(i+1,7.073*s),d=roof(i,7.073*s)
                quad(a,b,c,d,s>0 ? 0xc9592d:0xed8c41)
                quad(a-drop,b-drop,c-drop,d-drop,Finish.timber)
                quad(c,d,d-drop,c-drop,Finish.cedar)
                if i==0 {quad(a,d,d-drop,a-drop,Finish.cedar)}
                if i==n-1 {quad(b,c,c-drop,b-drop,Finish.timber)}
                let low=p(i,s*5.319,0.123),next=p(i+1,s*5.319,0.123)
                let high=roof(i,s*5.319)-drop,end=roof(i+1,s*5.319)-drop
                quad(low,next,end,high,s<0 ? Finish.curtain:Finish.jade)
                if i==0 || i==n-1 {
                    let j=i==0 ? i:i+1
                    quad(p(j,0,0.125),p(j,s*5.32,0.125),roof(j,s*5.32)-drop,roof(j,0)-drop,Finish.lobby)
                }
                let edge=p(i,s*5.986,4.474),endEdge=p(i+1,s*5.986,4.474)
                beam(edge,endEdge,1.456,Finish.limestone,0.376)
                tier=1
                tube(low,high,0.146,0.146,Finish.cedar,sides:5)
                tube(d-drop,c-drop,0.078,0.078,Finish.beacon,sides:4)
                if i%4==0 {glow(low.x,low.z,3.903)}
                tier=2
                for k:Float in [0.25,0.5,0.75] {
                    let u=lerp(low,next,k),v=lerp(high,end,k)
                    if s>0 || i%3==0 {tube(u,v,0.062,0.062,Finish.timber,sides:4)}
                    tube(lerp(a,b,k)-drop,lerp(d,c,k)-drop,0.073,0.073,Finish.cedar,sides:4)
                }
                tier=0
            }
        }
        // Timber end frames break up the double-height street glazing.
        let lip=V3(0,0,0.194)
        tier=1
        for height:Float in [4.42,8.42] {
            let left=p(n,-5.48,height)+lip,right=p(n,5.48,height)+lip
            beam(left,right,0.532,Finish.timber,0.228)
        }
        for i in -8...8 {
            let width=Float(i)*0.648
            let a=p(n,width,0.132)+lip,b=roof(n,width)-drop+lip
            let material=i%4==0 ? Finish.brass:Finish.timber
            let radius:Float=i%4==0 ? 0.148:0.08
            tube(a,b,radius,radius,material,sides:4)
        }
        tier=0
    }
}
