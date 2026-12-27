import simd
import Foundation

extension Exterior {
    /// Street at +Z. The public access terminates at the gate. Transporters
    /// go around the tank apron, then turn onto the pad from its open side.
    mutating func rangeWorks(_ p:V2) {
        let developed=Loop([[-226,105],[-205,-54],[-92,-134],[-16,-109],[82,-113],
                            [138,-61],[172,72],[151,153],[-53,167],[-178,158]])
        volume(developed,-0.31,0.054,0x887c68,roof:Finish.scrub)
        let pad=Loop([p+[-78,-28],p+[-53,-54],p+[36,-52],p+[68,-23],
                      p+[71,25],p+[32,62],p+[-41,59],p+[-73,28]])
        volume(pad,0.055,0.152,0xc6c0b2,roof:Finish.hardstand)
        let back=Loop([[-146,-96],[-73,-119],[-40,-93],[-22,-55],[-41,-31],[-152,-45]])
        volume(back,0.056,0.151,Finish.concrete,roof:Finish.hardstand)
        volume(Loop([-37,100],[172,47],9),0.055,0.135,Finish.concrete,roof:Finish.hardstand)
        // A closed service route with cut corners. Painted edge lines
        // follow the actual curb, including the turn into the haul road.
        let route:[V2]=[[-198,146],[112,146],[144,115],[144,22],[105,-19],
                        [-12,-19],[-58,-26],[-171,-26],[-198,0],[-198,146]]
        rangeRoad(route,span:11.8)
        rangeRoad([[0,203.8],[0,146]],span:12)
        slab(0,206,0.106,12,8,Finish.asphalt)
        for sign:Float in [-1,1] {slab(sign*5.62,206,0.17,0.23,8,Finish.stripe)}
        rangeRoad([[-155,-26],[-102,-70],[-15,-70],[20,-48]],span:9.6)
        rangeRoad([[-180,144],[-180,76],[-155,48],[101,48],[144,89]],span:6.8)
        for x:Float in [-236,190] {
            let v:Float=x<0 ? 1:-1
            let trail:[V2]=[[x+v*15,153],[x,119],[x,-91],[x+v*60,-154],[x+v*135,-154]]
            for (a,b) in zip(trail,trail.dropFirst()){
                beam(xyz(a,0.072),xyz(b,0.072),4.32,Finish.scrub)
            }
        }
        // The service pads and settling ponds occupy only part of the
        // reserved land. The remaining ground is left as low scrub.
        basin([[11,-111],[88,-112],[104,-125],[68,-131],[16,-125]])
        basin([[21,-139],[77,-140],[84,-134],[15,-131]])
        basin([[-170,-98],[-96,-148],[-132,-148],[-183,-126]])
        rangeBerm([-171,33],[93,33],15,4.7)
        rangeBerm([-125,167],[-12,167],9,2.9)
        rangeBerm([12,167],[121,167],9,2.9)
        rangeBerm([162,-50],[168,106],10,3.4)
        rangeBerm([-177,-53],[-182,57],10,3.3)
        tankApron()
        waterYard()
        pipeTrestle([[-142,62],[-142,8],[-113,-4],[-29,-4],[1,-35],[p.x-11,p.y+6]])
        pipeTrestle([[90,68],[112,63],[112,12],[p.x+37,5],[p.x+21,p.y+9]])
        for x:Float in [-137,119] {
            for j in 0..<5 {
                block(x,65+Float(j)*13,2.38,7.76,11.86,2.31,Finish.seam,top:Finish.pale)
            }
        }
        let pillars:[V2]=[[-5,-81],[93,-77],[93,-3],[-6,-11],[-150,139],[118,132],[-157,-15],[-106,-47]]
        for (i,at) in pillars.enumerated() {rangeLight(at,rise:i<4 ? 30:16)}
        for i in 0..<18 {
            let a=2*Float.pi*Float(i)/18
            let mark=V2(cos(a),sin(a))
            let u=p+mark*30.6
            let q=perp(mark)*3.86
            beam(xyz(u-q,0.185),xyz(u+q,0.185),0.252,0xdeb053)
        }
        for y:Float in [19.4,20.0,39.3] {ring(p.x,p.y,0.177,y,0.16,y>30 ? 0xebe3ca:0x595450,sides:80)}
        // Survey marks, cable covers and equipment pads outside the table.
        for i in 0..<8 {
            let z=Float(i)*5.83-74
            slab(10,z,0.176,19.2,0.164,0xf2ece2)
            slab(12,z,0.182,3.45,0.29,0xdaa34a)
            block(102,z,1.19,0.85,5.61,1.04,Finish.pale)
        }
        for i in 0..<6 {
            let x=Float(i)*6.18+28
            block(x,-88,1.18,5.92,0.74,1,Finish.concrete)
            if i%2==0 {block(x,-90.9,2.23,4.49,2.52,2.15,Finish.louvers,top:Finish.steel)}
        }
        gateAndFence()
    }

