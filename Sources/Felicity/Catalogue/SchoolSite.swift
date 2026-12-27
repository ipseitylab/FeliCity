import Foundation
import simd

/// A single charge, service footprint and enrolment register. The approach,
/// front door and separate buildings share these same property coordinates.
struct SchoolSite:Sendable {
    let core,half:V2
    let trackLeft,trackRight:Float
    var ramp:Float {core.x-half.x*0.626}
}
extension BuildingAsset {
    var schoolSite:SchoolSite? {
        guard edition != .local,use == .school || use.secondary else{return nil}
        let block:V2=use == .school ? edition.choose([29,23],[40,30],[57,42]):
            use == .seniorHigh ? edition.choose([38,32],[48,37],[66,48]):edition.choose([32,25],[44,33],[61,45])
        let bounds=footprint*0.5,a=block*0.5
        let q=V2(-bounds.x+5+a.x,bounds.y-8-a.y)
        return SchoolSite(core:q,half:a,trackLeft:q.x+a.x+2.45,trackRight:bounds.x-3.68)
    }
}
extension Exterior {
    mutating func schoolGround(_ site:SchoolSite) {
        let high=type.secondary
        let paint:Int=high ? 0x396d79:edition == .regional ? 0xba813d:0x497a79
        let limits=half
        // Teach in a compact local frame. Translate only these exterior
        // triangles, including the two reduced detail ranges.
        let start=envelope.count
        let delta=V4(xyz(site.core,0),0)
        half=site.half
        daySchool()
        half=limits
        for i in start..<envelope.count {envelope[i]+=delta}
        for i in features.indices {features[i]+=delta}
        for i in trim.indices {trim[i]+=delta}
        for i in trees.indices {trees[i]+=delta}
        for i in lamps.indices {lamps[i]+=delta.xyz3}
        let core=site.core
        let rx=site.half.x,rz=site.half.y
        slab(core.x,0,0.046,2*rx+3.6,2*d-5.81,Finish.pale)
        slab(core.x,d-4.38,0.061,2*rx+3.6,8.73,Finish.deck)
        let span=(site.trackRight-site.trackLeft)*0.5
        let field=V2(site.trackLeft+span,-1.23)
        let bound=V2(span,d-5.36)
        if edition == .regional {
            athletics(field,bound)
            recreationCourt(site.trackLeft)
        } else {
            gamesCourt(field,bound,high)
        }
        let end=core.y-rz
        let front = -d+3.43
        let depth=min(17.5,(end-front)*(edition == .regional ? 0.445:0.6))
        let rear=V2(core.x,front+depth*0.5)
        activities(rear,rx,depth,paint)
        let garden=(front+depth+end)/2, gap=end-front-depth
        // Open-sided pedestrian link with individual columns and downpipes.
        let px=core.x-rx*0.539
        tier=0
        let link=(garden+end)*0.5-0.06
        let spanZ=gap*1.5+rz*0.295
        let z=link-gap*0.194
        block(px,z,3.82,3.11,spanZ,0.29,Finish.ceramic,top:Finish.seam,soffit:true)
        tier=1
        let n=max(2,Int(spanZ/4))
        for i in 0...n {
            let zz=z+(Float(i)/Float(n)-0.5)*(spanZ-0.37)
            for dx:Float in [-1.18,1.18] {
                post(px+dx,zz,0.046,3.62,0.12,Finish.pearl,sides:6)
            }
        }
        for s:Float in [-1,1] {
            let a=core.x+rx*(s<0 ? -0.836:0.106)
            let width=s<0 ? rx*0.208:rx*0.678
            let court=Loop([a,garden],[width*0.5,gap*0.281],1.3)
            volume(court,0.051,0.448,Finish.concrete,roof:Finish.planted)
            block(a,garden+gap*0.28,0.497,width*0.823,0.45,0.119,Finish.cedar)
            for i in 0...(s<0 ? 0:2) {
                tree(a+Float(i-(s<0 ? 0:1))*width*0.326,garden,5.6+1.4*hashF(i+27),0.44)
            }
        }
        if edition == .regional {
            studios(V2(core.x+rx*0.657,garden),width:rx*0.485,depth:gap*0.78,paint)
        }
        // Trees frame the playing surface outside its run-off strip.
        tier=1
        for k in 0..<Int(d/3.8) {
            let p = -d+4.61+Float(k)*7.03
            tree(-w+2.34,p,4.65+hashF(k+51)*2)
            tree(w-1.93,p,5.1+hashF(k+61))
        }
        for k in 0..<Int(span/3.13) {
            let dx = -span+2.97+Float(k)*6.25
            if edition == .regional && abs(dx)<9 {continue}
            tree(field.x+dx,d-3.06,5.85+hashF(k+78))
        }
        // Covered pick-up seating behind the gate, east of the main walk.
        courtSeat(core.x+rx*0.671,d-5.58)
        schoolGate(site,paint)
        tier=0
    }

