import Foundation
import simd

extension Exterior {
    /// A compact rectangular concert bowl over a recessed glass concourse.
    /// The copper trusses rise away from the ticket gates, carrying the
    /// chamfered upper seating deck and its acoustic roof.
    mutating func harbourArena() {
        let live = spec.concertLive
        let center = V2(0,-6)
        let lower = Loop(center, [41,32], 7, segments: 1)
        let upper = Loop(center, [52,42], 9.5, segments: 1)
        let terrace = Loop(center, [48,38], 6.4, segments: 1)
        slab(0, 0, 0.035, 2*w, 2*d, Finish.tile)
        volume(terrace, 0.035, 0.264, Finish.concrete, roof: Finish.deck)
        volume(lower, 0.26, 6.73, Finish.lobby, roof: Finish.cedar)
        frame(lower.scaled(1.065), lower.scaled(0.983), 5.66, 6.73, Finish.ceramic,
              top: Finish.seam, bottom: Finish.cedar)
        loft(lower.scaled(1.008), 6.72, upper, 26.2, Finish.reflective)
        volume(upper, 26.2, 27.49, Finish.louvers, roof: Finish.seam)
        let glowBand = live ? Finish.beacon : Finish.brass
        volume(upper.scaled(1.005), 26.23, 26.55, glowBand)
        frame(upper.scaled(1.014), upper.scaled(0.949), 27.3, 27.98, Finish.pearl,
              top: Finish.alloy, bottom: Finish.slate)

        for i in upper.v.indices {
            let j = (i+1)%upper.v.count
            let a = xyz(lower.v[i], 6.61), b = xyz(lower.v[j], 6.61)
            let c = xyz(upper.v[j], 26.24), e = xyz(upper.v[i], 26.24)
            let n = -perp(unit((b-a).plane))
            let step = xyz(n, 0)
            let bays = max(2,Int(round(distance(c,e)/6.8)))
            for k in 0..<bays {
                let t = Float(k)/Float(bays), u = Float(k+1)/Float(bays)
                let low = lerp(a,b,t), high = lerp(e,c,t)
                let right = lerp(a,b,u), tip = lerp(e,c,u)
                let root = (low+right)*0.5 + step*0.81
                tier = 0
                // Twin diagonal members and a folded, ventilated outer face.
                let bronze = (k+i)%3==0 ? 0xda8750 : 0xa95a38
                let p = lerp(low, high, 0.21) + step*0.64
                let q = lerp(right, tip, 0.21) + step*0.64
                let r = lerp(right, tip, 0.94) + step*0.64
                let s = lerp(low, high, 0.94) + step*0.64
                let shoulder = (r+s)*0.5 + step*0.83
                tri(p, shoulder, s, bronze)
                tri(q, r, shoulder, 0xc97340)
                tri(p, q, shoulder, Finish.louvers)
                tier = 1
                beam(root, high+step*1.05, 0.441, Finish.brass, 0.336)
                beam(root, tip+step*1.05, 0.441, Finish.steel, 0.336)
                let foot = xyz(root.plane+n*0.67, 0.268)
                tube(foot, root, 0.38, 0.52, Finish.pearl, sides: 5)
                let light = live ? (k%3==0 ? 0x13c8e6 : k%3==1 ? Finish.beacon : 0xb365fd) : Finish.alloy
                let front = step*0.054
                beam(p+front, shoulder+front, 0.227, light, 0.156)
                beam(q+front, shoulder+front, 0.227, light, 0.156)
                if live && k%3==1 {glow(root.x, root.z, 9.1)}
                tier = 2
                for bar in 1...4 {
                    let f = Float(bar)/5
                    beam(lerp(p, shoulder, f)+front, lerp(q, shoulder, f)+front,
                         0.075, live && bar==2 ? Finish.beacon : Finish.alloy, 0.057)
                }
                let middle = xyz(low.plane+n*0.08, 0.27)
                tube(middle, low+step*0.08, 0.097, 0.097, Finish.alloy, sides: 4)
            }
        }

        // Shallow lattice girders span the hall. Rooflight ridges sit
        // between girders, above the black-out shutters of the stage.
        tier = 0
        let roof = Loop(center,[42.1,32.8], 5.57, segments: 1)
        loft(roof, 27.43, roof.scaled(0.912), 29.11, Finish.alloy, top: Finish.roof)
        for i in -4...4 {
            let x = Float(i)*8.4
            func arch(_ step: Int, _ lift: Float) -> V3 {
                let f = Float(step-5)/5
                return [x, 29.16+lift*(1-f*f), center.y+f*29.71]
            }
            for j in 0..<10 {
                let a = arch(j,3.84), b = arch(j+1,3.84)
                let c = arch(j,0.38), e = arch(j+1,0.38)
                tier = 1
                beam(a, b, 0.399, Finish.pearl, 0.32)
                beam(c, e, 0.316, Finish.steel, 0.27)
                tier = 2
                if j%2==0 {beam(a,e,0.184,Finish.brass,0.169)}
                else {beam(c,b,0.184,Finish.brass,0.169)}
            }
            if i<4 {
                tier = 0
                let p = x+4.2
                let panel = live ? (i%2==0 ? 0x294bbb : 0x8041c5) : Finish.skylight
                block(p, -6, 29.54, 4.24, 49, 0.432, Finish.louvers, top: panel)
                tier = 2
                for k in -4...4 {slab(p,-6+Float(k)*5.28,29.59,4.33,0.141,live ? Finish.beacon : Finish.pearl)}
            }
        }
        for side: Float in [-1,1] {
            tier = 1
            for k in -2...2 {
                let x = Float(k)*12.82
                block(x, center.y+36.65*side, 28.73, 8.5, 2.7, 1.26, Finish.louvers, top: Finish.steel)
            }
            entrancePavilion(x: 36.51*side, z: 40.28, sign: side<0 ? "A" : "B")
            arenaPromenade(x: 58.69*side, z: -4.6, extent: 41.86, vertical: true)
            arenaPromenade(x: 34.35*side, z: 51.31, extent: 17.07, vertical: false)
        }
        arenaDoors(front: 27.48, count: 5)
        // The LED wall rakes with the facade, leaving the pavement clear.
        videoWall(origin: [0,12.1,32.78], rise: [0,11.4,5.88], width: 30.4, title: "HARBOUR")
        tier = 0
        datum = 27.49
    }

