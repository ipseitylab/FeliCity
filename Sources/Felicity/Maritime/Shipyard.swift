import Foundation
import simd

/// The sheer, bilge, chine, boot stripe, deckhouse and bulwark share the
/// same measured hull lines. Local x runs aft to bow, y=0 is the waterline.
extension Exterior {
    init(hull:SeaHull,loaded:Bool) {
        self.init(componentSize:V2(hull.length,hull.beam))
        if hull.freight {cargoHull(hull,loaded:loaded);return}
        let small=hull == .seineBoat,cat=hull == .passengerCat
        let top:Float=hull == .oceanCarrier ? 10.6:small ? 1.34:cat ? 1.5:hull == .vehicleShip ? 4.5:3.37
        let positions:[Float]=[-1,-0.96,-0.86,-0.64,0.27,0.49,0.66,0.79,0.89,0.965,1]
        let beam:[Float]=[0.77,0.88,0.972,1,1,0.986,0.911,0.742,0.49,0.217,0.014]
        let keel:[Float]=[0.12,0.14,0.16,0.20,0.22,0.23,0.26,0.32,0.37,0.51,0.65]
        let bands:[Float]=[-hull.draft*0.78,-0.43,0.17,0.26,top-0.18,top]
        let paints=[0x463a35,0x9a4031,0x35383c,hull.color,0xe1e4d8]
        func side(_ i:Int,_ j:Int,_ sign:Float)->V3{
            let u=positions[i]
            let flare:Float=j==0 ? 0.55:j<4 ? 0.93:1
            let shear=j<4 ? 0:keel[i]*top-0.18*top
            let stem=j>3 ? 0:max(0,u-0.6)*0.097
            return V3((u-stem)*w,bands[j]+shear,sign*beam[i]*d*flare)
        }
        for i in 1..<positions.count {
            for sign:Float in [-1,1] {
                for j in 1..<bands.count {
                    quad(side(i-1,j-1,sign),side(i,j-1,sign),side(i,j,sign),side(i-1,j,sign),paints[j-1])
                }
                tier=1
                let a=side(i-1,5,sign),b=side(i,5,sign),v=V3(0,small ? 0.42:0.74,0)
                tube(a,a+v,0.038,0.038,Finish.steel,sides:4)
                tube(a+v,b+v,0.036,0.036,Finish.alloy,sides:4)
                tier=0
            }
            quad(side(i-1,5,-1),side(i,5,-1),side(i,5,1),side(i-1,5,1),small ? Finish.deck:0x68726f)
        }
        for j in 1..<bands.count {
            for i in [0,positions.count-1] {quad(side(i,j-1,-1),side(i,j-1,1),side(i,j,1),side(i,j,-1),paints[j-1])}
        }
        let pilot:Float=small ? w*0.18:cat ? w*0.41:hull == .vehicleShip ? w*0.42 : -w*0.7
        let wheel:Float=small ? 4.37:cat ? 5.32:hull.mast-5.4
        let cross=d*(small ? 1.5:1.64)
        let depth:Float=small ? 4.3:cat ? 7.8:11.4
        if hull == .vehicleShip {
            block(-w*0.115,0,wheel-2,w*1.67,d*1.89,wheel-top-1.82,Finish.pearl,top:Finish.roof)
            tier=1
            for sign:Float in [-1,1] {
                block(-w*0.115,d*0.947*sign,top+2.1,w*1.64,0.085,1.06,0x227f84)
                for i in 0..<16 {block(Float(i)*3.22-27,sign*d*0.948,wheel-3.1,2.43,0.105,0.62,Finish.louvers)}
            }
            block(-w*0.958,0,top+5.6,0.56,d*1.44,5.8,Finish.graphite)
            for j in -3...3 {block(-w*0.97,Float(j)*1.6,top+5.55,0.3,0.25,5.7,Finish.steel)}
            tier=0
        }
        if cat {block(-1.6,0,3.71,16.2,6.81,2.4,Finish.curtain)}
        let base=hull == .vehicleShip ? wheel-2.3:top-0.18
        block(pilot,0,wheel-1.12,depth*0.84,cross*0.81,wheel-1.12-base,Finish.pearl,top:Finish.alloy)
        block(pilot,0,wheel-0.26,depth,cross,1.02,0x304858)
        block(pilot,0,wheel,depth+0.32,cross+0.33,0.27,Finish.white,top:Finish.slate,soffit:true)
        tier=1
        for sign:Float in [-1,1] {
            let z=sign*cross/2
            for j in 0...4 {
                let x=pilot+(Float(j)/4-0.5)*depth
                block(x,z,wheel-0.24,0.095,0.11,1.04,Finish.pearl)
            }
            for j in 0...6 {
                let y=Float(j)/6-0.5
                block(pilot+sign*depth/2,y*cross,wheel-0.23,0.1,0.095,1.09,Finish.pearl)
            }
            if !small {
                block(pilot,z*1.06,wheel-1,depth*1.09,1.3,0.26,Finish.white,soffit:true)
                for j in 0..<max(0,Int((wheel-2.25-base)/2.28)) {
                    let y=base+Float(j)*2.28+1.29
                    block(pilot,0,y+0.25,depth*0.91,cross*0.9,0.17,Finish.pale,soffit:true)
                    for k in -2...2 {block(pilot+Float(k)*1.45,z*0.81,y,0.85,0.13,0.66,0x304858)}
                }
            }
            post(pilot,z,wheel,wheel+0.64,0.072,Finish.steel,sides:5,cap:sign>0 ? 0x00996f:0xbf3323)
        }
        post(pilot,0,wheel,hull.mast,0.129,Finish.alloy)
        block(pilot,0,hull.mast-0.82,0.13,min(3.71,cross),0.13,0x43494e)
        block(pilot+0.45,0,wheel+0.97,0.35,1.72,0.16,Finish.white)
        for sign:Float in [-1,1] {
            tube([pilot, hull.mast-0.49,0],[pilot-1,wheel,sign*cross*0.25],0.022,0.026,Finish.steel,sides:4)
            post(pilot-1.1,sign*cross*0.23,wheel,wheel+0.65,0.263,Finish.white)
        }
        tier=0
        switch hull {
        case .seineBoat:
            for sign:Float in [-1,1] {
                let z=sign*d*0.81
                tube([-5.1,top,z],[-6.28,5.2,z],0.14,0.13,0xd69832)
                tube([-3.1,top,z],[-6.28,5.12,z],0.09,0.09,0xdeb342)
                tier=2
                for j in 0..<7 {post(Float(j)*1.64-6.1,z*1.208,0.62,1.28,0.217,Finish.rubber)}
                tier=0
            }
            tube([-6.28,5.21,-2.47],[-6.28,5.21,2.47],0.13,0.13,0xcb9532)
            tube([-5.09,2.14,-1.37],[-5.09,2.14,1.37],0.66,0.66,Finish.jade,sides:12,cap:Finish.charcoal)
            tier=1
            for j in -4...4 {
                let z=Float(j)*0.306
                tube([-5.09,2.14,z],[-5.09,2.14,z+0.061],0.69,0.69,0x86a098,sides:10)
            }
            if loaded {for j in -1...1 {block(-2.36,Float(j)*1.16,2.39,1.54,1.01,1,0xd4bc81,top:0x78a4ac)}}
        default:break
        }
        tier=2
        for sign:Float in [-1,1] {
            post(w*0.72,sign*d*0.47,top,top+0.61,0.17,Finish.steel)
            post(w*0.72,sign*d*0.47,top+0.52,top+0.72,0.29,Finish.graphite)
        }
    }

    mutating func seaBox(_ x:Float,_ z:Float,_ base:Float,seed:Int) {
        let colors=[0x2f5b70,0x984238,0x477889,0x9b6337,0xb6c1bc,0x507d73,0x4b544d,0xce7840]
        let tint=colors[abs(seed)%colors.count],level=tier
        block(x,z,base+2.58,6.05,2.43,2.58,tint,top:tint)
        tier=2
        for sign:Float in [-1,1] {
            block(x+3.03*sign,z,base+2.51,0.049,0.076,2.43,0x4e4d49)
            block(x,sign*1.181+z,base+2.609,6.08,0.105,0.103,Finish.steel)
        }
        tier=level
    }
}
