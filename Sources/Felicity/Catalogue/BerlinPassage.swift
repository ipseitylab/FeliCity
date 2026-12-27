import Foundation
import simd

extension Exterior {
    /// An open north–south walk crosses the former line of the wall. Two
    /// flush bronze bands continue across the gap between the broken ends.
    mutating func berlinPassage() {
        slab(0,0,0.021,65.91,47.928,Finish.grass)
        let court=Loop(.zero,[31.932,22.913],4.719)
        volume(court,0.02,0.111,Finish.concrete,roof:Finish.pale)
        slab(0,0,0.127,11.411,47.982,Finish.limestone)
        slab(0,0,0.131,63.683,2.064,Finish.slate)
        for sign:Float in [-1,1] {
            slab(0,sign*0.439,0.146,63.643,0.16,Finish.brass)
            slab(sign*5.47,0,0.143,0.117,47.871,Finish.brass)
            // Taper the approach to the opening without interrupting the
            // street level or placing a barrier in the clear passage.
            let left=V3(sign*5.61,0.142,0),right=V3(sign*5.61,0.142,22.876)
            tri(left,right,[sign*9.938,0.142,22.876],Finish.limestone)
            let bed=Loop([sign*18.014,13.938],[10.532,5.281],2.056)
            volume(bed,0.101,0.449,Finish.limestone,roof:Finish.planted)
            let path=V3(sign*18.014,0.467,14.263)
            beam(path-V3(9.823,0,0),path+V3(9.823,0,0),1.357,Finish.deck)
            for i in -2...2 {
                let x=sign*(18.02+Float(i)*4.492)
                tree(x,11.293,5.044+Float(i%2),0.433)
                tree(x,17.416,4.579+cos(x),0.433)
                if i%2==0 {berlinBench(x,8.241,-1)}
            }
            for i in -1...1 {tree(sign*30.358,Float(i)*8.027-13.141,5.227+sin(Float(i)),0.105)}
            for i in 0..<3 {
                let z:Float=i==1 ? -3.517:Float(i)*15.857-16.507
                let x=sign*5.987
                post(x,z,0.136,4.644,0.091,Finish.charcoal)
                block(x-sign*0.403,z,4.678,0.982,0.244,0.138,Finish.slate)
                block(x-sign*0.56,z,4.55,0.511,0.206,0.119,Finish.beacon)
                glow(x-sign*0.56,z,4.404)
            }
            tier=2
            for i in 0..<42 {
                let x=sign*(Float(i)*0.746+0.376)
                slab(x,0,0.147,0.707,0.645,i%5==0 ? 0x95634e:0x78503d)
            }
            tier=0
        }
        for side:Float in [-1,1] {
            for i in 0..<19 {
                let x=side*(6.474+Float(i)*1.204)
                let c=V2(x,0)
                wallSegment(c,axis:[1,0],slot:i)
            }
            let angle:Float=side<0 ? 0.383:-0.527
            wallSegment([5.326*side,0.324],axis:[cos(angle),sin(angle)],slot:-1)
            brokenEnd(side)
        }
        tier=1
        for side:Float in [-1,1] {
            for i in 0..<7 {
                let z=side*(4.634+Float(i)*2.674)
                slab(0,z,0.142,10.814,0.046,Finish.slate)
                for s:Float in [-1,1] {
                    slab(s*4.772,z,0.158,1.064,0.184,Finish.brass)
                }
            }
            for i in 0..<7 {
                let x=side*(7.944+3.218*Float(i))
                block(x,2.189,0.321,0.471,0.379,0.209,Finish.charcoal,top:Finish.beacon)
                glow(x,2.189,0.397)
            }
        }
        tier=0
        // A low, sheltered oral-history gallery and an outdoor reading
        // garden sit behind the surviving concrete, preserving the gap.
        passageGallery()
        bronzeFlight()
        datum=5.121
    }