    /// Two glazed concourses wrap the oval. Shell ribs and overlapping
    /// panels follow the same meridians from the eaves to a glazed lantern.
    mutating func pearlDome() {
        let live = spec.concertLive
        let center = V2(0,-7.4)
        let radius = V2(96.4, 78.18)
        let n = 56
        func ellipse(_ s: Float) -> Loop {
            Loop(count: n) { a in center+V2(cos(a),sin(a))*radius*s }
        }
        slab(0, 0, 0.031, 2*w, 2*d, Finish.limestone)
        volume(ellipse(1.151), 0.032, 0.11, Finish.concrete, roof: Finish.deck)
        volume(ellipse(1.031), 0.11, 6.94, Finish.lobby, roof: Finish.tile)
        volume(ellipse(0.955), 6.94, 13.05, Finish.curtain, roof: Finish.tile)
        volume(ellipse(0.903), 13.05, 24.01, Finish.jade, roof: Finish.ceramic)
        for (f, y) in [(Float(1.058),Float(7.18)),(0.988,13.4)] {
            tier = 0
            frame(ellipse(f), ellipse(f-0.102), y-0.862, y, Finish.ceramic, top: Finish.deck, bottom: Finish.cedar)
            tier = 1
            volume(ellipse(f-0.006), y, y+1.09, Finish.guardGlass)
            volume(ellipse(f-0.005), y+1.09, y+1.19, live ? Finish.beacon : Finish.alloy)
            tier = 2
            volume(ellipse(f+0.001), y-0.654, y-0.427, live ? 0xae5bfc : Finish.steel)
        }
        let foot = ellipse(0.904).v, upper = ellipse(1).v
        func point(_ i: Int, _ j: Int) -> V3 {
            let t = Float(j)/9
            let a = 2*Float.pi*Float(i)/Float(n) + t*0.098
            let angle = 1.29 - 1.098*t
            let r = sin(angle)/sin(Float(1.29))
            let p = center + V2(cos(a), sin(a))*radius*r
            return xyz(p, 18.54+39.92*cos(angle))
        }
        for i in 0..<n {
            let k = (i+1)%n
            let a = xyz(foot[i],14.24), b = xyz(foot[k],14.24)
            let c = point(i+1,0), e = point(i,0)
            let normal = xyz(unit((a.plane+b.plane)*0.5-center),0)
            let middle = (a+b)*0.5+normal*1.33
            tier = 0
            quad(a,b,c,e,Finish.reflective)
            let top = (c+e)*0.5+normal*0.72
            tri(a+normal, top, b+normal, i%2==0 ? Finish.ceramic : Finish.alloy)
            tier = 1
            let down = V3(0,0.584,0)
            quad(e,c,c-down,e-down, live ? Finish.beacon : Finish.pearl)
            let light = live ? (i%2==0 ? 0x22ccdc : 0x9961fd) : Finish.pearl
            beam(middle, e+normal, 0.787, light, 0.39)
            beam(middle, c+normal, 0.787, Finish.pearl, 0.39)
            let column = xyz(center+(upper[i]-center)*1.035, 0.115)
            if i%2==0 {tube(column, column+[0,6.36,0], 0.387, 0.467, Finish.pearl, sides: 5)}
            if i%3==0 {glow(column.x, column.z, 5.66)}
            if live && i%2==0 {glow(e.x, e.z, e.y-0.77)}
            for j in 0..<9 {
                let p = point(i,j), q = point(i+1,j)
                let r = point(i+1,j+1), s = point(i,j+1)
                let cap = j==7 || (i%7==0 && j>1 && j<7)
                let window = live ? (j==7 ? 0x22cde8 : 0x6946bc) : Finish.skylight
                let finish = cap ? window : (i+j)%3==0 ? Finish.ceramic : Finish.pearl
                tier = 0
                quad(p,q,r,s,finish)
                if i%2==0 {
                    tier = 1
                    let offset = V3(0,0.224,0)
                    beam(p+offset,s+offset,0.357,live && i%4==0 ? Finish.beacon : Finish.alloy,0.196)
                }
                if j%2==0 {
                    tier = 2
                    let lift = V3(0,0.133,0)
                    beam(p+lift,q+lift,0.114,Finish.steel)
                }
            }
            tier = 0
            let p = point(i,9), q = point(i+1,9)
            tri(p, q, xyz(center, 59.22), Finish.skylight)
            tier = 1
            beam(p+[0,0.37,0], q+[0,0.37,0], 0.811, live ? Finish.beacon : Finish.white, 0.59)
            if i%4==0 {beam(p+[0,0.24,0],xyz(center,59.48),0.227,Finish.pearl,0.15)}
        }
        for sign: Float in [-1,1] {
            domeAccess(sign)
            entrancePavilion(x: 61.44*sign, z: 69.98, sign: sign<0 ? "E" : "F")
            arenaPromenade(x: 49.41*sign, z: 95.26, extent: 30.67, vertical: false)
            arenaPromenade(x: 111.69*sign, z: 1.63, extent: 49.66, vertical: true)
            arenaPromenade(x: 56.62*sign, z: -93.19, extent: 36.61, vertical: false)
            let pool = Loop([sign*89.6,77.4], [20.76,8.44], 7.59, rotation: -0.63*sign, segments: 5)
            volume(pool,0.038,0.427,Finish.steel,roof:Finish.pool)
            for i in -1...1 {
                let x = sign*(89.6+Float(i)*7.8), z = 77.4-Float(i)*5.46
                ring(x,z,0.484,3.15,0.181,live ? Finish.beacon : Finish.pale,sides:24)
                glow(x,z,0.55)
            }
        }
        arenaDoors(front: 74.02, count: 7)
        videoWall(origin: [0,14.54,65.92], rise: [0,11.78,6.68], width: 39.16, title: "PEARL DOME")
        tier = 0
        datum = 29.64
    }

