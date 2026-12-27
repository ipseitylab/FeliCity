import Foundation
import simd

extension Exterior {
    mutating func housingEstate(_ plan:HousingCourt) {
        half=plan.footprint*0.5
        block(0,0,0,w*2,d*2,0.44,Finish.concrete,top:Finish.grass)
        if spec.phase != 0 {construction();return}
        let layout=plan.passage
        courtPaths(plan)
        for (i,p) in plan.blocks.enumerated() {
            apartmentHouse(p,ordinal:i,edition:plan.edition)
        }
        courtGate(layout)
        datum=height
    }

    private mutating func apartmentHouse(_ p:V2,ordinal:Int,edition:BuildingEdition) {
        let x=p.x,z=p.y
        let span:Float=edition.choose(14.5,21.5,28.2)
        let depth:Float=edition.choose(11.1,13.5,16.3)
        let floors=max(2,spec.floors-(ordinal>1 && spec.floors>8 ? 2:0))
        let dy:Float=3.12,roof=Float(floors)*dy+0.56
        let face=z+depth/2,back=z-depth/2
        let stone=ordinal%2==1 ? 0xc4b8a7:0xd6cbbb
        let sides=ordinal%2==1 ? 0x887d75:0x897f76
        let bays=edition.choose(4,6,8),pitch=(span-1.28)/Float(bays)
        tier=0
        block(x,z,roof,span,depth,roof,stone,top:Finish.roof)
        block(x,z,3.54,span+0.32,depth+0.34,3.54,0x81786d,top:Finish.pale)
        block(x,z,roof+0.28,span+0.46,depth+0.6,0.32,0x635b53,top:Finish.roof,soffit:true)
        block(x,z-depth*0.19,roof+2.84,4.44,3.71,2.61,Finish.concrete,top:Finish.roof)
        block(x,face+0.24,3.03,3.1,0.24,2.89,Finish.graphite)
        block(x,face+1.19,3.4,5.45,3.05,0.28,Finish.brass,top:Finish.seam,soffit:true)
        for sign:Float in [-1,1] {
            let end=x+sign*(span*0.5-0.41)
            block(end,z,roof+0.56,0.47,depth+1.5,roof+0.54,sides,top:Finish.pale)
            block(x+sign*2.23,face+2.34,3.14,0.21,0.23,3.11,Finish.steel)
            block(x+sign*(span*0.5+0.012),z,roof-0.4,0.09,1.81,roof-3.86,Finish.curtain)
        }
        let openings=[face+0.04,back-0.04]
        for j in 0..<bays {
            let xc=x-span/2+0.64+(Float(j)+0.5)*pitch
            let loggia=j==0 || j==bays-1
            if loggia {
                block(xc,face+0.53,roof,pitch-0.03,1.15,roof-3.54,Finish.graphite,top:Finish.seam)
            }
            for k in 0..<floors {
                if k==0 && abs(xc-x)<2.05 {continue}
                let base=Float(k)*dy+0.54
                let bayWidth=pitch*(loggia ? 0.97:0.76)
                let a=xc-bayWidth/2,b=xc+bayWidth/2
                tier=k==1 ? 0:1
                for (side,surface) in openings.enumerated() {
                    let zz:Float=surface+(side==0 && loggia ? 1.105:0)
                    let h1=base+0.45,h2=base+2.58
                    quad([a,h1,zz],[b,h1,zz],[b,h2,zz],[a,h2,zz],Finish.living)
                    if tier==0 {tier=1}
                }
                let near=face+(loggia ? 1.189:0.13)
                if loggia {
                    block(xc,near,base+0.55,bayWidth+0.11,0.34,0.5,stone,top:Finish.pale,soffit:true)
                }
                tier=2
                for dx:Float in [-0.21,0.21] {
                    let u=xc+dx*bayWidth
                    quad([u,base+0.45,near],[u+0.049,base+0.45,near],
                         [u+0.049,base+2.58,near],[u,base+2.58,near],Finish.alloy)
                }
                block(xc,near,base+1.31,bayWidth,0.071,0.054,Finish.charcoal)
                if !loggia {block(xc,near,base+0.48,bayWidth+0.16,0.37,0.096,Finish.pale,soffit:true)}
            }
        }
        tier=1
        for sign:Float in [-1,1] {
            let edge=x+span*0.5*sign
            let duct=z-depth*0.30
            block(edge,duct,roof-0.29,0.76,1.22,roof-3.85,Finish.louvers,top:Finish.seam)
            block(x,z+sign*depth*0.5,roof+0.83,span+0.15,0.11,0.61,Finish.steel)
            block(x+sign*span*0.24,z-1.5,roof+0.89,2.35,1.53,0.68,Finish.louvers,top:Finish.alloy)
        }
        block(x,face+0.39,2.54,2.03,0.12,2.37,Finish.glass)
        block(x,face+0.46,2.58,0.11,0.049,2.43,Finish.alloy)
        let enamel:SignPaint=type == .eco ? .jade:edition.choose(.cobalt,.marine,.turquoise)
        block(x+2.24,face+0.203,2.35,1.31,0.065,0.84,Finish.brass)
        block(x+2.24,face+0.246,2.31,1.23,0.035,0.76,enamel.face)
        notice(String(format:"%02d",ordinal+1),at:[x+2.24,1.93,face+0.278],height:0.52,paint:enamel)
        glow(x,face+0.93,2.9)
        if type == .eco || (edition == .regional && ordinal==3) {
            block(x,z+1.87,roof+0.61,span*0.77,2.71,0.37,Finish.pale,top:Finish.planted)
            for i in -1...1 {tree(x+Float(i)*3.2,z+1.92,2.7,roof+0.62)}
        }
        panels([x,back+1.55],roof+0.38,edition.choose(3,4,6),rows:1)
        tier=0
    }
}

