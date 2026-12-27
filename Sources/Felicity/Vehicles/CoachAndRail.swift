import simd
import Foundation

extension CoachMesh {
    mutating func coachHull(_ half:Float,_ low:Float,_ top:Float,_ a:Float,_ b:Float,
                            front:Float,back:Float,glass:Float,rail:Bool,solid:Bool=false) {
        let sections=[9,5,2,1][lod]
        let h=top-low
        let cyan=AutoFinish.passengerGlass,silver=solid ? AutoFinish.paint:AutoFinish.ceramic
        let gr:Float=rail ? 0.31:0.18
        let cut:[Float]=[low+0.015,low+0.12,glass,glass+0.064,top-0.43,top-0.18,top]
        let paint=[AutoFinish.trim,silver,solid ? AutoFinish.band:AutoFinish.transitLine,
                   solid ? silver:cyan,silver,AutoFinish.alloy]
        let inset:[Float]=[0.08,0.015,0,0,0.013,0.055,gr]
        let rings=cut.indices.map{i->VehicleBelt in
            let f=clamp((cut[i]-low)/max(h,0.1),0,1)
            let curve:Float=solid ? 0.173:0.219
            return VehicleBelt(cut[i],half-inset[i],a+inset[i]+back*f*f,b-inset[i]-front*f*f,curve)
        }
        for i in 1..<rings.count{
            let lo=rings[i-1],hi=rings[i]
            let mat=paint[i-1]
            for side in 0...3{
                let k=(side+1)%4
                let end=side==0 || side==2
                let finish=i==4 && end && !solid ? AutoFinish.roofGlass:mat
                quad(lo.point(side,1),hi.point(side,1),hi.point(k,0),lo.point(k,0),finish)
                skin(sections,1,mat){u,v in lerp(lo.point(side,u),hi.point(side,u),v)}
            }
        }
        if let ring=rings.last {
            let center=V3(0,top,(a+b)*0.5)
            for side in 0...3{
                tri(center,ring.point(side,1),ring.point((side+1)%4,0),AutoFinish.alloy)
                for i in 0..<sections {
                    let a=Float(i)/Float(sections),b=Float(i+1)/Float(sections)
                    tri(center,ring.point(side,a),ring.point(side,b),AutoFinish.alloy)
                }
            }
        }
    }
    mutating func transitDoors(_ pos:Float,_ side:Float,_ x:Float,_ base:Float,_ height:Float,width:Float,lowFloor:Bool,ordinal:Int=0) {
        let original=joint
        let y=base+height*0.5
        // Fixed recessed vestibule, then two independent plug doors.
        let jamb=side*(x+0.055)
        box([jamb,y,pos],[0.027,height,width],AutoFinish.vestibule)
        let jointBase:Float=lowFloor ? (width<1.17 ? 20:18):Float(1016+ordinal*2)
        for s:Float in [-1,1] {
            joint=jointBase+(s>0 ? 1:0)
            let z=pos+width*0.249*s
            box([jamb+side*0.031,y,z],[0.032,height,width*0.497],lowFloor ? AutoFinish.roofGlass:AutoFinish.band)
            if middle {
                box([jamb+side*0.05,base+height*0.616,z],[0.019,height*0.621,width*0.412],AutoFinish.doorGlass)
                box([jamb+side*0.05,base+0.19,z],[0.012,0.174,width*0.413],AutoFinish.secondary)
                box([jamb+side*0.056,y,pos+s*0.014],[0.023,height,0.027],AutoFinish.trim)
            }
        }
        joint=original
        if middle {
            for sign:Float in [-1,1] {
                let edge=pos+sign*(width*0.5+0.019)
                box([jamb+side*0.024,y,edge],[0.061,height,0.04],AutoFinish.alloy)
                if detail {
                    box([jamb+side*0.013,base+1.07,edge+sign*0.12],[0.034,0.096,0.08],AutoFinish.amber)
                    // Safety rails are fixed to the recess and stay visible when open.
                    box([jamb+side*0.019,base+height*0.51,pos+sign*width*0.415],
                        [0.012,height*0.84,0.025],0xd59c28)
                }
            }
            box([jamb+side*0.011,base-0.013,pos],[0.119,0.037,width+0.038],0xe8bc5e)
        }
    }
    var busAxles:[Float] {model.coachAxles}
    mutating func bus() {
        let h=model.long/2
        let articulated=model.articulatedBus
        let x:Float=1.238
        let hi:Float=articulated ? 3.26:3.083
        let spacing:Float=model == .shuttle8 ? 0.886:1.18
        let parts:[(Float,Float)]=articulated ? [(-h,Float(-1.66)),(Float(-0.61),h)]:[(-h,h)]
        let line=AutoFinish.transitLine
        let doors:[Float]=articulated ? [6.664,0.53,-3.14,-6.614]:model == .shuttle8 ? [2.84,-0.47]:[4.82,0.1,-4.814]
        for (a,b) in parts {
            coachHull(x,0.193,hi,a,b,front:0.211,back:0.093,glass:1.142,rail:false)
            if middle {busDetail(a,b,top:hi,width:x,doors:doors)}
            if medium {
                for sign:Float in [-1,1] {
                    let edge=x*sign
                    box([edge,1.101,(a+b)/2],[0.054,0.149,b-a-0.56],line)
                    box([edge,2.672,(a+b)/2],[0.078,0.111,b-a-0.38],AutoFinish.trim)
                    let windows=Int((b-a)/spacing)
                    for j in 0..<windows {
                        let z=mixF(a+0.578,b-0.62,(Float(j)+0.5)/Float(windows))
                        if (sign<0 || model == .rapidBus) && doors.contains(where:{abs(z-$0)<0.681}) {continue}
                        box([edge,1.951,z],[0.046,1.51,0.085],AutoFinish.trim)
                        if detail {
                            box([edge+sign*0.022,0.51,z],[0.018,0.54,0.014],AutoFinish.seam)
                        }
                    }
                }
                for z in doors where z>a && z<b {
                    transitDoors(z,-1,x,0.27,2.35,width:model == .shuttle8 ? 1.08:1.25,lowFloor:true)
                    if model == .rapidBus {
                        transitDoors(z,1,x,0.27,2.35,width:1.25,lowFloor:true)
                        for side:Float in [-1,1] {
                            box([side*(x+0.06),2.692,z],[0.043,0.141,1.43],0x27a79f)
                        }
                    }
                }
                let y=hi+0.13
                let d=(b-a)*0.418
                box([0,y,(a+b)/2],[1.85,0.288,d],AutoFinish.alloy)
                if middle {
                    for s:Float in [-1,1] {
                        box([0,y+0.146,(a+b)/2+d*0.23*s],[1.68,0.083,d*0.352],AutoFinish.grille)
                    }
                }
            }
        }
        if articulated {
            box([0,1.526,-1.14],[2.36,2.69,1.25],AutoFinish.trim)
            if medium {
                for i in 0..<12 {
                    let z=mixF(-1.67,-0.61,Float(i)/11)
                    for side:Float in [-1,1] {
                        box([side*1.192,1.617,z],[0.086,2.64,0.043],0x61666b)
                    }
                    box([0,2.94,z],[2.382,0.068,0.047],0x5b6062)
                }
            }
        }
        if medium {
            func front(_ x:Float,_ t:Float)->V3 {
                let z=h+0.046-0.113*t*t-0.137*pow(abs(x),4)
                return V3(x*(1.14-0.054*t),1.05+1.7*t,z)
            }
            skin(7,detail ? 21:11,AutoFinish.windscreen){u,v in front(v*2-1,1-u)}
            if middle {
                for sign:Float in [-1,1] {
                    edge((0...10).map{front(sign,Float($0)*0.1)},0.043,AutoFinish.trim,sides:6)
                    let u=sign*0.428
                    let start=front(u,0.011)
                    let tip=front(u+0.183,0.175)+V3(0,0,0.023)
                    tube(start,tip,0.013,AutoFinish.trim,sides:6)
                    let path=(0...10).map{j -> V3 in
                        let t=Float(j)*0.1
                        return front(u-0.384+0.824*t,0.109+t*0.082)+V3(0,0,0.019)
                    }
                    edge(path,0.012,AutoFinish.trim)
                }
                for f:Float in [0,1] {
                    edge((0...16).map{front(Float($0)/8-1,f)},0.025,AutoFinish.trim)
                }
            }
            box([0,2.56,h-0.003],[1.934,0.291,0.058],AutoFinish.route)
            for sign:Float in [-1,1] {
                box([sign*0.85,0.725,h+0.013],[0.476,0.074,0.039],AutoFinish.led)
                box([sign*1.061,0.594,h-0.007],[0.096,0.339,0.082],AutoFinish.led)
                box([sign*0.977,1.481,-h+0.084],[0.148,1.238,0.21],AutoFinish.lens)
                box([sign*0.977,1.491,-h-0.021],[0.073,1.141,0.026],AutoFinish.tail)
                box([sign*0.868,0.651,h-0.026],[0.573,0.195,0.084],AutoFinish.lens)
                if middle {
                    for j in 0..<4 {
                        box([sign*(0.736+Float(j)*0.076),0.614,h+0.023],[0.054,0.056,0.036],AutoFinish.led)
                    }
                }
                if middle {
                    tube([sign*1.021,2.71,h-0.25],[sign*1.43,2.57,h+0.035],0.036,AutoFinish.trim)
                    box([sign*1.432,2.349,h+0.04],[0.18,0.4,0.148],AutoFinish.trim)
                }
            }
            if middle {busLights(h,hi)}
            if middle {numberPlate(h+0.019,0.549,1);numberPlate(-h-0.019,0.553,-1)}
        }
        let wheelsAt=busAxles
        let radius:Float=model == .shuttle8 ? 0.427:0.488
        if middle {
            for s:Float in [-1,1] {
                for axle in wheelsAt {
                    wheelSkirt(s*x,axle,radius)
                }
            }
        }
        wheels(track:2.29,axles:wheelsAt,radius:model == .shuttle8 ? 0.427:0.488,tire:0.306,spokes:8)
    }
    mutating func train(){
        let half=model.long*0.5
        if model == .cargoWagon {freightWagon();return}
        let cab=model != .railCoach && model != .urbanCoach && model != .regionalCoach
        let fastest=model == .rapid350
        let bullet=model == .rapid250 || model == .rapid300 || fastest
        let length=model.railNose
        let x:Float=bullet || model == .railCoach ? 1.656:1.496
        let height:Float=bullet || model == .railCoach ? 3.866:3.526
        let low:Float=0.396
        let start = -half+0.16,end=half-length
        let count=[56,32,16,10][lod]
        let layers:[Float]=[0,0.116,0.364,0.412,0.734,0.751,0.914,1]
        let finish=[AutoFinish.trim,AutoFinish.ceramic,AutoFinish.transitLine,AutoFinish.passengerGlass,AutoFinish.trim,AutoFinish.ceramic,AutoFinish.alloy]
        func side(_ sign:Float,_ f:Float,_ z:Float)->V3{
            let q=f*2-1
            let conic=pow(max(0,1-pow(abs(q),4)),0.21)
            return V3(sign*x*(0.72+0.28*conic),mixF(low,height,f),z)
        }
        for s:Float in [-1,1] {
            for i in 1..<layers.count {
                let f=layers[i-1],g=layers[i]
                skin(1,middle ? 5:1,finish[i-1]){u,v in
                    side(s,mixF(f,g,v),mixF(start,end,u))
                }
            }
            if medium {
                let cells=max(3,Int((end-start-2.52)/1.81))
                for k in 0..<cells {
                    let z=mixF(start+1.63,end-1.59,(Float(k)+0.5)/Float(cells))
                    let center=mixF(low,height,0.567)
                        box([s*x,center,z],[0.053,(height-low)*0.314,0.286],AutoFinish.trim)
                        if middle {
                            for side:Float in [-1,1] {
                                box([s*x,center+side*(height-low)*0.153,z],[0.034,0.047,1.89],AutoFinish.trim)
                            }
                        }
                }
                for (j,q) in model.railDoors.enumerated() {
                    transitDoors(q,s,x,0.824,2.297,width:model.railDoorWidth,lowFloor:false,ordinal:j)
                }
            }
        }
        if middle {railEquipment(x,low:low,height:height,start:start,end:end,bullet:bullet || model == .railCoach)}
        for f:Float in [0,1] {quad(side(-1,f,start),side(1,f,start),side(1,f,end),side(-1,f,end),AutoFinish.alloy)}
        for z in [start,end] {
            if cab && !bullet && z==end {continue}
            for i in 1..<layers.count {
                quad(side(-1,layers[i-1],z),side(1,layers[i-1],z),side(1,layers[i],z),side(-1,layers[i],z),AutoFinish.trim)
            }
        }
        if !cab {box([0,1.841,-half],[x*1.3,2.74,0.41],AutoFinish.trim)}
        else if !bullet {
            func bumper(_ u:Float,_ f:Float,_ layer:Float=0)->V3{
                let corner=0.208*pow(abs(u),5)
                let tilt=0.377*max(0,f-0.374)
                let outline:Float=0.969-0.142*pow(abs(2*f-1),5)
                let nose=half-tilt-corner-0.123*pow(abs(f-0.555)*1.8,4)
                return V3(x*u*outline,mixF(low,height,f),nose+layer)
            }
            for i in 1..<layers.count {
                let a=layers[i-1],b=layers[i]
                var material=finish[i-1]
                if i==5 || i==6 {material=AutoFinish.glass}
                if i==4 {material=AutoFinish.roofGlass}
                if i==3 {material=AutoFinish.trim}
                for s:Float in [-1,1] {
                    skin(middle ? 9:4,middle ? 5:2,material){u,v in
                        let f=mixF(a,b,v)
                        let p=side(s,f,end)
                        let q=bumper(s,f)
                        return p+(q-p)*u+V3(s*sin(u*Float.pi)*0.032,0,0)
                    }
                }
                skin(count,middle ? 5:2,material){u,v in bumper(2*u-1,mixF(a,b,v))}
            }
            for f:Float in [0,1] {
                skin(count/2,2,AutoFinish.alloy){u,v in
                    let p=bumper(u*2-1,f)
                    let b=side(u*2-1,f,end)
                    return p+(b-p)*v
                }
            }
            if medium {
                for s:Float in [-1,1] {
                    skin(8,2,AutoFinish.lens){u,v in bumper((u*0.395+0.481)*s,0.188+0.068*u+0.092*v,0.024)}
                    skin(10,2,AutoFinish.led){u,v in bumper((u*0.357+0.497)*s,0.234+0.058*u+0.033*v,0.039)}
                    skin(9,4,AutoFinish.band){u,v in bumper((u*0.343+0.551)*s,0.319+0.04*v,0.024)}
                    if detail {
                        let p=bumper(0.371*s,0.412,0.01)
                        let q=bumper(0.24*s,0.568,0.036)
                        tube(p,q,0.019,AutoFinish.trim,sides:6)
                        edge((0...12).map{bumper(s*(Float($0)*0.058+0.039),0.491+Float($0)*0.004,0.037)},0.015,AutoFinish.trim)
                    }
                }
                box([0,0.74,half+0.014],[0.553,0.287,0.182],AutoFinish.trim)
                skin(9,3,AutoFinish.lens){u,v in bumper(0.984*(u-0.5),0.769+v*0.074,0.019)}
            }
        }else{
            let quick=model == .rapid300 || fastest
            func nose(_ a:Float,_ t:Float)->V3 {
                let rise:Float=fastest ? smooth((t-0.029)/0.649):bullet ? smooth((t-0.034)/(quick ? 0.746:0.819)):t*t
                let narrowing:Float=fastest ? 0.458:bullet ? 0.331:0.127
                let width=x*(1-narrowing*t*t)*sqrt(max(0.00001,1-pow(t,fastest ? 7:bullet ? 9:15)))
                let bottom=low+(bullet ? 0.481:0.12)*t*t
                let crest:Float=fastest ? 1.464:quick ? 1.593:1.798
                let high=height-(height-crest)*rise
                let center=(bottom+high)*0.5
                let power:Float=0.446+0.541*t
                let u=(cos(a)<0 ? -1:1)*pow(abs(cos(a)),power)
                let v=(sin(a)<0 ? -1:1)*pow(abs(sin(a)),power)
                let alpha=smooth(t*(fastest ? 4.8:6))
                let delta:Float=sin(a)
                let start=side(clamp(cos(a)/0.6,-1,1),clamp(0.5+delta*0.625,0,1),0)
                let lx=mixF(start.x,u*width,alpha)
                let ly=mixF(start.y,center+v*(high-bottom)*0.5*sqrt(max(0.00001,1-pow(t,16))),alpha)
                return V3(lx,ly,end+t*length)
            }
            let sweep=detail ? 44:middle ? 26:medium ? 14:6
            skin(count,sweep,AutoFinish.ceramic){s,t in nose(s*Float.pi*2,1-(1-t)*(1-t))}
            if middle {bulletEquipment(nose,quick:quick)}
            if medium {
                // Cover the truck up to the inspection cutout. The lower
                // lip rises with the aerodynamic fairing near the coupler.
                for sign:Float in [-1,1] {
                    let offset:Float=sign>0 ? 0:.pi
                    func skirt(_ u:Float,_ v:Float)->V3 {
                        let f=u*0.927
                        let a=nose(offset-sign*(0.498+u*0.31),f)
                        let d=smooth((u-0.53)/0.46)
                        let bottom=0.285+0.39*d
                        return V3(a.x*(1.007-0.091*v),mixF(a.y,bottom,v),a.z-0.12*v)
                    }
                    skin(19,3,AutoFinish.ceramic){u,v in skirt(u,v*0.77)}
                    skin(19,2,AutoFinish.alloy){u,v in skirt(u,0.77+v*0.087)}
                    skin(19,2,AutoFinish.trim){u,v in skirt(u,0.857+v*0.143)}
                    if middle {
                        for i in 1...6 {
                            let f=Float(i)/8.2
                            tube(skirt(f,0.01),skirt(f,0.77),0.008,AutoFinish.band,sides:4)
                        }
                    }
                    let lip=skirt(1,1),upper=skirt(1,0)
                    let p=nose(offset-sign*1.35,0.993)
                    let q=V3(0,p.y-0.114,p.z-0.054)
                    quad(upper,p,q,lip,AutoFinish.alloy)
                }
            }
            // A limited, separately fitted optical screen leaves the roof
            // and nose silhouette intact even on a long, low high-speed cab.
            skin(max(6,count/2),max(3,sweep/2),AutoFinish.roofGlass){u,t in
                let q=bullet ? 0.035+t*0.353:0.386+0.601*t
                let phi=Float.pi*0.5+(u-0.5)*(bullet ? 2.631-0.735*t:3.413-0.127*t)
                let p=nose(phi,q)
                return p+V3(cos(phi)*0.024,sin(phi)*0.024,0.032)
            }
            if medium {
                for s:Float in [-1,1] {
                    let a:Float=s>0 ? 0:Float.pi
                    skin(12,1,AutoFinish.transitLine){u,v in
                        let p=nose(a+s*(-0.258+v*0.149),u*0.984)
                        return p+V3(s*0.019,0,0.022)
                    }
                    skin(7,2,AutoFinish.led){u,v in
                        let theta=a+s*(bullet ? (0.224+0.166*u+v*0.138):(-0.296+v*0.116))
                        let p=nose(theta,bullet ? (0.566+0.184*u):(0.736+0.228*u))
                        return p+V3(s*0.022,0.023,0.018)
                    }
                }
            }
        }
        if medium {
            if middle && cab {
                let base=V3(0,height+0.173,start+3.751)
                box(base,[1.317,0.159,1.842],AutoFinish.trim)
                let hinge=base+V3(0,0.694,0.852)
                let contact=base+V3(0,1.398,-0.45)
                for s:Float in [-1,1] {
                    let l=V3(s*0.442,0,0)
                    tube(base+l,hinge+l*0.71,0.046,AutoFinish.carbon)
                    tube(hinge+l*0.71,contact+l*0.823,0.038,AutoFinish.carbon)
                }
                tube(contact+[-0.941,0,-0.054],contact+[0.941,0,-0.054],0.036,AutoFinish.trim)
            }
            let bogies:[Float]=[start+2.38,half-model.forwardBogie]
            for z in bogies {
                box([0,0.616,z],[2.11,0.366,3.71],AutoFinish.trim)
                if middle {wheels(track:1.57,axles:[z-1.03,z+1.03],radius:0.413,tire:0.156,spokes:6)}
            }
            if middle {
                for z:Float in [-4.56,-0.12] where z-1.477>=start && z+1.477<end {
                    box([0,height+0.13,z],[1.82,0.261,2.94],AutoFinish.alloy)
                    box([0,height+0.27,z],[1.65,0.081,2.726],AutoFinish.grille)
                }
            }
        }
    }
}
extension CoachMesh {
    private mutating func freightWagon() {
        let h=model.long*0.5
        let w:Float=1.28
        box([0,0.871,0],[2.918,0.352,2*h-0.147],AutoFinish.trim)
        box([0,2.349,0],[w*2,2.627,2*h-0.626],AutoFinish.paint)
        if medium {
            for s:Float in [-1,1] {
                box([0,1.016,s*(h-0.156)],[2.835,0.193,0.282],AutoFinish.band)
                box([0,0.713,s*(h-2.712)],[2.188,0.411,4.297],AutoFinish.carbon)
                for k in 0..<3 {
                    box([w*s,2.348,(h-0.441)*Float(k-1)],[0.121,2.684,0.152],AutoFinish.alloy)
                }
                if middle {
                    for j in 0..<46 {
                        box([(w+0.015)*s,2.362,mixF(-h+0.714,h-0.712,Float(j)/45)],[0.042,2.398,0.088],AutoFinish.paint)
                    }
                    wheels(track:1.62,axles:[s*(h-3.79),s*(h-1.638)],radius:0.425,tire:0.154,spokes:6)
                }
            }
        }
    }
}
