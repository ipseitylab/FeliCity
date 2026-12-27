import Foundation
import simd

extension Exterior {
    /// The street is at +Z. Reserve an unscaled forecourt for staff vehicles.
    mutating func governmentBuilding() {
        let drive=asset.makeLot().drivePlan
        let forecourt=drive.kind == .civic
        let shift=DriveLayout.civicWidth*0.5
        let start=envelope.count
        if forecourt {half.x-=shift}
        let front=d*(type == .courthouse ? 0.244:type == .civicHall ? 0.267:type == .legalAid ? 0.331:0.23)
        let x:Float=type == .legalAid ? -0.035*w:0
        slab(0,0,0.041,1.945*w,1.95*d,Finish.pale)
        civicSquare(x,front)
        if !forecourt {servicePortico(drive,front)}
        switch type {
        case .courthouse:chambers(front,drive)
        case .civicHall:cityForum(front)
        case .cityHall:municipalPalace(front)
        case .financeBureau:treasury(front)
        case .prosecutorGeneral,.prosecutorOffice:prosecution(front,central:type == .prosecutorGeneral)
        default:lawCentre(x,front)
        }
        if forecourt {
            half=drive.half
            for i in start..<envelope.count {envelope[i].x-=shift}
            for i in features.indices {features[i].x-=shift}
            for i in trim.indices {trim[i].x-=shift}
            for i in trees.indices {trees[i].x-=shift}
            for i in lamps.indices {lamps[i].x-=shift}
            civicParking(drive)
        }
        tier=0
    }

    private mutating func servicePortico(_ drive:DriveLayout,_ front:Float) {
        let x=drive.aisle,z=drive.portal,span=drive.gateWidth
        let depth=z-front
        block(x,(front+z)/2,3.64,span+0.86,depth-0.15,3.6,Finish.charcoal)
        block(x,z-0.051,3.12,span,0.09,3.08,Finish.screen)
        block(x,(front+z)/2,4.05,span+1.28,depth+0.36,0.52,Finish.limestone,top:Finish.seam,soffit:true)
        tier=1
        slab(x,(d+z)/2,0.08,span,d-z,Finish.slate)
        for s:Float in [-1,1] {
            block(x+s*(span/2+0.24),z-0.31,3.54,0.45,0.89,3.51,Finish.limestone)
            block(x+s*(span/2+0.24),z+0.16,3.32,0.087,0.062,2.93,Finish.brass)
            slab(x+s*(span/2-0.17),(d+z)/2,0.093,0.077,d-z,Finish.pale)
        }
        let bedX=(x+span/2-0.28*w)/2
        let width = -0.28*w-x-span/2-1.31
        if width>1.1 {
            let bed=Loop([bedX,d*0.773],[width/2,0.142*d],0.27,segments:2)
            volume(bed,0.042,0.418,Finish.slate,roof:Finish.planted)
            for j in 0..<edition.index+1 {
                let dx=Float(j)-Float(edition.index)*0.5
                tree(bedX+dx*width*0.31,d*0.773,min(5.9,width*1.19),0.385)
            }
        }
        tier=0
    }

    private mutating func civicSquare(_ x:Float,_ front:Float) {
        let e=min(10.8,w*0.291),path=front+1.28
        let width=min(3.86,e*0.81)
        let end=d-0.435,slopeStart=front+0.83
        let landing=min(0.609,0.07+(end-slopeStart)/12)
        block(x,front+0.614,landing,e*2,1.337,landing-0.038,Finish.concrete,top:Finish.pearl)
        tier=1
        for k in 0..<4 {
            let h=mixF(landing,0.059,Float(k+1)/5)
            block(x,path+Float(k)*0.38+0.191,h,2*e,0.384,h-0.038,Finish.limestone,top:Finish.pale)
        }
        let mid=x+e+0.85
        block(mid,front+0.38,landing,1.72,0.90,landing-0.038,Finish.concrete,top:Finish.pearl)
        let a=V3(mid-0.85,landing+0.002,slopeStart),b=V3(mid-0.85,0.07,end)
        let side=V3(1.72,0,0)
        quad(a,b,b+side,a+side,Finish.pearl)
        for delta:V3 in [.zero,side] {
            tier=1
            let f=a+delta,g=b+delta
            quad(f,g,[g.x,0.052,g.z],[f.x,0.051,f.z],Finish.concrete)
            tier=2
            for j in 0...5 {
                let p=lerp(f,g,Float(j)*0.2)
                post(p.x,p.z,p.y,p.y+0.949,0.03,Finish.steel,sides:5)
            }
            for y:Float in [0.53,0.961] {tube(f+[0,y,0],g+[0,y,0],0.033,0.033,Finish.steel,sides:6)}
        }
        tier=1
        let t=path+1.52
        slab(x,(d+t)/2,0.059,2*e,d-t,Finish.deck)
        door(x,front,width,landing)
        if w>20 {
            for s:Float in [-1,1] {door(x+s*(width+0.24),front,width*0.82,landing)}
        }
        // Two narrow light channels flank a compass rose inlaid in the paving.
        for s:Float in [-1,1] {
            slab(x+s*e*0.88,(d+t)/2,0.071,0.23,d-t,Finish.slate)
            slab(x+s*e*0.88,(d+t)/2,0.079,0.057,d-t,Finish.brass)
            for j in 0...2 {
                let z=mixF(t,d,(Float(j)+0.5)/3)
                slab(x+s*e*0.88,z,0.088,0.088,0.42,Finish.beacon)
            }
        }
        let center=V3(x,0.077,(t+d)*0.5),r=min((d-t)*0.36,e*0.6)
        ring(x,center.z,0.071,r,0.145,Finish.slate)
        ring(x,center.z,0.072,r-0.17,0.045,Finish.brass)
        tier=2
        for j in 0..<16 {
            let angle=Float(j)*Float.pi/8
            let u=V2(cos(angle),sin(angle))
            let tip=r*(j%4==0 ? 0.93:j%2==0 ? 0.65:0.4)
            let p=center+xyz(u*tip,0)
            let base=center+xyz(u*(0.236*r),0)
            let offset=xyz(perp(u)*(0.0469*r),0)
            tri(center,base+offset,p,Finish.slate)
            tri(center,p,base-offset,Finish.brass)
        }
        for k in -2...2 {slab(mid+Float(k)*0.063,(end+d)/2,0.069,0.028,d-end,0xb89964)}
        let limit=Int((e-0.48)/1.42)
        for k in -limit...limit where k != 0 {
            let cx=x+Float(k)*1.42
            post(cx,d-0.55,0.06,0.818,0.079,Finish.steel,sides:7,cap:Finish.alloy)
            post(cx,d-0.55,0.678,0.734,0.081,Finish.beacon,sides:7)
        }
        tier=1
        let rowX=w*0.809,rowZ=d*0.714
        let bed=Loop([rowX,rowZ],[w*0.113,d*0.196],0.35,segments:2)
        volume(bed,0.04,0.466,Finish.concrete,roof:Finish.planted)
        let count=edition.choose(1,2,3)
        for k in 0..<count {
            let z=rowZ+(Float(k)-Float(count-1)*0.5)*d*0.151
            tree(rowX,z,min(w*0.238,5.85),0.421)
        }
        let left=mid+1.41,right=w*0.654
        if right-left>1.25 {
            let water=Loop([(left+right)*0.5,rowZ],[(right-left)/2,d*0.192],0.15,segments:1)
            volume(water,0.041,0.255,Finish.slate,roof:Finish.pool)
            frame(water,water.scaled(0.94),0.255,0.34,Finish.charcoal,top:Finish.slate)
            let r=min(0.576,(right-left)*0.156)
            tier=2
            for j in -1...1 {
                let x=(left+right)/2,z=rowZ+Float(j)*d*0.109
                post(x,z,0.255,0.311,r*0.24,Finish.brass,cap:Finish.beacon)
                ring(x,z,0.268,r,0.021,Finish.guardGlass,sides:20)
                ring(x,z,0.27,r*0.58,0.029,Finish.skylight,sides:16)
            }
        }
        tier=2
        block(w*0.696,rowZ,0.505,0.47,d*0.305,0.08,Finish.cedar)
        for s:Float in [-1,1] {
            let z=rowZ+s*d*0.165
            post(w*0.943,z,0.038,3.16,0.051,Finish.graphite,sides:6)
            post(w*0.943,z,3.16,3.64,0.088,Finish.beacon,sides:7,cap:Finish.graphite)
            glow(w*0.943,z,3.31)
        }
        tier=0
    }