    mutating func legacyApron(_ p:V2) {
        slab(0,0,0.064,2*w-0.05,2*d-0.05,Finish.scrub)
        volume(Loop(p,[w*0.71,d*0.63],6),0.065,0.15,Finish.concrete,roof:Finish.hardstand)
        slab(0,d*0.665,0.103,7,d*0.67,Finish.asphalt)
        for side:Float in [-1,1] {
            slab(side*3.17,d*0.667,0.123,0.13,d*0.64,Finish.stripe)
            rangeLight([side*w*0.74,d*0.48],rise:14)
        }
        ring(p.x,p.y,0.173,19,0.2,0xedad4b,sides:48)
    }

    private mutating func rangeRoad(_ road:[V2],span:Float) {
        for (i,a) in road.enumerated(){
            post(a.x,a.y,0.091,0.157,span*0.5,Finish.asphalt,sides:16)
            if i==0 {continue}
            let b=road[i-1],u=unit(b-a),n=perp(u)
            beam(xyz(a,0.162),xyz(b,0.162),span,Finish.asphalt)
            for side:Float in [-1,1] {
                let edge=n*side*(span*0.5-0.42)
                beam(xyz(a+edge+u*2,0.19),xyz(b+edge-u*2,0.19),0.18,0xede8d9)
            }
            for j in stride(from:Float(3),to:distance(a,b)-4,by:8.2) {
                beam(xyz(a+u*j,0.191),xyz(a+u*(j+3.2),0.191),0.21,0xd5a854)
            }
        }
    }

    private mutating func basin(_ corners:[V2]) {
        let rim=Loop(corners),inner=rim.scaled(0.838)
        loft(rim,0.065,rim.scaled(0.95),1.31,0x897e6d)
        loft(rim.scaled(0.95),1.31,inner,0.19,0x494847,top:Finish.settling)
        for (i,a) in corners.enumerated() {
            let b=corners[(i+1)%corners.count]
            beam(xyz(a,0.11),xyz(b,0.11),1.2,0xc5c0ab)
        }
    }

    private mutating func rangeBerm(_ a:V2,_ b:V2,_ width:Float,_ height:Float) {
        let u=unit(b-a),n=perp(u)*width/2
        let base=Loop([a-n,b-n,b+n,a+n])
        let crown=Loop([a-n*0.26+u*7,b-n*0.26-u*7,b+n*0.26-u*7,a+n*0.26+u*7])
        loft(base,0.063,crown,height,Finish.scrub,top:Finish.scrub)
        if height>4 {
            for j in 0..<21 {
                let q=a+u*(12.6+Float(j)*11.96)
                block(q.x,q.y,height+1.86,11.86,0.86,2.19,Finish.concrete,top:Finish.steel)
                block(q.x+5.82,q.y,height+1.91,0.51,1.87,2.65,0xa8a69d)
            }
        }
    }

