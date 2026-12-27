import simd
import Foundation

extension Exterior {
    // The flanking tree walks stop short of the road. They leave a wide,
    // unobstructed central axis for civic gatherings and quiet processions.
    private mutating func avenueCourt(_ paving:Int, rows:Int) {
        slab(0,0,0.022,w*2-0.5,d*2-0.5,paving)
        for side:Float in [-1,1] {
            let x = side * (w-3.8)
            block(x,-0.8,0.38,5.2,d*2-5.6,0.37,Finish.limestone,top:Finish.planted)
            for i in 0..<rows {
                let z = mixF(4.4-d,d-6,Float(i)/Float(rows-1))
                tree(x,z,6.8+2.2*hashF(i*731),0.38)
                if i%2==0 {
                    tier=2
                    block(x-side*2.7,z,0.55,0.74,3.8,0.54,Finish.limestone,top:Finish.cedar)
                    post(x-side*3,z+2.1,0.02,0.85,0.16,Finish.graphite,cap:Finish.beacon)
                    glow(x-side*3,z+2.1,0.9)
                    tier=0
                }
            }
        }
    }

    mutating func commonwealthSquare() {
        avenueCourt(Finish.limestone,rows:10)
        let ink = 0x164851, vermilion = 0x933a2c
        for s:Float in [-1,1] {
            block(s*24.6,5,0.28,12.4,41,0.26,Finish.pale,top:Finish.pool)
            for z:Float in [-11,5,21] {
                post(s*24.6,z,0.28,0.48,1.56,Finish.graphite,sides:20,cap:Finish.planted)
                tree(s*24.6,z,5.78,0.48)
            }
            for t:Float in [-1,1] {
                slab(s*24.6+t*6.18,5,0.31,0.12,41,Finish.brass)
            }
            for n in 0...5 {
                let z = Float(n*6)-10
                post(16.2*s,z,0.04,0.64,0.39,Finish.pale)
                post(16.2*s,z,0.64,4.73,0.095,Finish.brass)
                post(16.2*s,z,4.73,5.67,0.24,Finish.beacon)
                glow(16.2*s,z,5.1)
            }
        }
        ring(0,9,0.044,10,0.48,Finish.brass,sides:64)
        ring(0,9,0.046,9,0.11,Finish.brass,sides:64)
        for i in 0..<32 {
            let a = Float(i) * .pi / 16
            let v = V2(cos(a),sin(a))
            beam(xyz(V2(0,9)+v*7.4,0.049),xyz(V2(0,9)+v*8.77,0.049),i%4==0 ? 0.32:0.13,Finish.brass)
        }
        for n in 0..<9 {
            let k=Float(n)
            block(0,-18,0.2+0.17*k,44-k*0.98,23-k*1.02,0.18,Finish.pale)
        }
        // The three portals are open. Separate bronze shoes, piers, beams
        // and a swept roof give the gate a legible silhouette at street level.
        for s:Float in [-1,1] {
            for x:Float in [6.4,15.1] {
                for z:Float in [-21,-15] {
                    block(s*x,z,2.43,2.24,2.24,0.87,Finish.limestone)
                    post(s*x,z,2.43,12.4,0.75,vermilion,sides:12)
                    for y:Float in [2.43,10.5] {post(s*x,z,y,y+0.41,0.82,Finish.brass,sides:12)}
                    block(s*x,z,12.54,3.4,2.4,1.24,vermilion)
                    block(s*x,z,13,5,3.82,0.52,Finish.brass)
                }
                block(s*x,-18,14.14,1.64,12,1.14,vermilion)
            }
        }
        for z:Float in [-21,-15] {
            block(0,z,13.1,35,1.32,2,vermilion)
            block(0,z,13.25,36,1.69,0.27,Finish.brass)
        }
        block(0,-18,14.55,36,10.1,1.22,ink)
        block(0,-13.68,13.19,14,1.12,4.84,Finish.brass)
        block(0,-13.06,13.19,13.42,0.28,4.22,ink)
        foundingInscription()
        for s:Float in [-1,1] {
            func roof(_ x:Float,_ u:Float) -> V3 {
                let lift = pow(abs(x),5) * (1.2+u)
                return [x*(16+5.6*u),19.3-7.2*u+2.36*u*u+lift,-18+s*u*7.62]
            }
            for j in 0..<32 {
                let x = Float(j)/16-1, x1 = x+0.0625
                for k in 0..<6 {
                    let u=Float(k)/6, v=Float(k+1)/6
                    let a=roof(x,u),b=roof(x1,u),c=roof(x1,v),e=roof(x,v)
                    quad(a,b,c,e,ink)
                    let soffit=V3(0,0.33,0)
                    quad(e-soffit,c-soffit,b-soffit,a-soffit,Finish.cedar)
                    if k==5 {quad(e,c,c-soffit,e-soffit,vermilion)}
                    if j==0 {quad(a,e,e-soffit,a-soffit,ink)}
                    if j==31 {quad(c,b,b-soffit,c-soffit,ink)}
                    tier=1
                    tube(a,e,0.085,0.085,Finish.alloy,sides:4)
                    if j%2==0 {beam(a-soffit,e-soffit,0.28,vermilion,0.26)}
                    tier=0
                    if k==5 {beam(e,c,0.32,Finish.brass,0.53)}
                    if j==0 {beam(a,e,0.28,Finish.brass,0.47)}
                    if j==31 {beam(b,c,0.28,Finish.brass,0.47)}
                }
            }
        }
        datum=14.55
    }

