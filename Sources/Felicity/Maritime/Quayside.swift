import Foundation
import simd

extension Exterior {
    init(wharf type:WharfKind) {
        self.init(componentSize:type.size)
        if type == .oceanTerminal {oceanApron(overview:true);return}
        let amber=0xe3a748,steel=Finish.steel,white=Finish.pearl
        if type == .netFarm {
            for x:Float in [-12,0,12] {for z:Float in [-6.44,6.44] {
                ring(x,z,0.12,5.7,0.62,0x263e43,sides:32)
                ring(x,z,0.84,5.36,0.12,0x68a9aa,sides:32)
                tier=1
                for j in 0..<12 {
                    let a=Float(j)*Float.pi/6
                    post(x+5.36*cos(a),z+5.36*sin(a),-0.4,0.9,0.077,j%3==0 ? 0xe39c42:steel,sides:4)
                }
                tier=0
            }}
            block(0,0,0.184,43,1.22,0.43,Finish.rubber,top:Finish.deck)
            for s:Float in [-1,1]{block(s*18.5,0,0.18,1.27,24.4,0.52,Finish.rubber,top:Finish.deck)}
            block(-19,1.34,2.35,3.47,3.29,2.23,0x57727c,top:Finish.solar)
            post(-20,1,2.2,4.53,0.09,white,cap:Finish.beacon)
            return
        }
        if type == .harborLight {
            post(0,0,-11,1.2,5.5,Finish.concrete,sides:24)
            for i in 0..<5 {
                let a=Float(i)
                tube([0,1+a*4,0],[0,5+a*4,0],3.68-a*0.34,3.34-a*0.34,i%2==0 ? white:0xb54128,sides:24)
            }
            post(0,0,20.7,21.39,3.19,Finish.steel,sides:24)
            post(0,0,21.39,25,1.67,Finish.glass,sides:24)
            tube([0,25,0],[0,26.9,0],2.53,0.26,0x3e474b,sides:24)
            post(0,0,26.8,28.4,0.1,Finish.steel)
            ring(0,0,22.34,2.99,0.12,Finish.alloy,sides:32)
            tier=1
            for i in 0..<12 {
                let a=Float(i)*Float.pi/6
                post(cos(a)*1.7,sin(a)*1.7,21.36,25,0.072,steel,sides:4)
                post(cos(a)*2.98,sin(a)*2.98,21.37,22.42,0.053,white,sides:4)
                post(cos(a)*1.72,sin(a)*1.72,22.8,23.5,0.14,Finish.beacon)
            }
            return
        }
        if type == .armourMole {
            block(0,0,0,2*w,d*0.76,10,Finish.concrete)
            for j in 0..<32 {
                let x=Float(j)*1.57-w+1.46
                for dir:Float in [-1,1] {
                    let a=hashF(j*345+Int(dir))*1.3,h=hashF(j*163+9)*1.6
                    let tip=V3(x,h,d*0.42*dir)
                    tube(tip,[x+cos(a)*2,-2,d*0.84*dir],1.17,1.44,0x737671,sides:5,cap:Finish.concrete)
                    tier=1
                    tube(tip+[0,-1.0,0],tip+[sin(a),0,dir*1.1],1.01,0.83,0x8e8c83,sides:5,cap:0x9a978a)
                    tier=0
                }
            }
            for dir:Float in [-1,1] {post(dir*(w-2.42),0,0,3.3,0.37,white,cap:Finish.beacon)}
            return
        }
        let walking=type == .publicPier || type == .fishingDock
        if type != .repairDock {
            block(0,0,0,2*w,2*d,type == .seaWall ? 14:1.52,Finish.concrete,top:walking ? Finish.deck:Finish.asphalt,soffit:!type.onLand)
        }
        if !type.onLand {
            for sign:Float in [-1,1] {
                let n=max(3,Int(w/3.9))
                for j in 0...n {
                    let x=(w-0.92)*(Float(j)*2/Float(n)-1)
                    post(x,(d-0.91)*sign,-14,-0.8,0.55,Finish.concrete)
                    tier=1
                    if type != .repairDock {
                        post(x,(d-0.71)*sign,0,0.59,0.19,0x363d3d)
                        post(x,(d-0.71)*sign,0.47,0.66,0.31,0xb28c48)
                        block(x,sign*d,0.04,1.29,0.46,1.82,Finish.rubber)
                    }
                    tier=0
                }
                if type != .repairDock {
                    slab(0,(d-0.31)*sign,0.034,w*2,0.4,amber)
                    if type == .publicPier || type == .seaWall {
                        tube([-w,1.08,(d-0.3)*sign],[w,1.08,(d-0.3)*sign],0.074,0.074,Finish.steel)
                        for j in 0...n*2 {post((w-0.12)*(Float(j)/Float(n)-1),(d-0.3)*sign,0,1.1,0.051,white,sides:4)}
                    }
                }
            }
        }
        switch type {
        case .boxBerth:
            for j in 0..<6 {
                for i in -4...4 where (i+2*j)%5 != 0 {
                    let x=Float(j)*6.48-w+5,z=Float(i)*2.72
                    for k in 0..<(1+abs(i+2*j)%3){seaBox(x,z,Float(k)*2.615,seed:157*j+53*i+11*k)}
                }
            }
            containerCrane(x:w-12,reach:44,span:d*0.66,height:24,paint:0xb64e30)
            for sign:Float in [-1,1] {slab(w-14,sign*d*0.66,0.09,28,0.39,steel)}
        case .railGantry:
            for side:Float in [-1,1] {
                for j in 0..<8 {
                    seaBox(w-6.5*Float(j)-6,side*6.9,0.05,seed:43*j+Int(side))
                }
                slab(0,d*0.81*side,0.08,2*w,0.45,steel)
            }
            containerCrane(x:0,reach:28,span:d*0.78,height:12,paint:0xdc9325,rotated:true)
        case .bulkBerth:
            for j in -1...1 {
                let z=Float(j)*8.65
                post(-w+8,z,0,19.1,4.04,Finish.alloy,sides:20,cap:Finish.roof)
                tube([-w+8,19.1,z],[-w+8,21.1,z],4.14,0.35,Finish.steel,sides:20)
                tier=1
                for r in 1...5 {ring(-w+8,z,Float(r)*3,4.034,0.119,0xb5b5b2,sides:22)}
                tier=0
            }
            post(9,0,0,12,1.81,0x448a97)
            tube([-w+12,18,0],[10,12,0],1.218,1.07,Finish.steel,sides:6)
            tube([9,12,0],[w+14,17,0],1.44,1.09,0x4a8190,sides:6)
            tube([w+14,17,0],[w+14,6,0],0.83,0.67,Finish.graphite)
        case .autoRamp:
            for y in -3...3 {
                let z=Float(y)*3.48
                slab(0,z+1.59,0.047,w*1.87,0.093,Finish.stripe)
                for i in 0..<5 where abs(y+i)%4 != 0 {
                    let x=Float(i)*5.8-26
                    let tint=[0xd4d7d6,0x436577,0x58606b,0x45494d][abs(y+i)%4]
                    block(x,z,0.92,4.67,1.94,0.68,tint)
                    block(x-0.18,z,1.54,2.42,1.77,0.64,0x304858,top:tint)
                    tier=2
                    for a:Float in [-1,1]{for b:Float in [-1,1]{
                        tube([x+a*1.51,0.33,z+b*0.85],[x+a*1.51,0.33,z+b],0.33,0.33,Finish.rubber,sides:7,cap:Finish.graphite)
                    }}
                    tier=0
                }
            }
            for dir:Float in [-1,1]{block(w-8,dir*6.96,6.89,2.4,1.7,7,amber)}
            block(w-8,0,7,2.6,15.7,1.32,Finish.steel,soffit:true)
            for j in 0..<12 {slab(w-14.1,Float(j)*1.25-6.74,0.055,4.43,0.48,Finish.stripe)}
        case .coldStore:
            block(0,0,9.1,w*1.97,d*1.94,9.15,Finish.seam,top:Finish.roof)
            for i in -2...2 {
                let x=Float(i)*6.08
                block(x,0,9.26,4.2,d*1.62,0.23,Finish.solar)
                block(x,d*0.986,4.6,4.14,0.43,4.56,Finish.shutter)
                block(x,d*0.981,4.83,4.57,0.84,0.33,0x345c68)
            }
        case .repairDock:
            for sign:Float in [-1,1] {
                block(0,sign*(d-3.04),0.28,2*w,6.1,14,Finish.concrete,top:Finish.slate)
                for j in -6...6 {slab(Float(j)*6,sign*(d-4.68),0.32,3.62,0.54,amber)}
            }
            block(-w+4,0,0.2,8,2*d,14,Finish.concrete)
            containerCrane(x:14,reach:22,span:d-3.3,height:18,paint:0x447b82)
        case .publicPier,.fishingDock:
            let fish=type == .fishingDock
            for i in -1...1 {for sign:Float in [-1,1] {
                let x=Float(i)*5-6
                post(x,d*sign*0.55,0,3.3,0.133,Finish.alloy)
                tier=1
                if fish {
                    block(x+1,sign,1,1.65,1.48,1,0x3c807d,top:Finish.alloy)
                    block(x+1.08,sign,1.66,1.42,1.35,0.62,0xdb842e,top:Finish.pearl)
                }else {block(x,sign*1.21,0.51,2.8,0.55,0.34,Finish.cedar)}
                tier=0
            }}
            block(-6,0,3.6,13.5,d*1.47,0.38,Finish.white,top:fish ? Finish.solar:Finish.graphite,soffit:true)
        default:break
        }
        tier=1
        if !type.onLand {
            for sign:Float in [-1,1] {
                let z=(d-1.05)*sign
                post(w-2,z,0,4.28,0.084,steel)
                block(w-2,z,4.67,0.33,0.36,0.51,Finish.beacon)
            }
        }
    }

