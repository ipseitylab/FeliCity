import simd
import Foundation

struct VehicleBelt {
    let y,w,a,b,r:Float
    init(_ y:Float,_ width:Float,_ a:Float,_ b:Float,_ r:Float){
        self.y=y;self.w=width;self.a=a;self.b=b;self.r=min(width,r,(b-a)*0.498)
    }
    func point(_ side:Int,_ f:Float)->V3 {
        let u=Float(side)*Float.pi/2+f*Float.pi/2
        let x:Float=side==0 || side==3 ? w-r:r-w
        let z:Float=side<2 ? b-r:a+r
        return V3(x+cos(u)*r,y,z+sin(u)*r)
    }
    func end(_ side:Int,_ t:Float,bulge:Float)->V3 {
        let a=point(side,1),b=point((side+1)%4,0)
        let n:V3
        switch side {
        case 0:n=V3(0,0,1)
        case 1:n=V3(-1,0,0)
        case 2:n=V3(0,0,-1)
        default:n=V3(1,0,0)
        }
        return lerp(a,b,t)+n*(4*bulge*t*(1-t))
    }
}

extension CoachMesh {
    private mutating func belts(_ rows:[VehicleBelt],_ mats:[Int],cap:Int,steps:Int?=nil,cab:Bool=false){
        let count=steps ?? [10,4,2,1][lod]
        for i in 1..<rows.count {
            let p=rows[i-1],q=rows[i]
            let mat=mats[min(i-1,mats.count-1)]
            for k in 0..<4 {
                let a=p.point(k,1),b=q.point(k,1)
                let c=p.point((k+1)%4,0),d=q.point((k+1)%4,0)
                if cab && middle && k==0 {
                    let low:Float=i==1 ? 0.005:i==2 ? 0.018:i==3 ? 0.042:0.057
                    let high:Float=i==1 ? 0.018:i==2 ? 0.042:i==3 ? 0.057:i==rows.count-1 ? 0:0.057
                    let code=mat==AutoFinish.glass ? AutoFinish.windscreen:mat
                    skin(detail ? 18:8,2,code){u,v in
                        lerp(q.end(k,v,bulge:high),p.end(k,v,bulge:low),u)
                    }
                }else{quad(a,b,d,c,mat)}
                if middle {
                    skin(count,1,mat){u,v in lerp(p.point(k,u),q.point(k,u),v)}
                }else{for j in 0..<count {
                    let u=Float(j)/Float(count),v=Float(j+1)/Float(count)
                    quad(p.point(k,u),q.point(k,u),q.point(k,v),p.point(k,v),mat)
                }}
            }
        }
        let end=rows.last!
        for i in 0..<4 {
            let center=V3(0,end.y,(end.a+end.b)*0.5)
            tri(center,end.point((i+1)%4,0),end.point(i,1),cap)
            for j in 0..<count {
                tri(center,end.point(i,Float(j+1)/Float(count)),end.point(i,Float(j)/Float(count)),cap)
            }
        }
    }
    /// The health emblem is a six-spoked star. Postal doors have an envelope
    /// stamped over the two-tone panel, independent of the base chassis.
    mutating func missionMark(_ center:V3,r:Float,side:Float){
        if !medium { return }
        let old=joint
        joint = -5
        let dx=V3(side*0.0012,0,0)
        let up=V3(0,r,0),along=V3(0,0,r)
        for k in 0..<3 {
            let a=Float(k)*Float.pi/3
            let u=cos(a)*up+sin(a)*along,v=(cos(a)*along-sin(a)*up)*0.224
            let q=center+dx*Float(k)
            quad(q+u+v,q+u-v,q-u-v,q-u+v,AutoFinish.secondary)
        }
        if middle {
            tube(center+dx*4+0.65*up,center+dx*4-0.65*up,r*0.074,AutoFinish.emblem,sides:5)
        }
        joint = -6
        let h=up*0.578
        quad(center-h-along,center+h-along,center+h+along,center-h+along,AutoFinish.band)
        let pt=center+dx
        edge([pt+h*0.87-along*0.94,pt-h*0.26,pt+h*0.87+along*0.94],r*0.063,AutoFinish.secondary)
        joint=old
    }

