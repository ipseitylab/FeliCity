import Foundation
import simd

struct CoachProfile {
    let model:VehicleModel
    var half:Float,height:Float,track:Float,radius:Float
    var axles:[Float]
    var windowRear,roofStart,roofEnd,windowFront:Float
    var belt:Float,spokes:Int
    var square:Bool {model == .prism}
    var cab:Bool {model == .cabrioletPod}
    var longRoof:Bool {model == .lagoon || model == .solace || model == .patrolSUV}
    init(_ model:VehicleModel) {
        self.model=model
        let m:(Float,Float,Float,Float,Float,Float,Float,Float,Float,Float,Int)
        // Width, height, tyre radius, axle stations, D- through A-pillar
        // positions and shoulder height in model metres.
        switch model {
        case .cirrus:m=(1.944,1.626,0.371,-1.454,1.473,-2.055,-1.024,0.447,1.593,1.027,10)
        case .estuary:m=(1.858,1.411,0.338,-1.417,1.374,-1.886,-0.795,0.416,1.322,0.884,5)
        case .swiftback:m=(1.997,1.433,0.361,-1.592,1.528,-2.109,-0.817,0.315,1.434,0.911,7)
        case .citrine:m=(1.772,1.536,0.324,-1.326,1.29,-1.944,-1.439,0.488,1.292,0.935,6)
        case .prism:m=(2.086,1.864,0.426,-1.644,1.766,-1.489,-0.284,-0.179,1.806,1.181,8)
        case .vector,.patrolSUV:m=(1.986,1.743,0.388,-1.462,1.548,-2.309,-1.754,0.65,1.553,1.049,5)
        case .lagoon:m=(2.02,1.919,0.371,-1.664,1.571,-2.571,-2.305,0.893,2.071,1.001,9)
        case .solace:m=(2.018,1.777,0.387,-1.63,1.553,-2.386,-1.808,0.603,1.63,1.042,6)
        case .cabrioletPod:m=(1.83,1.561,0.33,-1.22,1.185,-1.748,-0.777,0.174,1.452,0.802,7)
        default:m=(1.816,1.492,0.34,-1.33,1.35,-1.93,-1.24,0.54,1.37,0.92,6)
        }
        half=m.0/2;height=m.1;radius=m.2;axles=[m.3,m.4]
        windowRear=m.5;roofStart=m.6;roofEnd=m.7;windowFront=m.8
        belt=m.9;spokes=m.10;track=m.0-0.222
    }
    var halfLength:Float {model.long/2}
    func shoulder(_ z:Float)->Float {
        let a=z/halfLength
        if square {return belt-0.114*a}
        let nose=smooth((a-0.508)/0.51)
        let deck=longRoof ? 0.092:Float(0.137)
        let height=belt-0.085*a-deck*nose+0.034*a*a
        let wheel=abs(z-axles[1])
        return height+0.032*exp(-wheel*wheel*5.12)
    }
    func width(_ z:Float)->Float {
        let v=abs(z)/halfLength
        if square {return half-0.022*v}
        let bumper=smooth((v-0.764)/0.263)
        let rearBump=z<0 ? Float(0.059):0.085
        let hips=exp(-pow((abs(z)-axles[1])*2.86,2))
        let corner=z<0 ? Float(0.125):0.156
        return half*(0.967-rearBump*bumper+0.033*hips)-corner*pow(v,23)
    }
    func arch(_ z:Float)->Float {
        let axle=min(abs(z-axles[0]),abs(z-axles[1]))
        let r=radius+0.061
        if square {return max(0.238,2.03*r-max(0,axle-r*0.61)*1.94)}
        let bottom=0.173+0.109*pow(abs(z/halfLength),5)
        if axle<r {return radius+sqrt(max(0,r*r-axle*axle))}
        return mixF(radius,bottom,smooth((axle-r)/0.069))
    }
    func side(_ z:Float,_ t:Float,_ sign:Float,_ inflate:Float=0)->V3 {
        let lo=arch(z),high=shoulder(z)
        let y=mixF(lo,high,t)
        let k=clamp((y-0.132)/(high-0.132),0,1)
        let d=k-0.795
        let upper=0.011*exp(-d*d*163)-0.009*exp(-pow(k-0.213,2)*114)
        let light:Float=square ? 0:0.047*sin(k*Float.pi)-0.007*sin(k*Float.pi*2.61)+upper
        let neck:Float=square ? 0.039:0.072
        let fender:Float=square ? 0:smooth((lo-0.18)/0.159)*0.032*exp(-t*t*14.7)
        let x=width(z)-neck*(1-k)+light+fender+inflate
        return V3(x*sign,y,z)
    }
    func roof(_ z:Float)->Float {
        let nose=shoulder(windowFront),rear=shoulder(windowRear)
        if z<=windowRear || z>=windowFront {return shoulder(z)+0.036}
        if z<roofStart {
            let t=(z-windowRear)/(roofStart-windowRear)
            let s:Float=square ? t:t*(1.39+t*(0.131-0.521*t))
            return mixF(rear+0.034,height-0.021,s)
        }
        if z>roofEnd {
            let t=(windowFront-z)/(windowFront-roofEnd)
            return mixF(nose+0.034,height-0.021,square ? t:t*(1.263+t*(0.464-0.727*t)))
        }
        let t=(z-roofStart)/max(0.01,roofEnd-roofStart)
        return height-0.021+0.021*4*t*(1-t)
    }
    func canopy(_ z:Float,_ t:Float,_ sign:Float,_ bias:Float=0)->V3 {
        let x=side(z,1,1).x,y=shoulder(z),h=roof(z)
        let roll:Float=longRoof ? 0.183:square ? 0.22:0.314
        let w=x-max(0,h-y)*roll*t-0.043*t+0.027*sin(t*Float.pi)
        return V3((w+bias)*sign,mixF(y,h-0.031,t),z)
    }
    func top(_ z:Float,_ t:Float,_ bias:Float=0)->V3 {
        let edge=canopy(z,1,1)
        let crown:Float=square ? 0.009:longRoof ? 0.054:0.047
        let q=abs(t)
        let hood=z>windowFront && !square
        let fin:Float=hood ? (0.018*exp(-pow(q-0.796,2)*101)-0.009*exp(-pow(q-0.482,2)*48)):0
        let form=fin*smooth((z-windowFront)/0.239)*smooth((halfLength-z)/0.16)
        return V3(edge.x*t,edge.y+crown*(1-0.62*t*t-0.38*t*t*t*t)+bias+form,z)
    }
}
extension CoachMesh {
    mutating func passengerBody() {
        let f=CoachProfile(model)
        let n=[42,21,9,5][lod],m=[13,6,2,1][lod]
        let width=f.half,length=f.halfLength
        let rear=f.windowRear,front=f.windowFront
        let paint=AutoFinish.paint
        let fine=detail,mid=middle
        var stations=[-length,length]
        if medium {
            for center in f.axles {
                let r=f.radius+0.061
                for sign:Float in [-1,1] {stations.append(center+sign*(r+0.079))}
                for j in 0...n {stations.append(center+r*cos(Float(j)/Float(n)*Float.pi))}
            }
        }
        for i in 1..<n {stations.append(-length+2*length*Float(i)/Float(n))}
        stations.sort()
        for side:Float in [-1,1] {
            for i in 1..<stations.count {
                let a=stations[i-1],b=stations[i]
                if b-a<0.00005 {continue}
                skin(1,m,paint){s,t in f.side(mixF(a,b,s),t,side)}
                let p=f.side(a,0,side),q=f.side(b,0,side)
                let color=f.square || f.longRoof ? AutoFinish.trim:paint
                let lower:Float=f.square ? 0.039:0.021
                quad(p,q,q-V3(0,lower,0),p-V3(0,lower,0),color)
                if mid && max(p.y,q.y)>0.262 {
                    let v=V3(-side*0.239,-lower,0)
                    quad(p-V3(0,lower,0),q-V3(0,lower,0),q+v,p+v,AutoFinish.trim)
                }
            }
            // The glass-house is a continuous secondary loft. Pillars,
            // seals and brightwork use the same surface evaluator.
            let levels=[-length,rear,f.roofStart,f.roofEnd,front,length]
            for j in 0..<5 {
                let z0=levels[j],z1=levels[j+1]
                let glass=j>0 && j<4
                let a=clamp((z0-rear)/(front-rear),0,1),b=clamp((z1-rear)/(front-rear),0,1)
                skin(max(2,n/4),max(1,m/2),glass ? AutoFinish.quarterWindow:paint,range:a...b){u,v in
                    f.canopy(mixF(z0,z1,u),v,side)
                }
            }
            if mid {
                for t:Float in [0,0.977] {
                    let q=(0...n).map{f.canopy(mixF(rear,front,Float($0)/Float(n)),t,side,0.006)}
                    edge(q,t==0 ? 0.012:0.018,f.longRoof ? AutoFinish.chrome:AutoFinish.trim)
                }
                for (z,shift,size,color):(Float,Float,Float,Int) in [
                    (rear,f.roofStart-rear,0.167,paint),(front,f.roofEnd-front,-0.076,paint),
                    (-0.093,-0.073,0.096,AutoFinish.trim)] {
                    if abs(shift)>0.121 {
                        let broad:Float=z>0 ? 0.175:f.longRoof ? 0.33:0.569
                        // Flush fit on the same longitudinal section as the
                        // glazing keeps the ends of the A and C pillars sealed.
                        skin(fine ? 20:10,fine ? 5:3,color){u,v in
                            let station=z+shift*u
                            let k=1-min(1,broad/max(0.051,u*1.46))
                            return f.canopy(station,k+(1-k)*v,side,0.0143)
                        }
                        if fine {
                            var gasket=[V3]()
                            for j in 0...19 {
                                let u=Float(j)/19
                                let k=1-min(1,broad/max(0.051,u*1.46))
                                gasket.append(f.canopy(z+shift*u,k,side,0.015))
                            }
                            edge(gasket,0.0062,AutoFinish.blackGlass)
                        }
                    }else{
                        skin(3,7,color){u,v in f.canopy(z+shift*v+u*size,v,side,0.012)}
                    }
                }
                if f.longRoof {
                    skin(1,4,AutoFinish.trim){u,v in f.canopy(-length*0.529-0.13*v+u*0.128,v,side,0.012)}
                }
                let mirror=f.canopy(front*0.74,0.17,side)
                tube(mirror,mirror+V3(side*0.13,0.028,0),0.029,AutoFinish.trim,sides:6)
                let pod=mirror+V3(side*0.166,0.071,0.009)
                bead(pod,V3(0.137,0.063,0.099),paint,steps:fine ? 16:6)
                if fine {bead(pod-V3(0,0.025,-0.002),[0.135,0.051,0.094],AutoFinish.trim,steps:14)}
                if fine {bead(pod-V3(0,0,0.074),V3(0.092,0.044,0.017),AutoFinish.chrome,steps:10)}
                let a=f.axles[0]+f.radius*1.24,b=f.axles[1]-f.radius*1.24
                let p=f.side(a,0,side)
                box([p.x,0.146,(a+b)/2],[0.071,0.085,b-a],AutoFinish.trim)
                if fine {
                    let edges:[Float]=f.cab ? [a,b]:[a-0.323,-0.112,b+0.049]
                    for z in edges {
                        let path=(0...13).map{i -> V3 in
                            let v=Float(i)/13
                            return f.side(z-0.119*v*v,v,side,0.0031)
                        }
                        edge(path,0.0042,AutoFinish.seam)
                    }
                    for z in f.cab ? [a+0.32]:[a+0.184,Float(0.13)] {
                        let p=f.side(z,0.824,side,0.002)
                        box(p,[0.027,0.029,0.189],AutoFinish.trim)
                        box(p+V3(side*0.01,0.007,0),[0.022,0.012,0.154],AutoFinish.chrome)
                    }
                    for z in f.axles {
                        let arc=(0...20).map{f.side(z+cos(Float($0)*Float.pi/20)*(f.radius+0.061),0,side,0.002)}
                        edge(arc,0.017,model == .prism || f.longRoof ? AutoFinish.trim:paint)
                    }
                }
            }
            if medium {
                joint = -3 // painted only on taxis and official vehicles
                let bandLo=f.axles[0]+f.radius*0.931,bandHi=f.axles[1]-f.radius*0.992
                skin(max(4,n/2),fine ? 4:1,AutoFinish.band){u,v in
                    let z=mixF(bandLo+v*0.089,bandHi,u)
                    return f.side(z,0.576+0.146*v+0.051*u,side,0.011)
                }
                if mid {
                    joint = -4
                    skin(8,4,AutoFinish.lettering){u,v in
                        let z=0.587+side*(0.5-u)*0.757
                        return f.side(z,0.411-v*0.141,side,0.0079)
                    }
                    skin(5,5,AutoFinish.crest){u,v in
                        let z = -0.697+side*(0.5-u)*0.182
                        return f.side(z,0.431-v*0.237,side,0.0078)
                    }
                    for i in 0..<12 {
                        let z=mixF(bandLo+0.102,bandHi-0.354,Float(i)/12)
                        skin(1,1,AutoFinish.secondary){u,v in f.side(z+u*0.096+v*0.08,0.463+0.074*v,side,0.007)}
                    }
                    joint = -2
                    skin(7,4,AutoFinish.lettering){u,v in
                        let z=0.519+side*(0.5-u)*0.398
                        return f.side(z,0.471-v*0.095,side,0.009)
                    }
                    for i in 0..<10 {
                        let z=mixF(bandLo+0.091,bandHi-0.237,Float(i)/10)
                        skin(1,1,AutoFinish.trim){u,v in f.side(z+u*0.079,0.516+0.072*v,side,0.01)}
                    }
                }
                joint=0
            }
        }
        let roof=[-length,rear,f.roofStart,f.roofEnd,front,length]
        for i in 0..<5 {
            let a=roof[i],b=roof[i+1]
            let color=i==0 || i==4 ? paint:i==2 ? AutoFinish.roofGlass:i==3 ? AutoFinish.windscreen:AutoFinish.rearWindow
            skin(max(3,n/3),max(2,m*2),color){u,v in f.top(mixF(a,b,u),v*2-1)}
            if mid {
                for sign:Float in [-1,1] {
                    let frac:Float=i==2 ? 0.872:i==0 || i==4 ? 0.811:0.955
                    skin(fine ? 14:7,3,paint){u,v in f.top(mixF(a,b,u),sign*(frac+(1-frac)*v),0.0043)}
                    let path=(0...8).map{f.top(mixF(a,b,Float($0)/8),sign*frac,0.006)}
                    edge(path,0.0055,AutoFinish.seam)
                }
            }
        }
        for end:Float in [-1,1] {
            let z=length*end
            let height=f.shoulder(z)
            let facade=Fascia(profile:f,end:end)
            let bump=facade.bow
            func nose(_ x:Float,_ t:Float,_ offset:Float)->V3 {facade.point(x,t,offset)}
            skin(max(8,n/2),m,paint){u,v in nose(u*2-1,v,0)}
            for side:Float in [-1,1] {
                skin(1,mid ? 6:2,paint){u,v in
                    let t=0.823+0.177*v
                    return lerp(f.side(z,t,side),nose(side,t,0),u)
                }
                let edge=f.side(z,1,side)
                let a=f.top(z,side)
                tri(edge,a,f.canopy(z,0.5,side),paint)
            }
            let color=end>0 ? AutoFinish.led:AutoFinish.tail
            if fine {fasciaDetails(facade)}
            if medium {
                let fullBar=f.square || f.longRoof || f.cab || end<0
                let level=facade.band
                for side:Float in [-1,1] {
                    let start=facade.start
                    skin(8,1,AutoFinish.lens){u,v in
                        let x=mixF(start,0.977,u)
                        let t=level+0.111*(x*x)+(fullBar ? 0.13:0.192)*(v-0.5)
                        return nose(side*x,t,0.014)
                    }
                    skin(9,1,color){u,v in
                        let x=mixF(start,0.973,u)
                        let t=level+0.111*(x*x)+0.038+(v-0.5)*(fullBar ? 0.032:0.033)
                        return nose(side*x,t,0.018)
                    }
                    if mid {
                        let stripe=(0...10).map{j in f.side(z-end*Float(j)*0.033,level+0.149+Float(j)*0.004,side,0.011)}
                        edge(stripe,end>0 ? 0.0085:0.014,color)
                        if fine && end<0 {
                            for module in 0..<4 {
                                let x:Float=0.542+0.088*Float(module)
                                skin(3,1,color){u,v in nose(side*(x+0.056*u),level+0.114*x*x-0.061+0.032*v,0.026)}
                            }
                        }
                        skin(3,2,AutoFinish.trim){u,v in nose(side*(0.696+u*0.18),0.21+v*0.257,0.008)}
                        if end>0 && fine {
                            skin(3,1,AutoFinish.led){u,v in nose(side*(0.72+u*0.11),0.377+v*0.064,0.016)}
                        }
                    }
                }
                skin(10,2,AutoFinish.trim){u,v in nose(u*2-1,0.042+v*0.136,0.008)}
                skin(9,2,AutoFinish.grille){u,v in nose((u*2-1)*(0.659-v*0.126),0.149+v*0.195,0.012)}
                if mid {
                    numberPlate(z+end*(bump+0.014),end>0 ? height*0.59:height*0.573,end)
                    let p=nose(0,end>0 && !fullBar ? 0.767:0.604,0.014)
                    for s:Float in [-1,1] {tube(p+V3(s*0.055,0,0),p+V3(0,0.037,0),0.007,AutoFinish.chrome,sides:4)}
                }
            }
        }
        if fine {
            parkedWipers(f)
            skin(2,21,AutoFinish.blackGlass){u,v in
                f.top(f.roofEnd+0.014*u,v*1.93-0.965,0.004)
            }
            skin(2,21,AutoFinish.trim){u,v in
                f.top(f.roofStart+0.013*u,v*1.946-0.973,0.005)
            }
            if !f.square {
                let p=f.top(f.roofStart+0.162,0,0.003)
                bead(p,[0.042,0.026,0.116],paint,steps:10)
                tube(p,p+V3(0,0.081,-0.073),0.035,paint,other:0.01,sides:9)
            }
        }
        if medium {
            quad([-width*0.83,0.146,-length*0.926],[width*0.83,0.146,-length*0.926],
                 [width*0.83,0.146,length*0.926],[-width*0.83,0.146,length*0.926],AutoFinish.trim)
            if !f.cab {
                joint = -2
                box([0,f.height+0.068,-0.134],[0.61,0.125,0.215],AutoFinish.route)
                if detail {box([0,f.height+0.012,-0.134],[0.724,0.032,0.244],AutoFinish.trim)}
                joint=0
            }
            lightBar(center:[0,f.height+0.062,-0.211],width:1.09)
        }
        wheels(track:f.track,axles:f.axles,radius:f.radius,tire:0.226,spokes:f.spokes)
    }
}