    /// Use the space between the rear hall and the bend of the track.
    private mutating func recreationCourt(_ edge:Float) {
        let primary=type == .school
        let x=edge+(primary ? 3.74:6.71),z = -d+8.38
        let pad=Loop([x,z],[primary ? 3.37:6.16,4.42],1.63)
        tier=1
        volume(pad,0.012,0.115,Finish.concrete,roof:primary ? 0x64918b:0x709892)
        if primary {
            // A low climbing arch over a resilient surface and a trail of
            // stepping drums at graduated heights.
            post(x,z-1.67,0.115,0.14,2.29,0xca904c,sides:28)
            var last=V3.zero
            for i in 0...10 {
                let t=Float(i)*Float.pi/10
                let p=V3(x+1.81*cos(t),0.134+1.54*sin(t),z-1.67)
                let side=V3(0,0,0.73)
                tube(p-side,p+side,0.067,0.067,Finish.pearl,sides:6)
                if i>0 {
                    for delta in [side,-side] {
                        tube(last+delta,p+delta,0.094,0.094,0xb45434,sides:6)
                    }
                }
                last=p
            }
            for i in -3...3 {
                let y=0.64-Float(abs(i))*0.105
                post(x+Float(i)*0.762,z+(i%2==0 ? 1.66:2.46),0.115,y,0.386,Finish.cedar,
                     sides:10,cap:i%2==0 ? 0xdba247:Finish.pearl)
            }
        } else {
            for i in -1...1 {
                let cx=x+Float(i)*3.84
                block(cx,z,0.88,1.525,2.74,0.081,Finish.pearl,top:0x335d79)
                for sign:Float in [-1,1] {
                    block(cx,z+0.83*sign,0.8,1.18,0.132,0.69,Finish.steel)
                }
                tier=2
                slab(cx,z,0.891,0.034,2.74,Finish.white)
                block(cx,z,1.037,1.78,0.043,0.157,Finish.graphite,top:Finish.white)
                tier=1
            }
        }
        tier=0
    }