    private mutating func civicCanopy(_ title:String,_ x:Float,_ front:Float,_ halfSpan:Float,_ depth:Float) {
        tier=0
        let z=front+depth
        block(x,front+depth/2,4.52,halfSpan*2,depth+0.08,0.77,Finish.charcoal,top:Finish.seam,soffit:true)
        tier=1
        block(x,z,4.57,halfSpan*2+0.08,0.17,0.105,Finish.brass)
        block(x,z-0.25,4.16,halfSpan*1.95,0.08,0.07,Finish.beacon)
        glow(x,z-0.34,4.03)
        tier=2
        notice(title,at:[x,4.293,z+0.064],height:0.505,width:halfSpan*1.77)
        let n=Int(halfSpan/0.51)
        for j in -n...n {
            block(x+Float(j)*0.51,front+depth*0.44,3.77,0.065,depth*0.88,0.077,Finish.brass)
        }
        tier=0
    }
}

extension Exterior {
    /// A recessed curtain wall, projecting piers and ventilated parapet.
    /// Major piers carry the silhouette even before the floor bands stream in.
    private mutating func civicWing(_ center:V2,_ half:V2,_ low:Float,_ top:Float,
                                    _ floors:Int,_ bays:Int,stone:Int=Finish.limestone) {
        let a=half.x,b=half.y,x=center.x,z=center.y
        let plan=Loop(center,half,0.56,segments:1)
        tier=0
        volume(plan,low,top,Finish.curtain,roof:Finish.roof)
        block(x,z,top+0.29,2*a+1.03,2*b+0.98,0.71,stone,top:Finish.roof,soffit:true)
        for s:Float in [-1,1] {
            for j in 0...bays {
                let edge=j==0 || j==bays
                let dx=mixF(0.39-a,a-0.39,Float(j)/Float(bays))
                let width:Float=edge ? 1.54:0.46
                tier=edge ? 0:1
                block(x+dx,z+s*b,top,width,0.94,top-low,stone)
                tier=2
                block(x+dx,z+s*(b+0.48),top-0.47,width*0.25,0.06,top-low-0.63,Finish.brass)
            }
            let n=max(2,Int(b/1.48))
            for j in 0...n {
                let end=j==0 || j==n
                tier=end ? 0:1
                let dz=mixF(0.51-b,b-0.51,Float(j)/Float(n))
                block(x+s*a,z+dz,top,0.92,end ? 1.91:0.46,top-low,stone)
            }
        }
        tier=1
        for j in 0..<floors {
            let y=mixF(low,top,Float(j)/Float(floors))
            volume(Loop(center,half+0.09,0.54,segments:1),y,y+0.56,Finish.slate,roof:Finish.steel)
        }
        screen(x,z,top+0.29,2*a+0.8,2*b+0.8,0.22,stone)
        tier=0
    }