    private mutating func domeAccess(_ sign: Float) {
        // The rising concrete stringers support the glazed handrails.
        let a = V3(35*sign,7.18,70.1), b = V3(35*sign,0.126,86.18)
        tier = 0
        block(a.x,67.86,7.18,10,7.14,0.889,Finish.pearl,top:Finish.deck,soffit:true)
        beam(a,b,9.83,Finish.concrete,0.976)
        for side: Float in [-1,1] {
            let dx = V3(side*4.81,0,0), up = V3(0,1.19,0)
            quad(a+dx,b+dx,b+dx+up,a+dx+up,Finish.guardGlass)
            beam(a+dx+up,b+dx+up,0.163,Finish.steel,0.12)
            post(a.x+side*4.06,69.97,0.11,6.68,0.32,Finish.pearl,sides:6)
        }
        tier = 2
        for i in 0..<44 {
            let p = lerp(a,b,Float(i)/44)
            block(p.x,p.z+0.179,p.y+0.024,9.56,0.368,0.191,Finish.pale)
        }
        tier = 0
    }

    /// Sign and concert imagery lie on the actual raked screen plane. The
    /// luminous bars switch with the programme, with no geometry per frame.
    private mutating func videoWall(origin p: V3, rise: V3, width: Float, title: String) {
        let live = spec.concertLive
        let across = V3(width/2,0,0)
        let normal = normalize(cross(across,rise))
        let frame = normal*0.69
        tier = 0
        quad(p-across,p+across,p+across+rise,p-across+rise,Finish.graphite)
        let a = p+frame
        for sign: Float in [-1,1] {
            let e = p+across*sign
            quad(e,e+rise,e+rise+frame,e+frame,Finish.alloy)
        }
        quad(p+rise-across,p+rise+across,a+rise+across,a+rise-across,Finish.steel)
        quad(p-across,p+across,a+across,a-across,Finish.graphite)
        quad(a-across,a+across,a+across+rise,a-across+rise,live ? 0x271455 : 0x102739)
        tier = 1
        let titleY = a + rise*0.592
        // A vertical LED sign projects far enough to clear the wall rake.
        let face = titleY.z+1.462
        block(0,face-0.81,titleY.y+1.584,width*0.83,1.621,3.21,live ? 0x4830a0 : 0x145363)
        notice(live ? "LIVE" : title, at:[0,titleY.y,face+0.031],height:2.897,width:width*0.78)
        let count = live ? 46 : 25
        for i in 0..<count {
            let t = Float(i)/Float(count)
            let x = (t*1.87-0.915)*across
            let span = across*(0.598/Float(count))
            let f: Float = live ? 0.188+0.151*sin(15*t)*cos(9*t) : 0.068+0.032*cos(12.566*t)
            let bottom = a+x+rise*0.046+normal*0.042
            let top = bottom+rise*f
            let color = live ? (i%4==0 ? Finish.beacon : i%2==0 ? 0x2ce2f6 : 0xed6084) : Finish.brass
            quad(bottom-span,bottom+span,top+span,top-span,color)
        }
        if live {
            for s: Float in [-1,1] {
                let top = a+rise*0.962+across*s*0.949+normal*0.041
                let bottom = a+rise*0.083+across*s*0.949+normal*0.041
                let offset = V3(0.176,0,0)
                quad(bottom-offset,bottom+offset,top+offset,top-offset,Finish.beacon)
                glow(top.x,top.z,top.y)
            }
        }
        tier = 0
    }

