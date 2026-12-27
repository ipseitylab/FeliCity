import Foundation
import simd

extension Exterior {
    /// The roof is an analytical surface. Its skin, ribs, standing seams and
    /// structural trees all sample the same ruled sections along the line.
    private static func sweep(_ x:Float,_ u:Float)->V3 {
        let wing=smooth((87-abs(x))/43)
        let z=u*(11.06+wing*17.16)
        let crown=7.73+wing*9.56+1.11*cos(x*0.054)
        let y=crown+(1-u*u)*(1.23+wing*2.12)+wing*1.23*pow(abs(u),6)
        return V3(x,y,z)
    }
    private mutating func shell() {
        let nx=48,nz=16
        let delta=V3(0,0.53,0)
        func point(_ i:Int,_ j:Int)->V3 {Self.sweep(Float(i)*4.6,Float(j)*0.125)}
        for i in -nx/2..<nx/2 {
            for j in -nz/2..<nz/2 {
                let a=point(i,j),b=point(i+1,j),c=point(i+1,j+1),d=point(i,j+1)
                let lane=j<0 ? -1-j:j
                let centre=abs(Float(i)+0.5)
                let strip=lane==2 || (lane==5 && centre<10) || (lane==0 && centre<7)
                let rim=lane==7
                tier=0
                quad(a,b,c,d,strip ? Finish.skylight:rim ? Finish.ceramic:Finish.pearl)
                if i == -nx/2 {quad(a,a-delta,d-delta,d,Finish.white)}
                if i == nx/2-1 {quad(b,c,c-delta,b-delta,Finish.white)}
                if j == -nz/2 {quad(a,b,b-delta,a-delta,Finish.white)}
                if j == nz/2-1 {quad(d,d-delta,c-delta,c,Finish.white)}
                tier=1
                quad(d-delta,c-delta,b-delta,a-delta,strip ? Finish.skylight:Finish.pale)
                tier=2
                if j%2==0 || strip {beam(a+[0,0.084,0],b+[0,0.084,0],0.149,Finish.alloy,0.092)}
                if strip {beam(a+[0,0.09,0],d+[0,0.09,0],0.11,Finish.alloy,0.064)}
                tier=1
                if i%3==0 {
                    beam(a-delta,d-delta,0.29,Finish.steel,0.295)
                    if j%4==0 {beam(a-delta,b-delta,0.125,Finish.charcoal,0.16)}
                }
                if rim && abs(i)<13 {
                    let p=j<0 ? a:d,q=j<0 ? b:c
                    let z=V3(0,0.404,0)
                    beam(p-z,q-z,0.13,Finish.beacon,0.065)
                }
            }
        }
    }
    private mutating func expressLounge(_ side:Float,_ low:Float,metro:Bool) {
        let z=side*18.54
        tier=0
        let hall=Loop([0,z],[45.3,6.08],4.42,segments:7)
        volume(hall,low,13.88,Finish.curtain,roof:Finish.roof)
        volume(hall.scaled(1.005),low,low+0.77,Finish.concrete)
        volume(hall.scaled(1.009),5.47,6.13,Finish.ceramic)
        volume(hall.scaled(1.005),13.1,13.98,Finish.louvers)
        fins(hall,from:low+0.4,to:13.66,spacing:2.6,width:0.128,depth:0.26,material:Finish.steel)
        let f=side*24.62
        tier=1
        for i in -5...5 {
            let x=Float(i)*7.38
            let postBase=V3(x,low,f+side*1.58)
            let y=Self.sweep(x,0.933*side)
            tube(postBase,y,0.365,0.226,Finish.white)
            for k:Float in [-1,1] {
                let q=Self.sweep(x+3.58*k,0.91*side)
                tube(lerp(postBase,y,0.66),q,0.216,0.157,Finish.white)
            }
        }
        for i in stride(from:low+3.9,through:13.1,by:3.38) {
            block(0,f+side*0.051,i,82,0.16,0.085,Finish.alloy)
        }
        // Close the clerestory up to the curved roof. The outer forks
        // carry the overhang, leaving the approach to every gate clear.
        for i in -9..<9 {
            let x=Float(i)*4.6
            let a=Self.sweep(x,f/28.22)-V3(0,0.5,0)
            let b=Self.sweep(x+4.6,f/28.22)-V3(0,0.5,0)
            quad([a.x,13.92,f],[b.x,13.92,f],b,a,Finish.glass)
            block(x,f,a.y,0.16,0.29,a.y-13.91,Finish.alloy)
        }
        let top=low+5.53
        for sign:Float in [-1,1] {
            block(sign*9.4,f+side*1.06,9.48,0.37,2.17,1.45,Finish.steel)
        }
        block(0,f+side*2.29,10.46,25.61,0.68,3.26,SignPaint.marine.face)
        notice("HIGH SPEED RAIL",at:[0,8.83,f+side*2.652],axis:[side,0],height:2.62,paint:.marine,width:24.4)
        if metro {
            block(side*16.1,f+side*2.29,10.46,6.22,0.68,3.26,SignPaint.jade.face)
            notice("METRO",at:[side*16.1,8.83,f+side*2.652],axis:[side,0],height:2.54,paint:.jade,width:5.4)
        }
        block(0,f+side*1.84,top,62,4.3,0.42,Finish.alloy,top:Finish.skylight,soffit:true)
        block(0,f+side*4.01,top-0.23,61.58,0.087,0.089,Finish.beacon)
        for j in -4..<4 {
            let x=(Float(j)+0.5)*7.38
            block(x,f+side*0.076,low+3.62,5.66,0.24,3.62,Finish.glass)
            for k:Float in [-1,0,1]{block(x+k*2.81,f+side*0.24,low+3.62,0.136,0.1,3.64,Finish.alloy)}
            block(x,f+side*0.168,low+4.27,5.05,0.15,0.59,0x27555f)
            if j%2==0 {glow(x,f+side*3.2,top-0.45)}
            notice("GATE "+String(j+5),at:[x,low+3.975,f+side*0.263],axis:[side,0],height:0.36)
            tier=2
            for k:Float in [-1,1]{block(x+k*0.15,f+side*0.28,low+1.87,0.071,0.142,0.93,Finish.steel)}
            tier=1
        }
        // Deep vertical mullions cast individual shadows across the glass.
        tier=2
        for i in -15...15 {
            let x=Float(i)*2.43
            let p=V3(x,6.3,f+side*0.21)
            let q=V3(x+side*1.16,13.8,f+side*0.52)
            tube(p,q,0.107,0.107,Finish.alloy,sides:5)
        }
        tier=1
        for k:Float in [-1,1] {
            if metro && k==side {
                railTransferWing(side,low)
                continue
            }
            let x=41.3*k
            let plot=Loop([x,side*28.02],[10.4,1.46],1.41)
            volume(plot,low,low+0.76,Finish.concrete,roof:Finish.planted)
            for j:Float in [-1,0,1]{tree(x+6.16*j,side*28.02,5.31+0.81*j*k,low+0.66)}
        }
    }
    /// Each public face gets a metro vestibule linked into the lounge.
    /// The street floor follows the forecourt, including on a viaduct.
    private mutating func railTransferWing(_ side:Float,_ base:Float) {
        let x=side*49.4,z=side*19.54
        let wing=Loop([x,z],[9.54,5.43],2.86,segments:5)
        let h=base+7.41
        tier=0
        volume(wing,base,h-0.36,Finish.jade)
        loft(wing.scaled(1.04),h-0.36,wing.scaled(1.14),h+0.19,Finish.pearl,top:Finish.skylight,bottom:Finish.cedar)
        frame(wing.scaled(1.14),wing.scaled(0.78),h+0.19,h+0.32,Finish.alloy,top:Finish.pearl)
        fins(wing,from:base+0.13,to:h-0.36,spacing:1.62,depth:0.14,material:Finish.steel)
        tier=1
        passengerGate(.metro,x:x,z:side*24.97,base:base,width:12.67,depth:4.21,side:side)
        for i in -8...8 {
            block(x+Float(i)*0.78,z,h+0.29,0.097,8.38,0.1,Finish.alloy)
        }
        for sign:Float in [-1,1] {
            let c=x+sign*2.96
            slab(c,side*27.82,base+0.024,0.32,4.92,0xd4b273)
            slab(c,side*30.27,base+0.048,0.53,0.53,0xe8bc66)
            for j in 0..<3 {
                let u=x+sign*(7.36+Float(j)*0.68)
                post(u,side*29.7,base,base+0.86,0.105,Finish.steel,sides:6,cap:Finish.beacon)
            }
        }
        // The outermost tactile paving on the public walk is 2.5 bays
        // from the centre. Turn both branches back to that landing.
        let landing:Float=2.5*7.38
        let end=abs(x)+2.96
        slab(side*(landing+end)/2,side*30.27,base+0.031,end-landing,0.32,0xd4b273)
        slab(side*landing,side*30.6,base+0.027,0.32,0.66,0xd4b273)
        slab(side*landing,side*30.27,base+0.048,0.53,0.53,0xe8bc66)
        block(side*35,side*28.76,base+3.83,1.88,0.5,3.83,SignPaint.jade.face)
        notice("METRO",at:[side*35,base+3.14,side*29.03],axis:[side,0],height:0.74,paint:.jade)
        // A faceted arrow points outwards on both sides of the building.
        let p=V3(side*35,base+2.19,side*29.04)
        let right=V3(side,0,0),up=V3(0,1,0)
        for sign:Float in [-1,1] {
            let v=up*sign
            quad(p+right*0.55,p+v*0.55,p-right*0.31+v*0.55,p+right*0.24,Finish.beacon)
        }
        glow(x,side*28.4,base+3.6)
    }
    private mutating func expressPlatform(_ sign:Float,_ base:Float) {
        let z=sign*7.43
        tier=0
        block(0,z,1.175,220,6.04,1.42,Finish.concrete,top:Finish.tile,soffit:true)
        if base < -3 {
            for j in -6...6 {
                let x=Float(j)*16.2
                block(x,sign*8.12,-0.16,2.74,3.36,2.33,Finish.concrete)
                block(x,sign*8.12,-1,1.52,1.64,abs(base)-0.76,Finish.concrete)
            }
        }
        tier=1
        slab(0,sign*4.8,1.188,219.68,0.19,0xe3b546)
        slab(0,sign*5.32,1.19,219.68,0.16,Finish.white)
        for j in -8...8 {
            let x=Float(j)*12.95
            let stem=V3(x,1.17,sign*8.63)
            let p=Self.sweep(x,sign*8.63/Self.sweep(x,1).z)
            let v=V3(x,min(p.y-0.32,abs(x)<45 ? 6.66:15.68),sign*8.63)
            tube(stem,v,0.216,0.16,Finish.steel)
            if abs(x)>45 {
                tube(lerp(stem,v,0.63),v-V3(0,0,sign*2.84),0.119,0.12,Finish.white)
            }
            if j%2==0 {glow(x,sign*7.14,5.54)}
            tier=2
            if j%2==1 || j%2 == -1 {
                block(x,z,4.66,2.38,0.142,0.86,0x124961)
                for k:Float in [-1,1] {
                    notice(sign>0 ? "01  HSR":"02  HSR",at:[x,4.23,z+0.088*k],axis:[k,0],height:0.31)
                    let y=min(p.y-0.31,abs(x)<45 ? 6.39:16.2)
                    block(x+0.81*k,z,y,0.045,0.06,y-4.65,Finish.steel)
                }
                block(x-2.2,z,1.68,3.27,0.59,0.119,Finish.timber)
                for d:Float in [-1,1]{block(x-2.2+d,z,1.57,0.144,0.59,0.39,Finish.steel)}
            }
            block(x,sign*10.42,2.27,0.081,0.12,1.1,Finish.steel)
            tier=1
        }
        for y:Float in [1.55,1.89,2.27]{block(0,sign*10.42,y,219.8,0.081,0.077,Finish.alloy)}
    }
    mutating func intercityHall(raised:Bool,metro:Bool) {
        let low:Float=raised ? -10.48:-0.55
        tier=0
        block(0,0,low,126,61.88,2.13,Finish.concrete,top:Finish.tile)
        // An open gallery bridges the tracks above the pantograph envelope.
        block(0,0,6.97,82.2,26.2,0.79,Finish.ceramic,soffit:true)
        block(0,0,13.77,81.93,25,6.82,Finish.curtain,top:Finish.roof)
        for side:Float in [-1,1] {
            expressPlatform(side,low)
            expressLounge(side,low,metro:metro)
            tier=1
            for j in -5...5 {
                block(side*41.01,Float(j)*2.1,13.76,0.15,0.137,6.82,Finish.steel)
            }
            for k:Float in [-1,1] {
                let x=k*28,z=side*8.38
                block(x,z,6.4,6.18,2.94,5.24,Finish.jade)
                for s:Float in [-1,1]{block(x+s*3,z,6.44,0.21,3.05,5.28,Finish.ceramic)}
            }
        }
        shell()
        tier=0
    }
}
