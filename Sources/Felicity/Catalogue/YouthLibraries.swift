import Foundation
import simd

extension Exterior {
    /// Two rounded reading rooms share a low entry hall. The smaller upper
    /// floor leaves a sheltered storytelling terrace over the east room.
    mutating func childrenLibrary() {
        let ground=Loop([0,-2],[13.45,9.55],5.1,segments:9)
        let upper=Loop([-3.7,-2.7],[8.95,8.13],4.6,segments:9)
        for (i,plan) in [ground,upper].enumerated() {
            let y=Float(i)*4.55, top=y+4.55
            tier=0
            volume(plan,y,top-0.33,Finish.curtain)
            let lip=plan.scaled(i==0 ? 1.076:1.103)
            volume(lip,top-0.36,top,Finish.ceramic,roof:i==0 ? Finish.deck:Finish.roof,bottom:Finish.cedar)
            tier=1
            volume(plan.scaled(1.015),y,y+0.61,i==0 ? Finish.terra:Finish.cedar)
            volume(lip.scaled(1.003),top-0.38,top-0.27,Finish.cedar)
            // Group timber blades in pairs with occasional coloured panels.
            let colors=[0xc98242,0x558d88,0xb75d43,0x869451]
            var bay=0
            plan.along(1.38) {p,u in
                defer {bay+=1}
                if i==0 && p.y>7 && abs(p.x)<4.7 {return}
                if i==1 && p.x>5 && abs(p.y+1.86)<1.55 {return}
                let n = -perp(u)
                let q=p+n*0.25
                let paint=bay%3==0 ? colors[(bay/3)%4]:Finish.cedar
                let r:Float=bay%3==0 ? 0.205:0.084
                beam(xyz(q-u*r,top-0.35),xyz(q+u*r,top-0.35),0.56,paint,3.99)
                tier=2
                let v=p+u*0.49+n*0.11
                beam(xyz(v-u*0.053,top-0.35),xyz(v+u*0.053,top-0.35),0.255,Finish.timber,3.65)
                tier=1
            }
        }
        // Sliding doors from the upper room to the garden.
        block(5.37,-1.86,7.49,0.26,2.69,2.94,Finish.lobby)
        for z:Float in [-3.18,-1.86,-0.54] {
            block(5.53,z,7.54,0.093,0.079,2.99,Finish.alloy)
        }
        block(5.86,-1.86,7.73,1.42,3.25,0.21,Finish.cedar,top:Finish.pearl,soffit:true)
        let guardrail=ground.scaled(1.042)
        volume(guardrail,4.55,5.58,Finish.guardGlass)
        volume(guardrail.scaled(1.003),5.55,5.64,Finish.alloy)
        guardrail.along(2.16){p,_ in post(p.x,p.y,4.55,5.6,0.044,Finish.steel,sides:5)}
        // Facing arcs of timber seats around a circular mat.
        let mat=Loop(count:40){t in [9.48+cos(t)*2.56,-1+sin(t)*2.56]}
        volume(mat,4.55,4.61,0x5a9286,roof:0x639986)
        for s:Float in [-1,1] {
            let z = -1+4.42*s
            post(9.43,z,4.55,5.15,1.31,Finish.limestone,sides:24,cap:Finish.planted)
            tree(9.43,z,4.26,5.15)
            for i in -4..<4 {
                func seat(_ k:Int)->V3 {
                    let a=Float(k)*0.236
                    return [9.48+2.68*sin(a),5.01,-1+2.68*s*cos(a)]
                }
                beam(seat(i),seat(i+1),0.54,Finish.cedar,0.45)
            }
        }
        tier=0
        let light=Loop([-3.7,-2.7],[6.68,5.75],4.96,segments:9)
        loft(light,9.1,light.scaled(0.74),10.78,Finish.seam,top:Finish.skylight)
        tier=1
        frame(light.scaled(0.77),light.scaled(0.692),10.69,10.94,Finish.ceramic,top:Finish.white)
        for i in -3...3 {
            let x=Float(i)*1.14
            block(x-3.7,-2.7,10.86,0.085,7.98-x*x*0.22,0.09,Finish.alloy)
        }
        libraryEntry("KIDS LIBRARY",face:7.55,soffit:3.32,paint:0xba6943)
    }

