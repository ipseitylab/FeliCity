import Foundation
import simd

extension Exterior {
    /// The three galleries share a recessed glass foyer. Above it a continuous
    /// gallery surrounds an open-air sculpture garden. The rooflight, soffit
    /// and inner wall follow the same sections as the outer screen.
    mutating func modernGallery() {
        let folded=edition == .district,large=edition == .regional
        let centre=V2(0,-0.113*d)
        let foyer:Float=edition.choose(4.15,5.35,6.35)
        let radius=V2(w*0.878,d*0.728)
        let plan=Loop(centre,[w*0.752,d*0.595],w*0.231)
        let court=Loop(centre,[w*0.358,d*0.3],w*0.191)
        let pedestal=Loop(centre,[w*0.935,d*0.786],1.54)
        frame(pedestal,court,0,0.36,Finish.pale,top:Finish.limestone)
        frame(plan,court,0.36,foyer,Finish.lobby,top:Finish.graphite)
        let treeBed=court.scaled(0.92)
        volume(treeBed,0,0.43,Finish.slate,roof:Finish.planted)
        tree(centre.x,centre.y,foyer*1.65,0.42)
        let n=edition.choose(40,16,64)
        let rise:Float=edition.choose(5.96,9.65,14.88)
        let stepped=edition.choose(1,1,2)
        func section(_ i:Int,_ fraction:Float)->V3 {
            let a=Float(i%n)*2*Float.pi/Float(n)
            let t=a+fraction*(large ? 0.429:folded ? 0.119:0)
            let shape:Float=large ? 1+0.123*sin(3*t+0.44+fraction*1.84):
                folded ? (i%2==0 ? 1.048:0.909):1/sqrt(sqrt(pow(cos(t),4)+pow(sin(t),4)))
            let flare:Float=large ? 0.854+0.134*fraction:0.915+0.081*fraction
            let p=centre+radius*V2(cos(t),sin(t))*(shape*flare)
            let wave:Float=folded ? (i%2==0 ? 0.123:-0.079):0.096*sin(a*2+0.49)
            return xyz(p,foyer+rise*(fraction+wave*fraction))
        }
        for i in 0..<n {
            let a=section(i,0),b=section(i+1,0)
            let e=section(i,1),f=section(i+1,1)
            let p=xyz(centre+(a.plane-centre)*0.418,foyer)
            let q=xyz(centre+(b.plane-centre)*0.418,foyer)
            let j=xyz(p.plane,e.y-0.21),k=xyz(q.plane,f.y-0.21)
            quad(a,b,q,p,Finish.cedar)
            quad(p,q,k,j,Finish.jade)
            let m=lerp(j,e,0.25),r=lerp(k,f,0.25)
            quad(j,k,r,m,Finish.skylight)
            quad(m,r,f,e,Finish.pearl)
            for level in 0..<stepped {
                let lo=Float(level)/Float(stepped),hi=Float(level+1)/Float(stepped)
                let g=section(i,lo),h=section(i+1,lo)
                let u=section(i,hi),v=section(i+1,hi)
                let o=lerp(g,u,0.235),s=lerp(h,v,0.235)
                let cladding=folded ? (i%2==0 ? Finish.brass:Finish.terra):Finish.ceramic
                quad(g,h,s,o,Finish.reflective)
                quad(o,s,v,u,cladding)
                tier=1
                let drip=V3(0,0.164,0)
                quad(u,v,v+drip,u+drip,Finish.white)
                let delta=xyz(unit(((o+s)*0.5).plane-centre)*0.096,0)
                quad(o+delta,s+delta,s+delta+drip,o+delta+drip,Finish.brass)
                tier=2
                // Fine shadows are cast by slanted metal fins. Keep the
                // broad folded planes free of ribs on the district building.
                if !folded || i%2==0 {
                    let metal=large ? Finish.white:folded ? Finish.brass:Finish.timber
                    let count=max(1,Int(distance(o,s)/(large ? 0.66:0.42)))
                    for k in 0..<count {
                        let t=Float(k)/Float(count)
                        let p=lerp(o,s,t),q=lerp(u,v,t)
                        quad(p,p+delta*3.51,q+delta*3.51,q,metal)
                    }
                }
                tier=0
            }
            tier=1
            tube(j,m,0.071,0.071,Finish.alloy,sides:4)
            tube(p,j,0.061,0.061,Finish.brass,sides:4)
            tier=0
        }
        let front=centre.y+d*0.595,entryWidth=0.637*w
        door(0,front,entryWidth*0.54,0.36)
        tier=1
        for i in 0..<3 {
            let y:Float=0.36-Float(i)*0.117
            block(0,centre.y+0.786*d+0.194+Float(i)*0.389,y,w*0.891,0.39,y,Finish.limestone)
        }
        for sign:Float in [-1,1] {
            let x=sign*w*0.458
            for k:Float in [-1,1] {
                tube([x,0.36,front+0.97],[x+k*foyer*0.28,foyer,front+1.11],0.158,0.207,Finish.white)
            }
            glow(x,front+0.89,foyer-0.32)
            tree((w-1.43)*sign,-d+1.66,5.94)
        }
        block(0,front+1,3.98,entryWidth,2.68,0.52,SignPaint.vermilion.face,top:Finish.brass,soffit:true)
        tier=2
        notice("美术馆",at:[0,3.721,front+2.36],height:0.47,paint:.vermilion)
        // A vermilion folded loop marks the entrance across the reflecting pool.
        let x=w*0.705,z=d*0.776,h=w*0.137
        let basin=Loop([x,z],[w*0.22,d*0.174],0.82)
        volume(basin,0,0.441,Finish.slate,roof:Finish.pool)
        post(x,z,0.442,0.74,0.46*h,Finish.limestone)
        func ribbon(_ i:Int,_ side:Float)->V3 {
            let t=Float(i)*Float.pi/20
            let r=h*(0.848+0.148*side*cos(t*1.5))
            return [x+r*cos(t),0.65+0.92*h+r*sin(t),z+h*(0.297*sin(2*t)+0.24*side*sin(t*1.5))]
        }
        for i in 0..<40 {
            quad(ribbon(i,-1),ribbon(i,1),ribbon(i+1,1),ribbon(i+1,-1),0xe04726)
        }
        glow(x,z,0.77)
        tier=0
        datum=height
    }

