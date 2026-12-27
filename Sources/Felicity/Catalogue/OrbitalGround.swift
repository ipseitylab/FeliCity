import Foundation
import simd

extension Exterior {
    mutating func launchComplex() {
        let layout=LaunchLayout(half,edition)
        let s=layout.scale,base=layout.deck
        let p=layout.pad/s
        var e=Exterior(componentSize:half*(2/s))
        if w>120 && d>100 {
            // The civil works share one 4:3 ground plan. Do not rescale the
            // stack, platform or mast with it.
            let f=w/280
            var field=Exterior(componentSize:[560,420])
            field.rangeWorks(layout.pad/f)
            let scale=V4(f,f,f,1)
            envelope+=field.envelope.map{$0*scale}
            features+=field.features.map{$0*scale}
            trim+=field.trim.map{$0*scale}
            lamps+=field.lamps.map{$0*f}
        }else{
            // Compact legacy plots cannot claim their neighbours' land.
            e.legacyApron(p)
        }
        e.launchPlatform(p,deck:base,heavy:layout.heavy)
        e.serviceTower(p,heavy:layout.heavy)
        if spec.previewLaunch {
            var rocket=Exterior(componentSize:[18,18])
            rocket.launchModel(layout.heavy)
            let offset=V4(p.x,base,p.y,0)
            e.envelope+=LaunchDisplay.oriented(rocket.vertices,heavy:layout.heavy).map{$0+offset}
        }
        let scale=V4(s,s,s,1)
        envelope+=e.envelope.map{$0*scale}
        features+=e.features.map{$0*scale}
        trim+=e.trim.map{$0*scale}
        trees+=e.trees.map{$0*s}
        lamps+=e.lamps.map{$0*s}
        height=max(height,e.height*s)
        datum=12*s
    }

    // Open table with sloped piers, a recessed throat, service decks,
    // segmented armour, walkways and a rail around the outer edge.
    private mutating func launchPlatform(_ p:V2,deck y:Float,heavy:Bool) {
        let x=p.x,z=p.y,r:Float=heavy ? 6.86:4.35
        let outer=Loop(p,[r,r],r,segments:10)
        let inner=outer.scaled(0.52)
        let iron=0x474d50
        post(x,z,0.173,0.201,r*2.16,Finish.charred,sides:48)
        post(x,z,0.195,0.31,r*1.43,0x777671,sides:36,cap:0x575653)
        post(x,z,0.312,0.36,r*0.86,0x252729,sides:36)
        for k in 0..<3 {
            let rr=r+2.16+Float(k)*1.039
            ring(x,z,0.202,rr,0.084,0x66635f,sides:48)
        }
        for i in 0..<6 {
            let a=Float(i)*Float.pi/3+0.25
            let radial=V2(cos(a),sin(a))
            let bottom=p+radial*(r+1.34),top=p+radial*(r-1)
            tube(xyz(bottom,0.32),xyz(top,y-1.99),1.39,0.92,Finish.concrete,sides:8)
            post(bottom.x,bottom.y,0.27,1.22,1.51,0x90918d,sides:8)
            tier=1
            tube(xyz(bottom+radial*0.96,0.43),xyz(top+radial*0.76,y-2.15),0.27,0.27,Finish.steel)
            tier=0
        }
        frame(outer,inner,y-2.23,y-0.15,iron,top:Finish.graphite,bottom:Finish.steel)
        frame(outer.scaled(1.084),inner,y-2.67,y-2.23,Finish.steel,top:Finish.pale,bottom:iron)
        frame(outer.scaled(1.072),inner,y-0.28,y,0x8f9391,top:0x535654,bottom:Finish.steel)
        tier=0
        frame(outer.scaled(1.055),outer.scaled(1.036),y+0.81,y+0.91,0xd09e40,top:0xd09e40)
        for j in 0..<24 {
            let a=Float(j)*Float.pi/12
            let u=p+V2(cos(a),sin(a))*r
            post(u.x,u.y,y-2.26,y-0.22,0.157,0x767b7a,sides:5)
            let rail=p+(u-p)*1.043
            post(rail.x,rail.y,y,y+0.84,0.058,Finish.steel,sides:5)
        }
        tier=0
    }