    private mutating func arenaDoors(front z: Float, count: Int) {
        let live = spec.concertLive
        let width = Float(count)*6.1+1.1
        tier = 0
        block(0,z-2.76,5.591,width,6.197,5.48,Finish.lobby,top:Finish.alloy)
        block(0,z+2.51,4.26,width+1.54,5.676,0.686,Finish.pearl,top:Finish.seam,soffit:true)
        block(0,z+5.36,4.107,width+1.53,0.087,0.417,live ? Finish.beacon : Finish.brass)
        for i in 0..<count {
            let x = Float(i-count/2)*6.1
            tier = 1
            door(x,z+0.348,4.71,0.236)
            block(x-2.923,z+4.61,3.64,0.278,0.311,3.54,Finish.steel)
            glow(x,z+4.13,3.47)
            tier = 2
            for j in -1...1 {
                let lane = x+Float(j)*1.49
                block(lane,z+2.83,1.165,0.267,1.396,1.08,Finish.alloy,top:Finish.jade)
                block(lane,z+3.37,1.252,0.242,0.313,0.09,Finish.beacon)
            }
        }
        tier = 0
        for sign: Float in [-1,1] {
            let start = z+5.49
            let dx = sign*(width/2-1.49)
            let y: Float = 0.136
            beam([dx,y,start],[dx+sign*4.71,y,d-0.275],0.503,Finish.brass)
            beam([dx-sign*1.37,y,start],[dx+sign*2.75,y,d-0.275],0.237,Finish.slate)
        }
    }

