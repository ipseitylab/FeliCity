import Foundation
import simd

extension Exterior {
    mutating func advancedCampus(_ branch:SpecialUse) {
        switch branch {
        case .shipbuilding,.dryDock:marineYard(branch == .dryDock)
        case .spaceport:launchComplex()
        case .orbitalPark:assemblyHangar()
        default:technologyPlant(branch)
        }
        tier=0
    }

    // The reception wing, mechanical bridge and truck gate face the street.
    // Land behind them buys more bays and parallel mechanical runs.
    private mutating func technologyPlant(_ branch:SpecialUse) {
        let lab=branch == .lifeScience,display=branch == .displayWorks,lens=branch == .opticsWorks
        let memory=spec.yield == .dramChip || spec.yield == .nandChip
        let paint=lab ? 0x049589:display ? 0x2361b5:lens ? 0x426274:memory ? 0x5366ab:0x1479ad
        let tag=lab ? "HELIX":display ? "NOVA":lens ? "IRIS":memory ? "MEM":"FAB"
        let h:Float=lab ? 13.7:lens ? 11.7:display ? 14.6:17.3
        let z = -0.32*d,x = -0.14*w
        let width=1.46*w,depth=1.08*d
        block(x,z,h,width,depth,h,lab ? Finish.white:Finish.ceramic,top:Finish.roof)
        screen(x,z,h,width,depth,0.62,Finish.pale)
        for k in 0..<(lab ? 3:2) {
            let y=h-1.36-Float(k)*3.88
            block(x,z,y,width+0.17,depth+0.17,lab ? 2.23:1.14,lab ? Finish.jade:Finish.curtain)
            block(x,z,y+0.24,width+0.29,depth+0.28,0.24,paint)
        }
        let rows=clamp(Int(width/5.4),2,16),step=width/Float(rows)
        let units=clamp(Int(depth/4.9),1,9)
        for i in 0..<rows {
            let u=x-width/2+(Float(i)+0.5)*step
            tier=1
            block(u,z,h+0.41,step*0.76,depth*0.86,0.38,Finish.louvers)
            if i%3==1 || display {
                block(u,z,h+0.85,step*0.69,depth*0.83,0.44,lens ? Finish.skylight:Finish.solar)
            }else{
                for j in 0..<units {
                    let v=z+depth*0.82*((Float(j)+0.5)/Float(units)-0.5)
                    chiller(u,v,h+0.41,min(step*0.72,3.5))
                }
            }
            tier=2
            block(u-step*0.44,z,h+0.63,0.17,depth*0.87,0.6,Finish.alloy)
            block(u,d*0.22+0.1,h-0.14,0.18,0.38,h-0.16,Finish.pale)
        }
        tier=0
        let r=min(2.77,min(w*0.139,d*0.146))
        for j in 0..<3 {
            let v=d*(Float(j)*0.357-0.686),u=w*0.78
            let rise=h*(j==2 ? 0.61:0.82)
            post(u,v,0,rise,r,Finish.alloy,sides:18)
            post(u,v,rise*0.68,rise*0.82,r+0.05,paint,sides:18)
            tube([u,rise,v],[u,rise+0.49,v],r,0.17,Finish.pale,sides:18,cap:Finish.steel)
            tier=1
            tube([u,3.82,v],[w*0.56,3.82,v],0.21,0.21,Finish.steel)
            tier=0
        }
        let lobbyX = -w*0.411,front=d*0.614
        let lobby=Loop([lobbyX,d*0.439],[w*0.45,d*0.175],lab || lens ? min(w*0.39,d*0.17):0.47,segments:7)
        for i in 0..<(lab ? 3:2) {
            let y=Float(i)*4.23
            volume(lobby,y,y+3.75,Finish.curtain)
            volume(lobby.scaled(1.04),y+3.73,y+4.23,Finish.white,roof:lab ? Finish.planted:Finish.seam,bottom:Finish.pale)
        }
        block(lobbyX,d*0.25,7.92,w*0.39,d*0.19,3.61,Finish.jade,top:Finish.pale,soffit:true)
        nameplate(tag,lab ? .jade:lens ? .marine:.cobalt,at:[lobbyX,6.25,front+0.23],width:min(8,w*0.68),height:1.47)
        block(lobbyX,front+0.78,3.67,min(9,w*0.71),2.18,0.23,paint,soffit:true)
        let bays=max(1,Int(w*0.49/4.6)),bay=w*0.48/Float(bays)
        for j in 0..<bays {
            let u=w*0.074+(Float(j)+0.5)*bay
            tier=1
            block(u,d*0.22+0.22,4.42,min(4.02,bay*0.87),0.24,4.42,Finish.shutter)
            block(u,d*0.22+0.67,4.75,bay*0.97,1.75,0.32,paint,soffit:true)
            slab(u+0.46*bay,d*0.513,0.043,0.11,d*0.487,Finish.stripe)
        }
        tier=0
        for i in 0..<4 {
            let u=w*(Float(i)*0.45-0.8)
            if u>0 && u<w*0.59 {continue}
            streetPlanter(u,d*0.79,w*0.29)
            tree(u,d*0.79,3.91)
        }
        datum=h
    }