    /// Slender coconut trunks and paired, arched leaflets replace the temperate
    /// street trees on the beach. The crown stays legible at medium distance.
    private mutating func palm(_ x:Float,_ z:Float,_ y:Float,_ size:Float) {
        let old=tier
        let phase=x*0.971+z
        let root=V3(x,y,z)
        let lean=V3(cos(phase),0,sin(phase))*(0.161*size)
        let head=root+lean+V3(0,size,0)
        let knee=lerp(root,head,0.45)-lean*0.248
        tier=1
        tube(root,knee,size*0.031,size*0.024,Finish.cedar,sides:6)
        tube(knee,head,size*0.024,size*0.019,Finish.timber,sides:6)
        for i in 0..<11 {
            let a=phase+Float(i)*2.39996
            let radial=V3(cos(a),0,sin(a)),across=V3(-sin(a),0,cos(a))
            let length=size*(0.396+0.02*Float(i%4))
            let lift=length*(-0.58+Float(i)*0.103)
            let mid=head+radial*(length*0.481)+V3(0,length*0.254+lift*0.46,0)
            let tip=head+radial*length+V3(0,lift,0)
            let delta=V3(0,0.084*length,0)
            let pigment=i<4 ? 0x285f42:i<8 ? 0x468447:0x78a745
            for sign:Float in [-1,1] {
                let lobe=mid+across*(length*0.146*sign)-delta
                tri(head,mid,lobe,pigment)
                tri(lobe,mid,tip,pigment)
                tier=2
                for j in 1...5 {
                    let p=lerp(mid,tip,Float(j)/6)
                    let extensionLength=length*(0.21-Float(j)*0.018)
                    tri(p,p+radial*0.28,p+across*(extensionLength*sign)+radial*0.53-delta,pigment)
                }
                tier=1
            }
        }
        tier=old
    }

    private mutating func sunBeds(_ x:Float,_ z:Float,_ y:Float,_ stripe:Int) {
        let old=tier
        tier=1
        post(x,z,y,y+2.94,0.045,Finish.cedar,sides:5)
        for j in 0..<12 {
            let a=Float(j)*Float.pi/6,b=a+Float.pi/6
            let p=V3(x+1.628*cos(a),y+2.338,z+1.628*sin(a))
            let q=V3(x+1.628*cos(b),y+2.338,z+1.628*sin(b))
            let paint=j%2==0 ? stripe:Finish.canvas
            tri([x,y+2.94,z],p,q,paint)
            let hem=V3(0,0.124,0)
            quad(p,q,q-hem,p-hem,paint)
        }
        tier=2
        for side:Float in [-1,1] {
            let dx=x+side*0.873
            block(dx,z-0.29,y+0.31,0.739,2.093,0.304,Finish.timber,top:Finish.canvas)
            beam([dx,y+0.348,z+0.183],[dx,y+0.846,z+0.828],0.741,Finish.canvas,0.076)
            slab(dx,z-0.825,y+0.331,0.73,0.481,stripe)
        }
        tier=old
    }