    mutating func holocaustMemorial() {
        avenueCourt(Finish.pale,rows:8)
        // The gaps between stone leaves open out into a single, sheltered
        // courtyard. The empty centre is reserved for a living tree.
        let basin = Loop(count:48){a in V2(8.45*cos(a),8.45*sin(a)-2)}
        volume(basin,0.02,0.19,Finish.charcoal,roof:Finish.pool)
        frame(basin.scaled(1.032),basin,0.03,0.28,Finish.slate,top:Finish.graphite)
        post(0,-2,0.16,0.58,2.36,Finish.pale,sides:32,cap:Finish.planted)
        tree(0,-2,12.6,0.58)
        for i in 0..<31 {
            let u=Float(i)/30, a = (.pi * 0.62) + u * .pi * 1.76
            let v=V2(cos(a),sin(a))
            let h:Float=2.26+10.65*pow(sin(.pi*u),2)
            let p = v*13+V2(0,-2),q = v*17+V2(0,-2)
            beam(xyz(p,h),xyz(q,h),1.43,Finish.slate,h-0.03)
            tier=1
            let k = perp(v)*0.715
            quad(xyz(p-k,0.03),xyz(p+k,0.03),xyz(p+k,h),xyz(p-k,h),Finish.graphite)
            quad(xyz(q-k,0.03),xyz(q+k,0.03),xyz(q+k,h),xyz(q-k,h),Finish.charcoal)
            beam(xyz(p-v*0.05,0.17),xyz(p-v*1.3,0.17),0.12,Finish.brass,0.14)
            tier=0
            if i%3==0 {glow(p.x,0.34,p.y)}
        }
        for s:Float in [-1,1] {
            block(2.96*s,17.6,0.34,0.44,10.27,0.31,Finish.graphite)
            block(2.96*s,17.6,0.36,0.12,10.27,0.02,Finish.brass)
        }
        block(0,-21,4.28,29,5,4.25,Finish.graphite,top:Finish.planted)
        for s:Float in [-1,1] {door(10.64*s,-18.5,4.03)}
        datum=4.28
    }

