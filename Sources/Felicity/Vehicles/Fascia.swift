import simd

/// All trim is evaluated on the same surface as the bumper. The bonnet edge
/// and quarter panels therefore meet the front and rear skin at the same point.
struct Fascia {
    let profile:CoachProfile
    let end:Float
    var z:Float {profile.halfLength*end}
    var bow:Float {
        if profile.square {return 0.03}
        return end<0 ? 0.069:0.096
    }
    func point(_ x:Float,_ t:Float,_ offset:Float=0)->V3 {
        let high=profile.top(z,x)
        let p=profile.side(z,t,1)
        let edge=profile.side(z,1,1)
        let v=smooth((t-0.836)/0.164)
        let start=mixF(p.x*x,high.x,v)
        let roof=high.y-edge.y
        let amount:Float=1-x*x
        let rise=bow*(t*(1-t)*4)*amount
        let lip:Float=profile.square ? 0:0.014*exp(-pow((t-0.117)*16,2))*amount
        return V3(start,p.y+roof*t,z+end*(rise+lip+offset))
    }
}
extension CoachMesh {
    mutating func haloLens(_ hub:V3,sign:Float,size:Float,lit:Bool){
        let axis=V3(0,0,sign)
        tube(hub,hub+axis*0.006,size,AutoFinish.chrome,sides:12,cap:true)
        tube(hub+axis*0.006,hub+axis*0.009,size*0.83,AutoFinish.lens,sides:12,cap:true)
        bead(hub+axis*0.009,[size*0.668,size*0.677,0.005],lit ? AutoFinish.led:AutoFinish.optic,steps:10)
    }
}
extension Fascia {
    var band:Float {
        if end<0 {return profile.longRoof ? 0.713:0.781}
        if profile.square {return 0.769}
        switch profile.model {
        case .cirrus: return 0.742
        case .swiftback:return 0.764
        case .estuary:return 0.774
        case .citrine:return 0.697
        default:return 0.728
        }
    }
    var start:Float {
        if profile.square || profile.longRoof || profile.cab || end<0{return 0}
        return profile.model == .cirrus ? 0.436:profile.model == .swiftback ? 0.506:0.471
    }
}
extension CoachMesh {
    mutating func fasciaDetails(_ part:Fascia) {
        let f=part.profile
        let end=part.end
        let front=end>0,low=part.band
        func nose(_ x:Float,_ t:Float,_ shift:Float)->V3{part.point(x,t,shift)}
        for s:Float in [-1,1] {
            // The internal projector assemblies have individual metallic
            // bezels. The upper light blade wraps onto each fender.
            if front {
                for i in 0..<3 {
                    let x=0.603+Float(i)*0.118
                    let t=low+0.111*x*x-0.023
                    let r:Float=f.longRoof ? 0.0255:0.021
                    haloLens(nose(x*s,t,0.018),sign:1,size:r,lit:i==0)
                }
                skin(5,2,AutoFinish.amber){u,v in
                    let x=0.894+u*0.061
                    return nose(s*x,low+0.111*x*x-0.03+v*0.029,0.026)
                }
                let distance:Float=f.square ? 0.13:f.longRoof ? 0.246:0.307
                skin(9,2,AutoFinish.lens){u,v in
                    let z=part.z-distance*u
                    let h=low+0.149+u*0.041
                    return f.side(z,h-(1-v)*0.095*(1-u),s,0.007)
                }
                if !f.square {
                    skin(12,1,AutoFinish.led){u,v in
                        let z=part.z-distance*u
                        return f.side(z,low+0.081+u*0.108+v*0.012,s,0.011)
                    }
                }
                // Radiator shutters and side intakes are recessed below
                // the main graphic. No engine bay is generated.
                for i in 0..<3 {
                    let t=Float(i)*0.05+0.235
                    skin(3,1,AutoFinish.satin){u,v in nose(s*(0.706+u*0.138),t+v*0.009+u*0.014,0.018)}
                }
            }else{
                for i in 0..<13 {
                    let x=0.249+Float(i)*0.053
                    skin(1,1,AutoFinish.tail){u,v in
                        nose(s*(x+u*0.018),low+0.111*x*x-0.056+0.063*v,0.022)
                    }
                }
                skin(6,1,AutoFinish.tail){u,v in nose(s*(0.716+u*0.131),0.299+v*0.038+u*0.036,0.014)}
                for i in 0..<4 {
                    let x=0.133+Float(i)*0.159
                    skin(1,2,AutoFinish.carbon){u,v in nose(s*(x+u*0.025),0.061+v*0.151,0.022+0.012*v)}
                }
                if !f.longRoof && !f.square {
                    let bezel=(0...8).map{j in
                        let k=Float(j)*0.125
                        return f.top(part.z+0.139-k*k*0.067,s*k*0.936,0.002)
                    }
                    edge(bezel,0.004,AutoFinish.seam)
                }
            }
            for x:Float in [0.359,0.887] {
                let r:Float=front ? 0.471:0.532
                let p=nose(s*x,r,0.007)
                tube(p,p+V3(0,0,0.003*end),0.013,AutoFinish.trim,sides:8,cap:true)
                tube(p,p+V3(0,0,0.004*end),0.009,AutoFinish.paint,sides:8,cap:true)
            }
            let metallic:Float=front ? 0.124:0.192
            skin(14,1,AutoFinish.satin){u,v in nose(s*(0.131+u*0.715),metallic-v*0.018+0.048*u*u,0.02)}
        }
        for side:Float in [-1,1] {
            let p=nose(side*0.97,0.083,0.011)
            let a=nose(side*0.541,0.07,0.016)
            let b=nose(0,0.05,0.018)
            let dz=V3(0,-0.045,-0.073*end)
            quad(p,a,a+dz,p+dz,AutoFinish.trim);quad(a,b,b+dz,a+dz,AutoFinish.trim)
        }
        let camera=nose(0,front ? 0.31:0.556,0.028)
        bead(camera,[0.018,0.016,0.016],AutoFinish.lens,steps:8)
    }
}
extension CoachMesh {
    mutating func parkedWipers(_ p:CoachProfile) {
        let z=p.windowFront
        for i in 0..<2 {
            let x:Float=i==0 ? -0.409:0.445
            func blade(_ t:Float,_ lift:Float)->V3 {
                let u=mixF(x-0.402,x+0.355,t)
                let d=0.066+0.021*Float(i)+t*0.018+0.021*t*t
                return p.top(z-d,u,lift)
            }
            let axis=p.top(z-0.026,x+0.239,0.015)
            let fulcrum=blade(0.504,0.018)
            tube(axis,fulcrum,0.007,AutoFinish.trim,sides:5)
            tube(axis-V3(0,0.008,0),axis+V3(0,0.005,0),0.014,AutoFinish.seam,sides:8,cap:true)
            edge((0...10).map{blade(Float($0)/10,0.011)},0.007,AutoFinish.trim)
        }
    }
}