    private mutating func poolRim(_ plan:Loop,_ y:Float,_ width:Float,_ color:Int=Finish.white) {
        let edge=plan.scaled(1-width)
        volume(edge,y,y+0.117,Finish.ceramic,roof:Finish.pool)
        frame(plan,edge,y,y+0.187,color,top:color)
    }

    private mutating func entrySign(_ text:String,_ x:Float,_ front:Float,_ width:Float,_ tint:SignPaint) {
        let old=tier
        door(x,front,width*0.6,0.122)
        tier=1
        block(x,front+1.62,3.998,width,3.43,0.793,tint.face,top:Finish.seam,soffit:true)
        for side:Float in [-1,1] {
            let p=x+side*(width/2-0.353)
            post(p,front+2.96,0,3.21,0.108,Finish.brass)
            glow(p,front+2.86,3.029)
        }
        tier=2
        notice(text,at:[x,3.601,front+3.35],height:0.607,paint:tint)
        tier=old
    }
}

extension Exterior {
    /// The shore is on -z. Each storey steps back at both ends, preserving
    /// a wide ocean view from the rooms and a continuous terrace over the lobby.
    mutating func islandResort() {
        slab(0,0,0.022,103.54,75.5,Finish.grass)
        let deck=Loop([0,-15],[33.62,20.45],8.81)
        volume(deck,0.022,0.177,Finish.timber,roof:Finish.deck)
        let water=Loop(count:60) { a in
            let r:Float=1+0.115*cos(3*a-0.5)
            return V2(26.21*cos(a)*r,-15.4+11.92*sin(a)*r)
        }
        poolRim(water,0.177,0.03)
        let island=Loop([-7.6,-16.4],[4.95,3.73],3.49)
        volume(island,0.286,0.758,Finish.limestone,roof:Finish.planted)
        palm(-9.65,-16.52,0.75,7.51)
        palm(-6.32,-15.07,0.75,5.21)
        palm(-5.28,-17.76,0.75,6.73)
        // The footbridge crosses the narrow eastern inlet.
        tier=1
        for i in 0..<10 {
            let a=Float(i)/10,b=Float(i+1)/10
            let p=V3(19.76,0.253+sin(a*Float.pi)*1.89,-28.3+24*a)
            let q=V3(19.76,0.253+sin(b*Float.pi)*1.89,-28.3+24*b)
            beam(p,q,2.732,Finish.timber,0.24)
            for side:Float in [-1,1] {
                let lift=V3(side*1.249,1.18,0)
                beam(p+lift,q+lift,0.115,Finish.cedar,0.094)
                tier=2
                tube(p+lift,p+V3(lift.x,-0.063,0),0.052,0.052,Finish.steel,sides:4)
                if i==9 {tube(q+lift,q+V3(lift.x,-0.063,0),0.052,0.052,Finish.steel,sides:4)}
                tier=1
                if i%3==2 {glow(p.x+lift.x,p.z,p.y+1.09)}
            }
        }
        tier=0
        for i in -5...5 {
            let x=Float(i)*4.85
            sunBeds(x,-30.68,0.177,i%3==1 ? 0xd47946:0x32949d)
        }
        for i in -3...3 {sunBeds(Float(i)*4.82,0.74,0.177,0xe7ae54)}
        for side:Float in [-1,1] {
            slab(34.51*side,-2.39,0.121,2.32,65.4,Finish.deck)
            slab(25.23*side,27.7,0.119,20.88,4.57,Finish.deck)
            for i in 0..<3 {
                let x=42.281*side,z=Float(i)*19.86-23.66
                resortVilla(x,z)
                palm(45.63*side,z+6.92,0.022,6.48+Float(i))
                tree(36.49*side,z+6.7,4.79)
                tree(48.36*side,z+5.78,5.49)
                glow(x-side*6.46,z,1.14)
            }
            for i in 0..<4 {
                let x=side*(29.19+Float(i%2)*2.376),z = -31.86+Float(i)*11.2
                palm(x,z,0.16,7.21+Float(i%3))
            }
            for x:Float in [9.57,16.1,22.6,40.6,47] {
                palm(x*side,33.21,0.022,7.24+sin(x))
                glow(x*side,33.21,0.55)
            }
        }
        let hotel=Loop([0,14.16],[31.33,10.62],7.7,segments:4)
        let terrace=Loop([0,14.16],[33.32,11.98],8.24,segments:4)
        volume(terrace,0,0.201,Finish.limestone,roof:Finish.deck)
        volume(hotel,0.201,4.99,Finish.lobby)
        volume(terrace,4.93,5.41,Finish.white,roof:Finish.deck,bottom:Finish.timber)
        fins(hotel,from:0.24,to:4.93,spacing:2.81,width:0.21,depth:0.71,material:Finish.brass)
        entrySign("RESORT",0,24.798,9.54,.turquoise)
        slab(0,31.48,0.129,10.91,12.92,Finish.limestone)
        let floors=7
        for i in 0..<floors {
            let t=Float(i),base=5.41+t*3.51,roof=base+3.51
            let span=33.38-t*1.741,depth=9.37-t*0.194
            let mid=V2(-t*0.571,14.26)
            let balcony=Loop(mid,[span,depth],depth*0.852,segments:5)
            let rooms=Loop(mid,[span-1.73,depth-1.672],depth*0.747,segments:5)
            volume(rooms,base,roof,Finish.jade)
            volume(balcony,roof-0.393,roof,Finish.ceramic,roof:i==floors-1 ? Finish.planted:Finish.deck,bottom:Finish.pale)
            tier=1
            let rail=balcony.scaled(0.991)
            volume(rail,base,base+1.013,Finish.guardGlass)
            tier=2
            volume(rail,base+1.013,base+1.112,Finish.brass)
            rooms.along(4.33) { p,u in
                let n = -perp(u)
                let a=xyz(p,base),b=xyz(p+n*1.47+u*0.64,base)
                let rise=V3(0,3.151,0)
                quad(a,b,b+rise,a+rise,Finish.timber)
                tube(b,b+rise,0.069,0.083,Finish.white,sides:4)
            }
            if i%2==0 {
                for side:Float in [-1,1] {
                    let x=mid.x+side*(span-0.739)
                    tree(x,mid.y,2.518,base+0.1)
                    glow(x,mid.y,base+1.39)
                }
            }
            tier=0
        }
        datum=5.41+3.51*Float(floors)
        let lobby=Loop([-3.5,14.26],[11.9,4.3],3.76)
        volume(lobby,datum,datum+3.78,Finish.curtain)
        volume(lobby.scaled(1.229),datum+3.78,datum+4.15,Finish.pearl,roof:Finish.white,bottom:Finish.timber)
        fins(lobby,from:datum,to:datum+3.75,spacing:1.22,width:0.148,depth:0.39,material:Finish.timber)
        for side:Float in [-1,1] {
            for i in 0..<3 {tree(-3.53+16.09*side,Float(i)*3.7+10.45,3.58,datum)}
        }
    }

