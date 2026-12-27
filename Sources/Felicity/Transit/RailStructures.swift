import Foundation
import simd

extension Geometry {
    mutating func railStructures(_ city:City,_ net:Network){
        guard let rail=city.town.metro else{return}
        let stone=0xb4b2a9,grey=0x555c60,paint=0xe4b341
        func block(_ base:V3,_ axis:V2,_ w:Float,_ d:Float,_ h:Float,_ material:Int,_ cap:Int){
            let a=xyz(axis*w/2,0),b=xyz(perp(axis)*d/2,0),y=V3(0,h,0)
            let q=[base-a-b,base+a-b,base+a+b,base-a+b]
            for i in 0...3 {
                let u=q[i],v=q[(i+1)%4]
                quad(u,v,v+y,u+y,material)
            }
            quad(q[0]+y,q[1]+y,q[2]+y,q[3]+y,cap)
        }
        var degrees=[Int:Int]()
        for line in rail.tracks.values {degrees[line.a,default:0]+=1;degrees[line.b,default:0]+=1}
        for edge in rail.tracks.values.sorted(by:{$0.id<$1.id}){
            guard let a=rail.stations[edge.a],let b=rail.stations[edge.b] else{continue}
            if a.tier.underground && b.tier.underground{continue}
            var path=edge.path,chain=edge.stations
            let express=a.design == .highSpeedHall
            // The centre of a terminus is the train's stopping point. Build
            // the second half of the platform track, including its buffer.
            let n=express ? 20:12
            for first in [true,false] {
                let station=first ? a:b
                if station.border != nil || degrees[station.id] != 1 || station.tier.underground {continue}
                let origin=station.center
                let inward=first ? edge.path[1]:edge.path[edge.path.count-2]
                let dir=unit((origin-inward).plane)
                let extra=(1...n).map{Float($0)*6}
                let extensionRail=extra.map{origin+xyz(dir*$0,0)}
                if first {path.insert(contentsOf:extensionRail.reversed(),at:0);chain.insert(contentsOf:extra.reversed().map{-$0},at:0)}
                else{path+=extensionRail;chain+=extra.map{edge.distance+$0}}
                for side:Float in [-1,1] {
                    let q=origin+xyz(dir*(Float(n)*6-1.72)+perp(dir)*side*station.trackSide,0.16)
                    block(q,dir,0.59,2.09,0.9,grey,stone)
                    block(q+V3(0,0.89,0),dir,0.52,2.42,0.38,0xba3d2d,0xe6d2bc)
                }
            }
            var sinceSupport:Float=0,mast:Float=0
            var bore=path[0].y<floor.height(path[0].plane)-2.5
            for i in 1..<path.count{
                let x=path[i-1],y=path[i],m=(x+y)*0.5
                let g=floor.height(m.plane)
                let inside=m.y<g-2.5
                if inside != bore {
                    let t=unit((y-x).plane)*(inside ? 1:-1),across=perp(t)
                    let gate=x-xyz(t*2.4,0)
                    for side:Float in [-1,1] {
                        let jamb=gate+xyz(across*(side*5.33),-0.72)
                        block(jamb,t,6.8,1.25,8.6,0x858783,stone)
                        block(jamb-xyz(t*3.7,0),t,1.2,1.46,8.24,stone,0xc4c3bc)
                    }
                    block(gate+V3(0,7.14,0),t,8.2,12.3,1.14,0x92928f,stone)
                    bore=inside
                }
                if inside {continue}
                let normal=perp(unit((y-path[max(0,i-2)]).plane))
                let end=perp(unit((path[min(i+1,path.count-1)]-x).plane))
                let w=edge.spacing(at:chain[i-1],from:a,to:b)
                let nextWidth=edge.spacing(at:chain[i],from:a,to:b)
                let throat=express && min(chain[i],edge.distance-chain[i-1])<111
                func strip(_ u:Float,_ v:Float,_ h:Float,_ rgb:Int,to second:Float?=nil){
                    let t=second ?? h
                    let du=u+(u>0 ? 1:-1)*(nextWidth-w)
                    let dv=v+(v>0 ? 1:-1)*(nextWidth-w)
                    quad(x+xyz(normal*u,h),y+xyz(end*du,h),y+xyz(end*dv,t),x+xyz(normal*v,t),rgb)
                }
                strip(-w-2,w+2,0,express ? 0x92918c:0x858687)
                mast+=distance(x,y)
                for sign:Float in [-1,1]{
                    let r=(w+2)*sign
                    strip(r,r,-1.3,stone,to:throat ? 0.06:0.48)
                    if !throat {strip(r,r-sign*0.28,0.49,0xcaccc7)}
                    if express {
                        let v=w*sign
                        strip(v-1.22,v+1.22,0.038,0xb4b0a5)
                        strip(v-0.018,v+0.018,5.52,0x363832)
                        strip(v,v,5.51,0x4f4d48,to:5.57)
                        if !throat {
                            strip(v,v,6.23,0x404238,to:6.29)
                            if mast>=47.5 {
                                let axis=unit((y-x).plane)
                                let z=m.plane+perp(axis)*(sign*(w+1.72))
                                post(z,m.y+0.18,m.y+6.98,0.094,0x485051)
                                block(xyz(z-perp(axis)*sign*1.12,m.y+6.24),axis,0.14,2.4,0.116,grey,0x939590)
                                post(z-perp(axis)*sign*1.72,m.y+5.51,m.y+6.32,0.048,grey)
                            }
                        }
                    }
                    for j:Float in [-0.746,0.746]{
                        let k=w*sign+j
                        strip(k-0.075,k+0.075,0.15,0xb8bcbf)
                        strip(k,k,0.01,grey,to:0.15)
                    }
                }
                if mast>=47.5 {mast=0}
                if m.y>g+1.9 {
                    strip(-w-2,w+2,-1.29,0x6f7271)
                    sinceSupport+=distance(x,y)
                    if sinceSupport>24 && !net.occupied(m.plane,extra:3.2){
                        let t=unit((y-x).plane)
                        block(xyz(m.plane,g-0.5),t,2.4,3.6,m.y-g-1.9,0xb3aea4,grey)
                        block(m-V3(0,2.5,0),t,3,2*w+2,1.24,0x9d9b93,stone)
                        sinceSupport=0
                    }
                }else{
                    for direction:Float in [-1,1] {
                        let d=(w+2)*direction
                        strip(d,d+4*direction,-0.18,0x868373,to:min(-1.6,g-m.y-1))
                    }
                }
                if clipped{return}
            }
        }
        for site in rail.stations.values.sorted(by:{$0.id<$1.id}){
            let t=site.tangent,n=perp(t)
            let color=city.town.lines.first(where:{$0.route?.stops.contains(site.id)==true})?.paint ?? 0x1e7265
            if site.design == .highSpeedHall || !site.servesHouse {continue}
            for access in site.access where !site.design.modern {
                let base=xyz(access,city.land.h(access))
                // Route paint is instance-specific. Share the rest of the shell.
                block(base+xyz(t*3.97,3.36),t,0.19,3.62,0.124,color,color)
            }
            if site.tier.underground {continue}
            let center=site.center
            let island=site.design != .sidePlatforms
            let sides:[Float]=island ? [0]:[-1,1]
            for side in sides {
                let base=center+xyz(n*side*6.2,0.15)
                let width:Float=island ? 7.12:4.1
                block(base,t,132,width,1.02,grey,0xc8bda9)
                for sign:Float in [-1,1]{
                    block(base+xyz(n*sign*(width/2-0.43),1.03),t,131.6,0.22,0.02,paint,paint)
                }
                for j in -5...5{
                    let p=base.plane+t*Float(j*11)
                    post(p,base.y+1,base.y+5,0.17,grey)
                    lamps.append(xyz(p,base.y+4.76))
                    block(xyz(p+n*0.54,base.y+1.22),t,2.6,0.48,0.32,0x6e5241,0x917259)
                }
                // Shallow butterfly canopies drain towards the central spine.
                block(base+V3(0,4.88,0),t,116,0.56,0.23,grey,grey)
                for sign:Float in [-1,1] {
                    let delta=xyz(t*58,0)
                    let eave=base+xyz(n*sign*(width/2+0.26),5.64)
                    let ridge=base+xyz(n*sign*0.19,5.05)
                    let lip=V3(0,0.18,0)
                    quad(ridge-delta,ridge+delta,eave+delta,eave-delta,0xd4d9d9)
                    quad(ridge-delta-lip,eave-delta-lip,eave+delta-lip,ridge+delta-lip,0xb09b7c)
                    quad(eave-delta,eave+delta,eave+delta-lip,eave-delta-lip,color)
                    for j in -5...5 {
                        let p=xyz(t*Float(j*11),0)
                        let knee=ridge+p-V3(0,1.18,0)
                        let tip=lerp(ridge,eave,0.76)+p-lip
                        let v=V3(0,0.18,0)
                        quad(knee,tip,tip-v,knee-v,0xdfe1dd)
                    }
                }
            }
        }
        for yard in rail.yards.values.sorted(by:{$0.id<$1.id}){
            if let platform=rail.stations[yard.platform],!platform.tier.underground {
                let axis=platform.tangent
                block(yard.yard,axis,66,Float(yard.tracks)*5.4,7.7,0x879698,0x788184)
                for i in 0..<yard.tracks {
                    let p=yard.yard+xyz(axis*33.1+perp(axis)*Float(2*i+1-yard.tracks)*2.7,0)
                    block(p,axis,0.1,4,5.9,0x303d43,0xd2a252)
                }
            }
        }
    }
}
