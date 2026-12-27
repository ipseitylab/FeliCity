import Foundation
import simd

/// A 2,350 m quay uses seven identical operational bays. Repeated yard
/// blocks and cranes are resident once and submitted as instanced draws.
extension Exterior {
    mutating func oceanApron(overview:Bool) {
        let graphite=Finish.graphite
        block(0,0,0,2*w,2*d,25,Finish.concrete,top:Finish.asphalt)
        block(-w+17,0,0.11,22,2*d,0.14,Finish.concrete,top:graphite)
        block(w-122,0,0.04,39,2*d,0.12,0x68757b)
        for x:Float in [-w+17,w-122,w-23] {
            for side:Float in [-1,1] {
                slab(x+side*8,0,0.19,0.28,d*2,Finish.stripe)
            }
        }
        for i in 0..<7 {
            let z=Float(i-3)*2350/7
            slab(w-40,z,0.16,65,1.35,0xf2d38a)
            for j in 0..<6 {
                let band=z+Float(j)*48-120
                if overview {
                    for k in 0..<3 {
                        let x=Float(k)*210-w+193
                        let col=[0x9b4b36,0x286677,0x506f70,0x45668a][(j+k+i)%4]
                        block(x,band,12,185,28,12,col,top:0x7c939c)
                        for sign:Float in [-1,1] {
                            block(x+45,band+17.8*sign,18,5,2.7,18,0xd79638)
                        }
                        block(x+45,band,20,6.5,39,2.9,0xe6a242,soffit:true)
                    }
                    let head=V3(w-42,64,band)
                    for s:Float in [-1,1] {
                        tube([w-48,0,band+11*s],head,2.48,1.53,0xbc4432,sides:4)
                        tube([w-8,0,band+11*s],[w-13,42,band],1.94,1.38,0xda593b,sides:4)
                    }
                    tube([w-83,41,band],[w+52,41,band],2.73,2.24,0xd65436,sides:4)
                    tube(head,[w+48,42,band],0.55,0.27,Finish.alloy,sides:4)
                }else{
                    slab(w-79,band,0.094,144,8.4,0x475461)
                    for sign:Float in [-1,1] {
                        slab(w-81,band+4.24*sign,0.116,145,0.31,0xc9963d)
                        slab(-51,band+18*sign,0.118,624,0.49,0x92979a)
                    }
                    tier=1
                    for k in 0..<7 {slab(w-51-Float(k)*12,band,0.173,5.3,0.18,0xf1efdf)}
                    tier=0
                }
            }
            for x:Float in [-w+60,w-5] {
                for dir:Float in [-1,1] {
                    let level=dir*151+z
                    post(x,level,0,32,0.62,Finish.steel)
                    block(x,level,32,5.6,6,1.4,Finish.beacon,soffit:true)
                }
            }
            block(-w+56,z,10,29,117,10,Finish.seam,top:Finish.solar)
            for sign:Float in [-1,1] {
                block(-w+56,z+sign*66,4.87,30,8,4.87,Finish.shutter)
            }
        }
        // Remote operations centre with a glass sky lobby and service cores.
        for j in -1...1 {
            let x = -w+77,y:Float=j==0 ? 44:24,z=Float(j)*45
            block(x,z,y,33,42,y,Finish.curtain,top:Finish.roof)
            block(x-9,z,y+3,10,31,y+3,Finish.pearl)
            block(x+11,z,y+1,19,45,2,0x367685,soffit:true)
            for k in 1..<Int(y/4){block(x,z,Float(k)*4,33.6,42.8,0.41,Finish.alloy)}
        }
        for x:Float in [w-8,w-46] {slab(x,0,0.19,0.91,2*d,Finish.steel)}
        block(w-0.89,0,0.32,1.65,2*d,0.46,0xc18534)
        tier=2
        for i in 0..<196 {
            let z=Float(i)*12-d+5
            post(w-1,z,0.1,1.12,0.42,Finish.steel)
            block(w,z,0.04,1.26,3.7,4.65,Finish.rubber)
        }
    }

