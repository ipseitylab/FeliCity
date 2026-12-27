import simd
import Foundation

extension Exterior {
    mutating func pitched(_ x:Float,_ z:Float,_ base:Float,_ width:Float,_ depth:Float,_ lift:Float,_ finish:Int,_ gable:Int) {
        let a=x-width*0.5,b=x+width*0.5,c=z-depth*0.5,e=z+depth*0.5
        let top=base+lift
        for side:Float in [a,b] {
            quad([side,base,c],[x,top,c],[x,top,e],[side,base,e],finish)
        }
        for side:Float in [c+0.23,e-0.23] {
            tri([a+0.3,base,side],[b-0.3,base,side],[x,top,side],gable)
        }
        let old=tier;tier=1
        block(x,z,top+0.084,0.23,depth+0.16,0.16,finish)
        for i:Float in [a,b] {block(i,z,base+0.058,0.185,depth,0.23,Finish.charcoal)}
        tier=old
    }
    mutating func houses() {
        let shared=type == .rowhouse
        let count=shared ? edition.choose(3,4,5):edition.choose(1,1,2)
        let width=(w*2-(shared ? 1.21:4.25))/Float(count)
        let depth=d*1.18
        let z:Float = -0.72,front=z+depth*0.5
        let h=Float(spec.floors)*3.16
        let wall=edition.choose(Finish.clinker,Finish.limestone,Finish.white)
        let roof=edition.choose(Finish.tile,Finish.seam,Finish.slate)
        for i in 0..<count {
            let cx=width*(Float(i)-Float(count-1)/2)
            let omit=(i>0 ? 8:0)+(i+1<count ? 2:0)
            block(cx,z,h,width,depth,h,i%2==1 ? Finish.clinker:wall,top:0,omit:omit)
            let bump=Float(i%2)*0.72
            pitched(cx,z,h,width+(shared ? 0.012:0.54),depth+0.56,shared ? 1.96+bump:3.2,roof,wall)
            let doorX=cx-width*0.25
            slab(doorX,(front+d)*0.5,0.081,1.47,d-front,Finish.concrete)
            tier=1
            block(doorX,front+0.08,2.42,1.14,0.24,2.42,Finish.cedar)
            block(doorX,front+0.64,2.65,1.85,1.54,0.16,Finish.charcoal,soffit:true)
            block(doorX,front+0.37,0.19,1.65,0.78,0.19,Finish.pale)
            block(cx+width*0.24,z-2,h+2.12,0.7,0.84,2.57,Finish.clinker)
            for floor in 0..<spec.floors {
                let y=Float(floor)*3.16
                for side:Float in [-1,1] {
                    let f=z+depth*side*0.5
                    let slots=shared ? 2:4
                    for k in 0..<slots {
                        if floor==0 && k==0 && side>0 {continue}
                        let x=cx+width*((Float(k)+0.5)/Float(slots)-0.5)
                        let ww=width/Float(slots)*0.63
                        block(x,f+side*0.033,y+2.48,ww,0.088,1.68,Finish.living)
                        tier=2
                        block(x,f+side*0.097,y+0.87,ww+0.18,0.25,0.107,Finish.pale)
                        block(x,f+side*0.089,y+2.47,0.068,0.052,1.63,Finish.white)
                        tier=1
                    }
                }
            }
            tier=0
        }
        for s:Float in [-1,1] {
            block(s*(w-0.45),0,0.84,0.59,d*2-1.1,0.86,Finish.canopy)
            tree(s*(w-1.6),d-1.88,4.4)
        }
        if !shared && edition == .district {
            block(3.9,1.71,3.56,6.06,9.42,3.56,Finish.cedar,top:Finish.seam)
            block(3.9,6.47,2.8,4.96,0.13,2.62,Finish.shutter)
            slab(3.9,8.97,0.04,4.96,4.9,Finish.concrete)
        }else if edition == .regional {
            for sign:Float in [-1,1] {block(sign*w*0.61,-d+1.67,0.52,w*0.52,2.18,0.58,Finish.pale,top:Finish.planted)}
        }
        datum=h+2.2
    }