    /// A glazed public hall between two office wings. Splayed stone piers
    /// carry a spanning council chamber and a flat, deeply recessed roof garden.
    private mutating func municipalPalace(_ front:Float) {
        let z = -d*0.266,base:Float=7.6,bridge:Float=28.1,top:Float=38.2
        let lobby=Loop([0,z],[0.771*w,front-z],1.3,segments:2)
        volume(lobby,0.04,base,Finish.lobby)
        let canopy=Loop([0,z],[0.897*w,0.636*d],2.17,segments:2)
        loft(canopy.scaled(0.925),base-1.08,canopy,base,Finish.limestone,top:Finish.deck,bottom:Finish.charcoal)
        tier=1
        volume(canopy.scaled(1.001),base-0.088,base+0.056,Finish.brass)
        for i in -7...7 {
            let x=Float(i)*1.37
            block(x,front+1.35,base-0.99,0.127,2.4,0.157,Finish.brass)
        }
        tier=0
        let spine=Loop([0,z-1.25],[0.245*w,0.431*d],0.4,segments:1)
        volume(spine,base,bridge,Finish.reflective)
        fins(spine,from:base,to:bridge,spacing:1.34,width:0.097,depth:0.335,material:Finish.brass)
        for sign:Float in [-1,1] {
            let x=sign*w*0.528
            let wing=Loop([x,z],[w*0.301,d*0.511],1.59,segments:3)
            volume(wing,base,bridge,Finish.curtain)
            tier=1
            for k in 1..<5 {
                let y=base+Float(k)*4.1
                volume(wing.scaled(1.009),y-0.41,y+0.19,Finish.graphite,roof:Finish.steel)
            }
            fins(wing,from:base,to:bridge,spacing:1.26,width:0.12,depth:0.49,material:Finish.alloy,slant:0.17*sign)
            tier=0
            for k in 0...4 {
                let u=sign*(w*0.238+Float(k)*w*0.144)
                let delta=sign*Float(k-2)*0.67
                let foot=Loop([u,front+0.1],[0.58,0.859],0.14,segments:1)
                let head=Loop([u+delta,front+1.26],[0.97,1.67],0.21,segments:1)
                loft(foot,base,head,bridge,Finish.pearl)
                if k.isMultiple(of:2) {
                    let toe=Loop([u-delta*0.7,front+0.08],[0.73,0.93],0.12,segments:1)
                    loft(toe,0.04,foot,base-0.71,Finish.limestone)
                }
                tier=1
                let point=V3(u,base,front+0.984)
                let cap=V3(u+delta,bridge,front+2.966)
                beam(point,cap,0.175,Finish.brass)
                tier=0
            }
            for k in 0...3 {
                let u=z+d*(Float(k)-1.5)*0.284
                let foot=Loop([sign*0.836*w,u],[0.78,0.49],0.103,segments:1)
                let head=Loop([sign*0.859*w,u],[1.48,0.85],0.16,segments:1)
                loft(foot,base,head,bridge,Finish.limestone)
            }
            let garden=Loop([sign*w*0.583,d*0.661],[0.221*w,0.173*d],0.79,segments:3)
            if sign<0 {
                volume(garden,0.042,0.49,Finish.slate,roof:Finish.planted)
                for k in -1...1 {tree(sign*w*0.583+Float(k)*5.5,d*0.661,4.94,0.49)}
            }
        }
        // A folded soffit and a fine bronze reveal make the chamber read
        // as a single cantilever from a distant aerial view.
        let ledge=Loop([0,z],[0.945*w,d*0.682],2.17,segments:2)
        let crown=Loop([0,z],[0.917*w,d*0.651],1.9,segments:2)
        loft(crown.scaled(0.94),bridge-1.01,ledge,bridge+0.67,Finish.pearl,top:Finish.seam,bottom:Finish.charcoal)
        volume(ledge,bridge+0.67,bridge+1.12,Finish.limestone,roof:Finish.deck)
        let chambers=Loop([0,z],[0.86*w,0.546*d],1.66,segments:2)
        volume(chambers,bridge+1.12,top-1.3,Finish.reflective,roof:Finish.roof)
        fins(chambers,from:bridge+1.12,to:top-1.37,spacing:1.59,width:0.164,depth:0.61,material:Finish.brass)
        let opening=Loop([0,z],[0.47*w,0.333*d],1.6,segments:2)
        frame(ledge,opening,top-1.56,top,Finish.pearl,top:Finish.limestone,bottom:Finish.charcoal)
        tier=1
        volume(ledge.scaled(1.001),top-1.584,top-1.427,Finish.brass)
        for sign:Float in [-1,1] {
            let x=sign*w*0.87
            block(x,z,top-1.51,1.43,d*1.24,top-bridge-2.62,Finish.pearl)
            let bed=Loop([x*0.79,z],[w*0.132,d*0.458],1.24,segments:3)
            volume(bed,top,top+0.42,Finish.slate,roof:Finish.planted)
            for j in -2...2 {tree(x*0.79+Float(j%2)*1.53,z+Float(j)*4.4,3.2,top+0.42)}
        }
        let roof=opening.scaled(0.956)
        loft(roof,top-1.29,roof.scaled(0.9),top-0.16,Finish.skylight,top:Finish.skylight)
        for k in -7...7 {
            block(Float(k)*2.13,z,top-0.066,0.157,d*0.554,0.132,Finish.steel)
        }
        civicCanopy("市政府",0,front,10.76,6.2)
    }