    private mutating func assemblyHangar() {
        let tall=spec.yield == .launchVehicle || spec.yield==nil
        let h:Float=tall ? 28:18
        block(-w*0.23,-d*0.19,h,w*1.23,d*1.32,h,Finish.seam,top:Finish.roof)
        let z=d*0.47
        for sign:Float in [-1,1] {
            let x=w*(-0.23+sign*0.189)
            block(x,z+0.12,h-3.81,w*0.375,0.34,h-3.81,Finish.shutter)
            block(x+sign*w*0.19,z+0.36,h-3.43,0.41,0.41,h-3.43,Finish.alloy)
            for j in 0..<4 {
                block(x,z+0.32,3+Float(j)*(h-6)/5,w*0.314,0.14,0.53,Finish.curtain)
            }
            slab(x+sign*w*0.267,d*0.71,0.042,0.12,d*0.45,0xf9bd41)
        }
        block(-w*0.23,-d*0.19,h-1,w*1.241,d*1.331,1.85,0x234970)
        nameplate("AERO",.marine,at:[-w*0.23,h-1.93,z+0.23],width:min(11,w*0.86),height:1.76)
        let n=max(2,Int(d/3.22))
        for j in 0..<n {
            let v=d*(-0.79+1.2*(Float(j)+0.5)/Float(n))
            block(-w*0.23,v,h+0.42,w*1.07,d*0.594/Float(n),0.42,Finish.skylight)
        }
        block(0.647*w,-d*0.25,9.81,0.459*w,1.14*d,9.81,Finish.ceramic,top:Finish.roof)
        for j in 1...3 {block(w*0.647,-d*0.25,Float(j)*3,0.47*w,d*1.15,1.32,Finish.curtain)}
        chiller(w*0.647,-d*0.27,9.81)
        post(w*0.62,d*0.58,0,13.2,min(2.16,w*0.154),Finish.white,sides:20)
        datum=h
    }