    /// A central valley gutter and two upward sweeping roof planes. The
    /// glazed clerestory, fascia and skylights all follow the same section.
    mutating func teenLibrary() {
        let face:Float=8.6, rear:Float = -13.4, eave:Float=12.71
        tier=0
        block(0,-2.4,eave,36,22,eave,Finish.curtain)
        for side:Float in [-1,1] {
            let x=side*11.54
            block(x,-2.4,4.36,12.98,22.54,4.36,Finish.slate,top:Finish.pale)
            block(x,face+0.36,4.11,10.39,0.24,3.43,Finish.lobby)
            for i in 0...1 {
                let y=4.35+4.18*Float(i)
                block(x,-2.4,y+0.34,14.55,24.36,0.54,Finish.limestone,top:Finish.pale,soffit:true)
            }
            tier=1
            for i in 0...9 {
                let z=rear+Float(i)*22/9
                block(side*18.3,z,eave,1.04,0.25,eave-0.34,Finish.limestone)
            }
            for i in 0...11 {
                let px=side*(5.24+1.14*Float(i))
                block(px,face+0.47,eave,0.175,1.14,8.33,i%4==0 ? Finish.limestone:Finish.cedar)
                block(px,rear-0.32,eave,0.19,0.76,eave-0.13,Finish.pearl)
            }
            block(side*4.87,-2.4,eave,0.59,24.19,eave,Finish.limestone)
            tier=0
            // Keep the curved portion beyond the wall as an exposed eave.
            func point(_ i:Int,_ z:Float)->V3 {
                let u=Float(i)/10
                return [side*20*u,eave+0.37+3.75*u-1.42*u*u,z]
            }
            let rise=V3(0,0.44,0)
            let cuts:[Float]=[rear-1.48,-8.7,-6.6,0.5,2.6,face+2.21]
            for i in 0..<10 {
                let a=point(i,cuts[0]),b=point(i+1,cuts[0])
                let delta=V3(0,0,cuts[5]-cuts[0])
                quad(a,b,b+delta,a+delta,Finish.cedar)
                for j in 0..<5 {
                    let glass=(j==1 || j==3) && i>0 && i<8
                    let p=point(i,cuts[j])+rise,q=point(i+1,cuts[j])+rise
                    let v=V3(0,0,cuts[j+1]-cuts[j])
                    quad(p,q,q+v,p+v,glass ? Finish.skylight:Finish.seam)
                    if glass {
                        tier=2
                        beam(p+V3(0,0.046,0),p+v+V3(0,0.046,0),0.089,Finish.alloy,0.052)
                        tier=0
                    }
                }
                for end in [V3.zero,delta] {
                    let p=a+end,q=b+end
                    quad(p,q,q+rise,p+rise,Finish.pearl)
                }
                if i<9 {
                    for z in [rear,face] {
                        let p=point(i,z),q=point(i+1,z)
                        quad([p.x,eave,z],[q.x,eave,z],q,p,Finish.jade)
                    }
                }
            }
            let tip=point(10,cuts[0]),back=point(10,cuts[5])
            quad(tip,back,back+rise,tip+rise,Finish.pearl)
            let wall=point(9,face),end=point(9,rear)
            quad([wall.x,eave,face],[end.x,eave,rear],end,wall,Finish.jade)
        }
        tier=1
        for i in -3...3 {
            let x=Float(i)*1.29
            block(x,face+0.081,eave,0.119,0.28,eave-4.36,Finish.alloy)
            block(x,rear-0.081,eave,0.119,0.28,eave,Finish.alloy)
        }
        for y:Float in [6.33,9.51,12.69] {
            block(0,face+0.076,y,9.56,0.24,0.094,Finish.steel)
        }
        block(0,-2.035,13.645,0.39,25.71,0.14,Finish.graphite)
        for s:Float in [-1,1] {
            block(s*18.38,-2.4,eave+0.16,1.19,22.54,0.245,Finish.limestone)
        }
        // A folded metal book above the doors. The pages curve away
        // from the mullions and meet at a single brass spine.
        let centre=V3(0,8.14,face+0.64)
        for s:Float in [-1,1] {
            func page(_ i:Int)->V3 {
                let u=Float(i)/8
                return centre+V3(s*2.74*u,1.56*u-u*u*0.94,-0.31*u)
            }
            for i in 0..<8 {
                let a=page(i),b=page(i+1)
                let up=V3(0,2.08,0)
                quad(a,b,b+up,a+up,Finish.pearl)
                beam(a-[0,0.13,0],b-[0,0.13,0],0.15,Finish.brass,0.16)
            }
        }
        tube(centre-[0,0.29,0],centre+[0,2.16,0],0.073,0.073,Finish.brass,sides:6)
        libraryEntry("YOUTH LIBRARY",face:face,soffit:3.77,paint:0x325865)
    }

    /// Keep the west service portal open. The entry is flush with the path.
    private mutating func libraryEntry(_ title:String,face:Float,soffit:Float,paint:Int) {
        tier=1
        slab(0,(face+d)/2,0.057,9.52,d-face,Finish.deck)
        door(0,face+0.015,4.57,0.06)
        block(0,face+1.57,soffit+0.54,9.32,3.38,0.54,paint,top:Finish.seam,soffit:true)
        notice(title,at:[0,soffit+0.27,face+3.28],height:0.444,width:8.67)
        for s:Float in [-1,1] {
            post(4.13*s,face+2.76,0.05,soffit,0.135,Finish.steel)
            glow(2.13*s,face+2.17,soffit-0.16)
            tree((w-1.59)*s,-d+2.66,6.87)
            tier=2
            block(2.08*s,face+2.25,soffit,3.14,0.13,0.058,Finish.beacon)
            for j in 0...2 {post(s*(2.34+Float(j)*0.95),d-0.68,0.05,0.86,0.074,Finish.steel)}
            tier=1
        }
        let x=w*0.634
        let bed=Loop([x,d-2.46],[w*0.286,1.47],1.38)
        volume(bed,0,0.49,Finish.limestone,roof:Finish.planted)
        block(x,d-1.14,0.54,w*0.419,0.53,0.14,Finish.cedar)
        for s:Float in [-1,1] {tree(x+w*s*0.144,d-2.68,5.71,0.49)}
        tier=0
        datum=height
    }
}