    private mutating func tankApron() {
        let cream=0xe0e1da
        for i in 0..<11 {
            let x=Float(i)*11.82-120+(i>6 ? 3.2:0)
            let far:Float=i>6 ? 81:74
            let r:Float=i>6 ? 4.16:4.92
            let y=r+1.45
            let paint=i%3==1 ? 0xd0d3cd:cream
            tube([x,y,far],[x,y,126],r,r,paint,sides:20)
            for s:Float in [-1,1] {
                let z:Float=s<0 ? far:126
                tube([x,y,z],[x,y,z+2*s],r,r*0.797,paint,sides:20)
                tube([x,y,z+2*s],[x,y,z+3.1*s],r*0.797,r*0.428,paint,sides:20)
                tube([x,y,z+3.1*s],[x,y,z+3.5*s],r*0.428,r*0.105,paint,sides:16,cap:Finish.steel)
                block(x,z-s*6,2.81,r*1.54,1.57,2.73,0x878580)
                if s<0 {
                    tube([x,y,z-3.5],[x,y,z-5.1],0.26,0.26,Finish.alloy)
                    post(x,z-5.1,1.33,y,0.26,Finish.steel)
                }
            }
            tier=1
            for j in 0..<5 {
                let z=far+2+(124-far)*Float(j)/4
                tube([x,y,z],[x,y,z+0.188],r+0.026,r+0.026,0x999f9f,sides:20)
            }
            tier=0
        }
        for i in 0..<7 {
            let x=Float(i%4)*22+35,z:Float=i<4 ? 112:87
            let h:Float=i<4 ? 29.7:23.1,r:Float=i<4 ? 8.45:7.31
            post(x,z,0.14,1.37,r+0.66,0x888786,sides:24)
            post(x,z,1.37,h,r,i%2==0 ? 0xeeeeea:0xd3d8d8,sides:28)
            tube([x,h,z],[x,h+1.66,z],r,r*0.69,cream,sides:28)
            tube([x,h+1.66,z],[x,h+2.45,z],r*0.69,1.19,0xe2e5e4,sides:24,cap:Finish.steel)
            post(x,z,h+2.45,h+3.38,0.68,Finish.alloy)
            for j in 1...4 {
                let y=Float(j)*h/4
                tube([x,y,z],[x,y+0.123,z],r+0.043,r+0.043,0xb9bdbc,sides:28)
            }
            let ringEdge=Loop([x,z],[r+0.56,r+0.56],r+0.56)
            frame(ringEdge,ringEdge.scaled(0.914),h-0.21,h,Finish.steel,top:Finish.alloy)
            ring(x,z,h+0.83,r+0.49,0.132,0x8b8b84,sides:24)
            for k in 0..<16 {
                let theta=Float(k)*Float.pi/8
                block(x+cos(theta)*(r+0.48),z+sin(theta)*(r+0.48),h+0.86,0.13,0.13,0.89,Finish.steel)
            }
            for k in 0..<2 {
                let u=x-r-0.28-Float(k)*0.43
                post(u,z,0.46,h+0.75,0.199,0x9da3a2,sides:6)
                tube([u,h+0.75,z],[x-r+1.47,h+0.75,z],0.192,0.192,0x8e9697)
            }
            tier=1
            for s:Float in [-1,1] {post(x+s*0.38,z+r+0.13,1.32,h+1.24,0.063,Finish.steel,sides:5)}
            for j in 0..<24 {block(x,z+r+0.13,Float(j)*(h-1)/23+1.81,0.83,0.12,0.1,Finish.steel)}
            tier=0
        }
        // Shared inspection walkways and pipe racks over the horizontal tanks.
        for z:Float in [70.1,130.8] {
            block(-58,z,4.35,137,1.68,0.27,Finish.steel,soffit:true)
            for j in 0..<18 {
                let x=Float(j)*7.87-125
                block(x,z,4.18,0.29,1.49,4.07,Finish.concrete)
                block(x,z+0.82,5.52,0.11,0.113,1.21,0x8c8f90)
                block(x,z,3.1,0.56,2.32,0.48,Finish.graphite)
                post(x,z-0.43,2.26,5.73,0.17,j%3==0 ? 0x96452c:0xb3b9b6,sides:6)
            }
            block(-58,z+0.82,5.51,137,0.085,0.097,0xc09445)
        }
        for i in 0..<11 {
            let x=Float(i)*11.82-120+(i>6 ? 3.2:0)
            let y:Float=i>6 ? 10.3:11.78
            let z:Float=i>6 ? 100:92
            block(x,z,y+0.24,2.12,3.58,0.82,Finish.louvers,top:Finish.alloy)
            post(x,z+2.19,y-0.83,y+1.41,0.36,Finish.steel,sides:8)
            post(x,z+2.19,y+1.41,y+1.63,0.52,0x994f34,sides:9)
            tube([x,y+0.38,z],[x,y+0.38,128],0.18,0.18,Finish.steel)
            post(x,128,4.36,y+0.38,0.18,Finish.steel)
        }
        for j in 0..<3 {
            let y=1.76+Float(j)*0.48
            tube([-155,y,62],[101,y,62],0.24,0.24,Finish.alloy)
            tube([-124,y,134],[105,y,134],0.215,0.215,Finish.steel)
        }
        for j in 0..<5 {
            let z=Float(j)*14+71
            block(-158,z,4.21,17.13,10.28,4.1,Finish.louvers,top:Finish.seam)
            for i in -1...1 {chiller(-158+Float(i)*4,z,4.21)}
        }
    }