    private mutating func entrancePavilion(x: Float, z: Float, sign: String) {
        let live = spec.concertLive
        tier = 0
        block(x,z,3.58,12.32,4.03,3.55,Finish.jade,top:Finish.cedar)
        block(x,z,0.934,12.47,4.122,0.89,Finish.slate)
        block(x,z+2.089,1.06,11.09,0.69,0.139,Finish.pale)
        block(x,z+0.45,4.323,16.137,7.276,0.857,live ? 0x5346a8 : 0x176374,top:Finish.pearl,soffit:true)
        tier = 1
        notice("TICKETS  "+sign, at:[x,3.91,z+4.117], height:0.77)
        for i in -2...2 {
            let p = x+Float(i)*2.107
            block(p,z+2.09,3.52,0.129,0.167,2.491,Finish.alloy)
            block(p,z+2.25,0.96,0.061,3.23,0.913,Finish.steel)
        }
        glow(x,z+3.62,3.23)
        for side: Float in [-1,1] {
            let p = x+side*7.294
            block(p,z+0.18,3.554,0.255,5.09,3.51,Finish.louvers)
        }
        tier = 0
    }

    private mutating func arenaPromenade(x: Float, z: Float, extent: Float, vertical: Bool) {
        let bays = Int(extent/4.84)
        let step = 2*extent/Float(bays)
        let axis = vertical ? V2(0,1) : V2(1,0)
        for i in 0..<bays {
            let p = V2(x,z) + axis*(step*(Float(i)+0.5)-extent)
            let span = vertical ? V2(4.61,step-1.32) : V2(step-1.32,4.61)
            tier = 1
            block(p.x,p.y,0.461,span.x,span.y,0.422,Finish.pale,top:Finish.planted)
            tree(p.x,p.y,6.97+hashF(57+i)*2.045,0.451)
            let seat = p+perp(axis)*1.88
            let size = vertical ? V2(0.582,4.313) : V2(4.313,0.582)
            block(seat.x,seat.y,0.573,size.x,size.y,0.138,Finish.cedar)
            if i%2==0 {
                tier = 2
                let lamp = p+axis*(step*0.5-0.886)
                post(lamp.x,lamp.y,0.411,4.32,0.094,Finish.steel,sides:5)
                post(lamp.x,lamp.y,4.32,4.553,0.328,Finish.beacon,sides:6)
                glow(lamp.x,lamp.y,4.15)
            }
        }
        tier = 0
    }
}