extension Exterior {
    private mutating func courtPaths(_ plan:HousingCourt) {
        let lane=plan.loopZ
        let forecourt=plan.gateX
        let halfDepth:Float=plan.edition.choose(5.55,6.75,8.15)
        let back=plan.blocks[0].y+halfDepth+4.5
        slab(0,0,0.025,w*2-4.9,d*2-5.3,Finish.grass)
        slab(0,(back+lane)/2,0.082,3.8,lane-back+2.6,Finish.tile)
        for p in plan.blocks {
            let z=p.y+halfDepth
            slab(p.x,z+2.22,0.083,3.89,4.7,Finish.tile)
            slab(p.x/2,z+4.46,0.077,abs(p.x)+3.87,2.41,Finish.concrete)
        }
        let y:Float=0.13
        slab(0,lane,y,2*forecourt+4.41,4.59,Finish.asphalt)
        for sign:Float in [-1,1] {
            let x=forecourt*sign
            slab(x,d-(d-lane)/2,y+0.004,4.47,d-lane,Finish.asphalt)
            let u=x-2.20*sign
            quad([u,y+0.009,lane+2.2],[u,y+0.009,lane+4.53],[u-2.36*sign,y+0.009,lane+2.2],
                 [u-2.36*sign,y+0.009,lane+1.97],Finish.asphalt)
            let edge=w*sign-sign*0.263
            block(edge,0,1.12,0.35,d*2-0.29,1.12,0xb4ab9b,top:Finish.slate)
            block(edge,0,1.72,0.12,d*2-0.28,0.67,Finish.screen)
            block(edge,0,1.79,0.18,d*2-0.27,0.081,Finish.charcoal)
            tier=1
            let sections=Int(ceil(2*d/4.9))
            for j in 0...sections {
                let p=(2*d-0.66)*(Float(j)/Float(sections)-0.5)
                block(edge,p,1.96,0.41,0.41,1.96,Finish.limestone,top:Finish.slate)
            }
            for j in 0..<Int(d/3.9) {
                let pos=Float(j)*6.7-d+3.22
                if pos<lane-6.91 {tree(edge-sign*1.49,pos,4.5+hashF(j*457)*3.1)}
            }
            let inner:Float=plan.edition == .regional ? 5.1:4.3
            for j in 0...2 {
                let z=mixF(back+3.44,lane-4.5,Float(j)*0.5)
                tree(sign*inner,z,3.92+hashF(j*739)*2.65)
            }
            tier=0
        }
        block(0,-d+0.34,1.45,w*2-0.31,0.28,1.45,0xb4ab9b,top:Finish.slate)
        block(0,-d+0.34,1.91,w*2-0.32,0.14,0.49,Finish.screen)
        for j in -3...3 {tree(Float(j)*(w-4)/3,-d+2.78,4.5+hashF(j+6)*2.15)}
        for i in -2...2 {slab(Float(i)*0.7,lane,y+0.017,0.36,4.04,Finish.stripe)}
        if plan.edition != .local {
            let x:Float=plan.edition == .regional ? 23:17,z:Float=5.4
            slab(x,z,0.073,18.39,14.2,Finish.terra)
            slab(x,z,0.086,17.2,12.89,0x527976)
            for k:Float in [-1,1] {
                slab(x+7.61*k,z,0.097,0.081,11.21,Finish.stripe)
                slab(x,z+5.59*k,0.097,15.21,0.081,Finish.stripe)
                let path=x+9.87*k
                for j in 0..<3 {tree(path,z-6.3+Float(j)*5.91,4.27+Float(j)*0.64)}
                tier=1
                post(x+k*8.23,z,0,3.27,0.079,Finish.steel)
                block(x+k*8.01,z,3.63,0.089,1.7,1.04,Finish.white)
                ring(x+k*7.58,z,3.05,0.24,0.048,0xd7603b,sides:14)
                tier=0
            }
            ring(x,z,0.113,1.78,0.083,Finish.stripe,sides:24)
            slab(x,z,0.103,0.084,11.15,Finish.stripe)
            slab(x*0.5,z+9.09,0.083,x+2.6,2.73,Finish.tile)
            for j in 0...2 {courtBench(x+Float(j-1)*4.9,z+7.35)}
        }else{
            for k:Float in [-1,1] {
                courtBench(k*11,7.15)
                tree(14*k,8.5,4.75)
                tree(18*k,5.93,5.2)
            }
        }
        for side:Float in [-1,1] {
            for z:Float in [back+0.7,lane-3.53] {
                let x=side*2.44
                post(x,z,0,3.05,0.061,0x474541)
                block(x,z,3.26,0.34,0.34,0.44,0xffe4ae,top:Finish.graphite)
                glow(x,z,3.07)
            }
        }
    }
    private mutating func courtBench(_ x:Float,_ z:Float) {
        tier=1
        for k:Float in [-1,1] {block(x+k*0.86,z,0.56,0.14,0.58,0.57,Finish.charcoal)}
        block(x,z,0.63,2.56,0.67,0.13,Finish.cedar)
        block(x,z+0.29,1.05,2.56,0.12,0.38,Finish.cedar)
        tier=0
    }
}


