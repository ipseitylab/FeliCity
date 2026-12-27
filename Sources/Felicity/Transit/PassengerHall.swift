import Foundation
import simd

extension Exterior {
    /// A recessed entrance with a continuous illuminated reveal. Coordinates
    /// describe the façade plane, so the same kit fits either side of a hall.
    enum Entrance {
        case metro, express, departures, arrivals
        var paint:SignPaint {
            switch self {case .metro:.jade;case .express:.cobalt;case .departures:.marine;case .arrivals:.ochre}
        }
        var label:String {
            switch self {case .metro:"METRO";case .express:"HIGH SPEED RAIL";case .departures:"DEPARTURES";case .arrivals:"ARRIVALS"}
        }
    }
    mutating func passengerGate(_ mode:Entrance,x:Float,z:Float,base:Float,width:Float,depth:Float,side:Float=1) {
        let old=tier
        defer {tier=old}
        let f=z+side*depth
        let tall=width>9
        let y=base+(tall ? 5.24:4.08)
        let band:Float=tall ? 1.48:0.94
        let paint=mode.paint
        tier=1
        block(x,z+side*0.14,y,width,0.37,y-base,Finish.graphite)
        block(x,z+side*depth/2,y+0.12,width+0.34,depth,0.24,Finish.pearl,top:Finish.skylight,soffit:true)
        block(x,f,y+0.06,width+0.36,0.24,band,paint.face)
        notice(mode.label,at:[x,y+0.06-band/2,f+side*0.14],axis:[side,0],height:band*0.86,paint:paint,width:width*0.89)
        block(x,f,y-band+0.07,width+0.37,0.26,0.064,Finish.beacon)
        let count=width>12 ? 4:width>5.4 ? 2:1
        let bay=(width-0.64)/Float(count)
        for i in 0..<count {
            let u=x+(Float(i)-Float(count-1)/2)*bay
            block(u,z+side*0.38,base+3.04,bay-0.11,0.15,3.04,Finish.lobby)
            tier=2
            for sign:Float in [-1,1] {
                block(u+sign*0.14,z+side*0.51,base+1.74,0.046,0.11,0.77,Finish.steel)
            }
            block(u,z+side*0.46,base+3,0.061,0.055,3,Finish.alloy)
            block(u,z+side*0.47,base+1.12,bay-0.14,0.033,0.07,Finish.pale)
            tier=1
        }
        for sign:Float in [-1,1] {
            let u=x+sign*(width/2-0.12)
            block(u,f-side*0.24,y-0.12,0.21,0.29,y-base-0.12,Finish.alloy)
            block(u,f-side*0.083,y-band,0.076,0.04,y-band-base,Finish.beacon)
        }
        glow(x,f-side*0.45,y-band-0.15)
    }

