import Foundation
import simd

extension Exterior {
    mutating func motorCourt() {
        let typ=spec.stalls ?? .parkingDeck
        let form:GateKind=typ == .surfaceLot ? .surface:typ == .parkingDeck && min(w,d)>=10.72 ? .spiral:.subsurface
        let line=DriveLayout(kind:form,half:half,levels:max(1,spec.floors))
        switch form {
        case .surface:surfaceYard(line)
        case .spiral:openDeck(line)
        default:subterraneanGate(line)
        }
    }
    private mutating func surfaceYard(_ site:DriveLayout) {
        let y=site.grade
        slab(0,0,y,2*w-0.16,2*d-0.12,Finish.asphalt)
        for sign:Float in [-1,1] {
            let x=sign*(w-0.21)
            block(x,0,y+0.15,0.28,d*2-0.22,0.15,Finish.pale)
            let low=site.surfaceSlot(0).z-site.span/2
            let depth:Float=5.18
            let cx=sign*(w-0.36-depth/2)
            for i in 0...6 {
                let z=low+site.span*Float(i)
                slab(cx,z,y+0.012,depth,0.088,Finish.stripe)
                if i==6 {continue}
                let center=z+site.span/2
                if i==0 {
                    slab(cx,center,y+0.013,depth-0.12,site.span-0.19,0x396e7a)
                    let ax=sign*(w-depth+0.19)
                    ring(ax,center,y+0.024,0.449,0.091,0xe7ecea,sides:18)
                    slab(ax,center,y+0.025,0.72,0.092,Finish.stripe)
                }
                tier=2
                block(sign*(w-1.22),center,y+0.144,0.159,1.71,0.15,Finish.rubber)
                for dz:Float in [-0.47,0.47] {slab(sign*(w-1.22),center+dz,y+0.147,0.16,0.41,0xf8be37)}
                tier=0
                if i%3==0 {
                    block(sign*(w-0.52),center,y+1.28,0.38,0.56,1.28,Finish.graphite,top:Finish.alloy)
                    block(sign*(w-0.31),center,y+1.02,0.079,0.34,0.13,0x3fe4c4)
                }
            }
            for z:Float in [-d+0.41,d-0.53] {
                let xx=sign*(w-0.45)
                post(xx,z,y,y+4.56,0.083,Finish.charcoal)
                block(xx-sign*0.53,z,y+4.64,1.39,0.23,0.136,Finish.graphite)
                glow(xx-sign*0.75,z,y+4.45)
            }
        }
        block(0,-d+0.16,y+0.12,2*w-0.42,0.29,0.12,Finish.pale)
        for i in -3...3 {
            slab(0,Float(i)*1.97,y+0.013,0.085,0.73,Finish.stripe)
        }
        for sx:Float in [-1,1] {
            let dir:Float=sx>0 ? -1:1,x=sx*1.18,z=1.6*dir
            slab(x,z,y+0.02,0.115,1.51,Finish.stripe)
            for q:Float in [-1,1] {
                beam([x,y+0.021,z+dir*0.78],[x+q*0.38,y+0.021,z+dir*0.27],0.124,Finish.stripe)
            }
        }
        post(-3.18,d-0.39,0.15,2.221,0.079,Finish.steel)
        parkingSign(-3.18,d-0.38,2.35,0.82)
        datum=0.3
    }

