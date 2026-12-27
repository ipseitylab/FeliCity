import simd

extension Exterior {
    /// All coordinates are tied to the aft perpendicular, deck sheer and
    /// funnel. No hidden engine, accommodation or hold geometry.
    mutating func poopDeck(_ lines:LinesPlan) {
        let end = -lines.half
        let top=lines.point(end,1).y
        let white=0xd7dbcf,iron=0x3a4443,teal=0x50817a,dark=0x26393e
        let funnel = -w*0.637-21.8
        let cap=lines.freeboard+6.17
        tier=0
        // Ventilation house and insulated exhaust duct to the funnel
        block(funnel+0.2,0,cap,10.4,15.5,6.78,0xdaddd3,top:0x4a7168)
        for s:Float in [-1,1] {
            let z=s*7.75
            let q=lines.point(end+7,s)
            tier=1
            for j in -1...1 {
                let x=funnel+Float(j)*2.85
                block(x,z,cap-0.98,2.27,0.17,2.14,dark)
                tier=2
                for i in 0..<7 {
                    block(x,z+s*0.11,cap-0.98-Float(i)*0.293,2.36,0.19,0.124,0x8e9c98)
                }
                tier=1
            }
            let wall=funnel-5.02
            let rear=wall-6.55
            // Perforated companionways, twin handrails and landing
            for side:Float in [-1,1] {
                let a=V3(rear,top-0.28,s*5.6+side*0.77)
                let b=V3(wall,cap,a.z)
                tube(a,b,0.143,0.143,white,sides:4)
                tube(a+[0,1.06,0],b+[0,1.06,0],0.059,0.059,white,sides:4)
                tier=2
                for i in 0...4 {
                    let v=lerp(a,b,Float(i)/4)
                    tube(v,v+[0,1.06,0],0.052,0.052,white,sides:4)
                }
                tier=1
            }
            for i in 0...17 {
                let t=Float(i)/17
                block(mixF(rear,wall,t),s*5.6,mixF(top-0.28,cap,t),0.395,1.54,0.107,iron,top:0x969f92)
            }
            let inletX=funnel+0.66
            let inletZ=s*5.88
            post(inletX,inletZ,cap,cap+1.78,0.82,white,sides:10)
            post(inletX,inletZ,cap+1.68,cap+2.02,1.2,iron,sides:10)
            post(inletX,inletZ,cap+2.02,cap+2.29,1.24,white,sides:10)
            // Aft breast lines to rolling chocks and fairleads.
            let line=V3(q.x+1.66,q.y+1.25,q.z*0.65)
            let fair=V3(end+0.55,top+0.74,q.z*0.81)
            tube(line,fair,0.086,0.086,0xd2bd91,sides:5)
            for i:Float in [-1,1] {
                post(fair.x,fair.z+i*0.5,top,top+1.05,0.32,dark)
                post(fair.x,fair.z+i*0.5,top+0.98,top+1.15,0.394,0xb7914b)
            }
            let ex=end+9.5
            let yy=lines.point(ex,1).y
            let cz=s*4.37
            block(ex,cz,yy+0.37,3.02,3.24,0.51,teal)
            post(ex,cz,yy+0.22,yy+1.82,0.8,iron,sides:10)
            post(ex,cz,yy+1.62,yy+1.98,1.15,0x98764d,sides:12)
            tier=2
            for i in 0..<6 {
                let y=yy+0.46+Float(i)*0.18
                post(ex,cz,y,y+0.16,0.94,0xb4a484,sides:12)
            }
            // Liferaft capsules, closed hose lockers and hydrant
            tier=1
            let rafts=funnel-6.75
            let stand=lines.point(rafts,s)
            let out=stand.z-s*3.01
            block(rafts,out,stand.y+0.64,5.58,2.77,0.91,teal)
            for i in -1...1 {
                let a=V3(rafts+Float(i)*1.79,stand.y+1.34,out-s*1.08)
                let b=a+[0,0,s*2.16]
                tube(a,b,0.679,0.679,0xd6d6c7,sides:10,cap:white)
                tier=2
                for f:Float in [0.2,0.8] {
                    let c=lerp(a,b,f)
                    tube(c,c+[0,0,s*0.101],0.704,0.704,0x535e5e,sides:10)
                }
                tier=1
            }
            block(funnel,s*9,top+1.28,1.42,0.97,1.65,0xba4a34)
            post(funnel-1.35,s*9,top-0.69,top+0.98,0.16,0xc14e32,sides:8)
            post(funnel-1.35,s*9,top+0.95,top+1.11,0.23,white,sides:8)
        }
        tier=1
        let a=V3(end+0.34,top,-12.82)
        let b=V3(a.x,a.y,12.82)
        for step:Float in [0.54,1.15] {
            tube(a+[0,step,0],b+[0,step,0],0.059,0.059,white,sides:4)
        }
        for i in 0...12 {
            let q=lerp(a,b,Float(i)/12)
            tube(q,q+[0,1.15,0],0.05,0.05,white,sides:4)
        }
        post(end+1.43,0,top-0.11,top+6.4,0.147,white)
        post(end+1.43,0,top+6.34,top+6.61,0.21,Finish.beacon)
        for (str,y,sz) in [("PETREL 07",Float(10.7),Float(1.76)),("EAST SHOAL",8.72,0.92)] {
            let bytes=Array(str.utf8)
            let x1=lines.outline(-1,(y-sz*0.5)/top,1).x-0.096
            let x2=lines.outline(-1,(y+sz*0.5)/top,1).x-0.096
            for (i,b) in bytes.enumerated() where b != 32 {
                let id=Int(b)<65 ? Int(b)-48:Int(b)-55
                let z=(Float(i)-Float(bytes.count-1)*0.5)*sz*0.823
                let dz=sz*0.354
                let lo=y-sz*0.5,hi=y+sz*0.5
                freightPanel([x1,lo,z-dz],[x1,lo,z+dz],[x2,hi,z+dz],[x2,hi,z-dz],face:7,seed:id<10 ? (id==0 ? 128:256):id)
            }
        }
        tier=0
    }
}