    /// The shorter trolley serves the transfer deck, the waterside trolley
    /// reaches across the beam. Both run on the same measured working axis.
    static func sts()->Exterior {
        var e=Exterior(componentSize:[144,29])
        let paint=0xc14f39
        for sign:Float in [-1,1] {
            let z=sign*10.7
            for x:Float in [-46,-8] {
                let at:Float=x < -10 ? -38:-14
                e.tube([x,0,z],[at,44,z],1.57,1.12,paint,sides:4)
                e.tube([x,2,z-5],[x,2,z+5],1.38,1.38,Finish.graphite,sides:5,cap:paint)
                e.tube([at,39,z],[at,44,z*0.23],1.02,1.17,paint,sides:5)
                e.tube([at,44,z],[-29,69,z*0.32],0.72,0.69,paint,sides:5)
                e.tier=1
                for offset in [-4,-1,1,4] {
                    e.tube([x-0.89,1,z+Float(offset)],[x+0.91,1,z+Float(offset)],0.94,0.94,Finish.rubber,sides:8,cap:Finish.alloy)
                }
                e.tier=0
            }
            e.block(-14,sign*3.3,43.8,147,1.5,2.53,paint,top:Finish.steel,soffit:true)
            e.tube([-46,7,z],[-14,38,z],0.47,0.53,paint,sides:4)
            e.tube([-8,7,z],[-38,38,z],0.47,0.53,paint,sides:4)
            for x:Float in [-83,21,52] {
                e.tube([-29,69,z*0.32],[x,44,z*0.32],0.132,0.138,Finish.steel,sides:4)
            }
            e.tier=1
            for j in 0..<14 {
                let x=Float(j)*10-82
                e.block(x,0,44.3,0.72,8.18,0.61,Finish.steel)
                e.tube([x,44.4,sign*4],[x,45.5,sign*4],0.081,0.081,Finish.alloy,sides:4)
            }
            e.tube([-84,45.5,sign*4],[57,45.5,sign*4],0.097,0.097,Finish.alloy,sides:4)
            e.tier=0
        }
        e.block(-71,0,49,19,12,5.31,Finish.seam,top:Finish.solar,soffit:true)
        e.block(-19,0,17.5,17,19,2.42,0x40505d,soffit:true)
        e.block(-46,7,42,4.3,4.7,42,Finish.louvers)
        e.block(-12,6,40,4.54,4.22,3.39,Finish.curtain,top:Finish.pearl,soffit:true)
        e.post(-29,0,68,70.12,0.64,Finish.beacon)
        return e
    }

