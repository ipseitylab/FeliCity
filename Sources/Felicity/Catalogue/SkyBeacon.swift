import Foundation
import simd

/// Two faceted wings rise from a two-storey public foyer. The outward
/// rake belongs to the roof, not to the habitable floor plates.
private struct Sail {
    let side:Float
    var storeys:Int {side<0 ? 22:17}
    var shoulder:Float {9 + 3.8*Float(storeys)}
    var apex:Float {side<0 ? 104:83}
    func plan(_ y:Float)->[V2] {
        let rise=min(1,(y-9)/(shoulder-9))
        let outer:Float=17.1-rise*(side<0 ? 2.2:3)
        let inner:Float=1.82+rise*0.78
        let depth:Float=10.4-rise*2.2
        let chamfer:Float=2.7-0.8*rise
        let corners=[V2(inner,depth-1.55),V2(inner+1.55,depth),
                     V2(outer-chamfer,depth),V2(outer,depth-chamfer),
                     V2(outer,-depth+chamfer),V2(outer-chamfer,-depth),
                     V2(inner+1.55,-depth),V2(inner,-depth+1.55)]
        return corners.map{V2(side*$0.x,$0.y+side*2.35-2.1)}
    }
    func summit(_ p:V2)->V3 {
        let range=plan(shoulder)
        let t=(abs(p.x)-abs(range[0].x))/(abs(range[3].x)-abs(range[0].x))
        let slope=side<0 ? t:1-t
        return xyz(p,shoulder+0.8+slope*(apex-shoulder-0.8))
    }
}

extension Exterior {
    mutating func skyBeacon() {
        slab(0,0,0.025,2*w-0.64,2*d-0.64,Finish.tile)
        let forecourt=Loop([0,-1.5],[23.5,16.9],2.3)
        let foyer=Loop([0,-1.5],[21.6,15.2],2.2)
        volume(forecourt,0.02,0.48,Finish.limestone,roof:Finish.pale)
        volume(foyer,0.48,8.48,Finish.lobby)
        fins(foyer,from:0.51,to:8.48,spacing:2.56,width:0.13,depth:0.46,material:Finish.brass)
        volume(forecourt.scaled(0.965),4.62,4.89,Finish.pearl,roof:Finish.steel,bottom:Finish.cedar)
        volume(forecourt,8.37,9,Finish.pearl,roof:Finish.deck,bottom:Finish.cedar)
        frame(forecourt.scaled(0.992),forecourt.scaled(0.987),9,10.11,Finish.guardGlass,top:Finish.alloy)
        for f:Float in [-1,1] {
            block(f*16.95,20.5,0.19,16.6,7.99,0.16,Finish.limestone,top:Finish.pool)
            block(f*16.95,20.5,0.208,15.92,7.34,0.022,Finish.pool)
            for i in 0..<4 {
                let x=f*(10.6+3.96*Float(i))
                block(x,20.5,0.74,2.64,3.65,0.54,Finish.pale,top:Finish.planted)
                tree(x,20.5,5.35+0.39*Float(i),0.74)
                glow(x-f*1.3,21.9,0.76)
                block(x,24.59,0.48,2.82,0.64,0.43,Finish.graphite,top:Finish.cedar)
            }
            for i in 0..<7 {
                let z=Float(i)*6.1-20
                block(f*27,z,0.46,3.4,5.62,0.43,Finish.pale,top:Finish.planted)
                tree(f*27,z,6.3+2*hashF(i*11),0.46)
                if i%2==0 {post(f*24.5,z,0.03,3.28,0.065,Finish.slate,cap:Finish.beacon)}
            }
            block(f*20.6,-1,9.45,3.31,24.5,0.45,Finish.pale,top:Finish.planted)
            for i in 0..<6 {tree(f*20.6,Float(i)*4.06-11.2,3.36,9.45)}
            door(2.1*f,13.74,3.72,0.48)
        }
        for i in 0..<3 {
            block(0,15.89+Float(i)*0.92,0.48-0.15*Float(i),14+Float(i),0.96,0.16,Finish.limestone)
        }
        awning(0,13.78,4.31,12.87,4.75,Finish.brass)
        notice("TIDE",at:[0,6.75,14.23],height:1.46,paint:.jade)
        for side:Float in [-1,1] {sailWing(Sail(side:side))}
        // A glazed public crossing replaces two floors between the wings.
        let deck:Float=9+3.8*14
        block(0,-1.1,deck,11.4,12,0.62,Finish.pearl,soffit:true)
        block(0,-1.1,deck+6.91,10.3,10.5,6.91,Finish.jade)
        block(0,-1.1,deck+7.6,11.4,12,0.69,Finish.pearl,top:Finish.deck,soffit:true)
        for f:Float in [-1,1] {
            block(0,-1.1+f*5.94,deck+8.71,9.87,0.1,1.11,Finish.guardGlass,top:Finish.alloy)
            for i in -2...2 {
                block(Float(i)*1.55,-1.1+f*5.32,deck+6.91,0.12,0.18,6.91,Finish.brass)
            }
            glow(0,-1.1+f*5.78,deck+7)
        }
        datum=92.6
    }