    private mutating func serviceTower(_ p:V2,heavy:Bool) {
        let x=p.x+(heavy ? 14.3:9.16),z=p.y-2.37
        let r:Float=heavy ? 4.92:3.1,h:Float=heavy ? 95.4:49.87
        let n=heavy ? 9:8
        let step=(h-2.1)/Float(n)
        let steel=heavy ? 0x4e5557:0x84898b
        let dark=0x303537
        block(x,z,2.51,2*r+2.21,2*r+2.21,2.51,Finish.concrete)
        block(x+r*0.25,z-r*0.21,h-0.6,r*0.91,r*1.23,h-2.7,Finish.graphite)
        for side:Float in [-1,1] {
            for end:Float in [-1,1] {
                block(x+r*side,z+r*end,h,1.27,1.27,h-2.24,steel)
                block(x+r*side,z+r*end,6.34,1.81,1.81,4.07,0x777d7b)
            }
            block(x-r-0.87,z+r*side,h-0.8,0.56,0.73,h-3.19,0x242a2b)
            tier=0
            for j in 0..<3 {
                let u=x+side*(1.47+Float(j)*0.862)
                post(u,z-r+1.13,2.18,h-0.68,0.19,Finish.alloy,sides:6)
            }
            tier=0
        }
        for i in 0..<n {
            let y=2.1+step*Float(i),y1=y+step
            let k:Float=i%2==0 ? 1:-1
            for j in 1...2 {
                let t=y+Float(j)*step/3
                block(x,z,t,1.42*r,1.54*r,0.226,0x979993,soffit:true)
                block(x+r*0.48,z+0.66*r,t+0.81,1.92,0.51,0.86,Finish.louvers)
                block(x-0.61*r,z+0.72*r,t+0.467,0.38,0.19,0.136,Finish.beacon)
            }
            block(x,z,y1,r*2+1.17,r*2+1.17,0.723,steel,top:0x888c86,soffit:true)
            for side:Float in [-1,1] {
                let u=x+side*r,v=z+side*r
                tube([u,y,z-k*r],[u,y1,z+k*r],0.435,0.435,steel,sides:5)
                tube([x-k*r,y,v],[x+k*r,y1,v],0.435,0.435,steel,sides:5)
                tier=0
                tube([u,y,z+k*r],[u,y1,z-k*r],0.214,0.214,0x8c9393,sides:5)
                tube([x+k*r,y,v],[x-k*r,y1,v],0.214,0.214,0x8c9393,sides:5)
                block(x,z+side*(r+0.52),y1+1.06,2*r+1.15,0.09,0.103,Finish.steel)
                for j in -2...2 {
                    block(x+r*Float(j)*0.5,z+side*(r+0.52),y1+1.08,0.074,0.08,1.14,Finish.alloy)
                }
                tier=0
            }
            tier=0
            let u=x+r*0.55
            for j in 0..<4 {
                let v=y+step*Float(j)/4
                let sign:Float=j%2==0 ? 1:-1
                beam([u,v,z-sign*r*0.71],[u,v+step/4,z+sign*r*0.71],1.32,Finish.pale,0.24)
            }
            block(x-r*0.37,z+r*0.49,y+0.83,1.61,0.35,0.13,Finish.beacon)
            tier=0
        }
        block(x,z,h+1.34,2*r+1.74,2*r+1.72,1.38,dark,top:Finish.alloy,soffit:true)
        block(x,z-r*0.31,h+3.68,2*r+0.71,r*1.024,2.57,Finish.louvers,top:Finish.steel)
        post(x+r-0.6,z-r*0.61,h+3.58,h+11.94,0.147,Finish.steel)
        post(x+r-0.6,z-r*0.61,h+11.94,h+12.39,0.226,0xe24228)
        for side:Float in [-1,1] {
            block(x+r*side,z,h+4.29,0.49,2*r+1.14,0.83,0xb1ada2,soffit:true)
            glow(x+r*side,z,h+4.32)
        }
        if heavy {
            // Cable sheaves, outboard lift rails and exposed service risers.
            for side:Float in [-1,1] {
                let rail=x+side*(r-0.39),face=z+r+0.77
                block(rail,face,h-0.34,0.43,0.47,h-3.19,0x353d40)
                for j in 0..<5 {
                    let t=x-2.21+Float(j)*0.54
                    let v=z+side*(r+0.28)
                    post(t,v,2.6,h-0.27,0.143,j==3 ? 0x9d8758:0xa2a5a3,sides:6)
                    for k in 0..<10 {
                        block(t,v,3+Float(k)*9.49,0.403,0.421,0.164,0x353e40)
                    }
                }
                for j in 0..<3 {
                    let u=x-r-1.31+Float(j)*0.34
                    let v=z+side*3.71
                    post(u,v,55.31,h+0.54,0.066,0x252b2d,sides:5)
                    tube([u-0.135,h+0.71,v],[u+0.135,h+0.71,v],0.63,0.63,0x585f62,sides:10,cap:Finish.steel)
                }
            }
            for i in 1...8 {
                let y=2.1+step*Float(i)
                let face=z+r+0.76
                block(x,face,y+0.16,8.56,1.38,0.24,0x777d80,soffit:true)
                for rail:Float in [0.55,0.99] {
                    block(x,face+0.69,y+rail,8.56,0.065,0.066,0xc1a564)
                }
                for j in -3...3 {block(x+Float(j)*1.32,face+0.69,y+1,0.115,0.094,1,Finish.steel)}
            }
            block(x+2.84,z+r+0.65,77.22,1.83,1.47,5.33,0x8e5d36)
            block(x+2.84,z+r+1.43,76.31,1.37,0.12,2.17,Finish.glass)
            // The two carriage arms stay on opposite sides of the vehicle.
            block(x-r-1.1,z,56.21,2.52,r*2+3.21,18.81,dark)
            for side:Float in [-1,1] {
                let v=p.y+side*7.53
                let a=V3(x-r-0.85,48.1,z+side*(r+0.66))
                let b=V3(p.x-9.7,48.1,v)
                towerArm(a,b,3.56)
                block(b.x,b.z,49.86,0.76,1.91,4.13,0x9a4b32)
                tube([x-r-1.54,55.44,z+side*r],b,0.19,0.19,steel,sides:8)
                tube([x-r-1.54,55.44,z+side*r],(a+b)*0.5,0.162,0.162,steel,sides:7)
                for y:Float in [39.58,44.8,52.53,56.2] {
                    block(x-r-1.15,z+side*r,y,3.25,3.91,0.44,0x777c7c,soffit:true)
                }
            }
            towerArm([x,63.1,z-r],[p.x+1.63,63.1,p.y-4.47],2.67)
            block(p.x+2.12,p.y-4.35,65.69,2.8,2.49,4.28,0x343d3f)
        }else{
            // Slender transport erector with utility runs behind the stack.
            block(p.x,p.y-2.84,40.96,1.68,1.16,40.46,dark)
            for k in 0..<4 {post(p.x+(Float(k)-1.5)*0.41,p.y-3.62,1.55,40.31,0.11,Finish.alloy)}
            for y:Float in [9.1,15.2,24.7,35.68] {block(p.x,p.y-2.217,y,2.74,1.35,0.72,steel,soffit:true)}
            towerArm([x,45.6,z],[p.x+2.31,45.6,p.y],2.08)
            block(x,z,51.8,2*r+0.82,2*r,4.22,Finish.seam,top:Finish.roof)
            post(x,z,51.8,66.17,0.33,Finish.white,sides:10)
        }
    }

    private mutating func towerArm(_ a:V3,_ b:V3,_ depth:Float) {
        let dark=0x202528
        beam(a,b,1.91,dark,0.46)
        let y=V3(0,depth-0.43,0)
        beam(a-y,b-y,1.7,dark,0.44)
        for j in 0..<7 {
            let u=a+(b-a)*(Float(j)/7),v=u+(b-a)/7
            tube(u,v-y,0.26,0.26,dark,sides:5)
            tube(u-y,v,0.197,0.197,0x42494b,sides:5)
        }
        let up=V3(0,0.85,0)
        beam(a+up,b+up,0.13,0xb4ad98,0.097)
        for j in 0...8 {
            let t=a+(b-a)*(Float(j)/8)
            post(t.x,t.z,t.y,t.y+0.86,0.051,Finish.pale,sides:4)
        }
    }
}