    /// Plunge pool, cedar shutter walls and a folded hip roof with a clerestory.
    private mutating func resortVilla(_ x:Float,_ z:Float) {
        block(x,z-1.41,0.383,13.92,14.28,0.383,Finish.slate,top:Finish.timber)
        block(x,z,3.69,10.72,8.36,3.36,Finish.glass,top:0)
        block(x,z-6.293,0.62,6.744,3.459,0.24,Finish.pale,top:Finish.pool)
        let edge=Loop([x,z],[6.306,5.238],0.316,segments:1)
        let ridge=Loop([x,z],[3.821,1.484],0.197,segments:1)
        loft(edge,3.593,ridge,5.83,Finish.seam,bottom:Finish.cedar)
        volume(ridge,5.83,6.22,Finish.jade)
        volume(ridge.scaled(1.19),6.22,6.381,Finish.pearl,roof:Finish.pale,bottom:Finish.cedar)
        tier=1
        for side:Float in [-1,1] {
            block(x+5.402*side,z,3.63,0.24,6.89,3.25,Finish.cedar)
            block(x,z+4.233*side,3.64,5.6,0.279,3.25,Finish.timber)
            post(x+5.44*side,z-4.91,0.38,3.597,0.13,Finish.timber)
        }
        tier=2
        for i in -4...4 {
            block(x+Float(i)*0.64,z-4.47,3.597,0.071,0.263,3.231,Finish.cedar)
        }
        tier=0
        sunBeds(x+4.94,z-6.03,0.384,Finish.canvas)
    }
}