    /// The entire spiral is drivable. The exposed deck is a continuous
    /// helix. Twelve radial spaces, landings and reflectors share its pitch.
    private mutating func openDeck(_ site:DriveLayout) {
        let n=48,inner=site.ramp-1.91,outer=site.outer
        let upper=site.floor(Float(site.levels))
        let edge=V3(0,0.27,0)
        post(0,0,0,upper+1.36,inner-0.48,Finish.curtain,sides:28,cap:Finish.roof)
        for k in 0..<site.levels {
            post(0,0,site.floor(Float(k))+1.11,site.floor(Float(k))+1.33,inner-0.29,Finish.steel,sides:28)
        }
        post(0,0,upper+1.34,upper+1.58,inner-0.15,Finish.pale,sides:28,cap:Finish.roof)
        let sensor=V3(0,0.026,0)
        for j in 0..<(site.levels*n) {
            let a=Float(j)/Float(n),b=Float(j+1)/Float(n)
            let p=site.helical(a,radius:inner),q=site.helical(b,radius:inner)
            let u=site.helical(a,radius:outer),v=site.helical(b,radius:outer)
            quad(p,q,v,u,Finish.asphalt)
            quad(p-edge,u-edge,v-edge,q-edge,Finish.concrete)
            quad(u-edge,v-edge,v,u,Finish.white)
            quad(p-edge,q-edge,q,p,Finish.charcoal)
            let c=V3(0,0.72,0),r=V3(0,0.96,0)
            quad(u,v,v+c,u+c,Finish.screen)
            quad(u+c,v+c,v+r,u+r,j%12<3 ? accent:Finish.alloy)
            let between=site.ramp+1.45
            tier=1
            let left=site.helical(a,radius:between)
            let right=site.helical(b,radius:between)
            if j%2==0 {beam(left+sensor,right+sensor,0.083,Finish.stripe)}
            if j%4==0 {beam(left+sensor,u+sensor,0.076,Finish.stripe)}
            if j%4==2 {
                let wheel=site.helical(a,radius:outer-1.07)
                let z=xyz(perp(unit(wheel.plane))*0.877,0)
                beam(wheel-z+V3(0,0.145,0),wheel+z+V3(0,0.145,0),0.132,0xd4a347,0.135)
            }
            tier=0
        }
        slab(site.ramp,d/2,site.grade,3.75,d,Finish.asphalt)
        for i in 0..<24 {
            let angle=Float.pi*Float(i)/12
            let x=(outer+0.123)*cos(angle),z=(outer+0.123)*sin(angle)
            let overhead=upper-site.pitch*Float(i)/24
            let foot:Float=z>0 && abs(x-site.ramp)<2.12 ? site.floor(1-Float(i)/24):0
            post(x,z,foot,overhead+0.96,0.131,Finish.steel,sides:6)
            if i%2==0 {
                let radial=V3(cos(angle),0,sin(angle))
                let p=V3(x,foot,z)+radial*0.108,yaw=V3(-sin(angle),0,cos(angle))
                let cap=V3(0,overhead+0.96-foot,0)
                for j in -1...1 {
                    let a=p+yaw*Float(j)*0.407
                    let side=yaw*0.144+radial*0.092
                    let b=a+cap+yaw*0.414
                    quad(a-side,a+side,b+side,b-side,j==0 ? Finish.ceramic:Finish.steel)
                }
                glow(x,z,overhead+0.82)
            }
        }
        block(site.ramp,d-0.44,2.94,4.3,0.36,0.38,accent,top:Finish.alloy)
        for dx:Float in [-1.99,1.99]{block(site.ramp+dx,d-0.44,2.68,0.24,0.32,2.68,Finish.steel)}
        block(site.ramp,d-0.24,2.85,2.12,0.055,0.073,Finish.beacon)
        parkingSign(site.ramp-1.731,d-0.176,2.853,0.51)
        datum=upper+1.58
    }

