import Foundation
import simd

extension Exterior {
    /// A ground-floor podium and separately inhabited upper floors. The
    /// service face stays behind the kitchen windows on both corner plots
    /// and paired blocks. Dimensions below are in the building's local frame.
    mutating func cityApartments() {
        let twin=edition == .regional,shops=type == .mixed
        let social=type == .affordable
        let stone=shops ? edition.choose(Finish.clinker,Finish.limestone,Finish.ceramic)
                          :social ? Finish.pale:edition.choose(Finish.limestone,Finish.white,Finish.limestone)
        let trim=shops ? Finish.terra:social ? Finish.clinker:Finish.cedar
        let ledge=shops ? Finish.pale:Finish.limestone
        let span=w*(twin ? 1.77:1.72)
        let base:Float=shops ? 4.36:3.69
        let z:Float = -d*0.081
        let depth:Float=d*(shops ? 1.09:1.239)
        let front=z+depth/2
        let ground:Float=shops ? 2.03:0.62
        let lip=front+ground
        block(0,z,base-0.14,span-0.46,depth,base-0.14,shops ? Finish.display:Finish.limestone,top:0)
        block(0,z+ground/2,base,span+0.09,depth+ground+0.19,0.29,ledge,top:Finish.deck,soffit:true)
        slab(0,(d+front)/2,0.057,span+0.49,d-front,Finish.deck)
        if shops {
            let n=twin ? 5:3
            let pitch=(span-0.52)/Float(n)
            for j in 0...n {
                let x=(Float(j)-Float(n)*0.5)*pitch
                block(x,lip-0.16,base-0.24,0.43,0.54,base-0.24,stone)
                tier=1
                block(x,lip-0.16,0.58,0.52,0.61,0.55,Finish.charcoal)
                if j<n {
                    let centre=x+pitch/2
                    let isDoor=j==n/2
                    door(centre,front,min(2.16,pitch*0.6))
                    if isDoor {
                        block(centre,front+0.085,3.62,pitch-0.13,0.18,0.71,Finish.timber)
                    } else {
                        let names=["日生咖啡","书店","面包坊","花店","茶室"]
                        shopSign(names[j],at:V3(centre,3.31,front+0.27),width:pitch-0.27)
                    }
                }
                tier=0
            }
        }else{
            let cap=min(4.87,w*0.54)
            door(0,front,cap-1.48)
            awning(0,front,3.19,cap,1.79,Finish.brass)
            for s:Float in [-1,1] {
                let width=span/2-cap/2-1.04
                let p=s*(cap/2+width/2+0.21)
                block(p,front+0.039,2.99,width,0.134,2.43,Finish.living)
                block(p,front+0.13,0.62,width+0.15,0.28,0.11,Finish.pale)
                tier=1
                for k in -1...1 {block(p+Float(k)*width*0.31,front+0.15,3.01,0.106,0.10,2.46,Finish.cedar)}
                tier=0
            }
        }
        for j in 0..<(twin ? 2:1) {
            let count=max(0,spec.floors-1-(j==1 && spec.floors>6 ? (social ? 1:2):0))
            guard count>0 else{continue}
            let span=w*(twin ? 0.798:1.535)
            let x=twin ? (j==0 ? -1:Float(1))*w*0.438:0
            let side:Float=twin ? (j==0 ? 0.066:-0.06):0
            let rear=z-depth/2+0.83
            let z1=lip-d*0.041+side
            let top=base+Float(count)*3.13
            let center=(rear+z1)*0.5
            let bays=twin || edition == .local ? 4:6
            let pitch=(span-0.58)/Float(bays)
            block(x,center,top,span,z1-rear,top-base,stone,top:Finish.roof)
            block(x,center,top+0.19,span+0.32,z1-rear+0.43,0.24,ledge,top:Finish.roof,soffit:true)
            block(x,rear-0.33,top+0.14,1.46,0.79,top-base+0.18,trim,top:Finish.seam)
            // Long grilles conceal vertically stacked condensers. Put the
            // kitchen window and the bedroom return on opposite sides.
            for s:Float in [-1,1] {
                let end=x+span/2*s
                let strip=rear+1.63
                block(end,strip,top-0.11,0.842,1.14,top-base-0.18,Finish.louvers,top:Finish.alloy)
                block(end,z1-0.19,top+0.39,0.31,1.13,top-base+0.45,trim,top:ledge)
                tier=1
                for i in 0..<count {
                    let y=base+Float(i)*3.13
                    block(end+0.036*s,center+0.66,y+2.65,0.135,1.78,1.72,Finish.living)
                    block(end+0.086*s,center+0.66,y+0.96,0.27,1.98,0.129,ledge)
                    block(end,strip,y+0.212,0.961,1.24,0.154,Finish.pale)
                }
                tier=0
            }
            for k in 0..<bays {
                let u=x+(Float(k)-Float(bays-1)/2)*pitch
                let outer=k==0 || k==bays-1
                let balcony = !social && (shops ? !outer && abs(u-x)<pitch:outer)
                let reveal=outer || social ? Float(0.064):0.46
                let width=pitch*(balcony ? 0.96:social ? 0.64:0.787)
                if balcony {
                    block(u,z1+0.027,top,width,0.13,top-base,Finish.living,top:0)
                    block(u,z1+0.56,top+0.19,pitch,1.25,0.29,ledge,top:Finish.seam,soffit:true)
                } else if !outer && !social {
                    block(u,z1+reveal*0.458,top-0.1,width+0.07,reveal,top-base-0.118,stone)
                }
                for i in 0..<count {
                    let y=base+Float(i)*3.13
                    tier=1
                    let low:Float=balcony ? 0.27:outer ? 0.87:0.69
                    let sill=y+low
                    let edge=z1+(balcony ? 0.112:reveal)
                    let door:Float=balcony ? 0.11:outer ? 0.148:0.101
                    let frame=balcony ? Finish.alloy:Finish.charcoal
                    if balcony {
                        block(u,z1+0.58,y+0.239,pitch,1.33,0.228,ledge,top:Finish.deck,soffit:true)
                        block(u,z1+1.172,y+1.18,pitch-0.064,0.097,0.942,Finish.guardGlass)
                        for s:Float in [-1,1] {
                            block(u+s*(pitch/2-0.073),z1+0.593,y+1.18,0.082,1.11,0.941,Finish.guardGlass)
                        }
                    }else{
                        block(u,edge-0.036,y+2.596,width,0.117,2.596-low,Finish.living)
                        block(u,edge+0.012,sill+0.043,width+0.099,0.277,0.143,ledge,soffit:true)
                    }
                    let back=rear-0.04
                    let ww=width*0.817
                    quad([u-ww/2,y+0.99,back],[u+ww/2,y+0.99,back],
                         [u+ww/2,y+2.51,back],[u-ww/2,y+2.51,back],Finish.living)
                    tier=2
                    if balcony {
                        block(u,z1+1.172,y+1.235,pitch,0.116,0.059,Finish.alloy)
                        for s:Float in [-1,1] {
                            block(u+s*width*0.418,z1+1.172,y+1.186,0.046,0.118,0.97,frame)
                        }
                    }
                    block(u,edge+0.037,y+2.703,width+0.182,0.22,door,ledge,soffit:true)
                    let bar=u+Float(k%2==0 ? -1:1)*0.14*width
                    block(bar,edge+0.05,y+2.594,0.054,0.066,2.594-low,frame)
                    block(u,edge+0.053,y+2.128,width,0.067,0.053,frame)
                    tier=0
                }
            }
            // Roof access, parapets, water tanks and collectors are present
            // from the normal zoning scale, pipework only at street scale.
            let at=top+0.19
            tier=1
            screen(x,center,at,span-0.12,z1-rear-0.12,0.57,ledge)
            block(x,rear+2.235,at+2.326,3.181,3.343,2.32,stone,top:Finish.seam)
            block(x,rear+3.968,at+1.98,0.95,0.121,1.99,Finish.steel)
            let sy=rear+(z1-rear)*0.669
            panels([x,sy],at,max(2,Int((span-2.54)/1.99)))
            chiller(x-3.29,rear+2.26,at,2.397)
            tier=2
            for off:Float in [-0.186,0.186] {
                tube([x-2.32,at+0.48,rear+2.322+off],[x,at+0.48,rear+2.322+off],0.085,0.085,Finish.steel,sides:6)
            }
            tier=0
        }
        treesAtFront(twin ? 6:2)
        datum=max(base,height-2.326)
    }
}