extension Exterior {
    /// A stone threshold, paired guard rooms and deep layered eaves. The
    /// garage has its own mouth so a fire engine can clear the entry court.
    private mutating func courtGate(_ gate:DriveLayout) {
        let z=d-2.45,q=gate.exitX,width=q+3.24
        let bronze=0x745943,ink=0x333334,pier=0xdbd0bd
        let plaza:Float=2*(q-3.11)
        slab(0,d-2.73,0.091,plaza,5.45,Finish.tile)
        let gap=gate.mouthX,x1=gap+2.46
        slab(gap,d-5.91,0.11,4.63,11.82,Finish.asphalt)
        block(gap,d-12.01,3.19,4.57,0.27,3.14,0x17191a)
        block(gap,d-11.7,3.68,5.2,2.02,0.47,Finish.slate,top:Finish.seam,soffit:true)
        for side:Float in [-1,1] {
            block(gap+side*2.38,d-11.62,3.33,0.35,2.19,3.32,pier)
            block(gap+side*2.41,d-6.66,0.43,0.36,8.95,0.43,Finish.pale)
            block(gap+side*2.36,d-2.1,1.34,0.21,0.31,1.33,Finish.graphite)
        }
        let walls:[(Float,Float)]=[(-w+0.22,gap-2.52),(x1,-width+0.28),(width-0.28,w-0.22)]
        for (a,b) in walls where b-a>0.05 {
            let m=(a+b)/2
            block(m,z,1.03,b-a,0.33,1.03,pier,top:Finish.slate)
            block(m,z,1.86,b-a,0.15,0.85,Finish.screen)
            block(m,z,1.94,b-a,0.17,0.093,bronze)
            if b-a>5 {
                let n=Int(ceil((b-a)/4))
                for j in 1..<n {
                    let u=mixF(a,b,Float(j)/Float(n))
                    block(u,z,2.14,0.41,0.41,2.14,pier,top:ink)
                    block(u,z,2.26,0.47,0.47,0.12,bronze)
                    if b>0 {tree(u,z-1.57,4.24+hashF(j)*2.7)}
                }
                block(m,z+0.71,0.54,b-a-0.83,0.89,0.58,Finish.limestone,top:Finish.planted)
            }
        }
        for sign:Float in [-1,1] {
            let booth=(q-3.98)*sign,u=(q+2.82)*sign
            block(booth,z,3.17,2.45,2.79,3.17,bronze)
            block(booth,z+0.12,2.46,2.54,2.81,1.45,Finish.glass)
            block(booth,z,1.08,2.59,2.99,0.18,Finish.pale)
            block(booth,z,3.36,3.12,3.25,0.24,ink,top:Finish.seam,soffit:true)
            for delta:Float in [-1.18,0,1.18] {
                block(booth+delta,z+1.55,2.56,0.078,0.113,1.55,Finish.steel)
            }
            for x in [u,booth] {
                block(x,z-0.35,5.11,0.62,1.25,5.12,pier)
                block(x,z-0.29,0.58,0.82,1.52,0.58,Finish.slate)
                block(x,z,4.92,1.14,1.94,0.57,bronze,top:Finish.brass)
            }
            block(u,z+0.4,3.68,0.24,0.16,2.52,bronze)
            block(u,z+0.49,3.62,0.118,0.036,2.41,0xffe1a6)
            block(sign*(q+2.17),z+1.39,1.17,0.36,0.49,1.14,ink)
            let x=sign*(q+2.15)
            block(x,z+1.39,1.08,0.39,0.51,0.12,0x58b687)
            tier=1
            // Barrier arms stand upright while this access is open.
            for j in 0..<8 {
                block(x,z+1.39,1.54+Float(j)*0.35,0.106,0.111,0.35,j%2==0 ? 0xcd4637:Finish.stripe)
            }
            for j in 0..<3 {
                let v=sign*(2.53+Float(j)*0.52)
                post(v,z+0.62,0,1.08,0.062,Finish.steel)
            }
            tier=0
            glow(booth,z+0.96,3.23)
        }
        block(0,z,5.18,width*2+0.21,3.56,0.37,bronze,top:Finish.slate,soffit:true)
        block(0,z,5.42,width*2+1.42,4.37,0.27,ink,top:Finish.seam,soffit:true)
        block(0,z,5.51,width*2+1.63,4.44,0.092,Finish.brass,top:Finish.seam)
        block(0,z-0.17,5.99,plaza+4.92,3.12,0.53,pier)
        block(0,z-0.17,6.22,plaza+5.94,4.21,0.28,ink,top:Finish.seam,soffit:true)
        block(0,z+2.2,5.80,6.37,0.42,1.24,ink,soffit:true)
        for y:Float in [4.64,5.79] {block(0,z+2.416,y,6.39,0.042,0.047,Finish.brass)}
        for dx:Float in [-3.12,3.12] {block(dx,z+2.415,5.76,0.043,0.048,1.13,Finish.brass)}
        tier=1
        block(gap,d-10.61,3.64,1.07,0.11,0.91,SignPaint.cobalt.face)
        notice("P",at:[gap,3.18,d-10.54],height:0.66,paint:.cobalt)
        let ribs=Int((width-4.43)*4)
        for sign:Float in [-1,1] {
            for j in 0..<ribs {
                block(sign*(3.55+Float(j)*0.25),z,4.93,0.09,3.41,0.29,Finish.cedar)
            }
        }
        notice("云栖里",at:[0,5.21,z+2.438],height:1.026,width:5.92)
        tier=0
    }
}