    mutating func districtBuilding() {
        let kind=type.group
        let education=kind == .education
        let care=type == .hospital || type == .clinic || type == .welfareCenter
        let civic=type.category==3
        let apartment=kind == .homes || type == .hotel
        let retail=kind == .shops || type == .mixed || type == .bank
        let tower=kind == .business || type == .tower
        let classic=type == .bank || type == .crematorium
        let large=edition == .regional
        let h=max(3.42,Float(spec.floors)*3.28)
        let mid=edition == .district
        let x:Float=0,z:Float = -0.97
        let width=w*(large ? 1.78:1.62),depth=d*(large ? 1.27:1.24)
        let front=z+depth/2
        let wall:Int
        if tower {wall=type == .tech ? Finish.jade:type == .finance ? Finish.graphite:Finish.curtain}
        else if care {wall=Finish.white}
        else if education {wall=type == .university ? Finish.limestone:Finish.clinker}
        else if type == .eco || type == .organic {wall=Finish.timber}
        else if type == .police || type == .policeHQ {wall=Finish.steel}
        else if classic {wall=Finish.limestone}
        else if type == .leisure {wall=Finish.terra}
        else if type == .hotel {wall=Finish.brass}
        else if type == .affordable {wall=Finish.ceramic}
        else {wall=edition.choose(Finish.clinker,Finish.white,Finish.limestone)}
        let base:Float=min(3.66,h)
        block(x,z,base,width,depth,base,retail ? Finish.display:tower || apartment || care ? Finish.lobby:wall,top:Finish.roof)
        block(x,z,base+0.24,width+0.4,depth+0.4,0.24,classic ? Finish.pale:accent,top:Finish.roof)
        if h>base+0.45 {
            if large {
                let wing=width*(tower ? 0.385:0.365)
                let dx=width*0.5-wing*0.5
                let other=max(base+1.42,h-(tower || care ? 6.56:3.28))
                createWing(-dx,z,base+0.21,h,wing,depth-0.12,wall:wall,balconies:apartment,glass:tower)
                createWing(dx,z+0.29,base+0.21,other,wing,depth-0.65,wall:wall,balconies:apartment,glass:tower)
                let center:Float=max(base+0.63,h*0.53)
                block(0,z-depth*0.24,center,width-2*wing,depth*0.48,center-base,Finish.curtain,top:Finish.planted,omit:10)
                if (tower || care || education) && other>13 {
                    let loft=other-5.4
                    block(0,0,loft,width-2*wing,3.4,2.82,Finish.jade,top:Finish.alloy,soffit:true,omit:10)
                }
                if care || education {panels([dx,z+2],other+0.39,3)}
            }else if mid && h>12 {
                let retreat:Float=tower ? 2.14:1.46
                let midY=max(base+3.28,floor(h*0.68/3.28)*3.28)
                createWing(0,z,base+0.21,midY,width-0.54,depth-0.68,wall:wall,balconies:apartment,glass:tower,service:false)
                createWing(-0.31,z-0.28,midY+0.21,h,width-retreat-0.78,depth-retreat-0.64,
                           wall:tower ? Finish.jade:wall,balconies:apartment,glass:tower)
                if tower {
                    tier=1
                    block(width*0.41,z-2,h+3.8,2.15,3.84,h+3.8-base,Finish.louvers)
                    post(width*0.41,z-2,h+3.8,h+9.1,0.108,Finish.steel,cap:0xff7255)
                    tier=0
                }
            }else{
                createWing(0,z,base+0.21,h,width-0.27,depth-0.34,wall:wall,balconies:apartment,glass:tower)
            }
        }else{
            screen(0,z,base+0.24,width,depth,0.5,Finish.pale)
            chiller(2,z-2,base+0.24)
        }
        datum=h+0.31
        slab(0,(front+d)*0.5,0.096,min(width,7.26),d-front,Finish.concrete)
        door(0,front,classic ? 4.3:3.56)
        if classic {
            let n=edition.choose(4,6,8)
            let crown=min(7.52,h+0.58)
            for i in 0..<n {
                let x=width*((Float(i)/Float(n-1))-0.5)*0.84
                post(x,front+1.23,0.04,crown,0.35,Finish.limestone,sides:10)
                post(x,front+1.23,crown-0.38,crown+0.12,0.49,Finish.pale)
            }
            block(0,front+0.78,crown+0.51,width*0.98,2.4,0.61,Finish.white,top:Finish.seam,soffit:true)
            tri([-width*0.49,crown+0.5,front+2],[width*0.49,crown+0.5,front+2],[0,crown+2.31,front+2],Finish.pale)
        }else if retail {
            shopFront(front,width,base)
        }else{
            awning(0,front+0.09,3.51,min(width-0.6,care ? 10:6.15),2.15,accent)
        }
        if care || type == .police || type == .policeHQ {
            let yy=min(10.34,h)
            let anchor=width*0.32
            block(anchor,front+0.21,yy,2.89,0.66,yy,accent)
            if care {rescueMark(anchor,front+0.56,yy-1.72,1.16)}
            else {post(anchor,front,h+0.6,h+5.08,0.078,Finish.charcoal)}
        }
        if type == .police || type == .policeHQ || type == .shelter || type == .evacuationHub {
            bayMarkings(x:-w+2.18,z:d-2.26,slots:1)
            if large {bayMarkings(x:w-2.18,z:d-2.26,slots:1)}
        }else if education {
            slab(0,-d+1.76,0.09,width*0.87,3.33,0x9a644a)
            for ix:Float in [-1,1] {
                post(ix*(w-1.2),front+1,0,7.15,0.073,Finish.steel)
                block(ix*(w-1.2)-0.67,front+1,7.15,1.41,0.03,0.84,ix>0 ? 0xc48237:0x647d79)
            }
            treesAtFront(large ? 6:2)
        }else{treesAtFront(large ? 4:2)}
        if type == .eco {panels([large ? -width*0.3:0,z+1.85],datum,3,rows:1)}
        if civic && !care && !classic {
            tier=2
            block(-3.53,d-1.07,1.16,1.84,0.29,1.16,accent)
            for i in 0...2 {block(-3.53,d-0.91,0.96-Float(i)*0.19,1.34,0.044,0.065,Finish.pale)}
            tier=0
        }
    }
    mutating func createWing(_ x:Float,_ z:Float,_ low:Float,_ high:Float,_ width:Float,_ depth:Float,
                             wall:Int,balconies:Bool,glass:Bool,service:Bool=true){
        let rise=high-low
        guard rise>0.08 else{return}
        let front=z+depth/2
        block(x,z,high,width,depth,rise,wall,top:Finish.roof)
        block(x,z,high+0.23,width+0.36,depth+0.36,0.24,Finish.pale,top:Finish.roof)
        tier=1
        screen(x,z,high+0.23,width,depth,0.32,Finish.pale)
        if glass {
            let count=max(2,Int(width/3.22))
            for k in 0...count {
                let shift=width*(Float(k)/Float(count)-0.5)
                for side:Float in [-1,1] {
                    block(x+shift,z+side*depth*0.5,high+0.13,0.151,0.39,rise+0.19,type == .finance ? Finish.brass:Finish.alloy)
                }
            }
        }
        var y=low
        while y<high-1.82 {
            let finish=min(y+2.58,high-0.17)
            if !glass {
                for side:Float in [-1,1] {
                    let face=z+depth*0.5*side
                    block(x,face+side*0.041,finish,width-1.4,0.135,1.7,Finish.glass)
                    block(x+side*(width/2+0.042),z,finish,0.132,depth-1.65,1.71,Finish.guardGlass)
                    if balconies && side>0 {
                        for i:Float in [-1,1] {
                            let u=x+i*width*0.212
                            let span=min(3.8,width*0.35)
                            block(u,front+0.54,y+0.16,span,1.15,0.16,Finish.pale,soffit:true)
                            block(u,front+1.089,y+1.08,span,0.067,0.94,Finish.guardGlass)
                            tier=2
                            block(u,front+1.089,y+1.12,span+0.08,0.087,0.073,Finish.steel)
                            tier=1
                        }
                    }
                }
            }
            if glass || type == .apartment || type == .mixed || type == .hospital {
                if !glass || Int(y/3.28)%3==1 {block(x,z,min(high,y+3.21),width+0.36,depth+0.29,0.158,Finish.pale,top:0)}
            }
            y+=3.28
        }
        if !glass {
            tier=2
            for j in 1..<max(2,Int(width/2.65)) {
                let u=width*(Float(j)/Float(max(2,Int(width/2.65)))-0.5)
                block(x+u,front+0.097,high,0.21,0.29,rise,wall)
            }
            tier=1
        }
        if service {
            block(x-width*0.205,z-1.09,high+2.26,3.02,4.22,2.04,Finish.louvers,top:Finish.alloy)
            chiller(x+width*0.22,z-2.2,high+0.23)
        }
        tier=0
    }
}