    static func boxBlock(_ seed:Int)->Exterior {
        var e=Exterior(componentSize:[187,40])
        let colors=[0xb1553b,0x805247,0x225674,0x497b85,0x216256,0xbfa478,0xacb6bc,0x30566a]
        for i in 0..<14 {
            let x=Float(i)*13.08-85
            for j in 0..<5 {
                let k=seed+1113*i+97*j
                let z=Float(j)*5.33-10.66
                let n=2+Int(hashF(k)*4)
                let height=Float(n)*2.61
                let c=colors[abs(k)%colors.count]
                e.block(x,z,height,12.41,5.12,height,c,top:c)
                e.tier=1
                for side:Float in [-1,1] {
                    let tint=colors[(k+n+(side>0 ? 1:3))%colors.count]
                    e.slab(x,z+side*1.28,height+0.028,12.21,2.46,tint)
                }
                e.tier=2
                for k in 1...n {
                    for dir:Float in [-1,1] {
                        let x2=Float(k)*2.6
                        if i==0 || i==13 {e.block(x+6.24*dir,z,x2,0.14,5.23,0.138,0x676661)}
                        if j==0 || j==4 {e.block(x,z+dir*2.602,x2,12.4,0.163,0.12,0x535550)}
                    }
                }
                e.tier=0
            }
        }
        let x=Float(-58+seed*32)
        for s:Float in [-1,1] {
            e.block(x,s*18,22.61,6.3,1.86,22.61,0xde953d,soffit:true)
            e.block(x,s*18,2.62,16.5,1.95,2.61,Finish.steel)
        }
        e.block(x,0,23.81,7.8,39,2.71,0xe0a242,soffit:true)
        e.block(x,4,26.23,6.34,6.2,2.68,Finish.graphite)
        return e
    }
    static func transporter()->Exterior {
        var e=Exterior(componentSize:[15,3.22])
        e.block(0,0,1.64,14.54,3.31,1.09,0x137f86,top:Finish.graphite,soffit:true)
        e.block(0,0,0.84,13.86,2.79,0.49,0x27303a,soffit:true)
        e.tier=1
        for sign:Float in [-1,1] {
            let tire=0x26282b,steel=0x949591
            let side:Float=sign*1.68
            for k:Float in [-5.72,-3.72,3.72,5.72] {
                let p=V3(k,0.75,side)
                e.tube(p-[0,0,sign*0.52],p+[0,0,sign*0.082],0.739,0.739,tire,sides:16,cap:tire)
                e.block(k,side,1.61,1.62,0.31,0.129,0x344448)
                let hub=p+[0,0,sign*0.109]
                e.tube(p,hub,0.415,0.393,0x474e50,sides:16,cap:steel)
                e.tier=2
                e.tube(hub,hub+[0,0,sign*0.064],0.313,0.27,0x6c7676,sides:12,cap:0x384145)
                e.tube(hub,hub+[0,0,sign*0.114],0.169,0.134,steel,sides:12,cap:0x81817a)
                for n in 0..<8 {
                    let theta=Float(n)*Float.pi/4
                    let bolt=hub+[0.227*cos(theta),0.227*sin(theta),0.063*sign]
                    e.tube(bolt,bolt+[0,0,0.043*sign],0.031,0.03,steel,sides:5,cap:0xb2b5aa)
                }
                e.tier=1
            }
            e.block(0,side,1.48,5.27,0.15,0.91,0x194951)
            for j in -2...2 {
                let p=Float(j)*1.02
                e.block(p,side+sign*0.052,1.44,0.975,0.18,0.79,0x30787b)
                e.block(p,side+sign*0.141,1.26,0.48,0.04,0.089,0x203539)
                e.block(p,side+sign*0.143,0.89,0.813,0.041,0.075,0xf2bf55)
            }
            e.block(sign*7.2,0,1.57,0.33,2.93,0.31,0x25383c)
            e.block(sign*7.31,0,0.97,0.16,3.42,0.265,0x2f3438)
            for face:Float in [-1,1] {
                e.block(sign*7.382,1.12*face,1.5,0.052,0.373,0.153,Finish.beacon)
                e.block(sign*7.18,1.39*face,1.67,0.37,0.36,0.13,0xe19e43)
                e.post(sign*6.68,1.32*face,1.61,2,0.185,0x263f44)
                e.post(sign*6.68,1.32*face,2,2.094,0.17,0xe6b23e)
                for j in 0..<5 {
                    let z=face*(0.135+Float(j)*0.293)
                    let p=V3(sign*7.396,0.733,z)
                    let b=p+[0,0,0.153*face],v=V3(0,0.212,0.142*face)
                    e.quad(p,b,b+v,p+v,0xe8bb61)
                }
            }
        }
        return e
    }
    static func boxLoad()->Exterior {
        var e=Exterior(componentSize:[12.1,2.4])
        e.isoContainer(.zero,seed:631,metres:12.19,high:2.59,top:true,port:true,starboard:true,door:true,back:true,details:true)
        e.quad([-6.095,0,-1.219],[6.095,0,-1.219],[6.095,0,1.219],[-6.095,0,1.219],0x3c4548)
        return e
    }
    static func hoist()->Exterior {
        var e=Exterior(componentSize:[12.4,2.5])
        for x:Float in [-5.5,5.5] {for z:Float in [-1.1,1.1] {
            e.post(x,z,0,1,0.062,Finish.steel,sides:4)
        }}
        return e
    }
}