    // A 200 m oval. The two curved ends meet tangent straights. Every
    // boundary is a true metric offset rather than a uniformly scaled oval.
    private mutating func athletics(_ p:V2,_ a:V2) {
        let lanes=type.secondary ? 6:5
        let radius=min(17.43,a.x-6.82),run=50-radius*Float.pi/2
        let width=Float(lanes)*1.037
        func lane(_ i:Float)->Loop {
            let r=radius+i
            return Loop(p,[r,r+run],r,segments:13)
        }
        tier=0
        let outside=lane(width)
        volume(outside.scaled(1.024),0.009,0.097,Finish.pale,roof:Finish.pale)
        volume(outside,0.097,0.114,0xab634c,roof:0xae6350)
        volume(lane(0),0.114,0.129,0x508050,roof:Finish.grass)
        let ground=0.156 as Float
        tier=1
        for i in 0...lanes {
            let offset=1.037*Float(i)
            frame(lane(offset+0.042),lane(offset-0.035),0.121,ground+0.006,Finish.pearl,top:Finish.white)
            if i==lanes {break}
            let x=p.x+radius+offset+0.51
            slab(x,p.y+run-1,ground,1.04,0.102,Finish.white)
            slab(x,p.y-run+Float(i)*2.97,ground,1.04,0.097,Finish.white)
        }
        let x=radius-3.46,z=run+8.17
        for i in 0..<14 {
            let dz=2*z/14
            slab(p.x,p.y-z+dz*(Float(i)+0.5),0.137,x*2,dz,i%2==0 ? 0x5e8b5a:0x628f5d)
        }
        for s:Float in [-1,1] {
            slab(p.x+x*s,p.y,ground,0.089,z*2,Finish.white)
            let base=p.y+z*s
            slab(p.x,base,ground,x*2,0.102,Finish.white)
            for dx:Float in [-1,1] {
                slab(p.x+dx*x*0.543,base-s*3.6,ground,0.098,7.26,Finish.white)
            }
            slab(p.x,base-s*7.21,ground,x*1.09,0.103,Finish.white)
            ring(p.x,base-5.42*s,ground,0.148,0.121,Finish.white,sides:12)
            for sign:Float in [-1,1] {
                let xx=p.x+sign*2.34
                post(xx,base,ground,2.146,0.058,Finish.white,sides:6)
                let back=V3(xx,ground,base+s*1.86)
                tube(back,[xx,2.136,base],0.036,0.036,Finish.alloy,sides:5)
            }
            block(p.x,base,2.204,4.76,0.108,0.108,Finish.white)
            block(p.x,base+s*1.86,ground+0.066,4.74,0.069,0.069,Finish.alloy)
            tier=2
            for k in 1..<17 {
                let xx=p.x+Float(k-9)*0.281
                quad([xx,0.176,base+s*1.86],[xx+0.018,0.176,base+s*1.86],
                     [xx+0.018,2.156,base],[xx,2.156,base],Finish.pale)
            }
            tier=1
        }
        slab(p.x,p.y,ground,x*2,0.089,Finish.white)
        ring(p.x,p.y,ground,3.81,0.084,Finish.white,sides:42)
        // Trackside bleachers with a light canopy along the west straight.
        let margin=a.x-radius-width
        if margin>4.65 {
            let edge=p.x-radius-width-4.61
            for i in 0..<4 {
                let xx=edge+2.64-Float(i)*0.69
                let h=Float(i+1)*0.36
                block(xx,p.y,h,0.721,22,h,Finish.concrete)
                for j:Float in [-1,1] {
                    block(xx+0.14,p.y+j*5.42,h+0.179,0.385,9.45,0.105,Finish.cedar)
                }
            }
            for i in -2...2 {
                let z=p.y+Float(i)*5.16
                block(edge+0.27,z,4.646,0.19,0.195,4.64,Finish.pearl)
                tube([edge+0.27,3.26,z],[edge+2.94,4.61,z],0.095,0.095,Finish.steel,sides:5)
            }
            block(edge+1.87,p.y,4.82,3.92,22.13,0.26,Finish.pearl,top:Finish.seam,soffit:true)
        }
        if margin>4.65 {
            // Parallel long jump runway and a recessed sand pit, clear of
            // the turn and the lighting columns at either end.
            let x=p.x+radius+width+margin*0.55
            let start=p.y-21
            slab(x,p.y,0.052,3.74,44.58,Finish.concrete)
            slab(x,start+16.5,0.072,1.45,33,0xab634c)
            for s:Float in [-1,1] {
                slab(x+0.61*s,start+16.5,0.093,0.058,33,Finish.white)
            }
            slab(x,start+31.7,0.095,1.25,0.24,Finish.white)
            block(x,start+37.64,0.148,3.15,9.28,0.097,Finish.concrete,top:Finish.pale)
            slab(x,start+37.64,0.159,2.86,9.03,0xd9bf91)
            tier=2
            for j in 0..<16 {
                let z=start+33.3+Float(j)*0.5
                slab(x+1.452,z,0.165,j%2==0 ? 0.245:0.122,0.052,Finish.graphite)
            }
            if margin>8 {
                for sign:Float in [-1,1] {
                    let dx=p.x+sign*(a.x-1.82)
                    slab(dx,p.y,0.029,2.58,2*run+26,Finish.deck)
                    if sign>0 && margin<12 {continue}
                    for j in -3...3 {
                        let z=p.y+Float(j)*7.1
                        let cx=dx-sign*1.94
                        block(cx,z,0.426,1.43,4.13,0.426,Finish.pale,top:Finish.planted)
                        block(cx+0.68*sign,z,0.492,0.412,3.88,0.105,Finish.cedar)
                        tree(cx,z,4.96+hashF(j+5),0.426)
                    }
                }
            }
        }
        tier=1
        for sign:Float in [-1,1] {
            for end:Float in [-1,1] {
                let x=p.x+(radius+width+0.61)*sign,z=p.y+(run+6.12)*end
                post(x,z,0,12.71,0.133,Finish.alloy)
                block(x,z,12.25,0.44,1.87,0.97,Finish.steel)
                block(x-0.255*sign,z,12.21,0.079,1.76,0.85,Finish.beacon)
                glow(x-0.69*sign,z,11.72)
            }
        }
    }
    private mutating func gamesCourt(_ p:V2,_ a:V2,_ high:Bool) {
        tier=0
        let paint:Int=high ? 0x427789:0x538d80
        block(p.x,p.y,0.095,2*a.x,2*a.y,0.095,Finish.pale,top:0x708e82)
        slab(p.x,p.y,0.115,15.06,28.12,paint)
        tier=1
        for s:Float in [-1,1] {
            slab(p.x+7.5*s,p.y,0.135,0.078,28.07,Finish.white)
            let z=p.y+14*s
            slab(p.x,z,0.135,15,0.078,Finish.white)
            slab(p.x,z-2.86*s,0.136,4.82,5.72,0xb0735f)
            ring(p.x,z-5.72*s,0.161,1.76,0.076,Finish.pearl,sides:32)
            let top:Float=high ? 3.19:2.885
            post(p.x,z+0.84*s,0.12,top+0.37,0.108,Finish.graphite)
            block(p.x,z,top+0.37,0.116,2.53,0.112,Finish.steel)
            block(p.x,z-1.14*s,top+0.92,1.82,0.088,1.074,Finish.pale)
            ring(p.x,z-1.42*s,top,0.246,0.04,0xb95534,sides:16)
            for k in 0..<24 {
                let u=Float(k)/24*Float.pi,v=Float(k+1)/24*Float.pi
                beam([p.x+cos(u)*6.54,0.157,z-(1.44+sin(u)*6.54)*s],
                     [p.x+cos(v)*6.54,0.157,z-(1.44+sin(v)*6.54)*s],0.092,Finish.white)
            }
        }
        slab(p.x,p.y,0.138,15.08,0.093,Finish.pearl)
        ring(p.x,p.y,0.155,1.69,0.078,Finish.white,sides:32)
        // Shade the two team benches beyond the end lines. Leave a gap
        // behind each basket for access from the outer track.
        for s:Float in [-1,1] {
            let z=p.y+16.67*s
            let x=p.x+3.42*s
            block(x,z,0.51,4.57,0.58,0.13,Finish.cedar)
            block(x,z+s*0.33,0.836,4.57,0.09,0.37,Finish.cedar)
            for dx:Float in [-1.86,1.86] {
                block(x+dx,z,0.39,0.16,0.49,0.26,Finish.concrete)
                post(x+dx,z+s*0.52,0.11,2.61,0.077,Finish.steel)
            }
            block(x,z,2.77,4.88,1.67,0.191,Finish.pearl,top:Finish.seam,soffit:true)
        }
        let run=a.y-1.24
        for i in 0...4 {
            let offset=Float(i)-2
            let outline=Loop(p,[a.x-2.48+offset,run-1.26+offset],a.x-2.48+offset,segments:10)
            if i==0 {
                let out=Loop(p,[a.x-0.48,run+0.74],a.x-0.48,segments:10)
                frame(out,outline,0.098,0.127,0xb7775e,top:0xb7775e)
            }
            frame(outline,outline.scaled(0.995),0.128,0.148,Finish.white,top:Finish.white)
        }
    }