    /// Projecting horizontal sunshades wrap the treasury's rounded glass
    /// galleries. Two heavy stone frames transfer their load to the podium.
    private mutating func treasury(_ front:Float) {
        let base:Float=5.4,z = -d*0.29
        let top=base+Float(spec.floors-1)*3.94
        let podium=Loop([0,z],[w*0.788,front-z],1.45)
        volume(podium,0.042,base,Finish.lobby)
        let glass=Loop([0,z],[w*0.803,d*0.511],2.78)
        let band=Loop([0,z],[w*0.856,d*0.566],3.35)
        volume(glass,base,top,Finish.reflective,roof:Finish.roof)
        fins(glass,from:base,to:top,spacing:1.19,width:0.104,depth:0.26,material:Finish.brass,slant:0.14)
        for k in 0..<spec.floors {
            let y=base+Float(k)*3.94
            let end=k==0 || k==spec.floors-1
            tier=end ? 0:1
            volume(band,y-0.68,y+0.16,Finish.pearl,roof:end ? Finish.roof:Finish.seam,bottom:Finish.slate)
            tier=2
            volume(band.scaled(1.003),y-0.68,y-0.557,Finish.brass)
        }
        tier=0
        for s:Float in [-1,1] {
            let x=s*w*0.514
            for side:Float in [-1,1] {
                block(x,z+side*d*0.541,top+1.32,0.125*w,0.13*d,top+1.27,Finish.limestone)
                tier=1
                block(x,z+side*d*0.609,top+0.89,0.049*w,0.09,top+0.83,Finish.brass)
                tier=0
            }
            block(x,z,top+1.32,0.125*w,1.214*d,0.86,Finish.limestone,top:Finish.pearl,soffit:true)
        }
        let atrium=Loop([0,z],[w*0.349,d*0.322],1.47)
        volume(atrium,top+0.16,top+1.21,Finish.slate)
        loft(atrium,top+1.21,atrium.scaled(0.73),top+2.86,Finish.skylight,top:Finish.seam)
        tier=1
        screen(0,z,top+2.86,0.43*w,0.32*d,0.47,Finish.steel)
        for s:Float in [-1,1] {chiller(s*w*0.116,z,top+2.86,min(w*0.143,3.5))}
        civicCanopy("财政局",0,front,w*0.352,min(4.4,d*0.2))
    }

    private mutating func prosecution(_ front:Float,central:Bool) {
        let base:Float=5.2,z = -0.28*d
        let floors=spec.floors-1,upper=central ? edition.choose(2,3,4):0
        let top=base+Float(floors)*4.12,parapet=top-Float(upper)*4.12
        volume(Loop([0,z],[0.806*w,front-z],0.52,segments:1),0.041,base,Finish.lobby)
        block(0,z,base,1.724*w,d*1.121,0.51,Finish.slate,top:Finish.seam,soffit:true)
        let wing=Loop([0,z],[0.795*w,d*0.463],0.34,segments:1)
        volume(wing,base,parapet,Finish.curtain)
        block(0,z,parapet+0.32,1.732*w,1.127*d,0.89,Finish.limestone,top:Finish.roof,soffit:true)
        let n=central ? edition.choose(10,14,20):edition.choose(6,10,14)
        for s:Float in [-1,1] {
            // Battered precast fins, warm metal lining on the recessed side.
            for k in 0...n {
                let x=(Float(k)/Float(n)-0.5)*w*1.54
                let depth=d*0.051
                let axis=z+s*d*0.496
                let a=Loop([x,axis],[0.324,depth],0.06,segments:1)
                let b=Loop([x,axis],[0.55,depth+0.257],0.06,segments:1)
                tier=0
                loft(a,base,b,parapet-0.53,Finish.limestone)
                tier=1
                block(x,axis+s*(depth+0.264),parapet-0.56,0.146,0.107,parapet-base-0.56,Finish.brass)
            }
            tier=0
            let x=s*0.736*w
            block(x,z,parapet+0.75,0.194*w,d*0.764,parapet+0.705,Finish.slate,top:Finish.seam)
            tier=1
            for j in -3...3 {
                block(s*0.836*w,z+Float(j)*d*0.092,parapet+0.67,0.266,d*0.035,parapet+0.62,Finish.brass)
            }
        }
        tier=1
        for j in 1..<(floors-upper) {
            let h=base+Float(j)*4.12
            volume(wing.scaled(1.007),h-0.36,h+0.14,Finish.charcoal)
        }
        tier=0
        if central {
            civicWing([0,z],[0.512*w,0.37*d],parapet+0.32,top,upper,edition.choose(6,8,12))
            for s:Float in [-1,1] {
                let x=s*0.416*w
                block(x,front-0.226*d,top+1.2,0.093*w,0.507*d,top+1.15,Finish.limestone,top:Finish.pearl)
                block(x,front+0.035*d,top+0.67,0.033*w,0.018*d,top+0.62,Finish.brass)
            }
        }
        let light=Loop([0,z],[0.323*w,0.26*d],0.61,segments:1)
        volume(light,top+0.29,top+1.42,Finish.slate)
        loft(light,top+1.42,light.scaled(0.74),top+3.06,Finish.skylight,top:Finish.seam)
        tier=1
        for j in -2...2 {
            block(Float(j)*w*0.085,z,top+3.21,0.133,d*0.379,0.168,Finish.brass)
        }
        civicCanopy(central ? "总检察院":"检察院",0,front,w*0.345,min(4.8,d*0.218))
    }