extension Exterior {
    mutating func thermalBaths() {
        slab(0,0,0.028,47.73,37.76,Finish.grass)
        let garden=Loop([0,-1.77],[21.23,15.32],3.298)
        volume(garden,0.01,0.158,Finish.slate,roof:Finish.deck)
        slab(0,15.63,0.141,9.283,6.627,Finish.limestone)
        // Screens along the lanes protect the open baths from the street.
        for side:Float in [-1,1] {
            block(21.557*side,-1.009,2.41,0.279,29.178,2.41,Finish.cedar,top:Finish.slate)
            block(14.342*side,13.627,2.41,14.23,0.286,2.41,Finish.cedar,top:Finish.slate)
            for j in -2...2 {
                let z=Float(j)*5.81-1.18
                tree(22.53*side,z,5.478+cos(z))
                tier=1
                post(21.49*side,z,0,2.58,0.216,Finish.slate,sides:4)
                glow(21.01*side,z,2.249)
                tier=0
            }
            for x:Float in [7.44,18.38,21.33] {tree(side*x,15.931,4.77)}
        }
        block(0,-17.096,2.35,41.29,0.39,2.35,Finish.cedar,top:Finish.slate)
        for i in -4...4 {tree(Float(i)*4.702,-17.911,5.57+cos(Float(i)*1.589))}
        let reception=Loop([-4,7.574],[13.986,4.066],0.47,segments:2)
        volume(reception,0.136,4.693,Finish.lobby)
        let rest=Loop([-16.57,-4.859],[3.537,8.418],1.337)
        volume(rest,0.142,3.888,Finish.jade)
        fins(rest,from:0.189,to:3.88,spacing:0.692,width:0.099,depth:0.33,material:Finish.timber)
        let roof=rest.scaled(1.138)
        volume(roof,3.887,4.226,Finish.charcoal,roof:Finish.planted,bottom:Finish.timber)
        lantern([-16.57,-5.1],4.211,4.606,[0.839,5.69])
        entrySign("SPA",0,11.653,6.464,.chestnut)
        for x:Float in [-16.47,-10.6,7] {
            let size:Float=x == -10.6 ? 7.36:3.978
            block(x,11.766,4.63,size,0.221,4.569,Finish.cedar)
            tier=2
            for i in 0...Int(size/0.332) {
                let p=x-size/2+Float(i)*0.332
                block(p,11.911,4.619,0.077,0.238,4.443,Finish.timber)
            }
            tier=0
        }
        // Butterfly roofs fold towards a recessed glazed ridge, keeping
        // deep timber-lined eaves over the courtyard and the teahouse.
        let upper=Loop([-5.59,7.5],[8.429,2.963],0.347,segments:2)
        volume(upper,4.65,7.941,Finish.curtain)
        fins(upper,from:4.779,to:7.89,spacing:0.911,width:0.122,depth:0.39,material:Finish.cedar)
        for upper in [false,true] {
            let span:Float=upper ? 10.381:15.879
            let depth:Float=upper ? 4.64:5.549
            let x:Float=upper ? -5.59:-4
            let y:Float=upper ? 7.627:4.252
            block(x,7.5,y+0.364,span*2,0.775,0.39,Finish.steel,top:Finish.skylight)
            for sign:Float in [-1,1] {
                let a=V3(x-span,y+0.283,7.5+sign*0.37),b=V3(x+span,a.y,a.z)
                let lift=V3(0,1.09,sign*(depth-0.37)),eave=V3(0,0.218,0)
                quad(a,b,b+lift,a+lift,Finish.slate)
                quad(a-eave,b-eave,b+lift-eave,a+lift-eave,Finish.timber)
                quad(a+lift,b+lift,b+lift-eave,a+lift-eave,Finish.charcoal)
                for p in [a,b] {quad(p,p+lift,p+lift-eave,p-eave,Finish.cedar)}
                tier=2
                for i in 0...Int(span*1.6) {
                    let p=lerp(a,b,Float(i)/Float(Int(span*1.6)))-eave
                    beam(p,p+lift,0.153,Finish.cedar,0.167)
                }
                tier=0
            }
        }
        datum=height
        let pools:[(V2,V2,Float)]=[([11.62,-6.4],[8.57,7.097],0),([-5.11,-10.61],[6.188,4.786],0.464),
                                   ([-5.109,-1.789],[4.798,3.261],1.932),([15.89,7.51],[3.816,3.628],3.98)]
        for (i,pool) in pools.enumerated() {
            let (centre,size,phase)=pool
            let basin=Loop(count:40) { a in
                let radius:Float=0.924+0.091*cos(3*a+phase)
                return centre+V2(cos(a),sin(a))*size*radius
            }
            poolRim(basin,0.158,i==0 ? 0.064:0.104,i%2==0 ? Finish.slate:Finish.timber)
            tier=1
            // Irregular stone retaining walls rise above the water and
            // leave a gap for the submerged timber steps on the near side.
            for k in stride(from:17,through:37,by:2) {
                let p=basin.v[k]
                let scale:Float=(i==0 ? 1.219:0.746)+0.21*cos(Float(k)*2.317)
                let base=Loop(p,[scale,scale*0.787],scale*0.44,rotation:Float(k),segments:1)
                let top=base.scaled(0.721).shifted([0.132,0.036])
                loft(base,0.155,top,scale*0.959,Finish.charcoal,top:k%3==0 ? Finish.slate:0x747474)
            }
            for j in 0..<2 {
                let q=lerp(basin.v[10],centre,0.089*Float(j+1))
                block(q.x,q.y,0.351-Float(j)*0.054,2.2,0.626,0.172,Finish.timber)
            }
            if i != 3 {tree(basin.v[18].x,basin.v[18].y,4.34+Float(i)*0.41,0.54)}
            tier=0
        }
        block(12.26,-14.128,2.936,7.661,1.523,2.86,Finish.slate,top:Finish.canopy)
        for i in -1...1 {
            let x=12.26+Float(i)*2.377
            let h:Float=i==0 ? 2.661:2.16
            block(x,-12.524,h,1.12,1.861,0.192,Finish.brass)
            beam([x,h+0.04,-11.736],[x,0.276,-10.526],0.89,Finish.pool)
            tier=2
            ring(x,-10.51,0.289,0.801,0.032,0x9bcdcc,sides:18)
            ring(x,-10.51,0.292,0.593,0.061,0xcee6dc,sides:18)
            tier=0
        }
        tier=1
        for i in 0..<5 {
            let z=Float(i)*6.145-14.11
            post(1.77,z,0.158,0.723,0.191,Finish.slate,sides:4)
            post(1.77,z,0.723,1.12,0.254,Finish.beacon,sides:4)
            post(1.77,z,1.12,1.201,0.353,Finish.slate,sides:4)
            glow(1.77,z,1.01)
        }
        tier=0
    }
}

