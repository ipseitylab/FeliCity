import Foundation
import simd

extension Exterior {
    /// The four approaches are rotations of the same plan. Each break in
    /// the table leads straight through a break in the arcade to an exit.
    mutating func choicePavilion() {
        let square = Loop(.zero, [27.73,22.73], 6.51, segments: 7)
        volume(square, 0, 0.049, Finish.pale, roof: Finish.limestone)
        post(0, 0, 0.052, 0.092, 12.17, Finish.steel, sides: 64, cap: Finish.deck)
        ring(0, 0, 0.097, 11.83, 0.297, Finish.brass, sides: 64)
        ring(0, 0, 0.105, 10.68, 0.062, Finish.slate, sides: 64)
        for i in 0..<4 {
            let forward: V2 = [[1,0],[0,1],[-1,0],[0,-1]][i]
            let angle = Float(i)*Float.pi/2
            let end = i%2==0 ? w : d
            let across = -perp(forward)
            tier = 0
            beam(xyz(forward*5.14,0.108), xyz(forward*end,0.108), 4.2, Finish.pale)
            for sign: Float in [-1,1] {
                let delta = across*sign*2.041
                beam(xyz(forward*5.14+delta,0.121), xyz(forward*end+delta,0.121), 0.102, Finish.brass)
                let lamp = forward*20.03+across*sign*2.426
                post(lamp.x,lamp.y,0.047,0.868,0.127,Finish.slate)
                post(lamp.x,lamp.y,0.868,1.074,0.131,Finish.beacon,cap:Finish.brass)
                glow(lamp.x,lamp.y,0.961)
            }
            equalTable(angle)
            openArcade(angle)
            choiceInscription(forward,across)
        }
        for x: Float in [-1,1] {
            for z: Float in [-1,1] {
                let bed = Loop([x*20.53,z*16.94], [6.34,4.53], 3.12, rotation: -x*z*0.31)
                volume(bed,0.05,0.426,Finish.pale,roof:Finish.planted)
                for k in -1...1 {
                    let v = Float(k)
                    tree(x*(20.31+v*3.83),z*(17.49-v*1.52),5.74+hashF(13+k)*1.91,0.421)
                }
                let grove = Loop([x*24.22,z*7.81], [2.48,4.27], 2.18)
                volume(grove,0.05,0.438,Finish.pale,roof:Finish.canopy)
                tree(x*24.33,z*8.27,6.37,0.43)
            }
        }
        splitGoblet()
        tier = 0
        datum = 5.86
    }

    /// Four eight-place curved tables. Visitors sit at the same height
    /// around the entire circumference, with an open place at either end.
    private mutating func equalTable(_ angle: Float) {
        func radial(_ t: Float) -> V2 {
            let a = angle + 0.293 + t*(Float.pi/2-0.586)
            return [cos(a),sin(a)]
        }
        let drop = V3(0,0.103,0)
        for i in 0..<16 {
            let u = radial(Float(i)/16), v = radial(Float(i+1)/16)
            let a = xyz(u*7.764,0.853), b = xyz(u*8.891,0.853)
            let c = xyz(v*8.891,0.853), e = xyz(v*7.764,0.853)
            tier = 0
            quad(a,b,c,e,Finish.cedar)
            quad(a,e,e-drop,a-drop,Finish.brass)
            quad(b,c,c-drop,b-drop,0x146254)
            if i==0 {quad(a,b,b-drop,a-drop,Finish.timber)}
            if i==15 {quad(e,c,c-drop,e-drop,Finish.timber)}
            tier = 1
            beam(a+drop*0.12,e+drop*0.12,0.061,Finish.brass)
            if i%4==2 {
                let p = u*8.167
                post(p.x,p.y,0.091,0.754,0.098,Finish.slate,sides:6)
                post(p.x,p.y,0.091,0.175,0.291,Finish.brass,sides:8)
            }
        }
        for i in 1...8 {
            let n = radial((Float(i)+0.5)/10), side = perp(n)
            let p = n*9.367, back = p+n*0.22
            tier = 1
            post(p.x,p.y,0.093,0.492,0.108,Finish.steel,sides:6)
            post(p.x,p.y,0.486,0.552,0.277,Finish.cedar,sides:8,cap:0x286e67)
            for sign: Float in [-1,1] {
                let edge = back+side*sign*0.186
                let rail = xyz(edge,0.51)
                beam(rail,xyz(edge+n*0.064,0.936),0.047,Finish.brass)
            }
            beam(xyz(back+0.053*n-side*0.246,0.987),xyz(back+0.053*n+side*0.246,0.987),
                 0.074,0x176052,0.254)
            tier = 2
            let cup = n*8.61
            post(cup.x,cup.y,0.853,0.875,0.132,Finish.ceramic,sides:8)
            tube(xyz(cup,0.875),xyz(cup,0.994),0.053,0.081,Finish.pearl,sides:8,cap:0x75482e)
        }
        tier = 0
    }