    private mutating func activities(_ p:V2,_ radius:Float,_ depth:Float,_ paint:Int) {
        let sports=type.secondary
        let width=radius*1.833
        let base:Float=sports ? 9.13:7.36
        let shape=Loop(p,[width*0.5,depth*0.5],sports ? 0.2:3.16,segments:sports ? 1:6)
        tier=0
        volume(shape,0.027,base,Finish.ceramic,roof:Finish.seam)
        volume(shape.scaled(1.006),base-2.17,base-0.31,Finish.jade)
        tier=1
        volume(shape.scaled(1.019),0.048,2.71,Finish.cedar)
        volume(shape.scaled(1.017),2.69,3.24,paint)
        fins(shape.scaled(1.024),from:2.92,to:base,spacing:sports ? 2.83:1.43,
             width:0.165,depth:0.46,material:Finish.white,slant:sports ? 0.35:0.15)
        door(p.x,p.y+depth*0.512,3.94,0.052)
        awning(p.x,p.y+depth*0.52,3.58,6.84,1.84,paint)
        tier=0
        if sports {
            // Curved metal roof with a glazed ridge. Every arch follows
            // the same parabolic section as the end closures.
            let lo=p.x-width*0.511,hi=p.x+width*0.511
            for i in 0..<14 {
                func pt(_ j:Int)->V3 {
                    let u=Float(j-7)/7
                    return [lo,base+0.12+2.81*(1-u*u),p.y+u*depth*0.548]
                }
                let u=pt(i),v=pt(i+1),across=V3(hi-lo,0,0)
                quad(u,v,v+across,u+across,(i==6 || i==7) ? Finish.skylight:Finish.seam)
                let ua=V3(lo,base,u.z),va=V3(lo,base,v.z)
                quad(ua,va,v,u,Finish.pearl)
                quad(ua+across,va+across,v+across,u+across,Finish.pearl)
                tier=2
                for j in 0...8 {
                    let k=across*Float(j)/8
                    beam(u+k,v+k,0.073,Finish.alloy)
                }
                tier=0
            }
        } else {
            let trim=shape.scaled(1.061)
            frame(trim,shape.scaled(0.961),base-0.097,base+0.496,Finish.pearl,top:Finish.pale,bottom:Finish.cedar)
            tier=1
            for i in -1...1 {
                let v=Loop([p.x+Float(i)*width*0.273,p.y],[width*0.101,depth*0.288],1.68)
                loft(v,base,v.scaled(0.768),base+1.21,Finish.ceramic,top:Finish.skylight)
            }
        }
        tier=2
        notice(sports ? "SPORT":"ARTS",at:[p.x,3.456,p.y+depth*0.52+1.851],height:0.22)
    }