    mutating func commercial(){
        let mat=AutoFinish.paint,dark=AutoFinish.trim,silver=AutoFinish.alloy
        let engine=model == .fireTender || model == .rescueRig || model == .ladderTruck
        let large=model.group == .largeTrucks || engine
        let trailer=model == .tractorTrailer
        let boxy=large || model == .ambulance || model == .stepVan
        let compact=model == .compactVan
        let ambulance=model == .ambulance || model == .emergencyVan
        let h=model.long*0.5
        let x:Float=large ? 1.22:boxy ? 1.062:compact ? 0.892:0.993
        let k:Float=large ? 0.499:boxy ? 0.387:0.351
        let low:Float=large ? 0.341:0.223
        let waist:Float=large ? 1.742:compact ? 1.02:1.214
        let height:Float=large ? (trailer ? 3.556:3.042):compact ? 1.918:boxy ? 2.509:2.413
        let roof:Float=engine ? 3.103:large ? 3.986:boxy ? 2.811:height
        let cab:Float=large ? (engine ? 3.16:2.552):compact ? 1.795:2.244
        let split=h-cab
        let nose:Float=large ? 0.202:compact ? 0.928:0.746
        let cowl=large ? h-0.138:h-nose*0.477
        let rear=boxy ? split:-h
        let rearAxle = -h+(large ? 1.677:0.911)
        let axles=model.commercialAxles
        let upper=height-(large ? 0.32:0.217)
        let band:Float=large ? 0.077:0.041
        let w=x-(boxy ? 0.033:0)
        let r:Float=large ? 0.263:0.235
        let frameY=k*1.49
        if trailer {
            // The prime mover carries its own tandem and fifth wheel.
            // Keep the semitrailer floor rigid above it through the turn.
            joint=16
            box([0,frameY-0.13,4.49],[x*1.41,frameY-0.071,5.84],dark)
            box([0,0.985,3.421],[1.16,0.166,0.94],0x313235)
            if medium {
                for side:Float in [-1,1] {
                    box([side*0.762,0.65,4.797],[0.587,0.626,0.762],0x969b9a)
                    box([side*0.783,0.845,1.806],[0.667,0.085,0.394],silver)
                }
            }
            joint=17
            box([0,0.731,-3.4],[x*1.41,0.67,8.46],dark)
            box([0,1.035,2.776],[1.788,0.101,4.239],0x636669)
            joint=0
        }else{
            box([0,frameY-0.13,0],[x*1.41,frameY-0.071,h*1.94],dark)
        }
        if large {
            if medium {
                for s:Float in [-1,1] {
                    let edge=s*(x-0.193)
                    let p=V3(edge,0.633,-h+0.148)
                    box(p,[0.408,0.581,0.367],dark)
                    box(p+[0,0.173,-0.186],[0.348,0.178,0.054],AutoFinish.lens)
                    let a=rearAxle+(trailer ? 3.108:engine ? 0.793:2.18)
                    let b=split-(trailer ? 3.88:0.21)
                    if b>a {
                        for y:Float in [0.634,0.892] {
                            box([edge+s*0.127,y,(a+b)/2],[0.078,0.094,b-a],silver)
                        }
                        for z in [a,b] {
                            box([edge,0.822,z],[0.24,0.364,0.093],dark)
                        }
                        box([edge*0.86,0.733,(a+b)/2],[0.497,0.496,(b-a)*0.79],0x535555)
                    }
                }
                box([0,0.471,-h+0.123],[2.358,0.187,0.263],silver)
            }
        }
        if medium {
            belts([VehicleBelt(low,w-0.047,rear+0.051,h-0.04,r),
                   VehicleBelt(low+0.11,w,rear,h,r),VehicleBelt(waist-0.22,w,rear,h-0.081,r),
                   VehicleBelt(waist,w,rear,cowl,r),VehicleBelt(upper,w-band,rear+0.074,h-nose,r+0.021),
                   VehicleBelt(height-0.081,w-band-0.061,rear+0.08,h-nose-0.127,r+0.041),
                   VehicleBelt(height,w-band-0.139,rear+0.156,h-nose-0.244,r+0.092)],
                  [dark,mat,mat,AutoFinish.glass,mat,mat],cap:mat,cab:true)
        } else {
            box([0,(low+waist)/2,(rear+h)*0.5],[w*2,waist-low,h-rear],mat)
            box([0,(waist+height)/2,(rear+h-nose)*0.5],[w*1.915,height-waist,h-rear-nose],AutoFinish.roofGlass,roof:mat)
        }
        let loadNose=split-(trailer ? 0.429:boxy ? 0.076:0.02)
        let loadEnd = -h+0.043,load=(loadNose+loadEnd)*0.5,d=loadNose-loadEnd
        let base:Float=large ? 1.087:0.449
        if boxy {
            if medium {
                belts([VehicleBelt(base,x-0.021,loadEnd,loadNose,0.071),VehicleBelt(roof-0.13,x,loadEnd,loadNose,0.139),
                       VehicleBelt(roof,x-0.111,loadEnd+0.091,loadNose-0.093,0.129)],
                      [mat,mat],cap:trailer ? 0xd8dad9:mat,steps:middle ? 4:2)
            }else {box([0,(base+roof)*0.5,load],[x*2,roof-base,d],mat)}
            if large && !engine && medium {
                let pitch=h-nose-0.428
                func fairing(_ u:Float,_ t:Float)->V3 {
                    let ridge=1-pow(abs(u*2-1),4)
                    let lift=mixF(roof-0.275,height-0.041,smooth(t))
                    let value=mixF(split+0.066,pitch,t)
                    return V3((u-0.5)*w*(1.775-t*0.447),lift+ridge*0.19,value)
                }
                skin(13,8,mat){u,t in fairing(u,t)}
                for side:Float in [0,1] {
                    skin(8,3,mat){u,v in
                        let a=fairing(side,u)
                        return lerp(a,V3(a.x*(1.086-0.021*u),height-0.19,a.z),v)
                    }
                }
            }
        }else{
            // A solid, stamped sliding door blanks the rear side glazing.
            for s:Float in [-1,1] {
                quad([s*(x+0.007),waist,loadEnd+0.091],[s*(x+0.007),waist,loadNose+0.064],
                     [s*(x-band+0.013),upper,loadNose+0.064],[s*(x-band+0.013),upper,loadEnd+0.092],mat)
            }
        }
        for s:Float in [-1,1] {
            let tx=s*(x+0.008)
            let z0=split+0.19,z1=h-nose
            if medium {
                for z in [z0,z1] {
                    let end=z==z1 ? cowl-0.12:z
                    let high=z==z1 ? z-0.169:z
                    tube([s*(w+0.008),waist,end],[s*(w-band+0.006),upper,high],0.052,mat,sides:4)
                }
                if middle {
                    let mirror=V3(s*(x+0.225),waist+0.168,cowl-0.22)
                    tube([s*w,waist+0.064,cowl-0.329],mirror,0.039,dark)
                    bead(mirror,[0.114,large ? 0.275:0.163,0.123],dark,steps:8)
                    box(mirror+V3(0,0,-0.112),[0.142,large ? 0.38:0.205,0.016],silver)
                    box([s*(w+0.026),waist-0.14,split+0.381],[0.039,0.052,0.204],dark)
                    box([tx,waist-0.13,split-0.347],[0.044,0.041,0.225],silver)
                    box([s*(w+0.01),waist*0.594+0.217,z0],[0.018,waist-0.56,0.014],AutoFinish.seam)
                }
            }
            let old=joint
            joint = -3
            let p=V3(tx,base+(roof-base)*0.31,load)
            box(p,[0.038,0.254,d-0.186],AutoFinish.band)
            if medium {
                box(p+V3(0,-0.204,0),[0.043,0.061,d-0.193],AutoFinish.secondary)
                let bh=large ? waist-0.461:waist-0.126
                box([s*(w+0.014),bh,split+cab*0.427],[0.031,0.169,cab*0.711],AutoFinish.band)
                if !engine {
                    let r=min(0.603,d*0.179,(roof-base)*0.167)
                    let y=base+(roof-base)*0.665
                    let reach:Float=boxy ? x+0.004:x-0.008
                    missionMark([s*reach,y,load+s*d*0.208],r:r,side:s)
                    if middle {
                        let place=V3(s*(reach+0.007),y+0.048,load-s*d*0.136)
                        let w=min(d*0.417,r*4.4)
                        agency(place,side:s,length:w,height:w*0.173)
                        agency(place-V3(0,w*0.143,0),side:s,length:w*0.482,height:w*0.084,mat:AutoFinish.serviceCode)
                    }
                }
            }
            joint=old
            if medium {
                if engine {
                    agency([s*(x+0.043),1.138,split+1.142],side:s,length:1.215,height:0.22)
                    let count=max(2,Int(d/1.35))
                    let gap=(d-0.27)/Float(count)
                    for i in 0..<count {
                        let z=loadEnd+0.148+gap*(Float(i)+0.5)
                        box([tx,2.032,z],[0.052,1.617,gap-0.104],silver)
                        if middle {
                            box([tx+s*0.025,2.04,z],[0.022,1.463,gap-0.183],AutoFinish.satin)
                            if detail {
                                for row in 0...19 {
                                    let p=V3(tx+s*0.038,1.316+Float(row)*0.074,z)
                                    box(p,[0.014,0.009,gap-0.196],0x73787d)
                                }
                            }
                            box([tx+s*0.047,1.49,z],[0.021,0.085,gap-0.192],AutoFinish.band)
                            box([tx+s*0.046,1.383,z],[0.024,0.109,0.391],AutoFinish.trim)
                            box([tx+s*0.059,1.377,z],[0.062,0.073,0.314],AutoFinish.chrome)
                        }
                    }
                }else if large {
                    for y in [base+0.06,roof-0.16] {
                        box([tx,y,load],[0.051,0.085,d-0.118],silver)
                    }
                    if detail {
                        for i in 1...Int(d/0.371) {
                            let z=loadEnd+Float(i)*0.366
                            box([s*(x-0.006),base+(roof-base)*0.5,z],[0.019,roof-base-0.246,0.03],mat)
                        }
                    }
                }else if ambulance {
                    box([tx,roof-0.241,load],[0.057,0.096,d-0.223],AutoFinish.band)
                    for sign:Float in [-1,1] {
                        box([tx,roof-0.248,load+sign*d*0.357],[0.116,0.121,0.293],AutoFinish.beacon)
                    }
                }
                if middle {
                    let y=(base+roof-0.16)*0.5
                    let h1=roof-base-0.211
                    box([s*x*0.482,y,-h+0.032],[x*0.908,h1,0.055],mat)
                    box([s*0.11,y,-h-0.004],[0.033,h1*0.87,0.05],large ? silver:dark)
                    if ambulance {box([s*x*0.478,y+h1*0.166,-h],[x*0.61,h1*0.342,0.033],AutoFinish.glass)}
                    if detail {
                        for fy:Float in [-0.4,0,0.4] {
                            box([s*x*0.878,y+h1*fy,-h-0.01],[0.157,0.045,0.048],silver)
                        }
                    }
                }
                if !middle {
                box([s*w*0.68,low+0.344,h-0.024],[w*0.388,0.12,0.089],AutoFinish.lens)
                box([s*w*0.689,low+0.361,h+0.022],[w*0.368,0.045,0.054],AutoFinish.led)
                box([s*w*0.815,low+0.264,h+0.019],[0.051,0.182,0.039],AutoFinish.led)
                }
                box([s*(x-0.092),base+0.335,-h+0.011],[0.111,0.472,0.065],AutoFinish.tail)
                if large {box([s*(x-0.193),0.804,-h-0.074],[0.264,0.102,0.072],AutoFinish.tail)}
            }
        }
        if medium {
            if !middle {box([0,low+0.35,h-0.019],[w*0.879,0.326,0.078],model == .voltTruck ? dark:AutoFinish.grille)}
            if middle {
                let z=h-nose
                for s:Float in [-1,1] {
                    let from=V3(s*(w-0.246),waist+0.019,cowl+0.019)
                    let to=V3(s*(w-0.273),upper-0.008,z+0.007)
                    tube(from,to,0.028,dark,sides:6)
                    let y1=waist-0.008
                    let loc=V3(s*w*0.428,y1,cowl+0.025)
                    let target=loc+V3(-0.153,0.129,-0.132*(cowl-z))
                    tube(loc,target,0.011,dark,sides:5)
                    tube(target+[0.279,0.024,-0.021],target+[-0.249,-0.018,0.018],0.011,dark,sides:5)
                    if large {
                        box([s*w*0.823,0.941,h-0.053],[0.201,0.207,0.091],AutoFinish.lens)
                        box([s*w*0.821,0.918,h+0.008],[0.094,0.114,0.043],AutoFinish.led)
                    }
                    for axle in axles {
                        if trailer {joint=axle>0 ? 16:17}
                        wheelSkirt(x*s,axle,k)
                        if detail && large {
                            box([s*(x-0.17),0.529,axle-k-0.061],[0.373,0.59,0.042],dark)
                        }
                        if trailer {joint=0}
                    }
                }
                box([0,waist-0.033,cowl-0.011],[w*1.53,0.084,0.079],dark)
                utilityFront(w:w,r:r,low:low,waist:waist,cowl:cowl,h:h,large:large)
                serviceBody(load:load,roof:roof,width:x,base:base,span:d,half:h,large:large,engine:engine,medic:ambulance,boxy:boxy)
                let pos=h-0.019
                if large && model != .voltTruck {
                    box([0,waist-0.498,pos],[w*1.41,0.558,0.099],model == .voltTruck ? dark:AutoFinish.grille)
                    for i in 0..<4 {
                        box([0,waist-0.674+Float(i)*0.127,pos+0.057],[w*1.407,0.028,0.038],silver)
                    }
                }
            }
            box([0,low+0.093,-h+0.017],[x*1.924,0.154,0.128],dark)
            if middle {
                numberPlate(h+0.026,low+0.183,1);numberPlate(-h-0.063,low+0.127,-1)
                if model == .rescueRig {
                    for side:Float in [-1,1] {
                        tube([side*0.381,roof+0.148,-h+0.188],[side*0.381,roof+0.148,h-0.473],0.055,silver)
                    }
                    for i in 1..<Int(model.long/0.32) {
                        let z = -h+Float(i)*0.311
                        box([0,roof+0.153,z],[0.774,0.046,0.073],silver)
                    }
                }
            }
            if ambulance || engine {lightBar(center:[0,height+0.051,h-nose-0.45],width:1.45)}
        }
        if model == .ladderTruck || model == .fireTender {fireBody(h)}
        wheels(track:2*x-0.1,axles:axles,radius:k,tire:large ? 0.328:0.247,spokes:large ? 9:6)
    }
}
extension CoachMesh {
    /// Lights and intake trim are placed on the folded nose instead of floating
    /// ahead of the quarter-panel radius. All values are local metres.
    fileprivate mutating func utilityFront(w:Float,r:Float,low:Float,waist:Float,cowl:Float,h:Float,large:Bool){
        let a=low+0.11,b=waist-0.22
        let outer=w-r
        func fascia(_ x:Float,_ y:Float,_ extra:Float)->V3 {
            let t=clamp((y-a)/(b-a),0,1)
            let deep=mixF(h,h-0.081,t)
            let bend=mixF(0.018,0.042,t)
            let contour=abs(x)
            let radius=max(0,contour-outer)
            let corner=r-sqrt(max(0,r*r-radius*radius))
            let bulge=bend*max(0,1-x*x/(outer*outer))
            return V3(x,y,deep+bulge+extra-corner)
        }
        let lamp:Float=large ? low+0.409:min(waist-0.361,low+0.492)
        let grd:Float=large ? 0.479:0.41
        for sign:Float in [-1,1] {
            func panel(_ u:Float,_ v:Float,_ coating:Float)->V3{
                let x=w*sign*mixF(0.466,0.936,u)
                let mid=lamp+0.054*u*u
                let size:Float=large ? 0.169:0.139
                return fascia(x,mid+(v-0.5)*size*(1-u*0.194),coating)
            }
            skin(12,3,AutoFinish.lens){u,v in panel(u,v,0.018)}
            skin(12,1,AutoFinish.led){u,v in panel(u,0.737+v*0.151,0.027)}
            skin(2,1,AutoFinish.amber){u,v in panel(0.804+u*0.171,0.261+v*0.312,0.026)}
            skin(10,1,AutoFinish.chrome){u,v in panel(u,0.169+v*0.097,0.023)}
            if detail {
                for i in 0..<3 {
                    let a=panel(0.164+Float(i)*0.199,0.444,0.026)
                    haloLens(a,sign:1,size:large ? 0.037:0.027,lit:i==1)
                }
                for i in 0..<7 {
                    let x=0.746+Float(i)*0.031
                    skin(1,1,AutoFinish.satin){u,v in panel(x+u*0.012,0.219+v*0.444,0.029)}
                }
            }
            skin(9,2,AutoFinish.trim){u,v in
                let x=w*sign*(0.569+u*0.267-0.042*(1-v))
                return fascia(x,a+0.015+v*0.159+0.047*u,0.011)
            }
            skin(8,1,AutoFinish.led){u,v in
                let x=w*sign*(0.572+u*0.193)
                return fascia(x,a+0.112+v*0.026+0.027*u,0.018)
            }
            if !large {
                skin(9,1,AutoFinish.satin){u,v in
                    let y=mixF(waist-0.187,waist-0.047,u)
                    let z=mixF(h-0.081,cowl,(y-b)/0.22)
                    return V3((0.626+(1-u)*0.092+0.018*v)*sign*w,y,z+0.021)
                }
            }
        }
        let opening=min(b-0.083,low+(large ? 0.534:0.427))
        skin(12,4,AutoFinish.grille){u,v in
            let x=(u*2-1)*w*grd*(1+(1-v)*0.142)
            return fascia(x,mixF(a,opening,v),0.019)
        }
        for i in 0..<(detail ? 4:2) {
            let f=Float(i)/Float(detail ? 4:2)
            skin(10,1,AutoFinish.satin){u,v in
                fascia((u*2-1)*w*grd,mixF(a+0.011,opening,f)+v*0.009,0.023)
            }
        }
        let strip:Float=large ? 0.097:0.068
        skin(17,1,AutoFinish.blackGlass){u,v in
            fascia((u*2-1)*w*0.465,lamp+v*strip,0.017)
        }
        skin(16,1,AutoFinish.led){u,v in
            fascia((u*2-1)*w*0.468,lamp+0.031+v*0.016,0.022)
        }
        let mark=fascia(0,lamp+0.036,0.034)
        for s:Float in [-1,1] {
            let x=mark+V3(s*0.066,-0.029,0.005)
            tube(x,mark+V3(0,0.031,0),0.012,AutoFinish.chrome,sides:5)
        }
    }
}
extension CoachMesh {
    fileprivate mutating func serviceBody(load:Float,roof:Float,width x:Float,base:Float,span d:Float,half h:Float,
                                          large:Bool,engine:Bool,medic:Bool,boxy:Bool){
        let dark=AutoFinish.trim,metal=AutoFinish.satin
        let red=AutoFinish.tail,orange=AutoFinish.amber
        let low=base+0.033,mid=roof-base
        let start=load-d/2,end=load+d/2
        for s:Float in [-1,1] {
            let trim=V3(s*(x+0.007),0,0)
            box(trim+[0,low,load],[0.071,0.073,d-0.194],dark)
            if boxy {
                for z in [start+0.136,end-0.136] {
                    box(trim+[0,base+0.5*mid,z],[0.037,mid-0.253,0.038],metal)
                }
            }
            if medic && !engine {
                let position=trim+[0,low+0.244,end-0.631]
                let pitch=(d-0.91)/5
                box(position,[0.025,0.351,0.779],metal)
                box(position+[s*0.014,0,0],[0.025,0.317,0.744],AutoFinish.paint)
                box(position+[s*0.032,0.078,0],[0.021,0.044,0.12],dark)
                box([s*(x+0.066),low-0.112,end-0.594],[0.241,0.049,0.966],metal)
                for j in 0..<6 {
                    let z=start+0.451+pitch*Float(j)
                    box(trim+[s*0.014,roof-0.093,z],[0.031,0.056,0.124],orange)
                }
                if detail {
                    for j in 0..<6 {
                        box(trim+[s*0.041,low+0.064+Float(j)*0.021,end-0.372],[0.026,0.011,0.132],dark)
                    }
                }
            }
            let outer:Float=s*x
            let rear=V3(outer*0.897,low+0.341,-h-0.009)
            box(rear,[0.122,0.528,0.046],AutoFinish.lens)
            for k in 0..<4 {
                let y=Float(k)*0.118-0.175
                let color=k==2 ? orange:k==1 ? AutoFinish.led:red
                box(rear+[0,y,-0.019],[0.082,0.085,0.016],color)
            }
            if boxy || medic {
                box([s*x*0.732,roof-0.166,-h-0.018],[0.307,0.079,0.038],medic ? AutoFinish.beacon:red)
                box([s*x*0.579,roof-0.166,-h-0.019],[0.072,0.058,0.038],AutoFinish.led)
            }
            if !detail {continue}
            if large {
                let n=Int(max(3,d/0.511))
                let unit=(d-0.55)/Float(n)
                for j in 0..<n {
                    let z=start+0.275+(Float(j)+0.5)*unit
                    box([s*(x+0.041),base+0.147,z],[0.019,0.073,unit*0.927],j%2==0 ? AutoFinish.reflector:0x9b301a)
                }
            }else{
                let top=trim+[0,roof-0.155,load]
                if !boxy {
                    box(top+[-s*0.124,-0.218,0],[0.056,0.039,d-0.19],dark)
                    for z in [start+0.188,end-0.241] {
                        let lower=V3(outer+0.01*s,base+0.061,z)
                        let hinge=V3(outer+0.01*s,roof-0.737,z)
                        let upper=V3(outer-0.024*s,roof-0.355,z+0.051)
                        edge([lower,hinge,upper],0.009,AutoFinish.seam)
                    }
                }
                for z in [start+0.264,end-0.343] {
                    box([s*(x+0.029),base+0.06,z],[0.022,0.05,0.096],orange)
                }
            }
        }
        if medic {
            let volume=V3(0,roof+0.071,load-0.192)
            let mass:Float=boxy ? 0.938:0.723
            box(volume,[mass,0.141,0.802],AutoFinish.satin,roof:0xb8c0bf)
            box(volume+[0,0.093,0],[mass*0.927,0.058,0.723],AutoFinish.paint)
            if detail {
                let p=volume+[0,0.131,0]
                tube(p-[0,0.012,0],p,0.256,AutoFinish.trim,sides:24,cap:true)
                for i in -5...5 {
                    let x=Float(i)*0.044
                    let size=sqrt(0.073-x*x)
                    box(p+[x,0.006,0],[0.006,0.008,size*2],metal)
                }
                for s:Float in [-1,1] {
                    box([0.772*x*s,roof+0.02,load],[0.048,0.062,d-0.264],AutoFinish.alloy)
                    box([s*0.529,roof+0.048,start+0.218],[0.215,0.057,0.107],AutoFinish.beacon)
                }
            }
        }
        let bottom=large ? base-0.101:base-0.113
        box([0,bottom,-h-0.051],[x*1.492,0.066,0.231],dark)
        box([0,bottom+0.043,-h-0.063],[x*1.448,0.034,0.193],metal)
        if detail {
            for s:Float in [-1,1]{
                let center=V3(x*s*0.497,base+mid*0.423,-h-0.051)
                box(center,[0.21,0.071,0.037],metal)
                box(center-[0,0,0.021],[0.163,0.039,0.027],dark)
                let cam=V3(s*0.33,roof-0.159,-h-0.012)
                box(cam,[0.086,0.038,0.066],AutoFinish.led)
            }
            bead([0,roof-0.161,-h-0.03],[0.054,0.038,0.033],AutoFinish.blackGlass,steps:8)
        }
    }
}