    /// Curtain wall, clerestory and roof share their section samples.
    /// An oval skylight broadens over the concourse, with a continuous
    /// white leading edge and a timber lining under the public overhang.
    mutating func passengerShell(air:Bool,large:Bool,front:Float,back:Float,radius:Float,eave:Float) {
        let rise:Float=air ? (large ? 4.7:3.1):(large ? 3.45:1.68)
        let depth=d
        let bays=air ? 24:16
        let lip:Float=air ? 0.53:0.34
        let dz=V3(0,lip,0)
        func section(_ i:Int)->[V3] {
            let u=2*Float(i)/Float(bays)-1
            let x=u*radius
            let c=1-u*u
            let arch=air ? 0.27*c+1.19*pow(abs(u),3):c
            let lift=eave+rise*arch
            let r=depth*(air ? 0.26:0.21)
            let eye=r*(0.09+0.91*c)
            let middle=(front+back)*0.5+depth*(air ? 0.11:-0.03)*c
            let leading=depth*(air ? 0.51+0.34*u*u:0.53+0.23*c)
            return [[x,lift,back-depth*0.09],[x,lift+rise*0.24,middle-eye],
                    [x,lift+rise*0.32,middle],[x,lift+rise*0.24,middle+eye],
                    [x,lift,front],[x,lift+rise*(air ? 0.39:0.16),leading]]
        }
        let lo=1,hi=bays-1
        let start=section(lo)[0].x,end=section(hi)[0].x
        for i in 0..<bays {
            let a=section(i),b=section(i+1)
            for j in 0..<5 {
                let glass=(j==1 || j==2) && i>=lo && i<hi
                tier=0
                quad(a[j],b[j],b[j+1],a[j+1],glass ? Finish.skylight:Finish.pearl)
                if j==4 || i<lo || i>=hi {
                    tier=1
                    quad(a[j]-dz,a[j+1]-dz,b[j+1]-dz,b[j]-dz,Finish.cedar)
                }
                if i==0 || i==bays-1 {
                    let p=i==0 ? a:b
                    quad(p[j],p[j+1],p[j+1]-dz,p[j]-dz,Finish.ceramic)
                }
                if i==lo || i==hi-1 {
                    let p=i==lo ? a:b
                    if j<4 {
                        quad(p[j]-dz,p[j+1]-dz,[p[j+1].x,0.07,p[j+1].z],[p[j].x,0.07,p[j].z],Finish.curtain)
                    }
                }
                tier=2
                let seam=V3(0,0.042,0)
                beam(a[j]+seam,a[j+1]+seam,glass ? 0.095:0.046,glass ? Finish.alloy:Finish.pale)
                if j==1 || j==3 {beam(a[j]+seam,b[j]+seam,0.14,Finish.alloy,0.066)}
            }
            tier=0
            for j in [0,5] {
                quad(a[j],b[j],b[j]-dz,a[j]-dz,Finish.ceramic)
            }
            if i>=lo && i<hi {
                for j in [0,4] {
                    let z=j==0 ? back-depth*0.09:front
                    quad([a[j].x,0.07,z],[b[j].x,0.07,z],b[j]-dz,a[j]-dz,Finish.curtain)
                }
            }
            tier=1
            let light=V3(0,lip*0.77,-0.034)
            beam(a[5]-light,b[5]-light,0.135,Finish.beacon,0.06)
            if i>=lo && i<=hi {
                let p=a[4]-dz
                block(p.x,front+0.07,p.y,0.114,0.17,p.y-0.07,Finish.steel)
                if i%2==1 && (!air || abs(p.x)>radius*0.46) {
                    let knee=V3(p.x,max(p.y*0.68,min(p.y-0.37,5.52)),front+0.14)
                    if i==lo || i==hi {
                        let root=V3(p.x*1.04,0.07,mixF(front,a[5].z,0.48))
                        tube(root,knee,0.142,0.107,Finish.white,sides:5)
                    }
                    for k in [-1,1] {
                        let q=section(i+k)
                        tube(knee,lerp(q[4],q[5],0.72)-dz*0.89,0.096,0.068,Finish.pearl,sides:5)
                    }
                }
            }
        }
        tier=1
        let rear=back-depth*0.09
        for x in [start,end] {
            let edgeHeight=section(lo)[4].y-lip
            let outward:Float=x>0 ? 1:-1
            tier=2
            for j in 1..<10 {
                let z=mixF(rear,front,Float(j)/10)
                block(x,z,edgeHeight,0.21,0.11,edgeHeight,Finish.alloy)
                if j<4 || j>6 {
                    for shift:Float in (air ? [-0.024,0.024]:[0.034]) {
                        let u=z+shift*(front-rear)
                        block(x+outward*0.19,u,edgeHeight,0.36,0.081,edgeHeight-0.29,Finish.brass)
                    }
                }
            }
            // Deep horizontal blades shade the mezzanine at the wing tips.
            if air {
                for j in 0..<4 {
                    let h=eave+Float(j)*0.42
                    block(x+outward*0.24,(rear+front)/2,h,0.52,front-rear,0.105,Finish.white,soffit:true)
                }
            }
        }
        tier=1
        for h in [Float(0.44),eave*0.84] {
            block(0,front,h,end-start,0.25,0.17,Finish.alloy)
            for x in [start,end] {block(x,(front+rear)/2,h,0.24,front-rear,0.17,Finish.alloy)}
        }
        tier=0
        datum=eave+rise*1.14
    }
}