extension Exterior {
    /// A single profiled roof carries over the glazed concert hall and
    /// becomes the open-air acoustic shell on the other side of the foyer.
    mutating func waterfrontPavilion() {
        let plaza=Loop([0,-1],[32.913,15.524],5.899)
        volume(plaza,0,0.164,Finish.pale,roof:Finish.limestone)
        let n=44
        func shell(_ i:Int,_ v:Float)->V3 {
            let u=Float(i)/Float(n),phase=u*Float.pi
            let x=63.72*u-31.86
            let lip=1.87*v*v+v*sin(3*phase)
            let y:Float=13.094+4.317*cos(phase*3.79+1.266)+1.514*sin(phase)+lip
            let z:Float = -1.379+v*(12.657+1.184*sin(phase*4.3-2))
            return [x,y,z]
        }
        let soffit=V3(0,0.709,0)
        let bands:[Float]=[-1,-0.78,-0.593,-0.509,-0.25,0,0.25,0.509,0.593,0.78,1]
        let start=2,end=28
        for i in 0..<n {
            for j in 1..<bands.count {
                let a=shell(i,bands[j-1]),b=shell(i+1,bands[j-1])
                let c=shell(i+1,bands[j]),e=shell(i,bands[j])
                let window=j==3 || j==8
                quad(a,b,c,e,window ? Finish.skylight:Finish.pearl)
                quad(a-soffit,b-soffit,c-soffit,e-soffit,window ? Finish.skylight:Finish.timber)
                if i==0 {quad(a,e,e-soffit,a-soffit,Finish.ceramic)}
                if i==n-1 {quad(b,c,c-soffit,b-soffit,Finish.ceramic)}
                if j==1 {quad(a,b,b-soffit,a-soffit,Finish.ceramic)}
                if j==bands.count-1 {quad(e,c,c-soffit,e-soffit,Finish.ceramic)}
                if j>1,j<bands.count-1 {
                    if i==start {pavilionGlass(a-soffit,e-soffit)}
                    if i==end {pavilionGlass(b-soffit,c-soffit)}
                }
                tier=2
                if j==2 || j==9 {
                    let y=V3(0,0.061,0)
                    tube(e+y,c+y,0.091,0.091,Finish.alloy,sides:4)
                }
                if i%2==0 {
                    tube(a-soffit,e-soffit,0.133,0.133,Finish.cedar,sides:4)
                }
                tier=0
            }
            if (start...end).contains(i) {
                for side:Float in [-1,1] {
                    let a=shell(i,0.78*side)-soffit,b=shell(i+1,0.78*side)-soffit
                    pavilionGlass(a,b)
                    if i%4==2 {
                        let foot=xyz(a.plane+V2(0,side),0.164)
                        for j in [i-1,i+1] {
                            let q=shell(j,0.909*side)-soffit
                            tube(foot,q,0.204,0.338,Finish.white,sides:6)
                        }
                        glow(foot.x,foot.z,1.83)
                    }
                }
            }
        }
        let doorPoint=shell(18,0.78)
        block(doorPoint.x,doorPoint.z-0.513,4.401,9.917,2.078,4.287,Finish.lobby,top:Finish.cedar)
        entrySign("MUSIC",doorPoint.x,doorPoint.z+0.536,8.652,.marine)
        let stage=Loop([20.49,-8.701],[9.072,4.744],2.895)
        volume(stage,0.146,1.096,Finish.cedar,roof:Finish.timber)
        for k in [30,42] {
            let p=shell(k,-0.881)-soffit
            let q=shell(k,0.87)-soffit
            for s in [p,q] {
                tube(xyz(s.plane,0.16),s,0.236,0.348,Finish.white)
                glow(s.x,s.z,s.y-0.211)
            }
        }
        for i in 0..<13 {
            let x=Float(i-6)
            let z = -12.711+0.113*x*x
            let y=5.88+0.634*cos(x)
            block(20.49+x*1.289,z,y,1.203,0.668,y-1,Finish.cedar,top:Finish.brass)
            tier=1
            block(20.49+x*1.289,z+0.389,y,0.103,0.112,y-1,Finish.beacon)
            tier=0
        }
        // Raked seating banks flank a straight central aisle.
        for row in 0..<7 {
            let r=8.76+Float(row)*1.357,y=0.42+Float(row)*0.258
            for side:Float in [-1,1] {
                func point(_ t:Float,_ radius:Float)->V3 {
                    let a=t*side
                    return [20.49+sin(a)*radius,y,-8.701+cos(a)*radius]
                }
                let count=7+row
                for i in 0..<count {
                    let a=1.02/r+Float(i)*0.671/Float(count)
                    let b=a+0.671/Float(count)
                    let p=point(a,r),q=point(b,r),u=point(a,r+1.365),v=point(b,r+1.365)
                    quad(p,q,v,u,Finish.deck)
                    let drop=V3(0,y-0.143,0)
                    if i==0 {quad(p,u,u-drop,p-drop,Finish.limestone)}
                    if i==count-1 {quad(q,v,v-drop,q-drop,Finish.limestone)}
                    if row==6 {quad(u,v,v-drop,u-drop,Finish.limestone)}
                    quad(p,q,q-drop,p-drop,Finish.limestone)
                    tier=1
                    let seat=V3(0,0.423,0)
                    let left=lerp(p,u,0.617)+seat,right=lerp(q,v,0.617)+seat
                    beam(left,right,0.514,row%3==0 ? 0x18737b:Finish.timber,0.372)
                    tier=0
                }
            }
        }
        for x:Float in [-30.3,-24.05,2.3,8.78,15.1,24.44,30.53] {tree(x,15.482,5.937)}
        datum=height
    }