    private mutating func wallSegment(_ c:V2,axis:V2,slot:Int) {
        let normal=perp(axis),half:Float=0.594
        func point(_ x:Float,_ y:Float,_ z:Float)->V3 {
            xyz(c+axis*x+normal*z,y)
        }
        let tint=slot%3==0 ? 0xaaa79e:Finish.concrete
        let a=point(-half,0.257,0.128),b=point(half,0.257,0.128)
        let rise=V3(0,3.347,0)
        let offset=xyz(normal*0.268,0)
        quad(a,b,b+rise,a+rise,tint)
        quad(a-offset,b-offset,b+rise-offset,a+rise-offset,tint)
        quad(a,a-offset,a+rise-offset,a+rise,Finish.slate)
        quad(b,b-offset,b+rise-offset,b+rise,Finish.slate)
        beam(point(-half,0.313,-0.267),point(half,0.313,-0.267),1.17,Finish.concrete,0.174)
        tube(point(-half,3.594,0),point(half,3.594,0),0.171,0.171,Finish.pale,sides:7,cap:Finish.pale)
        // Below the coping a low relief records the street frontage in
        // plain, exposed concrete. The broken wall remains legible behind it.
        tier=1
        if slot>=0 {
            let lintel:Float=0.84+hashF(slot*71+51)*1.56
            let lo=point(-0.516,0.35,0.148),hi=point(0.516,0.35,0.148)
            let up=V3(0,lintel,0)
            let sill=V3(0,0.26+hashF(slot*138+39)*0.48,0)
            quad(lo,hi,hi+up,lo+up,0x898a86)
            tri(lo+up,hi+up,lo+up+sill+xyz(axis*0.516,0),0x767773)
            tier=2
            for j in 0..<(lintel>1.5 ? 3:1) {
                let level=0.62+Float(j)*0.41
                for x:Float in [-0.28,0.095] {
                    quad(point(x,level,0.163),point(x+0.166,level,0.163),
                         point(x+0.166,level+0.235,0.163),point(x,level+0.235,0.163),0x555651)
                }
            }
        }
        tier=2
        for x:Float in [-0.418,0.418] {
            tube(point(x,0.612,-0.143),point(x,0.612,-0.16),0.035,0.035,Finish.charcoal,sides:5,cap:Finish.charcoal)
        }
        tier=0
    }

    private mutating func brokenEnd(_ side:Float) {
        // Both faces share the same fracture and are stitched at the edge.
        let cut:[Float]=[1.224,0.827,0.908,0.446,0.737,0.323,0.41,0.259,0.153]
        let base=V2(side*4.794,0.61),axis=V2(-side*0.925,0.38)
        func point(_ j:Int,_ x:Float)->V3 {
            xyz(base+axis*x,0.298+Float(j)*0.367)
        }
        let reach=xyz(perp(axis)*(side*0.277),0)
        for i in 0..<(cut.count-1) {
            let a=point(i,0),b=point(i,cut[i]),c=point(i+1,cut[i+1]),d=point(i+1,0)
            quad(a,b,c,d,Finish.concrete)
            quad(a+reach,b+reach,c+reach,d+reach,Finish.slate)
            quad(b,c,c+reach,b+reach,0x877e72)
            if i==cut.count-2 {quad(c,d,d+reach,c+reach,Finish.pale)}
            if i%2==0 {
                tier=2
                let p=lerp(b,c,0.36)+reach*0.5
                let q=p+xyz(axis*0.254,0.167)
                tube(p,q,0.022,0.022,0x8d5037,sides:4)
                tube(q,q+V3(-side*0.109,0.202,0),0.022,0.022,0x8d5037,sides:4)
                tier=0
            }
        }
        for i in 0..<5 {
            let x=side*(4.242+Float(i)*0.667),z=1.542+0.417*cos(Float(i)*4.537)
            let base=Loop([x,z],[0.49,0.347],0.138,rotation:Float(i)*0.574,segments:1)
            let top=base.scaled(0.592).shifted([0.109,0.086])
            loft(base,0.129,top,0.427+sin(x)*0.139,Finish.concrete,top:Finish.slate)
        }
    }