extension Exterior {
    /// The street-side airport lots have far less depth than airfield campuses.
    /// Keep the road and tower inside the surveyed parcel at every scale.
    mutating func cityTerminal() {
        let large=edition == .regional
        let eave:Float=edition.choose(6.8,8.5,10.8)
        let front=d*0.22
        let curb=d*0.79
        slab(0,-0.21*d,0.07,2*w-0.24,1.56*d,Finish.tile)
        passengerShell(air:true,large:large,front:front,back: -d*0.73,radius:w-0.42,eave:eave)
        let modes:[Entrance]=edition.choose([.departures,.arrivals],[.metro,.departures,.arrivals],
                                            [.metro,.departures,.arrivals,.express])
        let span=1.58*w/Float(modes.count)
        tier=1
        for (i,mode) in modes.enumerated() {
            let x=(Float(i)-Float(modes.count-1)/2)*span
            passengerGate(mode,x:x,z:front,base:0.07,width:span-0.76,depth:d*0.23)
            slab(x,front+d*0.195,0.086,0.31,d*0.31,0xd4b273)
            tier=2
            for j in -2...2 {slab(x+0.64*Float(j),curb,0.053,0.36,d*0.349,Finish.stripe)}
            tier=1
        }
        slab(0,d*0.59,0.053,w*1.97,0.12,0xe2b749)
        let marks=Int((w-1)/3.82)
        for j in -marks...marks {slab(Float(j)*3.82,curb,0.032,1.81,0.103,Finish.stripe)}
        let title=eave*0.79
        block(0,front+0.37,title+0.81,w*0.86,0.69,1.62,SignPaint.marine.face)
        notice("FELICITY AIR",at:[0,title,front+0.731],height:1.36,paint:.marine,width:w*0.81)
        for side:Float in [-1,1] {
            for j in 0..<3 {
                let u=side*(w*0.832+Float(j)*0.27)
                block(u,front+0.22,eave+1.21,0.093,0.49,eave+1.08,Finish.brass)
            }
        }
        // Tapered shaft, flared radar cab and an overhanging solar visor.
        let x = -w*0.58,z = -d*0.55
        let h=eave+edition.choose(7.2,10.6,14.1)
        let r=min(3.43,w*0.206)
        func deck(_ scale:Float)->Loop {
            Loop(count:12){V2(x,z)+V2(cos($0),sin($0))*r*scale}
        }
        tier=0
        loft(deck(0.61),eave,deck(0.38),h,Finish.ceramic)
        loft(deck(0.38),h,deck(0.91),h+1.68,Finish.louvers)
        loft(deck(0.91),h+1.68,deck(1.04),h+4.13,Finish.glass)
        volume(deck(1.12),h+4.13,h+4.51,Finish.white,roof:Finish.roof,bottom:Finish.pale)
        tier=1
        volume(deck(0.95),h+1.57,h+1.86,Finish.pearl)
        volume(deck(1.025),h+1.4,h+1.56,Finish.graphite,roof:Finish.alloy,bottom:Finish.steel)
        volume(deck(0.64),h+4.5,h+4.98,Finish.louvers,roof:Finish.seam)
        for (a,b) in zip(deck(0.61).v,deck(0.39).v) {
            tube(xyz(a,eave),xyz(b,h),0.074,0.09,Finish.steel,sides:4)
        }
        post(x,z,h+4.51,h+7.23,0.092,Finish.steel)
        post(x,z,h+7.23,h+7.44,0.133,Finish.beacon)
        tier=2
        for (a,b) in zip(deck(0.92).v,deck(1.05).v) {
            tube(xyz(a,h+1.81),xyz(b,h+4.14),0.058,0.061,Finish.alloy,sides:4)
        }
        for sign:Float in [-1,1] {
            post(x+sign*r*0.65,z,h+4.51,h+5.86,0.052,Finish.steel)
            block(sign*(w-0.98),d*0.424,0.54,1.14,d*0.236,0.47,Finish.concrete,top:Finish.planted)
        }
        tier=0
    }
}