    private mutating func pavilionGlass(_ a:V3,_ b:V3) {
        let p=xyz(a.plane,0.154),q=xyz(b.plane,0.154)
        quad(p,q,b,a,Finish.curtain)
        tier=1
        tube(p,a,0.092,0.092,Finish.brass,sides:4)
        tier=0
    }

    /// A sheltered training basin is contained entirely on the dry parcel.
    /// The club's long deck faces the waterfront beyond the sterns.
    mutating func yachtClub() {
        let deck=Loop([0,-1.514],[27.83,17.897],4.251)
        volume(deck,0.012,0.176,Finish.limestone,roof:Finish.deck)
        let harbour=Loop([17.78,-5.358],[8.874,12.489],2.473)
        poolRim(harbour,0.176,0.029,Finish.slate)
        block(17.78,0.478,0.678,1.778,13.785,0.39,Finish.cedar,top:Finish.timber)
        for i in -1...1 {
            let z=Float(i)*4.221-0.386
            for side:Float in [-1,1] {
                post(17.78+side*0.913,z,0.284,1.013,0.123,Finish.charcoal,cap:Finish.white)
            }
        }
        trainingYacht(13.455,-3.973,0x235d83)
        trainingYacht(22.298,-9.454,0xc44e2b)
        for side:Float in [-1,1] {
            for i in 0..<3 {
                let x=17.88+side*(3.21+Float(i)*2.722)
                block(x,5.819,0.698,2.373,0.923,0.409,Finish.cedar,top:Finish.timber)
            }
        }
        // Streamlined white decks advance toward the basin at the bow.
        for i in 0..<3 {
            let x:Float = -9.631-1.28*Float(i)
            let dx:Float=17.143-1.883*Float(i),dz:Float=10.92-1.956*Float(i)
            let base=0.169+Float(i)*4.231,roof=base+4.231
            let c=V2(x,0.359)
            let cabins=Loop(c,[dx-1.643,dz-1.573],dz*0.627)
            let terrace=Loop(c,[dx,dz],dz*0.695)
            volume(cabins,base,roof,Finish.reflective)
            volume(terrace,roof-0.437,roof,Finish.ceramic,roof:Finish.deck,bottom:Finish.white)
            tier=1
            let rim=terrace.scaled(0.988)
            volume(rim,roof,roof+0.947,Finish.guardGlass)
            volume(rim,roof+0.947,roof+1.049,Finish.white)
            fins(cabins,from:base,to:roof-0.433,spacing:2.219,width:0.113,depth:0.323,material:Finish.white)
            terrace.scaled(0.939).along(3.814) {p,_ in
                if p.y<0 || abs(p.x+8)>6 {
                    post(p.x,p.y,base,roof-0.43,0.096,Finish.steel,sides:5)
                }
            }
            tier=0
        }
        entrySign("YACHT CLUB",-8,9.724,9.511,.marine)
        let top:Float=12.862
        datum=top
        let cabin=Loop([-17.51,0.344],[6.517,3.357],2.98)
        volume(cabin,top,top+3.068,Finish.curtain)
        volume(cabin.scaled(1.174),top+3.068,top+3.437,Finish.ceramic,roof:Finish.pearl,bottom:Finish.timber)
        sunBeds(-7.169,-2.09,top,0x257183)
        sunBeds(-4.614,1.432,top,0x257183)
        tier=1
        post(-18.74,0.354,top+3.435,top+10.56,0.106,Finish.steel)
        beam([-21.55,top+7.613,0.354],[-15.932,top+7.613,0.354],0.138,Finish.white,0.131)
        for i in 0..<7 {
            let x=Float(i)*0.785-21.31
            tri([x,top+7.55,0.343],[x+0.65,top+7.55,0.343],[x+0.552,top+6.426,0.61],i%2==0 ? 0xd6512b:0x2b709c)
        }
        glow(-18.74,0.354,top+10.653)
        tier=0
        for i in -2...2 {sunBeds(-9.582+Float(i)*5.36,-14.711,0.176,0x2f647e)}
        for x:Float in [-24.6,-13.225,1.776,8.34,16.6,24.44] {palm(x,16.328,0,6.856)}
    }