    private mutating func marineYard(_ dock:Bool) {
        let cx = -w*0.247,red=0xc3422b,blue=0x215470
        let beamWidth=min(w*0.409,d*0.29)
        slab(cx,-d*0.127,0.04,w*1.06,d*1.673,Finish.concrete)
        slab(cx,-d*0.13,0.081,w*0.934,d*1.63,dock ? 0x32505c:Finish.deck)
        for side:Float in [-1,1] {
            let x=cx+side*w*0.546
            block(x,-d*0.14,0.33,0.39,d*1.63,0.33,Finish.steel)
            slab(x+side*0.49,-d*0.14,0.043,0.17,d*1.63,0xf1bb4c)
        }
        if dock {
            let depth=d*0.71,h=min(8.6,beamWidth*0.81)
            let shape=Loop([cx,-d*0.135],[beamWidth,depth],beamWidth*0.95,segments:10)
            volume(shape.scaled(0.94),0.16,h*0.33,0x993d2b)
            volume(shape,h*0.33,h,blue,roof:Finish.steel)
            block(cx,d*0.26,h+4.62,beamWidth*1.58,d*0.293,4.62,Finish.ceramic)
            block(cx,d*0.26,h+6.73,beamWidth*1.89,d*0.227,2.13,Finish.curtain,top:Finish.white,soffit:true)
            post(cx,d*0.26,h+6.62,h+11.3,0.146,Finish.steel)
            tier=1
            if d>21 {
                // Bridge wings, stacked decks and funnel over the engine room.
                for k in 1...3 {
                    let y=h+Float(k)*1.41
                    block(cx,d*0.26,y,beamWidth*1.61,d*0.298,0.51,Finish.curtain)
                    block(cx,d*0.26,y+0.18,beamWidth*1.64,d*0.301,0.16,Finish.pale)
                }
                block(cx,d*0.26,h+6.92,beamWidth*1.94,d*0.232,0.25,Finish.white)
                block(cx,d*0.26,h+9.67,4.83,0.21,0.18,Finish.steel)
                for s:Float in [-1,1] {
                    let x=cx+s*beamWidth*0.56
                    post(x,d*0.46,h,h+6.37,beamWidth*0.124,0xc25032,sides:14)
                    post(x,d*0.46,h+6.37,h+7.21,beamWidth*0.126,Finish.charcoal,sides:14)
                    for i in 0..<15 {
                        let z=d*(Float(i)*0.073-0.68)
                        let u=cx+s*beamWidth*0.968
                        post(u,z,h,h+0.92,0.071,Finish.pale,sides:5)
                        if i<14 {block(u,z+0.0365*d,h+0.95,0.088,0.074*d,0.085,Finish.pale)}
                    }
                }
            }
            tier=0
            for i in 0..<4 {
                let z = -d*(0.04+Float(i)*0.149)
                block(cx,z,h+0.6,beamWidth*1.65,d*0.132,0.63,Finish.seam)
                for s:Float in [-1,1] {
                    block(cx+s*beamWidth*0.83,z,h+0.93,0.13,d*0.127,0.76,0xecae43)
                }
            }
        }else{
            for i in 0..<5 {
                let z=d*(-0.73+Float(i)*0.275)
                block(cx,z,1.1,w*0.79,d*0.23,1.05,blue)
                for s:Float in [-1,1] {block(cx+s*w*0.38,z,4.21,0.41,d*0.23,3.14,red)}
            }
        }
        let h:Float=dock ? 24:15
        for z in [-d*0.478,d*0.115] {
            for s:Float in [-1,1] {
                let x=cx+s*w*0.546
                block(x,z,1.61,1.15,d*0.278,1.55,Finish.graphite)
                for t:Float in [-1,1] {
                    tube([x,1.46,z+t*d*0.113],[x,h,z+t*0.53],0.66,0.41,red)
                }
            }
            block(cx,z,h+2.35,w*1.35,2.21,2.35,red,top:Finish.terra,soffit:true)
            block(cx-w*0.196,z,h+3.57,2.37,2.05,1.25,Finish.graphite)
            for i:Float in [-1,1] {post(cx-w*0.196+i*0.71,z,h-4.74,h,0.061,Finish.steel)}
            block(cx-w*0.196,z,h-4.61,2.06,0.63,0.49,0xf4b632)
            tier=1
            block(cx+w*0.51,z+1.18,h-0.36,1.93,1.74,2.12,Finish.curtain,top:0xf69c21,soffit:true)
            block(cx,z+1.16,h+2.46,w*1.34,0.57,0.18,Finish.pale)
            block(cx,z+1.39,h+3.29,w*1.34,0.082,0.071,0xe3b43a)
            for j in -6...6 {post(cx+Float(j)*0.108*w,z+1.39,h+2.45,h+3.3,0.051,0xe4b638,sides:5)}
            for s:Float in [-1,1] {
                for j in 0..<6 {
                    let y=1.6+Float(j)*(h-1.6)/6
                    let gap=d*0.11*(1-y/h)+0.47
                    let sign:Float=j%2==0 ? 1:-1
                    let u=cx+s*w*0.546
                    tube([u,y,z+sign*gap],[u,y+(h-1.6)/6,z-sign*(gap-d*0.017)],0.156,0.156,red)
                }
            }
            tier=0
        }
        block(w*0.641,-d*0.14,8.84,w*0.457,d*1.413,8.84,Finish.seam,top:Finish.roof)
        block(w*0.641,-d*0.14,7.85,w*0.47,d*1.427,1.27,blue)
        nameplate("DOCK",.marine,at:[w*0.641,5.79,d*0.568+0.19],width:min(7,w*0.402),height:1.18)
        if d>21 {
            let n=Int(d/3.84)
            for j in 0..<n {
                let v=d*(-0.72+1.16*(Float(j)+0.5)/Float(n))
                block(w*0.641,v,9.26,w*0.39,1.91,0.42,Finish.skylight)
                for s:Float in [-1,1] {
                    let x=cx+s*w*0.73
                    post(x,v,0,1.01,0.22,Finish.graphite,sides:8,cap:0xfbb940)
                    slab(x,v+0.92,0.049,w*0.086,0.13,0xfbb940)
                }
            }
        }
        datum=8.84
    }
}