    private mutating func cityForum(_ front:Float) {
        let levels=max(3,spec.floors)
        let top=5.8+Float(levels-1)*3.96
        let base:Float=5.8,z = -0.27*d
        let shoulders=edition.choose(2,3,4)
        let cornice=base+Float(shoulders)*3.96
        let body=Loop([0,z],[0.815*w,front-z],0.87,segments:1)
        volume(body,0.04,base,Finish.lobby)
        block(0,z,base,1.764*w,2*(front-z)+0.92,0.85,Finish.limestone,top:Finish.deck,soffit:true)
        let span=w*0.337
        civicWing([0,z-0.081*d],[0.843*w,0.461*d],base,cornice,shoulders,edition.choose(10,14,22))
        if levels>shoulders+1 {
            let setback=edition == .regional ? 3:1
            let shoulderTop=top-Float(setback)*3.96
            civicWing([0,z],[w*0.527,d*0.411],cornice+0.29,shoulderTop,
                       levels-1-shoulders-setback,edition.choose(6,8,12),stone:Finish.pearl)
            civicWing([0,z],[span,d*0.328],shoulderTop+0.29,top,setback,edition.choose(4,6,8))
        }
        // The public stair and the clock are on the same axis. Graduated
        // narrow returns let the centre read as a bundle of fluted pylons.
        let summit=top+edition.choose(3.4,4.8,6.2)
        let cheek=w*0.169
        let face=front+0.31
        block(0,front-0.245*d,summit,cheek*2,d*0.49+0.62,summit-base,Finish.reflective,top:Finish.seam)
        for s:Float in [-1,1] {
            for j in 0...2 {
                let i=Float(j),width=w*0.047
                let x=s*(cheek+width*(i+0.43))
                let y=summit-(summit-top+1.1)*i/2
                let reach=face+1.21-i*0.35
                let foot:Float=j==2 ? 0.04:base
                block(x,(reach+z)*0.5,y,width+0.01,reach-z,y-foot,Finish.limestone,top:Finish.pearl)
                tier=1
                block(x,reach+0.065,y-0.32,width*0.33,0.14,y-foot-0.77,j==0 ? Finish.brass:Finish.pearl)
                tier=0
            }
            let wingX=w*0.69
            tier=1
            let plant=V2(s*wingX,z-d*0.182)
            chiller(plant.x,plant.y,cornice+0.29,min(4.1,w*0.149))
            screen(plant.x,plant.y,cornice+0.29,min(4.8,w*0.19),2.44,1.52,Finish.louvers)
            panels([s*wingX,z+d*0.117],cornice+0.31,edition.choose(2,3,5),rows:edition.choose(1,2,3))
            for j in 0...2 {
                let x=s*w*(0.337+Float(j)*0.047)
                block(x,front+0.31,5.02,0.37,1.13,5,Finish.limestone)
            }
            tier=0
        }
        civicCanopy("政务厅",0,front,w*0.286,min(4.4,d*0.21))
        let radius=min(cheek*0.8,4.3)
        let dial=summit-radius-0.57
        block(0,face+0.09,summit,cheek*2,0.26,2*radius+1.21,Finish.charcoal)
        tier=1
        for j in -3...3 {
            let dx=Float(j)*cheek*0.244
            block(dx,face+0.129,dial-radius-0.52,0.13,0.37,dial-radius-base-0.52,Finish.brass)
        }
        civicDial([0,dial,face+0.24],radius)
        tier=0
        let cap=Loop([0,front-0.245*d],[cheek*1.034,0.245*d+0.39],0.62,segments:1)
        loft(cap,summit,cap.scaled(0.69),summit+1.24,Finish.seam,top:Finish.brass)
        let lantern=cap.scaled(0.61)
        volume(lantern,summit+1.24,summit+2.73,Finish.skylight,roof:Finish.seam)
        fins(lantern,from:summit+1.24,to:summit+2.74,spacing:0.81,width:0.094,depth:0.21,material:Finish.brass)
        loft(cap.scaled(0.68),summit+2.73,cap.scaled(0.21),summit+3.88,Finish.seam,top:Finish.alloy)
        if edition != .local {
            let a=xyz(cap.center,summit+3.87),b=a+V3(0,edition == .regional ? 10.4:6.9,0)
            tube(a,b,0.46,0.064,Finish.brass,sides:10)
            post(b.x,b.z,b.y-0.15,b.y+0.22,0.103,Finish.beacon)
        }
        datum=top
    }

    private mutating func civicDial(_ center:V3,_ radius:Float) {
        let axis=V3(0,0,1)
        tube(center,center+axis*0.13,radius,radius,Finish.brass,sides:48,cap:Finish.brass)
        tube(center+axis*0.13,center+axis*0.16,radius*0.914,radius*0.914,Finish.slate,sides:48,cap:Finish.slate)
        tier=2
        for j in 0..<60 {
            let t=Float(j)*Float.pi/30
            let u=V3(sin(t),cos(t),0),v=V3(u.y,-u.x,0)*radius*(j%5==0 ? 0.035:0.012)
            let a=center+axis*0.18+u*radius*0.859
            let b=a-u*radius*(j%5==0 ? 0.186:0.064)
            quad(a-v,a+v,b+v,b-v,j%5==0 ? Finish.beacon:Finish.brass)
        }
        for delta:V3 in [[-0.45,0.32,0],[0.649,0.375,0]] {
            tube(center+axis*0.23,center+axis*0.23+delta*radius,0.051*radius,0.024*radius,Finish.brass,sides:6,cap:Finish.brass)
        }
        tube(center+axis*0.165,center+axis*0.36,0.089*radius,0.089*radius,Finish.brass,cap:Finish.beacon)
    }
}