    /// A floating, upswept roof over each quarter of the promenade. A
    /// clerestory between the two leaves admits light to the timber ribs.
    private mutating func openArcade(_ angle: Float) {
        func arc(_ t: Float, _ r: Float) -> V2 {
            let a = angle + 0.181 + t*(Float.pi/2-0.362)
            return V2(cos(a),sin(a))*r
        }
        func roof(_ t: Float, _ v: Float) -> V3 {
            let bow = sin(Float.pi*t)
            let r = 13.67-0.61*bow+v*(3.87+3.5*bow)
            let y = 5.96-1.92*bow + 0.84*v + 1.16*(1-abs(2*v-1))*bow
            return xyz(arc(t,r),y)
        }
        let drop = V3(0,0.348,0)
        let stops: [Float] = [0,0.132,0.448,0.552,0.867,1]
        for i in 0..<16 {
            let t = Float(i)/16, u = Float(i+1)/16
            let p = xyz(arc(t,14.47),0.14), q = xyz(arc(u,14.47),0.14)
            let s = xyz(arc(t,17.93),0.14), r = xyz(arc(u,17.93),0.14)
            tier = 0
            quad(p,q,r,s,Finish.pool)
            beam(p+drop*0.27,q+drop*0.27,0.232,Finish.slate,0.182)
            beam(s+drop*0.27,r+drop*0.27,0.232,Finish.slate,0.182)
            if i==0 {beam(p+drop*0.27,s+drop*0.27,0.231,Finish.slate,0.182)}
            if i==15 {beam(q+drop*0.27,r+drop*0.27,0.231,Finish.slate,0.182)}
            for j in 0..<5 {
                let x = stops[j], y = stops[j+1]
                let a = roof(t,x), b = roof(u,x), c = roof(u,y), e = roof(t,y)
                if j==0 || j==4 {
                    tier = 1
                    beam(a,e,0.154,Finish.cedar,0.195)
                    beam(lerp(a,b,0.5),lerp(e,c,0.5),0.131,Finish.cedar,0.161)
                } else {
                    tier = 0
                    quad(a,b,c,e,j==2 ? Finish.skylight : Finish.pearl)
                    if j != 2 {quad(a-drop,b-drop,c-drop,e-drop,Finish.cedar)}
                    if i==0 {quad(a,e,e-drop,a-drop,Finish.brass)}
                    if i==15 {quad(b,c,c-drop,b-drop,Finish.brass)}
                }
            }
            for v: Float in [0,1] {
                let a = roof(t,v), b = roof(u,v)
                tier = 0
                quad(a,b,b-drop,a-drop,0x146961)
                tier = 1
                beam(a+drop*0.085,b+drop*0.085,0.148,Finish.brass,0.104)
                beam(a-drop,b-drop,0.11,Finish.beacon,0.06)
            }
            if i%4==2 {
                let root = arc(t,16.34)
                let joint = xyz(root,2.93)
                post(root.x,root.y,0.141,0.47,0.474,Finish.slate,sides:8,cap:Finish.brass)
                tube(xyz(root,0.47),joint,0.261,0.178,Finish.cedar,sides:6)
                for v: Float in [0.141,0.5,0.859] {
                    tube(joint,roof(t,v)-drop*0.91,0.123,0.107,Finish.cedar,sides:5)
                }
                let lamp = roof(t,0.234)-drop
                tube(lamp-[0,0.81,0],lamp,0.055,0.055,Finish.brass,sides:4)
                tube(lamp-[0,1.21,0],lamp-[0,0.795,0],0.184,0.131,Finish.beacon,sides:6)
                glow(lamp.x,lamp.z,lamp.y-1.213)
            }
        }
        tier = 0
    }

