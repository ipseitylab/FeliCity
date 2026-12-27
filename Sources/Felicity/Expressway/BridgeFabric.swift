import Foundation
import simd

extension Geometry {
    // Lateral faces, caps and tapered skins only. Rotation is measured in
    // the local deck frame, including when the surveyed route is reversed.
    mutating func civilBeam(_ a:V3,_ b:V3,_ width:Float,_ height:Float,_ color:Int,
                           axis:V2?=nil,end:V2?=nil,cap:Bool=true,topColor:Int?=nil) {
        let v=b-a
        if length_squared(v)<0.0000001 {return}
        let direction=normalize(v)
        let guide=axis ?? (length_squared(v.plane)>0.0001 ? perp(unit(v.plane)):V2(1,0))
        let raw=xyz(guide,0)
        var normal=cross(direction,raw)
        if length_squared(normal)<0.0001 {normal=cross(direction,V3(0,1,0))}
        let h=normalize(normal)
        let x=normalize(cross(h,direction))
        let u=x*(width/2),w=h*(height/2)
        let t=x*((end?.x ?? width)/2),s=h*((end?.y ?? height)/2)
        let p=a-u-w,q=a+u-w,r=a+u+w,l=a-u+w
        let m=b-t-s,n=b+t-s,o=b+t+s,k=b-t+s
        quad(p,q,n,m,topColor ?? color)
        quad(q,r,o,n,color)
        quad(r,l,k,o,color)
        quad(l,p,m,k,color)
        if cap {quad(p,l,r,q,color);quad(m,n,o,k,topColor ?? color)}
    }
    mutating func civilCable(_ a:V3,_ b:V3,_ radius:Float,_ color:Int,sides:Int=6,end:Float?=nil) {
        if length_squared(b-a)<0.00001 {return}
        let v=normalize(b-a)
        let u=normalize(cross(v,abs(v.y)>0.9 ? V3(0,0,1):V3(0,1,0)))
        let w=cross(v,u)
        var n=u
        let other=end ?? radius
        for j in 1...sides {
            let q=2*Float.pi*Float(j)/Float(sides),m=u*cos(q)+w*sin(q)
            quad(a+n*radius,a+m*radius,b+m*other,b+n*other,color);n=m
        }
    }
    mutating func fixedFabric(_ main:FairwaySpan,section:Section,rail:Chainage) {
        let begin=rail.stations[main.from],finish=rail.stations[main.to]
        let width=section.half,height=main.form.soffit
        let gray=0xa3a6a2,bright=0xd4d7d2,steel=0x57636a,shadow=0x434b4f
        let widthOfCap=main.support
        let side=width+widthOfCap*0.62
        let xLength=finish-begin
        let stay=main.form == .fanStayed
        let arch=main.form == .tiedArch
        let color=arch ? 0xa84531:stay ? 0xe1e3dd:0x9c4035
        // Stay systems use a portal with enough clear width at the deck.
        let h=clamp(xLength*(arch ? 0.19:stay ? 0.217:0.141),16,295)
        func p(_ s:Float,_ z:Float,_ y:Float)->V3 {rail.point(s)+xyz(rail.normal(s)*z,y)}
        let radius=max(0.06,min(0.164,xLength*0.0003))
        let factor=clamp(widthOfCap*0.146,0.5,1.65)
        for i in (main.from+1)...main.to {
            let a=rail.stations[i-1],b=rail.stations[i]
            for sign:Float in [-1,1] {
                let left=sign*(width-0.4),right=sign*(width*0.6)
                quad(p(a,left,-0.84),p(a,right,-height),p(b,right,-height),p(b,left,-0.84),steel)
                let z=sign*(width-0.12)
                quad(p(a,z,-0.48),p(b,z,-0.48),p(b,z,-0.72),p(a,z,-0.72),arch ? color:bright)
            }
            let inner=width*0.6
            quad(p(a,-inner,-height),p(a,inner,-height),p(b,inner,-height),p(b,-inner,-height),shadow)
        }
        for s in [begin,finish] {
            let along=rail.tangent(s),across=perp(along)
            let capWidth=widthOfCap*1.56
            let footing=rail.point(s).y-main.stage
            // A single battered, water-stained caisson on each side of the
            // carriageway. Its full footprint also participates in navigation.
            for sign:Float in [-1,1] {
                let z=side*sign
                let base=p(s,z,0)
                let water=xyz(base.plane,main.stage)
                let floorY=min(floor.height(base.plane)-2.5,main.stage-2.0)
                let low=xyz(base.plane,floorY)
                let cap=base-[0,height+1,0]
                civilBeam(low,water+[0,1.03,0],capWidth*1.32,capWidth*1.65,0x69716e,axis:across)
                civilBeam(water+[0,1.02,0],water+[0,2.15,0],capWidth*1.39,capWidth*1.7,gray,axis:across)
                if footing>height+2.98 {
                    civilBeam(water+[0,2.14,0],cap,capWidth*1.07,capWidth*1.28,gray,axis:across,end:V2(capWidth*0.88,capWidth))
                }
                for end:Float in [-1,1] {
                    let buoy=water+xyz(along*end*capWidth*0.765,1.93)
                    post(buoy.plane,main.stage-0.47,main.stage+2.54,0.49*factor,0x252b2c)
                    post(buoy.plane,main.stage+2.42,main.stage+2.84,0.49*factor,0xd89234)
                }
                if arch {continue}
                let lean=stay ? min(width*0.55,h*0.083):width*0.12
                let top=p(s,(side-lean)*sign,h)
                let knee=p(s,z,10)
                let towerWidth=capWidth*0.698
                civilBeam(cap,knee,towerWidth,capWidth,gray,axis:across)
                civilBeam(knee,top,towerWidth,capWidth,color,axis:across,end:V2(towerWidth*0.65,capWidth*0.68))
                let outer=sign*capWidth*0.35
                let a=knee+xyz(across*outer,0)
                let b=top+xyz(across*outer*0.657,0)
                civilBeam(a,b,0.145,capWidth*0.3,stay ? 0x8b9797:0x792f27,axis:across)
                civilBeam(top-[0,0.04,0],top+[0,1.85*factor,0],towerWidth*0.75,capWidth*0.79,steel,axis:across)
                post(top.plane,top.y+1.66*factor,top.y+3.65*factor,0.167*factor,steel)
                post(top.plane,top.y+3.6*factor,top.y+4*factor,0.245*factor,0xed4529)
                lamps.append(top+[0,3.92*factor,0])
                if stay {
                    for d:Float in [-1,1] {
                        let maxLen=d>0 ? rail.length-s:s
                        let distance=min(xLength*0.492,maxLen-1.4)
                        guard distance>9 else{continue}
                        let count=clamp(Int(distance/12.4),5,36)
                        for i in 0..<count {
                            let f=Float(i+1)/Float(count)
                            let y=mixF(0.55,0.982,f)
                            let start=lerp(knee,top,y)+xyz(along*d*(capWidth*0.304),0)
                            let end=p(s+d*distance*(0.069+0.929*f),sign*(width+0.09),0.16)
                            civilCable(start,end,radius,0xd1d6d2,sides:5)
                            civilCable(end,lerp(end,start,0.038),radius*1.95,0x64767d,sides:6,end:radius*1.28)
                            civilBeam(end-[0,0.51,0],end+[0,0.76,0],0.92,0.81,steel,axis:across)
                        }
                    }
                }
            }
            let a=p(s,-side,-height-0.83),b=p(s,side,-height-0.83)
            civilBeam(a,b,capWidth,1.69,0x868f90)
            for sign:Float in [-1,1] {
                let base=p(s,sign*width*0.43,-height-0.19)
                civilBeam(base,base+[0,0.41,0],capWidth*0.56,2.22,0x353e44,axis:across)
            }
            if arch {continue}
            for level:Float in (stay ? [0.88]:[0.24,0.87,0.972]) {
                let y=h*level
                let z=side-(stay ? min(width*0.55,h*0.083):width*0.12)*level
                let a=p(s,-z,y),b=p(s,z,y)
                civilBeam(a,b,capWidth*0.62,min(h*0.06,capWidth*0.414),color)
                if !stay && level>0.94 {
                    for t:Float in [-1,1] {
                        civilBeam(p(s,z*t,y),p(s,-z*t,h*0.87),1.26*factor,1.4*factor,0x9d4131)
                    }
                }
            }
        }
        if arch {
            let count=clamp(Int(xLength/5.28),22,82)
            func hoop(_ t:Float,_ sign:Float)->V3 {
                let rise=4*t*(1-t)
                return p(mixF(begin,finish,t),sign*(side-min(0.09*h,width*0.18)*rise),rise*h)
            }
            for j in 1...count {
                let a=Float(j-1)/Float(count),b=Float(j)/Float(count)
                for sign:Float in [-1,1] {
                    let start=hoop(a,sign),end=hoop(b,sign)
                    civilBeam(start,end,1.45*factor,2.52*factor,color,cap:false)
                    if j<count {
                        let foot=p(mixF(begin,finish,b),sign*(width+0.18),0.06)
                        civilCable(end,foot,0.116*factor,0x9cabae)
                        civilBeam(foot,foot+[0,0.96,0],1.36,1.36,steel)
                    }
                }
                if b>0.14 && b<0.86 && j%3==0 {
                    civilBeam(hoop(b,-1),hoop(b,1),0.8*factor,0.925*factor,color)
                    let c=min(0.87,b+3/Float(count))
                    civilCable(hoop(b,-1),hoop(c,1),0.29*factor,color)
                    civilCable(hoop(b,1),hoop(c,-1),0.29*factor,color)
                }
            }
        }else if !stay {
            let count=clamp(Int(xLength/10),24,153)
            for sign:Float in [-1,1] {
                let z=sign*(side-width*0.12)
                func stretch(_ t:Float)->V3 {
                    let y=h*(1-3.62*t*(1-t))
                    return p(mixF(begin,finish,t),z,y)
                }
                let cableSize=clamp(xLength*0.00057,0.32,0.94)
                for j in 1...count {
                    let start=stretch(Float(j-1)/Float(count)),t=Float(j)/Float(count)
                    let end=stretch(t)
                    civilCable(start,end,cableSize,color,sides:9)
                    if j<count {
                        let deck=p(mixF(begin,finish,t),sign*(width+0.12),-0.91)
                        let shift=xyz(rail.tangent(mixF(begin,finish,t))*0.31,0)
                        for d:Float in [-1,1]{civilCable(deck+shift*d,end+shift*d,0.087*factor,0xbec5c4,sides:4)}
                        civilBeam(deck,deck+[0,0.84,0],1.51,1.16,steel)
                        civilCable(end-(end-start)*0.055,end+(end-start)*0.055,cableSize*1.22,steel)
                    }
                }
                for d:Float in [-1,1] {
                    let anchor=d<0 ? begin:finish
                    let run=min(xLength*0.383,d<0 ? begin:rail.length-finish)
                    var last=p(anchor,z,h)
                    for i in 1...30 {
                        let f=Float(i)/30
                        let s=anchor+run*f*d
                        let next=p(s,z,h*(1-f)*(1-0.47*f)+1.07*f)
                        civilCable(last,next,cableSize,color,sides:9)
                        if i<27 && i%2==0 {civilCable(next,p(s,sign*(width+0.18),-0.69),0.115*factor,bright)}
                        last=next
                    }
                    civilBeam(last-[0,6,0],last+[0,3,0],4*factor,7*factor,gray,axis:rail.normal(anchor+run*d))
                }
            }
        }
    }
}