extension Exterior {
    /// Splayed precast blades support a single deep lintel. Daylight enters
    /// the central hall through a folded, north-facing roof monitor.
    private mutating func chambers(_ front:Float,_ drive:DriveLayout) {
        let levels=max(3,spec.floors)
        let z = -d*0.259,depth=front-z
        let top=5.26+4.08*Float(levels-1)
        let span=w*0.793
        let nose=front+d*0.235
        let over=nose-front
        let crown=edition.choose(1.52,2.06,2.59) as Float
        block(0,z,top,span*2,2*depth,top,Finish.reflective)
        block(0,z,5.21,2*span+0.87,2*depth+0.43,0.61,Finish.brass,soffit:true)
        let roof=Loop([0,z+over*0.34],[w*0.91,depth+over*0.836],0.73,segments:1)
        let eave=roof.scaled(0.968)
        loft(eave,top-0.43,roof,top+0.23,Finish.charcoal,bottom:Finish.slate)
        volume(roof,top+0.23,top+crown,Finish.limestone,roof:Finish.roof)
        tier=1
        frame(roof,roof.scaled(0.984),top+crown,top+crown+0.24,Finish.pearl,top:Finish.pale)
        volume(roof.scaled(1.003),top+0.27,top+0.41,Finish.brass)
        for j in 1..<(levels-1) {
            let y=5.26+4.08*Float(j)
            block(0,z,y,span*2+0.21,2*depth+0.23,0.54,Finish.slate,top:Finish.steel)
        }
        for s:Float in [-1,1] {
            tier=0
            let thickness=w*0.115
            let edge=span-thickness*0.17
            block(s*edge,z,top,thickness,2*depth+0.68,top,Finish.limestone)
            // A fluted, dark stone shear wall wraps the end of each gallery.
            let flank=span+0.34*thickness
            block(s*flank,z,top,0.47,depth*1.58,top-0.035,Finish.charcoal)
            tier=1
            let n=edition.choose(7,11,17)
            for j in -n...n {
                let t=Float(j)/Float(n)
                let rise=top*(0.62+0.197*cos(2.28*t))
                block(s*(flank+0.29),z+t*depth*0.74,(top+rise)*0.5,0.23,0.189,rise,
                      j%4==0 ? Finish.brass:Finish.slate)
            }
            let pairs=edition.choose(3,4,6)
            for j in 0..<pairs {
                let t=Float(j)/Float(pairs-1)
                let x=s*mixF(max(w*0.37,min(10.8,w*0.291)+2.35),w*0.82,t)
                let foot=Loop([x,front+over*0.63],[0.385,over*0.213],0.124,segments:1)
                let head=Loop([x+s*(t-0.52)*0.76,front+over*0.513],[0.743,over*0.462],0.16,segments:1)
                tier=0
                let overBay=abs(x-drive.aisle)<drive.gateWidth/2+1
                let sill:Float=overBay ? 4.05:0.05
                loft(foot,sill,head,top-0.37,Finish.limestone)
                tier=1
                let a=xyz(foot.center,sill+0.58)+V3(0,0,over*0.213)
                let b=xyz(head.center,top-0.53)+V3(0,0,over*0.462)
                tube(a,b,0.053,0.125,Finish.brass,sides:6)
                volume(foot.scaled(1.17),sill-0.009,sill+0.57,Finish.slate,roof:Finish.charcoal)
                block(x,z-depth-0.216,top,0.561,0.62,top,Finish.limestone)
            }
            let plant=V2(s*w*0.631,z)
            chiller(plant.x,plant.y,top+crown,min(w*0.245,4.31))
            screen(plant.x,plant.y,top+crown,min(w*0.26,4.77),2.49,1.49,Finish.louvers)
            for k in [-1,1] {
                panels(plant+[0,Float(k)*depth*0.54],top+crown+0.05,edition.choose(2,3,4),rows:edition.choose(1,2,3))
            }
        }
        civicCanopy("法院",0,front,w*0.321,over*0.946)
        tier=1
        let bars=edition.choose(6,9,13)
        for j in -bars...bars {
            let dx=Float(j)/Float(bars)
            let x=dx*w*0.316
            let reach=0.36+0.65*abs(dx)
            block(x,front+reach/2,top-0.41,0.162,reach,top-5.47,Finish.brass)
        }
        // A faceted clerestory spans the chamber. Its ribs converge towards
        // the ridge, leaving a service path around the base on all four sides.
        let rise=edition.choose(2.45,3.35,4.85) as Float
        let light=Loop([0,z],[w*0.411,depth*0.85],w*0.136,segments:1)
        let y=top+crown
        tier=0
        volume(light,y,y+0.7,Finish.louvers)
        let ridge=light.scaled(0.71)
        loft(light,y+0.7,ridge,y+rise,Finish.skylight,top:Finish.skylight)
        frame(ridge.scaled(1.025),ridge.scaled(0.965),y+rise,y+rise+0.207,Finish.brass,top:Finish.alloy)
        tier=1
        for i in light.v.indices {
            let j=(i+1)%light.v.count
            let n=max(1,Int(distance(light.v[i],light.v[j])/1.615))
            for k in 0..<n {
                let t=Float(k)/Float(n)
                let a=lerp(light.v[i],light.v[j],t),b=lerp(ridge.v[i],ridge.v[j],t)
                tube(xyz(a,y+0.7),xyz(b,y+rise),0.094,0.078,Finish.alloy,sides:5)
            }
        }
        datum=y
    }
}

extension Exterior {
    /// The quieter consultation rooms face the rear. A circular mediation
    /// hall opens to the forecourt under a flared, ribbed lantern.
    private mutating func lawCentre(_ x:Float,_ front:Float) {
        let levels=max(2,spec.floors)
        let top=4.83+Float(levels-1)*3.81
        let center=V2(-w*0.174,-d*0.347)
        let half=V2(w*0.631,d*0.427)
        block(center.x,(front-d*0.745)/2,4.81,w*1.21,front+d*0.745,4.81,Finish.lobby)
        block(center.x,-d*0.223,4.83,w*1.394,d*1.118,0.49,Finish.pearl,top:Finish.deck,soffit:true)
        civicWing(center,half,4.83,top,levels-1,edition.choose(5,7,10))
        let plant=center-V2(half.x*0.53,0)
        chiller(plant.x,plant.y,top+0.29)
        screen(plant.x,plant.y,top+0.29,3.64,2.54,1.54,Finish.louvers)
        panels(center+[half.x*0.29,0],top+0.31,edition.choose(2,3,5),rows:edition.choose(2,3,4))
        let terrace=Loop([-0.427*w,0.235*d],[w*0.304,d*0.072],0.282,segments:2)
        volume(terrace,4.83,5.32,Finish.slate,roof:Finish.planted)
        for j in -1...1 {tree((-0.43+Float(j)*0.195)*w,d*0.236,2.36,5.29)}
        civicCanopy("法律援助",x,front,0.303*w,d*0.192)

        let east=V2(w*0.58,d*0.041)
        let r=min(w*0.282,d*0.351)
        let h=edition.choose(7.61,10.44,13.93) as Float
        let n=edition.choose(20,28,36)
        let drum=Loop(count:n){east+V2(cos($0),sin($0))*r}
        let lip=drum.scaled(1.29)
        volume(drum,0.041,h-0.82,Finish.jade)
        loft(drum,h-1.077,lip,h,Finish.limestone,top:Finish.roof)
        frame(lip,drum.scaled(0.926),h,h+0.31,Finish.pearl,top:Finish.limestone)
        let eye=drum.scaled(0.88),oculus=drum.scaled(0.377)
        loft(eye,h,oculus,h+r*0.322,Finish.skylight,top:Finish.skylight)
        tier=1
        for j in 1..<edition.choose(2,3,4) {
            let y=Float(j)*3.37
            frame(drum.scaled(1.06),drum.scaled(0.98),y,y+0.247,Finish.brass,top:Finish.pale,bottom:Finish.slate)
        }
        for j in drum.v.indices {
            let a=drum.v[j],u=unit(a-east),v=perp(u)
            let p=a+u*0.12
            let base=Loop([p-v*0.09,p+v*0.09,p+v*0.09-u*0.21,p-v*0.09-u*0.21])
            let q=lip.v[j]
            let head=Loop([q-v*0.178,q+v*0.178,q+v*0.178-u*0.32,q-v*0.178-u*0.32])
            tier=1
            loft(base,0.08,head,h,Finish.limestone)
            tier=2
            tube(xyz(p,0.24),xyz(q,h),0.036,0.068,Finish.brass,sides:5)
            tube(xyz(eye.v[j],h),xyz(oculus.v[j],h+r*0.322),0.065,0.042,Finish.steel,sides:5)
        }
        ring(east.x,east.y,h+r*0.322+0.026,r*0.377,0.133,Finish.brass,sides:n)
        datum=top
    }