    private mutating func waterYard() {
        for i in 0..<6 {
            let x = -120+Float(i)*10.97
            tube([x,4.8,-90],[x,4.8,-54],4.45,4.45,0xd4d5cf,sides:16,cap:Finish.pale)
            tube([x,4.8,-90],[x,4.8,-93],4.45,1.74,0xdae0de,sides:16,cap:Finish.alloy)
            for z:Float in [-87,-73,-59] {
                tube([x,4.8,z],[x,4.8,z+0.22],4.55,4.55,0x858d8b,sides:16)
                block(x,z,2.28,6.7,1.46,2.15,Finish.concrete)
            }
        }
        for j in 0..<4 {
            let x=Float(j)*6.1-126
            block(x,-44,3.07,4.61,8.03,2.96,Finish.louvers,top:Finish.pale)
        }
    }

    private mutating func pipeTrestle(_ points:[V2]) {
        for (a,b) in zip(points,points.dropFirst()) {
            let u=unit(b-a),n=perp(u)
            for j in 0..<4 {
                let v=n*(Float(j)-1.5)*0.94
                let paint=j==0 ? 0xbd9653:j==1 ? 0x8b8d88:Finish.alloy
                tube(xyz(a+v,3.32),xyz(b+v,3.32),0.36,0.36,paint,sides:8)
            }
            for t in stride(from:Float(0),to:distance(a,b),by:9) {
                let q=a+t*u
                beam(xyz(q-n*2.2,3),xyz(q+n*2.2,3),0.57,Finish.steel,0.51)
                for s:Float in [-1,1] {
                    let f=q+n*1.83*s
                    block(f.x,f.y,2.84,0.43,0.52,2.77,Finish.concrete)
                }
            }
        }
    }

    private mutating func rangeLight(_ at:V2,rise:Float) {
        let x=at.x,z=at.y
        post(x,z,0.12,1.95,0.82,Finish.concrete,sides:8)
        tube([x,1.94,z],[x,rise,z],0.31,0.148,Finish.steel,sides:8)
        block(x,z,rise,3.59,1.43,0.23,0x4a5356)
        for i in -1...1 {
            block(x+Float(i)*1.13,z,rise+0.74,0.97,0.6,0.74,Finish.graphite)
            block(x+Float(i)*1.13,z+0.32,rise+0.7,0.81,0.13,0.61,Finish.beacon)
        }
        glow(x,z,rise+0.5)
    }

    private mutating func gateAndFence() {
        let edge:[V2]=[[-9,187],[-215,187],[-250,147],[-250,-85],[-171,-166],
                       [138,-166],[203,-103],[203,135],[164,187],[9,187]]
        for (a,b) in zip(edge,edge.dropFirst()){
            beam(xyz(a,0.73),xyz(b,0.73),0.73,Finish.concrete,0.72)
            for y:Float in [1.53,2.33] {beam(xyz(a,y),xyz(b,y),0.097,Finish.steel,0.096)}
            tier=1
            for j in stride(from:Float(0),to:distance(a,b),by:6.1) {
                let c=a+j*unit(b-a)
                block(c.x,c.y,2.41,0.141,0.141,1.84,Finish.steel)
            }
            tier=0
        }
        for s:Float in [-1,1] {
            let x=s*10.4
            block(x,187,1.36,4.45,7.91,1.31,Finish.concrete)
            block(x,187,3.46,3.88,7.38,2.1,Finish.glass)
            block(x,187,3.84,5.74,8.54,0.39,Finish.white,top:Finish.steel)
            post(x,187,3.82,6.1,0.1,Finish.steel)
            post(x,187,6.1,6.44,0.18,0xc84325)
        }
        block(24,187,3.92,17.4,1.27,3.81,Finish.graphite)
        nameplate("ASTRA 01",.marine,at:[24,2.24,187.71],width:13.84,height:2.31)
    }
}
