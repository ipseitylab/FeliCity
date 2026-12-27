import Foundation
import simd

extension Exterior {
    /// A chain of north-light spans on concrete service cores. The long face
    /// opens onto the public forecourt, the back edge receives jet bridges.
    mutating func longTerminal(_ gallery:Bool) {
        let bays=gallery ? 6:8
        let y:Float=gallery ? 10.65:19.27
        let front=d*0.513,back = -d*0.912
        let reach=w*0.947
        let step=2*reach/Float(bays)
        let apron=gallery ? front+6.46:front+9.26
        let wall=Loop([0,(front+back)/2],[reach,(front-back)/2],4.67,segments:4)
        volume(wall,0,y,Finish.curtain,roof:Finish.deck)
        volume(wall.scaled(1.001),0,0.87,Finish.concrete)
        let decks=gallery ? 2:4
        for level in 1..<decks {
            let h=Float(level)*y/Float(decks)
            volume(wall.scaled(1.004),h-0.27,h+0.26,Finish.steel,bottom:Finish.ceramic)
        }
        let lift:Float=gallery ? 3.37:6.75
        let skin=V3(0,0.73,0)
        let chord=w*0.985
        func surface(_ k:Int,_ j:Int)->V3 {
            let u=Float(k)/Float(bays*8),v=Float(j)/10
            // Bend the glass panel grid, so the two central skylights taper
            // continuously into the crest without stair-stepping at each bay.
            let arch=sin(v*Float.pi)
            var t=2*u-1
            if !gallery && abs(t)<0.25 {
                let cell=abs(t)*32
                let edge=1.16+4.18*arch
                let offset=cell<=1 ? cell:cell<5 ? mixF(1,edge,(cell-1)/4):mixF(edge,8,(cell-5)/3)
                t=(t<0 ? -offset:offset)/32
            }
            let saddle=1-t*t
            let crown=gallery ? 0:pow(saddle,6)
            let x=chord*t
            let flare=pow(v,3.31)*(gallery ? 1.65:3.18)
            let angle=Float.pi*Float(k%8)/8
            let rise=lift*(0.22+0.71*arch+0.47*sin(angle)*(1-crown)+crown*(0.76+0.92*arch))
            let tip:Float=gallery ? 0.83:0.72+0.21*crown+0.07*t*t
            let z=mixF(-d*0.974,d*tip,v)
            return [x,y+1.31+rise+flare,z]
        }
        for k in 0..<(8*bays) {
            for j in 0..<10 {
                let a=surface(k,j),b=surface(k+1,j),c=surface(k+1,j+1),e=surface(k,j+1)
                let col=abs(2*k+1-bays*8)
                let eye=col<10 && col>1
                let span=(k%8==3 || k%8==4) && (2...7).contains(j)
                let glass=gallery || col>16 ? span:eye && (1...8).contains(j)
                tier=0
                quad(a,b,c,e,glass ? Finish.skylight:Finish.pearl)
                if j==0 {quad(a-skin,b-skin,b,a,Finish.pale)}
                if j==9 {quad(e-skin,c-skin,c,e,Finish.pearl)}
                if k==0 {quad(a-skin,e-skin,e,a,Finish.pearl)}
                if k==8*bays-1 {quad(b-skin,c-skin,c,b,Finish.pearl)}
                tier=1
                if j>=7 || j==0 || k==0 || k==8*bays-1 {
                    quad(a-skin,e-skin,c-skin,b-skin,glass ? Finish.skylight:Finish.cedar)
                }
                if k%4==0 {beam(a-skin,e-skin,0.36,Finish.ceramic,0.29)}
                tier=2
                let seam=V3(0,0.11,0)
                if glass || k%2==0 {
                    beam(a+seam,e+seam,0.147,glass ? Finish.alloy:Finish.pale,0.12)
                }
                if glass {beam(a+seam,b+seam,0.128,Finish.steel,0.117)}
                tier=1
                if j==9 {beam(e-0.61*skin,c-0.61*skin,0.12,Finish.beacon,0.144)}
            }
        }
        tier=1
        for i in 0...bays {
            let x=Float(i)*step-reach
            if i==0 || i==bays {
                // Expose the glazed gable instead of covering it with a service core.
                let start=back+4.67,span=front-4.67-start
                let sign:Float=i==0 ? -1:1
                let u=x+sign*0.41
                let count=gallery ? 8:16
                for j in 0...count {
                    let z=start+Float(j)*span/Float(count)
                    block(u,z,y,0.88,0.21,y,Finish.alloy)
                    if j==count {break}
                    let a=V3(u,0.08,z),b=V3(u,y,z+span/Float(count))
                    let brace=V3(0,y-0.08,0)
                    if j%2==0 {tube(a,b,0.19,0.14,Finish.pearl,sides:5)}
                    else {tube(a+brace,b-brace,0.14,0.19,Finish.pearl,sides:5)}
                }
                block(x,(back+front)/2,y+0.27,1.76,span,0.57,Finish.white)
            }else{
                block(x,(back+front)/2,y+0.23,1.26,front-back+0.54,y+0.23,Finish.pale,top:Finish.seam)
            }
            if i==bays {continue}
            // Glazed transoms follow the underside of each north-light bay.
            for k in i*8..<(i+1)*8 {
                func head(_ index:Int)->V3 {
                    let a=surface(index,8),b=surface(index,9)
                    let t=(front-a.z)/(b.z-a.z)
                    let h=mixF(a.y,b.y,t)-skin.y
                    return [a.x*reach/chord,h,front]
                }
                let a=head(k),b=head(k+1)
                quad([a.x,y,a.z],[b.x,y,b.z],b,a,Finish.glass)
                block(a.x,front+0.074,a.y,0.18,0.29,a.y-y,Finish.alloy)
            }
            let mid=x+step/2
            for side:Float in [-1,1] {
                let u=mid+side*step*0.367
                let heel=V3(u,0,apron-1.74)
                let knee=heel+V3(0,0.73*y,0)
                tube(heel,knee,0.59,0.405,Finish.white)
                for n in [0,2] {
                    let span=8*i+(side<0 ? n:6+n)
                    tube(knee,surface(span,9)-skin,0.376,0.265,Finish.pearl,sides:6)
                }
                block(u,back-0.54,6.15,5.27,2.46,3.32,Finish.alloy,top:Finish.seam,soffit:true)
                block(u,back-1.8,5.79,4.67,0.13,2.52,Finish.curtain)
            }
            if !gallery && abs(mid)<step {
                railLobby(mid,front:front,apron:apron)
            }else{
                block(mid,front+0.85,5.8,14.6,2.33,5.8,Finish.glass)
                awning(mid,front+1.8,5.93,15.67,apron-front-1.3,Finish.ceramic)
                door(mid,front+2.07,7.8)
                block(mid,apron-0.05,6.75,9.42,0.28,1.48,0x102738)
                notice((gallery ? "GATES ":"HALL ")+String(i+1),at:[mid,6.01,apron+0.111],height:0.924)
                glow(mid,apron-1.24,4.97)
            }
            tier=2
            for n in 1..<9 {
                let bay=x+step*Float(n)/9
                block(bay,front+0.064,y,0.158,0.56,y,Finish.alloy)
                block(bay,back-0.112,y,0.174,0.45,y,Finish.steel)
            }
            tier=1
        }
        tier=0
        let curb=(apron+d)/2
        let width=min(9.87,d-apron-0.76)
        let edge=curb-width/2
        slab(0,curb,0.078,reach*2+2,width,Finish.asphalt)
        slab(0,(front+edge)/2,0.064,reach*2+2,edge-front,Finish.tile)
        tier=1
        for j in -Int(reach/5)...Int(reach/5) {slab(Float(j)*5,curb,0.092,2.7,0.13,Finish.stripe)}
        for index in 0..<bays {
            let p = -reach+step*(Float(index)+0.5)
            for k in -4...4 {
                slab(p+Float(k)*0.751,curb,0.105,0.38,width-0.49,Finish.stripe)
            }
            slab(p,(front+edge)/2,0.084,0.39,edge-front,0xe2b453)
            if !gallery && index>0 {
                let x=p-step/2
                let bed=Loop([x,edge-1.82],[6.92,1.31],1.29,segments:4)
                volume(bed,0.061,0.62,Finish.concrete,roof:Finish.planted)
                for side:Float in [-1,1] {
                    tree(x+3.65*side,edge-1.82,5.56,0.6)
                    block(x+8.2*side,edge-0.22,0.92,0.16,0.16,0.86,Finish.alloy,top:Finish.beacon)
                }
            }
        }
        if !gallery {
            // Enclosed pedestrian bridge between the two vertical cores.
            let bridge=Loop([0,front+3.18],[28.4,3.89],3.28)
            volume(bridge,8.62,12.48,Finish.curtain,roof:Finish.skylight,bottom:Finish.cedar)
            for h:Float in [8.62,12.48] {
                volume(bridge.scaled(1.012),h-0.21,h+0.23,Finish.pearl)
            }
            // Mount the name on the public side of the forked columns.
            for sign:Float in [-1,1] {
                block(sign*16.4,front+4.81,16.47,0.54,9.84,0.7,Finish.steel,soffit:true)
            }
            block(0,apron+0.66,18.34,39.46,0.83,4.34,SignPaint.marine.face)
            notice("FELICITY AIR",at:[0,16.17,apron+1.103],height:3.57,paint:.marine)
            block(0,apron+0.66,14.08,39.48,0.88,0.09,Finish.beacon)
            fins(bridge,from:8.81,to:12.28,spacing:2.52,depth:0.19,material:Finish.alloy)
        }
        tier=0;datum=y
    }

    private mutating func railLobby(_ x:Float,front:Float,apron:Float) {
        let z=front+3.87
        let transfer:Entrance=x<0 ? .metro:.express
        let lobby=Loop([x,front+1.72],[10.82,2.15],1.73)
        tier=0
        volume(lobby,0,8.64,Finish.jade,roof:Finish.roof)
        tier=1
        passengerGate(transfer,x:x,z:z,base:0.07,width:16.42,depth:apron-z)
        // Recessed louvres above the ticket hall, clear of the door sign.
        block(x,z+0.117,8.23,16.47,0.36,2.44,Finish.louvers)
        for j in 0..<3 {
            block(x,z+0.46,6.14+Float(j)*0.87,16.52,0.67,0.118,Finish.alloy,soffit:true)
        }
        for sign:Float in [-1,1] {
            let u=x+sign*9.38
            block(u,z,8.6,1.85,1.44,8.54,Finish.louvers,top:Finish.steel)
            for n in -2...2 {
                block(u+Float(n)*0.33,z+0.78,8.48,0.136,0.26,8.38,Finish.brass)
            }
        }
    }
}