    /// A policy research centre on a commercial parcel. Keep its through
    /// drive clear of steps and piers, including the two corner entrances.
    mutating func policyCentre() {
        let z = -d*0.193,front=d*0.31
        let base:Float=5.64
        let floors=max(3,spec.floors)-1
        let top=base+Float(floors)*3.82
        let span=w*0.837
        block(0,z,base,1.303*w,2*(front-z),base,Finish.lobby)
        slab(0,(front+d)/2,0.053,w*0.613,d-front,Finish.deck)
        door(0,front,3.62,0.054)
        civicCanopy("公共政策",0,front,min(4.36,w*0.422),d*0.223)
        let lower=Loop([0,z],[0.731*w,d*0.512],0.46,segments:1)
        let upper=Loop([0,z],[span,d*0.638],0.94,segments:1)
        loft(lower,4.77,upper,base,Finish.limestone,bottom:Finish.charcoal)
        let shoulder=top-3.38
        volume(upper,base,shoulder,Finish.reflective)
        for j in 0..<floors {
            let y=base+Float(j)*3.82
            let lip=upper.scaled(j==floors-1 ? 1.081:1.038)
            tier=j==floors-1 ? 0:1
            frame(lip,upper.scaled(0.995),y,y+0.477,Finish.pearl,top:Finish.slate,bottom:Finish.alloy)
            tier=2
            volume(lip.scaled(1.003),y+0.039,y+0.142,Finish.brass)
        }
        tier=0
        // The top-floor briefing room projects beyond the office floors.
        // Both ends of each louvre follow the setback of the inclined glazing.
        let gallery=upper.scaled(1.035),cap=upper.scaled(1.127)
        loft(gallery,shoulder,cap,top-0.62,Finish.jade)
        volume(cap,top-0.62,top+0.447,Finish.limestone,roof:Finish.seam,bottom:Finish.charcoal)
        tier=1
        let bays=edition.choose(8,10,14)
        for s:Float in [-1,1] {
            for j in -bays...bays {
                let p=V2(Float(j)/Float(bays)*(span-1),s*d*0.638)
                let a=xyz(1.035*p+[0,z+s*0.034],top-3.37)
                let b=xyz(1.127*p+[0,z+s*0.056],top-0.61)
                tube(a,b,0.056,0.101,Finish.brass,sides:5)
            }
        }
        tier=0
        for s:Float in [-1,1] {
            let x=s*w*0.564
            let side=s*w*0.783
            block(side,z,shoulder,w*0.238,d*0.899,shoulder,Finish.limestone,top:Finish.pale)
            let spine=s*w*0.907
            block(spine,z,shoulder,0.35,d*0.298,shoulder-0.04,Finish.charcoal,top:Finish.seam)
            let a=V3(x,0.04,front+0.36)
            for j:Float in [-1,1] {
                tube(a,a+[j*w*0.178,5.55,0.67],0.28,0.421,Finish.limestone,sides:8)
            }
            tier=1
            for j in -2...2 {
                block(spine+s*0.182,z+Float(j)*0.481,shoulder-0.14,0.13,0.126,shoulder-1.41,Finish.brass)
            }
            for j in -1...1 {
                let dx=s*(w*0.604+Float(j)*0.291)
                block(dx,z+d*0.646,top-3.41,0.177,0.67,top-base-3.31,Finish.brass)
            }
            if w>=11 {
                let bed=Loop([s*w*0.402,front+1.69],[w*0.095,0.53],0.24,segments:2)
                volume(bed,0.026,0.47,Finish.slate,roof:Finish.planted)
                tree(s*w*0.402,front+1.69,3.26,0.43)
            }
            tier=0
        }
        let room=Loop([0,z],[w*0.592,d*0.362],1.021,segments:2)
        volume(room,top+0.447,top+2.33,Finish.louvers,roof:Finish.roof)
        panels([0,z],top+2.41,Int(w*0.54),rows:2)
        let anchor=V3(-w*0.789,top+0.44,z)
        tube(anchor,anchor+[0,5.17,0],0.226,0.069,Finish.steel,cap:Finish.beacon)
        tier=2
        fins(room,from:top+0.51,to:top+2.37,spacing:0.818,width:0.072,depth:0.24,material:Finish.alloy)
        tier=0
        datum=top
    }
}

