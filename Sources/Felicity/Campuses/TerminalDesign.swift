import Foundation
import simd

extension Exterior {
    mutating func airTerminal(_ pier:Bool) {
        let y:Float=pier ? 8.02:14.85
        let z = -d*0.113
        let eave=d*(pier ? 0.68:0.61)+z
        let base=Loop([0,z],[w*0.91,eave-z],3.87,segments:8)
        volume(base,0,y,Finish.curtain,roof:Finish.roof)
        volume(base.scaled(1.008),0,0.53,Finish.steel)
        volume(base.scaled(1.005),y*0.48,y*0.5,Finish.pearl)
        fins(base,from:0.55,to:y-0.06,spacing:1.99,depth:0.216,material:Finish.steel)
        func canopy(_ i:Int,_ j:Int)->V3 {
            let u=Float(i)/24,v=Float(j)/6
            let front=0.868-0.047*cos(u*Float.pi*1.42)
            let ripple:Float=pier ? 0.72:1.87
            let rise=3.22*pow(abs(v),3.19)+(1-cos(u*Float.pi*3.8))*ripple
            let span=v<0 ? min(front,0.878):front
            return [u*w*0.987,y+0.93+rise,z+d*span*v]
        }
        let section=V3(0,0.55,0)
        for i in -24..<24 {
            for j in -6..<6 {
                let a=canopy(i,j),b=canopy(i+1,j),c=canopy(i+1,j+1),e=canopy(i,j+1)
                let light=(abs(i+3)%12<2 || j==0) && abs(j)<5
                tier=0
                quad(a,b,c,e,light ? Finish.skylight:Finish.pearl)
                quad(e-section,c-section,b-section,a-section,light ? Finish.skylight:Finish.cedar)
                if j == -6 {quad(a-section,b-section,b,a,Finish.ceramic)}
                if j==5 {quad(e-section,c-section,c,e,Finish.ceramic)}
                if i == -24 {quad(a-section,e-section,e,a,Finish.ceramic)}
                if i==23 {quad(b-section,c-section,c,b,Finish.ceramic)}
                tier=1
                if i%4==0 {beam(a-section,e-section,0.23,Finish.white,0.26)}
                if j==5 {beam(e-[0,0.37,0],c-[0,0.37,0],0.167,Finish.beacon,0.083)}
            }
        }
        for k in -5...5 {
            let x=Float(k)*w*0.16
            for sign:Float in [-1,1] {
                let a=V3(x,0.057,z+sign*d*(pier ? 0.738:0.677))
                let mid=a+V3(0,y*0.721,0)
                tube(a,mid,0.32,0.217,Finish.pearl)
                for v in [-1,1] {
                    let p=canopy(k*4+v*2,Int(sign)*5)
                    tube(mid,p,0.239,0.125,Finish.ceramic)
                }
            }
        }
        tier=0
        if pier {
            for j in -2...2 {
                let x=Float(j)*11.2
                block(x,-d*0.80,6.04,4.12,d*0.32,3.04,Finish.jade,top:Finish.white,soffit:true)
                post(x,-d*0.853,0,3.05,0.45,Finish.alloy)
                block(x,-d*0.966,5.65,3.86,0.18,2.38,Finish.graphite)
                block(x,eave+0.11,6.72,3.52,0.32,1.74,0x15384a)
                notice("A0\(j+3)",at:[x,5.83,eave+0.286],height:0.81)
            }
        }else{
            let curb=d*0.847
            slab(0,curb,0.097,2*w-1.63,6.52,Finish.asphalt)
            slab(0,(eave+curb-3.26)/2,0.063,2*w-1.63,curb-3.26-eave,Finish.tile)
            for j in -13...13 {slab(Float(j)*3.23,curb,0.12,1.63,0.113,Finish.stripe)}
            for j in -2...2 {
                let x=Float(j)*14.64
                if abs(j)==2 {
                    passengerGate(j<0 ? .metro:.arrivals,x:x,z:eave,base:0.06,width:11.76,depth:5.66)
                }else{
                    block(x,eave+0.558,4.86,11.49,1.37,4.86,Finish.jade)
                    door(x,eave+1.24,6.82)
                    awning(x,eave+1.24,4.98,12.76,4.51,Finish.white)
                    block(x,eave+5.66,5.71,5.36,0.33,1.11,0x123444)
                    notice("GATE 0\(j+2)",at:[x,5.17,eave+5.838],height:0.568)
                }
                slab(x,(eave+curb-3.26)/2,0.081,0.32,curb-3.26-eave,0xd4b273)
                for q in -3...3 {slab(x+Float(q)*0.64,curb,0.137,0.37,5.76,Finish.stripe)}
            }
            block(0,eave+3.05,12.6,19.29,0.72,2.86,0x153947)
            notice("DEPARTURES",at:[0,11.17,eave+3.427],height:1.645)
            for i:Float in [-1,1]{block(i*6.77,eave+1.67,11.44,0.117,3.28,0.219,Finish.alloy)}
        }
        datum=y+0.69
    }
    mutating func aircraftShed(_ cargo:Bool) {
        let eave:Float=cargo ? 8.88:15.13
        let width=w*1.878
        let back = -0.89*d
        let z = -d*0.128
        block(0,z,eave,width,d*1.514,eave,Finish.alloy,top:Finish.roof)
        for k in -14..<14 {
            func line(_ j:Int)->V3 {
                let t=Float(j)/14
                return V3(t*(w-0.63),eave+0.33+(1-t*t)*2.45,back)
            }
            let a=line(k),b=line(k+1),s=V3(0,0,d*1.556)
            quad(a,b,b+s,a+s,k%6==2 ? Finish.skylight:Finish.pearl)
            quad(a,b,[b.x,eave,b.z],[a.x,eave,a.z],Finish.louvers)
            quad(a+s,b+s,[b.x,eave,b.z]+s,[a.x,eave,a.z]+s,Finish.glass)
        }
        let n=cargo ? 7:4
        for i in 0..<n {
            let slot=width/Float(n+1)
            let x=(Float(i)-Float(n-1)/2)*slot
            block(x,back,eave*0.889,slot-(cargo ? 0.81:0.14),0.31,eave*0.88,Finish.shutter)
            block(x,back-0.16,eave*0.672,slot*0.864,0.14,1.59,Finish.glass)
            if cargo {block(x,back-0.276,1.071,slot*0.88,1.32,1.06,Finish.graphite)}
        }
        let f=d*0.652
        block(1,f,5.58,width*0.643,3.07,5.58,Finish.curtain)
        door(0,f+1.54);awning(0,f+1.57,3.76,8.34,2.71,Finish.graphite)
        let title=cargo ? "AIR CARGO":"HANGAR"
        block(0,f+0.17,8.39,15.72,1.68,2.18,0x1f3849)
        notice(title,at:[0,7.3,f+1.037],height:1.16)
        tier=1
        for i in -5...5 {
            let x=Float(i)*w*0.174
            block(x,d*0.632,eave,0.311,0.427,eave,Finish.steel)
            if i%2==0 {glow(x,back-0.64,eave-0.183)}
        }
        datum=eave+2.66
    }
    mutating func controlTower(){
        let foot=Loop([0,-0.61],[w*0.84,d*0.77],3.78)
        volume(foot,0,4.51,Finish.curtain,roof:Finish.roof)
        frame(foot.scaled(1.05),foot,4.07,4.78,Finish.ceramic,top:Finish.pale)
        door(0,d*0.77-0.59,4.88)
        func ring(_ size:Float)->Loop {Loop(count:12){V2(cos($0),sin($0))*size+[0,-1.46]}}
        loft(ring(3.88),4.41,ring(2.87),26.62,Finish.ceramic,top:Finish.concrete)
        for i in 0..<6{
            let angle=Float(i)*Float.pi/3
            let n=V2(cos(angle),sin(angle))
            let a=xyz(n*3.78+[0,-1.46],4.59),b=xyz(n*2.83+[0,-1.46],26.62)
            tube(a,b,0.278,0.196,i%2==0 ? Finish.graphite:Finish.alloy)
        }
        loft(ring(2.85),26.1,ring(6.41),30.81,Finish.louvers,top:Finish.roof)
        volume(ring(6.72),30.52,31.19,Finish.ceramic,roof:Finish.steel)
        loft(ring(5.78),31.19,ring(7.26),36.58,Finish.glass,top:Finish.roof)
        volume(ring(7.62),36.58,37.11,Finish.pearl,roof:Finish.roof)
        for (a,b) in zip(ring(5.84).v,ring(7.37).v){tube(xyz(a,31.13),xyz(b,36.57),0.111,0.097,Finish.white)}
        post(0,-1.46,37.1,43.43,0.16,Finish.alloy)
        post(0,-1.46,43.43,43.71,0.22,Finish.beacon)
        for i:Float in [-1,1]{post(i*3.52,-1.46,37.1,40.03,0.114,Finish.steel)}
        chiller(0,1.84,37.1)
        datum=37.11
    }
}