    mutating func containerCrane(x:Float,reach:Float,span:Float,height h:Float,paint:Int,rotated:Bool=false) {
        func p(_ i:Float,_ z:Float,_ y:Float)->V3{rotated ? V3(z,y,i):V3(x+i,y,z)}
        let steel=Finish.steel
        for dir:Float in [-1,1]{
            for k:Float in [-1,1] {
                tube(p(k*5,dir*span,0),p(k*3,dir*span,h),0.87,0.56,paint,sides:5,cap:paint)
                tube(p(k*6,dir*span,0.9),p(k*3,dir*span,0.9),1.04,1.04,steel,sides:5)
            }
            tube(p(-6,dir*span,h*0.57),p(6,dir*span,h*0.57),0.44,0.44,paint,sides:4)
            tube(p(-9,dir*1.28,h),p(reach,dir*1.28,h),0.92,0.74,paint,sides:4,cap:steel)
            tube(p(0,dir*span,h),p(0,dir*1.38,h+9),0.42,0.31,paint,sides:5)
            tube(p(0,dir*1.38,h+9),p(reach-1,dir*1.38,h),0.082,0.081,steel,sides:4)
            tube(p(0,dir*1.38,h+9),p(-9,dir*1.38,h),0.082,0.081,steel,sides:4)
            tube(p(6,dir*1.28,h),p(6,dir*1.28,h-5.8),0.056,0.056,steel,sides:4)
        }
        tube(p(0,-span,h),p(0,span,h),1.09,1.09,paint,sides:5)
        let position=p(6,0,h-5.84)
        block(position.x,position.z,position.y,rotated ? 6.4:2.9,rotated ? 2.9:6.4,0.66,0xd19e3e,soffit:true)
        let cab=p(-1,3.1,h-0.26)
        block(cab.x,cab.z,cab.y,2.6,2.78,2.19,0x304858,top:Finish.pearl,soffit:true)
    }
}