    private mutating func passageGallery() {
        block(-17.817,-13.086,4.651,19.865,10.745,4.591,Finish.lobby,top:Finish.roof)
        block(-17.817,-13.086,5.121,22.311,13.29,0.47,0x8e4e36,top:Finish.planted,soffit:true)
        block(-25.749,-13.086,4.67,4.297,11.23,4.563,0x91523f,top:Finish.seam)
        door(-13.419,-7.707,4.114,0.127)
        tier=1
        for i in -8...8 {
            let x = -17.802+Float(i)*1.244
            if x < -15.723 || x > -11.318 {
                block(x,-7.258,4.664,0.128,0.823,4.556,Finish.cedar)
            }
            block(x,-18.633,4.651,0.177,0.591,4.556,Finish.timber)
        }
        block(-12.413,-7.029,4.164,8.35,1.851,0.768,SignPaint.chestnut.face,top:Finish.seam,soffit:true)
        notice("BERLIN",at:[-12.413,3.778,-6.081],height:0.637,paint:.chestnut)
        for i in 0...2 {
            let x = -24.444+Float(i)*6.449
            block(x,-13.63,5.643,4.954,3.628,0.537,Finish.steel,top:Finish.skylight)
            glow(x,-7.368,4.46)
        }
        tier=0
        let grove=Loop([18.133,-13.056],[10.532,7.53],1.393,segments:3)
        volume(grove,0.102,0.196,Finish.limestone,roof:Finish.deck)
        for line in 0...1 {
            let z:Float=line==0 ? -18.759:-7.589
            for j in 0..<5 {
                let x=9.868+Float(j)*4.11
                block(x,z,0.489,1.986,1.964,0.297,Finish.slate,top:Finish.planted)
                tree(x,z,5.758+0.58*sin(x),0.458)
                if j<4 {berlinBench(x+2.039,z,line==0 ? 1:-1)}
            }
        }
        // Inclined metal lecterns face the clear central aisle.
        for i in 0..<6 {
            let x=10.193+Float(i)*3.131
            let p=V3(x,1.096,-11.734),q=V3(x,1.413,-12.717)
            block(x,-12.41,1.288,0.249,0.304,1.146,Finish.slate)
            beam(p,q,1.848,0x8e4e36,0.056)
            tier=2
            let ink=V3(0,0.016,0)
            for j in 0..<6 {
                let left=lerp(p,q,0.183+0.109*Float(j))+ink+V3(-0.731,0,0)
                beam(left,left+V3(j%3==0 ? 0.659:0.822,0,0),0.041,Finish.pale)
            }
            beam(p+ink+V3(0.469,0,-0.002),q+ink+V3(0.469,0,0.002),0.53,i%2==0 ? Finish.steel:Finish.pale)
            tier=0
        }
    }

    private mutating func berlinBench(_ x:Float,_ z:Float,_ side:Float) {
        let previous=tier
        tier=1
        block(x,z,0.621,2.329,0.561,0.151,Finish.timber)
        block(x,z-0.257*side,1.047,2.337,0.114,0.29,Finish.cedar)
        for s:Float in [-1,1] {
            let a=x+s*0.766
            block(a,z,0.506,0.156,0.456,0.386,Finish.slate)
            block(a,z-0.24*side,0.942,0.093,0.079,0.491,Finish.steel)
        }
        tier=previous
    }

    /// Folded bronze birds rise from the wall ends. Their slim masts stay
    /// outside the pedestrian opening, leaving the historic line unbroken.
    private mutating func bronzeFlight() {
        for i in 0..<12 {
            let left=i<6
            let k=Float(i%6),side:Float=left ? -1:1
            let x=side*(14.387-1.683*k)
            let top=4.918+0.163*k*k+(left ? 1.154:0.41)*sin(k*2.68)
            let root=V3(x,0.216,-0.94)
            let p=V3(x-side*0.617*k,top,-1.562+sin(k*3.61)*0.807+side*0.418)
            let shade=i%3==0 ? Finish.brass:Finish.ceramic
            let heading=V3(-side*0.905,0.276,-0.418)
            let span=V3(0.418,0,-side*0.905)
            tier=1
            tube(root,p,0.044,0.026,Finish.steel,sides:5)
            tier=0
            for wing:Float in [-1,1] {
                let elbow=p+span*wing*0.683+V3(0,0.621,0)
                let tip=elbow+span*wing*0.897-heading*0.418+V3(0,0.242*sin(k*3.216),0)
                quad(p-heading*0.449,p+heading*0.22,elbow+heading*0.241,elbow-heading*0.298,shade)
                tri(elbow-heading*0.298,elbow+heading*0.241,tip,shade)
                tri(p+span*wing*0.163,p+heading*0.643,p-heading*0.746,0xa87546)
            }
            if i%3==0 {glow(root.x,root.z,0.317)}
        }
    }
}