    private mutating func studios(_ p:V2,width:Float,depth:Float,_ paint:Int) {
        tier=0
        let bounds=V2(width,depth)*0.5
        for i in 0...1 {
            let offset=i==0 ? V2.zero:V2(-0.78,0.68)
            let sides=Loop(p+offset,bounds,i==0 ? 0.12:1.56)
            let lo=Float(i)*3.87
            let trim=sides.scaled(1.088)
            volume(sides,lo+0.052,lo+3.869,Finish.glass,roof:Finish.roof,bottom:Finish.pale)
            frame(trim,sides.scaled(0.92),lo+3.57,lo+4.09,Finish.ceramic,top:Finish.pearl,bottom:Finish.cedar)
            tier=1
            volume(sides.scaled(1.017),lo+0.05,lo+0.904,paint)
            fins(sides.scaled(1.018),from:lo+0.05,to:lo+3.62,spacing:2.01,material:Finish.alloy)
            tier=0
        }
        panels([p.x-1.74,p.y],7.878,3,rows:3)
        tier=1
        door(p.x,p.y+bounds.y+0.012,3.15,0.068)
        block(p.x+width*0.314,p.y,9.12,2.05,depth*0.622,1.46,Finish.louvers,top:Finish.pale)
    }
    private mutating func schoolGate(_ site:SchoolSite,_ paint:Int) {
        let x=site.core.x,z=d-2.32
        let primary=type == .school
        tier=0
        let span=site.half.x*0.496
        // Paired pedestrian leaves and a sheltered security desk. The
        // service ramp has its own opening well west of this gate.
        block(x,z,4.17,span+5.7,3.43,0.571,paint,top:Finish.seam,soffit:true)
        let lodge=x+span*0.5+0.54
        block(lodge,z,3.64,3.64,3.16,3.57,Finish.curtain,top:Finish.pearl)
        block(lodge,z,0.88,3.72,3.23,0.82,Finish.ceramic)
        tier=1
        block(x,z,4.25,span+6.13,3.81,0.143,Finish.pearl,top:Finish.seam)
        block(lodge,z+1.61,3.59,0.093,0.16,2.77,Finish.alloy)
        block(lodge,z+1.62,2.87,3.63,0.14,0.088,Finish.alloy)
        for i in -2...2 {
            let px=x+Float(i)*span*0.084
            block(px,z,4.32,span*0.074,2.63,0.081,Finish.alloy,top:Finish.skylight)
        }
        let banner=V3(x,3.86,z+1.753)
        notice(primary ? "PRIMARY SCHOOL":type == .seniorHigh ? "SENIOR HIGH":"JUNIOR HIGH",at:banner,height:0.455)
        for end:Float in [-1,1] {
            let xx=x+end*(0.5*span-1.35)
            block(xx,z,3.67,0.37,3.11,3.59,Finish.pearl)
            for j in 0..<3 {
                block(xx+Float(j)*0.48,z+0.26,1.18,0.12,1.91,1.155,Finish.steel)
            }
            glow(xx-end*0.63,z,3.37)
        }
        let gate=site.ramp
        let b=V2(gate-3.04,z),c=V2(gate+3.04,z)
        let front=x+span*0.5
        let bounds=[V2(x-span*0.5-1.38,z),c,b,V2(-w+0.87,z),V2(-w+0.87,-d+0.84),V2(w-0.87,-d+0.84),V2(w-0.87,z),V2(front+2.37,z)]
        for k in 1..<bounds.count where k != 2 {
            let a=bounds[k-1],b=bounds[k]
            beam(xyz(a,0.49),xyz(b,0.49),0.31,Finish.concrete,0.491)
            beam(xyz(a,1.81),xyz(b,1.81),0.071,Finish.steel,0.074)
            let n=Int(ceil(distance(a,b)/2.94))
            for i in 0...n {
                let q=a+(b-a)*Float(i)/Float(n)
                block(q.x,q.y,1.812,0.079,0.079,1.42,Finish.graphite)
            }
            tier=2
            for i in 0..<n {
                for j in 1...5 {
                    let q=a+(b-a)*(Float(i)+Float(j)/6)/Float(n)
                    beam(xyz(q,1.801),xyz(q+[0.013,0.014],1.801),0.038,Finish.steel,1.34)
                }
            }
            tier=1
        }
        let wall=front+6.8
        block(wall,z,1.816,8.97,0.774,1.8,Finish.slate,top:Finish.pale)
        notice(primary ? "01  ARTS":"02  SCIENCE",at:[wall,1.075,z+0.407],height:0.423)
        tier=2
        block(wall,z+0.452,1.617,7.91,0.149,0.067,Finish.beacon)
    }
}