extension Exterior {
    /// Staff enter through the side gate. Beyond the guardhouse the drive
    /// opens into a separate parking court, screened from the public plaza.
    private mutating func civicParking(_ site:DriveLayout) {
        let x=site.aisle,y=site.grade
        let rear = -d+1.24,end=site.civicStation(site.civicRows-1)+2.18
        let mid=(rear+end)/2,depth=end-rear
        let court=Loop([x,mid],[8.97,depth/2],1.46,segments:4)
        tier=0
        slab(x,0,0.046,DriveLayout.civicWidth,2*d,Finish.deck)
        volume(court,0.048,y,Finish.asphalt,roof:Finish.asphalt)
        slab(x,(end+d)/2,y-0.001,site.gateWidth,d-end,Finish.asphalt)
        // Low kerbs, boundary planting and an opening to the office walk.
        for sign:Float in [-1,1] {
            let v=x+sign*9.72
            for side:Float in [-1,1] {
                let z=mid+side*(depth+3.65)*0.25
                let bed=Loop([v,z],[0.654,(depth-3.65)*0.25],0.39,segments:2)
                volume(bed,0.045,0.351,Finish.limestone,roof:Finish.planted)
                let count=max(1,Int(depth/16))
                for i in 0..<count {
                    let at=z+(Float(i)-Float(count-1)*0.5)*6.56
                    tree(v,at,3.51+Float(i%2)*0.74,0.351)
                }
            }
            let entry=Loop([x+sign*7.06,(end+d)*0.5],[3.01,(d-end)*0.5-0.63],1.18,segments:4)
            volume(entry,0.046,0.31,Finish.limestone,roof:Finish.planted)
            tree(x+sign*7.14,d-3.27,4.62,0.31)
            tree(x+sign*7.14,end+2.53,4.28,0.31)
            if sign>0 {tree(x+sign*7.14,site.portal,5.56,0.31)}
            for k in 0..<site.civicRows where (k+1)%6==0 {
                let bedX=x+sign*6.18,z=site.civicStation(k)
                let island=Loop([bedX,z],[2.46,1.21],0.7,segments:3)
                volume(island,y,0.356,Finish.concrete,roof:Finish.planted)
                tree(bedX,z,4.49,0.356)
            }
        }
        let border=Loop([x,rear-0.56],[9.77,0.501],0.364,segments:2)
        volume(border,0.045,0.382,Finish.limestone,roof:Finish.planted)
        // Every stripe and wheel stop is measured from a bookable space.
        tier=1
        for i in 0..<site.civicSpaces {
            let (spot,heading)=site.parking(i)
            let u=spot.x,v=spot.z,sign=heading.x
            if i>=site.civicSpaces-2 {
                slab(u,v,y+0.006,5.06,2.65,0x385f63)
                ring(u-sign*1.57,v,y+0.009,0.386,0.07,Finish.stripe,sides:16)
            }
            for edge:Float in [-1,1] {
                slab(u,v+edge*1.37,y+0.01,5.14,0.078,Finish.stripe)
            }
            slab(u+sign*2.54,v,y+0.011,0.093,2.78,Finish.stripe)
            tier=2
            let stop=u+sign*2.16
            block(stop,v,y+0.122,0.189,1.728,0.125,Finish.rubber)
            for delta:Float in [-0.51,0.51] {
                slab(stop,v+delta,y+0.125,0.191,0.414,0xf3c450)
            }
            if i%4==0 {
                let dock=u+sign*2.72
                block(dock,v,1.33,0.312,0.46,1.235,Finish.graphite,top:Finish.alloy)
                block(dock-sign*0.178,v,1.14,0.06,0.32,0.182,Finish.beacon)
            }
            tier=1
        }
        tier=0
        // Glazed security booth, two card readers and a shared kerb cut.
        let booth=x-6.76,at=site.portal
        block(booth,at,0.74,3.76,4.32,0.51,Finish.slate)
        block(booth,at,3.09,3.38,4.06,2.35,Finish.reflective)
        block(booth,at,3.49,4.36,4.88,0.431,Finish.pearl,top:Finish.seam,soffit:true)
        tier=1
        for sign:Float in [-1,1] {
            block(booth+sign*1.66,at,3.09,0.166,4.23,2.35,Finish.limestone)
            let u=x+sign*3.94
            block(u,at,1.35,0.416,0.53,1.29,Finish.steel,top:Finish.brass)
            block(u,at+sign*0.28,1.14,0.31,0.051,0.11,0x57e0b2)
            post(u,at,1.35,3.66,0.077,Finish.pearl)
            for k in 0..<4 {post(u,at,1.55+Float(k)*0.55,1.78+Float(k)*0.55,0.08,0xb24833)}
            let lane=x+sign*1.79,v=d-4.78
            slab(lane,v,y+0.014,0.19,2.12,Finish.stripe)
            let tip=V3(lane,y+0.015,v-sign*1.72)
            tri(tip,[lane-0.62,tip.y,v-sign*0.63],[lane+0.62,tip.y,v-sign*0.63],Finish.stripe)
            for j in 0...1 {
                let z=mid+Float(j*2-1)*depth*0.37,u=x+sign*9.14
                post(u,z,0.05,4.54,0.079,Finish.graphite)
                block(u-sign*0.53,z,4.58,1.31,0.22,0.14,Finish.steel)
                block(u-sign*0.79,z,4.46,0.667,0.2,0.084,Finish.beacon)
                glow(u-sign*0.79,z,4.35)
            }
        }
        slab(x,(d+end)/2,y+0.014,0.095,d-end,0xe1c38a)
        for i in 0...4 {
            slab(x,end-0.53*Float(i),y+0.014,6.48,0.24,Finish.stripe)
        }
        post(x-4.57,d-1.25,0.045,2.58,0.063,Finish.steel)
        parkingSign(x-4.57,d-1.25,2.44,1.14)
        tier=0
    }
}