    private mutating func sailWing(_ wing:Sail) {
        let foot=wing.plan(9),head=wing.plan(wing.shoulder)
        let tips=head.map(wing.summit)
        for i in foot.indices {
            let j=(i+1)%foot.count
            let a=xyz(foot[i],9),b=xyz(foot[j],9)
            let c=xyz(head[j],wing.shoulder),e=xyz(head[i],wing.shoulder)
            let u=tips[i],v=tips[j]
            let edge=unit(foot[j]-foot[i])
            let n=xyz(perp(edge)*wing.side,0)
            let chamfer=i%2==0
            tier=0
            quad(a,b,c,e,chamfer ? Finish.jade:Finish.reflective)
            quad(e,c,v,u,Finish.jade)
            let center=wing.summit(Loop(head).center)
            tri(center,u,v,Finish.skylight)
            // Continuous porcelain folds frame the two sloped roof planes.
            let down=V3(0,0.66,0)
            quad(u,v,v-down,u-down,Finish.pearl)
            beam(u+0.019*n,v+0.019*n,0.74,Finish.pearl,0.66)
            if i==2 || i==3 || i==4 || i==5 {
                let out=n*0.18
                let across=xyz(edge,i==2 || i==5 ? 0.38:0)*0.69
                quad(a+out,a+out+across,u+out+across,u+out,Finish.pearl)
                tube(a+out,u+out,0.36,0.29,Finish.pearl,sides:5)
            }
            tier=1
            // Floor lines stay level while the window bays taper in plan.
            for k in 1...wing.storeys {
                let t=Float(k)/Float(wing.storeys)
                let p=lerp(a,e,t)+n*0.074,q=lerp(b,c,t)+n*0.074
                beam(p,q,0.24,k%6==0 ? Finish.brass:Finish.alloy,k%6==0 ? 0.38:0.17)
            }
            let count=max(2,Int(round(distance(a,b)/1.58)))
            for m in 0..<count {
                let t=Float(m)/Float(count)
                let p=lerp(a,b,t)+n*0.108,q=lerp(u,v,t)+n*0.108
                tier=m%3==0 ? 1:2
                let depth:Float=chamfer ? 0.14:0.37
                let lip=xyz(edge*0.112,0)
                let fin=n*depth
                let finish=i==7 || chamfer ? Finish.brass:Finish.steel
                quad(p,p+fin,q+fin,q,finish)
                quad(p+fin,p+fin+lip,q+fin+lip,q+fin,finish)
                if m==0 && (i==1 || i==6) {
                    tier=1
                    tube(p+fin,q+fin,0.114,0.103,Finish.beacon,sides:4)
                    glow(q.x,q.z,q.y-0.24)
                }
            }
        }
        tier=0
    }
}
