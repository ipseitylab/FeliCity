import Foundation
import simd

private struct Airframe {
    let size:Float,radius:Float,span:Float,height:Float
    let compact:Bool,cargo:Bool
    init(_ m:VehicleModel) {
        compact=m == .tern78;cargo=m == .atlasFreighter
        size=m.long;radius=compact ? 1.47:cargo ? 2.61:1.98
        span=compact ? 13.57:cargo ? 25.64:17.88
        height=radius+(compact ? 1.14:cargo ? 2.26:1.62)
    }
    func surface(_ t:Float,_ theta:Float,_ gap:Float=0)->V3 {
        let z=(t-0.5)*size
        let rear=1-smooth(t/0.27)
        let bow=clamp((t-0.839)/0.161,0,1)
        let span=radius*sqrt(max(0,1-bow*bow))*(1-rear*0.874)+gap
        let y=height+rear*radius*0.74-bow*bow*radius*0.28
        return V3(-sin(theta)*span,y+cos(theta)*span*1.028,z)
    }
    func plane(_ t:Float,_ q:Float,_ side:Float,under:Bool=false)->V3 {
        let x=side*mixF(radius*0.737,span,t)
        let chord=size*(0.226-t*0.186)
        let z=size*(0.11-0.226*t)-chord*q
        let relief=(0.125+sin(Float.pi*q)*0.79)*chord*0.062
        let y=height-radius*0.62+span*0.088*t+pow(t,9)*0.52+(under ? -relief:relief)
        return [x,y,z]
    }
}
extension CoachMesh {
    mutating func jetliner() {
        let f=Airframe(model)
        let rings=[42,26,15,10][lod],steps=[50,30,17,10][lod]
        let paint=AutoFinish.ceramic,line=AutoFinish.transitLine
        skin(rings,steps,paint){u,v in f.surface(v,u*2*Float.pi)}
        for side:Float in [-1,1] {
            let windStart:Float=0.891
            skin(middle ? 14:5,3,AutoFinish.blackGlass){u,v in
                let a=windStart+0.067*u
                let b=mixF(0.72+0.23*u,1.267+u*0.14,v)
                return f.surface(a,side*b,0.04)
            }
            if detail {
                for i in 0...3 {
                    let u=Float(i)/3,a=windStart+0.067*u
                    tube(f.surface(a,side*(0.72+0.23*u),0.062),f.surface(a,side*(1.267+u*0.14),0.062),0.039,AutoFinish.alloy)
                }
            }
            if medium {
                skin(steps,2,line){u,v in
                    f.surface(0.055+0.89*u,side*(1.692+v*0.144-0.611*pow(1-u,6)),0.041)
                }
                if !f.cargo && middle {
                    let n=f.compact ? 23:35
                    for i in 0..<n where i != 1 && i != n-2 {
                        let t=0.236+Float(i)*0.621/Float(n)
                        let p=f.surface(t,side*1.346,0.045)
                        if detail {bead(p,[0.062,0.221,0.152],AutoFinish.aircraftWindow,steps:8)}
                        else{box(p,[0.048,0.352,0.259],AutoFinish.aircraftWindow)}
                    }
                }
                if detail {
                    let doors:[Float]=f.cargo ? [0.263,0.824]:[0.265,0.837]
                    for t in doors {
                        let width:Float=f.cargo ? 0.036:0.013
                        func point(_ a:Float,_ v:Float)->V3 {f.surface(t+width*a,side*v,0.048)}
                        for k:Float in [-1,1] {
                            let frame=(0...11).map{point(k,0.891+Float($0)*1.18/11)}
                            edge(frame,0.013,AutoFinish.seam)
                        }
                        for v:Float in [0.891,2.071] {tube(point(-1,v),point(1,v),0.016,AutoFinish.seam)}
                        box(point(0,1.57),[0.045,0.063,0.211],AutoFinish.chrome)
                    }
                }
            }
            let n=middle ? 10:4
            for i in 0..<n {
                let u=Float(i)/Float(n),v=Float(i+1)/Float(n)
                let count=detail ? 5:2
                for j in 0..<count {
                    let a=Float(j)/Float(count),b=Float(j+1)/Float(count)
                    let material=j==0 ? AutoFinish.alloy:paint
                    quad(f.plane(u,a,side),f.plane(u,b,side),f.plane(v,b,side),f.plane(v,a,side),material)
                    quad(f.plane(u,a,side,under:true),f.plane(v,a,side,under:true),f.plane(v,b,side,under:true),f.plane(u,b,side,under:true),material)
                }
                for edge:Float in [0,1] {
                    quad(f.plane(u,edge,side),f.plane(v,edge,side),f.plane(v,edge,side,under:true),f.plane(u,edge,side,under:true),AutoFinish.alloy)
                }
                if middle {
                    tube(f.plane(u,0.79,side),f.plane(v,0.79,side),0.035,AutoFinish.seam,sides:4)
                    if i%3==1 {
                        bead(f.plane(u,0.85,side,under:true),[0.14,0.124,0.96],AutoFinish.alloy,steps:8)
                    }
                }
            }
            let tip=f.plane(1,0,side)
            let lip=f.plane(1,1,side)
            let lift=V3(side*0.437,f.compact ? 1.16:1.86,-1.07)
            quad(tip,lip,lip+lift,tip+lift-[0,0,0.63],line)
            bead(tip,[0.085,0.094,0.17],side>0 ? AutoFinish.tail:0x28bc68,steps:6)
            let a=f.surface(0.147,side*1.17),k=a+V3(-side*f.span*0.36,0.65,-f.size*0.09)
            quad(a,k,k-[0,0,f.size*0.039],a-[0,0,f.size*0.096],paint)
            let z=f.size
            let point=V3(side*0.067,f.height+f.radius*0.5,-z*0.467)
            let cap=point+V3(0,z*0.179,-0.011*z)
            quad(point,point+V3(0,0,z*0.188),cap+V3(0,0,z*0.054),cap,line)
            if medium {tube(cap,cap+[0,0,z*0.054],0.078,AutoFinish.alloy,sides:5,cap:true)}
            let engine=V3(f.span*side*(f.compact ? 0.36:0.339),f.height-f.radius*0.901,f.size*0.061)
            jetEngine(engine,r:f.radius*0.569)
        }
        if medium {
            for axle in 0...2 {
                let x:Float=axle==0 ? 0:axle==1 ? f.radius*1.68:-f.radius*1.68
                let z=f.size*(axle==0 ? (f.cargo ? 0.304:0.327):-0.071)
                let h:Float=axle==0 ? 0.365:0.485
                let stem=V3(x,h,z)
                joint=11
                tube(stem,stem+[0,f.height-h-0.333,0],0.105,AutoFinish.alloy,sides:7)
                for side:Float in [-1,1] {
                    let at=stem+V3(side*0.219,0,0)
                    let delta=V3(side*0.132,0,0)
                    tube(at-delta,at+delta,h,AutoFinish.tyre,sides:detail ? 17:9,cap:true)
                    tube(at,at+delta*1.088,h*0.456,AutoFinish.alloy,sides:9,cap:true)
                }
                joint=0
            }
        }
    }
    private mutating func jetEngine(_ c:V3,r:Float) {
        let z=V3(0,0,r)
        let n=detail ? 30:middle ? 16:9
        tube(c-z*1.6,c+z,r*0.839,AutoFinish.transitLine,other:r,sides:n)
        tube(c+z,c+z*1.162,r,AutoFinish.chrome,other:r*0.924,sides:n)
        tube(c+z*1.162,c+z*0.91,r*0.924,AutoFinish.carbon,other:r*0.786,sides:n,cap:true)
        tube(c-z*1.62,c-z*2.01,r*0.73,AutoFinish.satin,other:r*0.531,sides:n,cap:true)
        box(c+[0,r,0],[0.312,r*1.43,r*1.19],AutoFinish.alloy)
        if middle {
            let hub=c+z*0.994
            for i in 0..<18 {
                let a=2*Float.pi*Float(i)/18
                let u=V3(sin(a),cos(a),0),v=V3(-u.y,u.x,0)
                quad(hub,hub+u*r*0.807,hub+(u*0.738+v*0.177)*r,hub+v*r*0.132,AutoFinish.alloy)
            }
            bead(hub,[r*0.214,r*0.214,r*0.157],AutoFinish.satin,steps:10)
        }
    }
}
