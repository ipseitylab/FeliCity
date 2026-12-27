import Foundation
import simd

extension Exterior {
    /// Seven overlapping parasols, one for each day. At street level they
    /// read as a continuous covered walk around the open garden.
    mutating func immunizationGarden() {
        let aqua=0x168e98, coral=0xd87351, brass=0xe5ac4e
        let paving=Loop(.zero,[w-0.96,d-0.96],9.12)
        volume(paving,0,0.24,Finish.pale,roof:Finish.tile)
        let court=Loop(count:56){a in V2(23.4*cos(a),21.2*sin(a))}
        volume(court,0.24,0.55,Finish.limestone,roof:Finish.grass)
        frame(court,court.scaled(0.66),0.55,0.63,Finish.white,top:Finish.limestone)
        let pond=Loop(count:56){a in V2(9.35*cos(a),9.35*sin(a))}
        volume(pond,0.55,0.74,Finish.graphite,roof:Finish.pool)
        frame(pond.scaled(1.06),pond,0.56,0.94,Finish.limestone,top:Finish.white)
        slab(0,16.07,0.65,7.44,12.16,Finish.tile)
        for i in 0..<4 {
            let k=Float(i)
            block(0,22.4+k*0.51,0.64-k*0.13,8.1+k*0.68,0.54,0.14,Finish.limestone)
        }
        for i in 0..<7 {
            let a=Float.pi * (Float(i)*2/7-0.5)
            let normal=V2(cos(a),sin(a))
            let tangent=perp(normal)
            let c=normal*19.12
            let tall=1-0.13*normal.y
            let base=Loop(c,[8.06,5.62],3.23,rotation:a+Float.pi/2)
            if i<3 || i>4 {
                volume(base,0.24,7.99,Finish.curtain,roof:Finish.slate)
                volume(base.scaled(1.035),3.95,4.25,Finish.white,roof:Finish.deck)
                volume(base.scaled(1.04),7.69,8.12,Finish.white,roof:Finish.pale)
                fins(base,from:0.6,to:7.91,spacing:1.52,width:0.11,depth:0.34,material:Finish.cedar)
            }
            // Slender branching columns carry the double-curved shells.
            for side: Float in [-1,1] {
                let root=c+tangent*side*3.4
                post(root.x,root.y,0.24,7.87,0.32,Finish.white)
                for r: Float in [-1,1] {
                    let end=root+normal*3.14*r
                    tube(xyz(root,7.42),xyz(end,10.46*tall+0.46),0.29,0.17,Finish.pearl,sides:6)
                }
            }
            func canopy(_ j:Int,_ u:Float) -> V3 {
                let angle=2*Float.pi*Float(j)/28
                let x=u*cos(angle),z=u*sin(angle)
                let p=c+tangent*(9.41*x)+normal*(8.3*z)
                let y=10.65+2.23*x*x+1.5*z+0.92*x*z
                return xyz(p,y*tall)
            }
            let paint=[aqua,brass,coral,aqua,coral,brass,aqua][i]
            for j in 0..<28 {
                for k in 1...4 {
                    let u=Float(k)/4
                    let p=canopy(j,u),q=canopy(j+1,u)
                    if k==1 {tri(xyz(c,10.65*tall),p,q,Finish.skylight)}
                    else {
                        let r=canopy(j+1,u-0.25),v=canopy(j,u-0.25)
                        quad(v,p,q,r,k==4 ? Finish.pearl:Finish.ceramic)
                        if j%4==0 {
                            tier=1
                            tube(v,p,0.079,0.079,Finish.alloy,sides:4)
                            tier=0
                        }
                    }
                    if k==4 {
                        let down=V3(0,0.52,0)
                        quad(p,q,q-down,p-down,paint)
                    }
                }
            }
            glow(c.x,9*tall,c.y)
            let planter=normal*12.43
            post(planter.x,planter.y,0.53,0.81,1.72,Finish.pale,sides:12,cap:Finish.planted)
            tree(planter.x,planter.y,4.66,0.81)
        }
        // Stylised interlocking figures, reflected in the central pool.
        post(0,0,0.73,1.35,5.55,Finish.pale,sides:32)
        for i in 0..<7 {
            let a=Float(i)*Float.pi*2/7
            let out=V2(cos(a),sin(a)),u=perp(out)
            let paint=[aqua,brass,coral,0x227baf,aqua,brass,coral][i]
            let shoulder=xyz(out*4.42,6.8)
            tube(xyz(out*3.46,1.35),shoulder,1.16,0.84,paint,sides:10,cap:paint)
            for side:Float in [-1,1] {
                let hand=xyz(out*3.94+u*1.91*side,8.16)
                tube(shoulder,hand,0.48,0.25,paint,sides:7,cap:paint)
            }
            for j in 0..<6 {
                let t=Float(j)*Float.pi/6, b=t+Float.pi/6
                let p=out*4.74
                tube(xyz(p,8.58-0.84*cos(t)),xyz(p,8.58-0.84*cos(b)),max(0.04,0.84*sin(t)),max(0.04,0.84*sin(b)),paint,sides:10)
            }
        }
        for s:Float in [-1,1] {
            for i in -2...2 {
                let x=29.35*s,z=Float(i)*9.86
                block(x,z,0.62,3.76,7.56,0.38,Finish.pale,top:Finish.planted)
                tree(x,z,6.2,0.62)
                glow(x-s*2.4,1.45,z)
            }
        }
        datum=8.12
    }
}