    private mutating func subterraneanGate(_ site:DriveLayout) {
        slab(0,0,0.061,w*1.98,d*1.98,Finish.concrete)
        let z=site.crown
        block(0,z-5.75,3.77,10.43,11.28,0.46,Finish.white,top:Finish.planted,soffit:true)
        block(0,z-10.92,3.49,10.31,0.28,3.54,Finish.charcoal)
        for x:Float in [-4.82,4.82,0] {
            block(x,z-5.19,3.42,abs(x)>1 ? 0.57:0.38,10.18,3.45,Finish.alloy)
            block(x,z-0.11,2.51,0.21,0.29,2.64,accent)
        }
        slab(0,z-3.05,site.grade,9.72,7.56,Finish.asphalt)
        for sign:Float in [-1,1] {
            let x=sign*2.42
            block(x,z+0.08,3.14,4.24,0.15,0.42,accent)
            block(x,z+0.18,3.14,0.82,0.067,0.14,sign>0 ? 0x65cf92:0xdd564d)
            glow(x,z-0.45,2.84)
            let span=w-5.85,ex=sign*(w-span*0.5-0.159)
            if span>1.68 {
                let bank=Loop([ex,d*0.32],[span/2-0.15,d*0.59],min(span*0.27,1.63))
                volume(bank,0.064,0.461,Finish.pale,roof:Finish.grass)
                volume(bank.scaled(0.88),0.46,0.63,0x586448,roof:Finish.grass)
                for j in 0..<3 {
                    let z=(Float(j)-0.22)*d*0.412
                    tree(ex+sign*0.76*sin(Float(j)*4),z,4.72+Float(j)*0.87,0.55)
                }
                tier=1
                for i in 0...2 {
                    let p=ex+Float(i-1)*(span-1.45)*0.27
                    block(p,d*0.93,0.6,0.14,0.73,0.102,Finish.timber)
                    block(p,d*0.93,0.51,0.079,0.41,0.506,Finish.steel)
                }
                tier=0
            }
            for i in 0...6 {
                let v=z-1.24-Float(i)*1.37
                block(sign*5.231,v,3.47,0.266,0.191,3.45,Finish.steel)
                block(sign*5.381,v,3.38,0.073,0.187,0.34,Finish.beacon)
            }
            let tx=sign*2.031
            block(tx,z+0.21,3.36,0.093,0.09,0.393,0xf1f1df)
            for side:Float in [-1,1] {
                let dir:Float=sign>0 ? -1:1
                beam([tx,0.134,z-0.49+dir*0.522],[tx+side*0.401,0.134,z-0.49-dir*0.064],0.12,Finish.stripe)
            }
            slab(tx,z-0.63,0.132,0.125,1.18,Finish.stripe)
        }
        let az = -d*0.647,core=Loop([0,az],[min(w*0.58,8.86),d*0.234],1.381)
        volume(core,0.076,3.73,Finish.curtain,roof:Finish.roof)
        fins(core,from:0.24,to:3.74,spacing:1.04,width:0.114,depth:0.26,material:Finish.steel)
        frame(core.scaled(1.125),core,3.68,4.03,Finish.pale,top:Finish.steel,bottom:Finish.timber)
        volume(core,3.71,4.018,Finish.steel,roof:Finish.roof)
        door(min(w*0.29,5.84),az+d*0.234+0.073,2.216)
        let parapet=Loop([0,z-5.7],[4.82,5.144],0.74)
        frame(parapet,parapet.scaled(0.901),3.782,4.08,Finish.pale,top:Finish.roof)
        slab(0,z-5.7,3.78,8.75,9.43,Finish.roof)
        if w>10 && d>10 {panels([0,az],4.032,4,rows:2)}
        for x:Float in [-3.4,3.4] {
            for j in 0..<7 {block(x,z-1.76-Float(j)*1.35,3.98,1.12,0.897,0.23,Finish.cedar,top:Finish.grass)}
        }
        parkingSign(-4.159,z+0.24,3.42,0.55)
        datum=4.36
    }
}
extension Exterior {
    mutating func parkingSign(_ x:Float,_ z:Float,_ y:Float,_ size:Float) {
        block(x,z,y+size/2,size,0.103,size,0x245b82)
        tier=1
        block(x-size*0.195,z+0.063,y+size*0.331,size*0.103,0.031,size*0.665,Finish.stripe)
        for k:Float in [0,0.277]{block(x,z+0.063,y+(k+0.054)*size,size*0.312,0.031,size*0.097,Finish.stripe)}
        block(x+size*0.159,z+0.063,y+0.305*size,size*0.096,0.031,size*0.289,Finish.stripe)
        tier=0
    }
}