    private mutating func trainingYacht(_ x:Float,_ z:Float,_ paint:Int) {
        let hull=Loop(count:22) { a in
            let halfBeam:Float=1.791+0.655*sin(a)
            return [x+halfBeam*cos(a),z+5.753*sin(a)]
        }
        loft(hull.scaled(0.741),0.296,hull,1.474,paint,top:Finish.timber)
        volume(hull.scaled(1.01),1.365,1.548,Finish.white)
        let cabin=Loop([x,z+1.312],[1.252,2.137],0.441,segments:2)
        loft(cabin,1.439,cabin.scaled(0.851),2.271,Finish.jade,top:Finish.white)
        post(x,z-0.853,1.446,14.207,0.069,Finish.steel,sides:6)
        let head=V3(x,13.912,z-0.853)
        for sign:Float in [-1,1] {
            let luff=V3(x,2.786,z-0.853+sign*0.095)
            let clew=V3(x+0.61*sign,2.719,z-0.853+sign*4.357)
            let peak=lerp(luff,head,sign==1 ? 0.988:0.784)
            for i in 0..<8 {
                let t=Float(i)/8,u=Float(i+1)/8
                let p=lerp(luff,peak,t),q=lerp(clew,peak,t)
                let color=i==2 || i==6 ? paint:Finish.canvas
                if i==7 {tri(p,q,peak,color)}
                else {quad(p,q,lerp(clew,peak,u),lerp(luff,peak,u),color)}
            }
            tier=2
            tube(head,[x,1.489,z+sign*5.222],0.017,0.017,Finish.charcoal,sides:4)
            tube(luff,clew,0.079,0.079,Finish.steel,sides:5)
            tier=0
        }
        glow(head.x,head.z,head.y+0.32)
    }
}