    mutating func unGarden() {
        avenueCourt(Finish.tile,rows:9)
        post(0,-2,0.02,0.28,16.58,Finish.limestone,sides:64,cap:Finish.pool)
        post(0,-2,0.28,1.35,7.8,Finish.white,sides:48,cap:Finish.pale)
        post(0,-2,1.35,2.53,4.9,Finish.brass,sides:40)
        let origin=V3(0,11,-2)
        func globe(_ a:Float,_ b:Float) -> V3 {
            let r: Float = cos(b)*8.8
            return origin+V3(cos(a)*r,sin(b)*8.8,sin(a)*r)
        }
        for i in 0..<12 {
            let a = Float(i)*Float.pi/6
            for k in -8..<8 {
                let b=Float(k)*Float.pi/16
                tube(globe(a,b),globe(a,b+Float.pi/16),0.17,0.17,Finish.brass,sides:5)
            }
            for j in 0..<2 {
                let u = a+Float(j)*Float.pi/12
                if (i==3 || i==9) && j==0 {continue}
                let p=V2(cos(u)*21.34,sin(u)*21.34-2)
                tier=1
                post(p.x,p.y,0.04,0.57,0.59,Finish.limestone,sides:12)
                post(p.x,p.y,0.57,4.06,0.18,Finish.brass,sides:8)
                post(p.x,p.y,4.06,6.14,0.29,Finish.beacon,sides:8)
                post(p.x,p.y,6.14,6.29,0.34,Finish.brass,sides:8)
                if j==0 {glow(p.x,p.y,5.03)}
                tier=0
            }
        }
        for j in -3...3 {
            let b=Float(j)*Float.pi/8
            for i in 0..<36 {
                let a=Float(i)*Float.pi/18
                tube(globe(a,b),globe(a+Float.pi/18,b),0.137,0.137,0x3f96cc,sides:4)
            }
        }
        for sign:Float in [-1,1] {
            block(0,sign*13-2,1.35,5.6,12,1.33,Finish.pale,top:Finish.tile)
            for i in 0..<7 {
                let h=1.35-Float(i+1)*0.18
                block(0,sign*(19.22+0.42*Float(i))-2,h,5.6,0.42,h,Finish.pale)
            }
            glow(4.2*sign,1.9,1)
        }
        datum=2.53
    }
}

extension Exterior {
    /// An unfinished bridge over a narrow reflecting channel. Inlaid rails
    /// and bronze sleepers lead from the forecourt up to the stone piers.
    mutating func labourMemorial() {
        avenueCourt(Finish.limestone,rows:7)
        block(0,-6,0.16,38,18,0.14,Finish.charcoal,top:Finish.pool)
        for sign:Float in [-1,1] {
            for i in 0..<4 {
                let k=Float(i)
                block(sign*10,-6,0.32+k*0.21,10.7-k*0.74,11-k*0.74,0.21,Finish.pale)
            }
            for z:Float in [-8.4,-3.6] {
                let x=sign*10
                let foot=Loop([x,z],[2.9,1.7],0.4)
                loft(foot,0.95,foot.scaled(0.61),13.8,Finish.slate,top:Finish.graphite)
                block(x,z,14.35,5.22,3.22,0.59,Finish.brass)
                for i in 0..<6 {
                    let u=Float(i)
                    let a=V3(sign*(17.51-u*2.43),14.72,z)
                    let b=V3(sign*(17.51-(u+1)*2.43),14.72,z)
                    let h=V3(0,2.41,0)
                    tube(a,b,0.34,0.34,Finish.brass,sides:6)
                    tube(a+h,b+h,0.26,0.26,Finish.brass,sides:6)
                    tube(a,a+h,0.19,0.19,Finish.brass,sides:6)
                    tube(i%2==0 ? a:a+h,i%2==0 ? b+h:b,0.15,0.15,Finish.brass,sides:5)
                    block(a.x,-6,14.78,0.36,5.24,0.34,Finish.steel)
                    if i==5 {tube(b,b+h,0.19,0.19,Finish.brass,sides:6)}
                }
            }
            block(sign*10,-6,14.39,5.22,8.2,0.43,Finish.graphite)
            block(sign*11,12,0.54,8.9,1.41,0.5,Finish.charcoal,top:Finish.cedar)
            glow(sign*10,1.08,-2)
        }
        for i in 0..<18 {
            block(0,4.5+Float(i)*0.98,0.082,3.25,0.29,0.06,Finish.graphite)
        }
        for s:Float in [-1,1] {block(0.88*s,13,0.14,0.13,17.6,0.065,Finish.brass)}
        block(0,4,1.82,8.8,1.72,1.79,Finish.slate)
        notice("一战劳工纪念碑",at:[0,1,4.89],height:0.9)
        datum=14.39
    }
}