    /// Two halves of a ceremonial glass separate along a faceted break.
    /// The paired inlays that span the fracture form an equals sign.
    private mutating func splitGoblet() {
        post(0,0,0.097,0.287,5.092,Finish.slate,sides:48,cap:Finish.pool)
        ring(0,0,0.302,4.99,0.157,Finish.brass,sides:48)
        post(0,0,0.28,0.509,3.19,Finish.graphite,sides:40,cap:Finish.slate)
        ring(0,0,0.521,2.991,0.067,Finish.beacon)
        // Height, radius and half-width of the break, in metres.
        let profile: [V3] = [
            [0.51,2.02,0.44],[0.737,1.94,0.44],[0.963,0.83,0.51],
            [1.371,0.34,0.579],[3.56,0.326,0.893],[4.06,0.744,1.12],
            [4.51,1.704,1.32],[5.21,2.293,1.47],[6.21,2.694,1.58],
            [7.24,2.781,1.68],[8.26,2.62,1.78],[9.14,2.303,2.17]
        ]
        let steps = 16
        for side: Float in [-1,1] {
            func point(_ q: V3, _ k: Int, inside: Bool = false) -> V3 {
                let a = (Float(k)/Float(steps)-0.5)*Float.pi
                let r = inside ? q.y-0.161 : q.y
                return [side*(q.z+r*cos(a)),q.x-0.106*(q.x-0.51)*cos(a),r*sin(a)]
            }
            for j in 1..<profile.count {
                let low = profile[j-1], high = profile[j]
                for k in 0..<steps {
                    let a = point(low,k), b = point(low,k+1), c = point(high,k+1), e = point(high,k)
                    tier = 0
                    quad(a,b,c,e,j==1 || j==5 ? Finish.brass : 0xc64832)
                    if j>5 {
                        let p = point(low,k,inside:true), q = point(low,k+1,inside:true)
                        let r = point(high,k+1,inside:true), s = point(high,k,inside:true)
                        quad(p,q,r,s,0xa43726)
                        if j==profile.count-1 {quad(e,c,r,s,Finish.brass)}
                        if k==0 {quad(a,e,s,p,Finish.brass)}
                        if k==steps-1 {quad(b,c,r,q,Finish.brass)}
                    }
                }
                if j<=5 {
                    let a = point(low,0), b = point(low,steps)
                    let c = point(high,steps), e = point(high,0)
                    quad(a,b,c,e,Finish.brass)
                }
            }
            glow(2.32*side,0,0.56)
        }
        for h: Float in [5.82,7.01] {
            let width: Float = h<6 ? 3.34 : 3.48
            block(0,0,h,width,0.754,0.421,Finish.brass,top:0xf4b445,soffit:true)
            tier = 1
            for sign: Float in [-1,1] {
                block(0,sign*0.388,h-0.07,width-0.18,0.071,0.241,Finish.beacon)
                // Concealed anchors terminate inside each cast bowl wall.
                let anchor: Float = h<6 ? 4.18 : 4.35
                tube([sign*1.47,h-0.21,0],[sign*anchor,h-0.21,0],
                     0.091,0.091,Finish.brass,sides:6)
            }
            tier = 0
        }
    }

    private mutating func choiceInscription(_ forward: V2, _ right: V2) {
        let p = forward*20.523 + right*5.172
        let a = p-right*2.43, b = p+right*2.43
        beam(xyz(a,1.961),xyz(b,1.961),0.493,Finish.slate,1.911)
        tier = 1
        beam(xyz(a,2.015),xyz(b,2.015),0.542,Finish.brass,0.056)
        let face = p+forward*0.266
        notice("无主位", at:xyz(face,1.385), axis:right, height:0.59,width:4.54)
        notice("可拒酒 可离席", at:xyz(face,0.69), axis:right, height:0.396,width:4.54)
        tier = 0
    }
}
