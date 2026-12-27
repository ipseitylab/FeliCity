import Foundation
import simd

extension Exterior {
    /// Front-of-house glazing faces the avenue. A service road separates it
    /// from the high bays, whose doors face the dispatch apron.
    mutating func assemblyCampus(vehicles:Bool) {
        let yard=vehicles ? DispatchYard(half*2):nil
        let large=w>=35 && d>=29
        let track=vehicles && w>=42 && d>=38
        let end=min(-d*0.16,(yard?.top ?? 0)-min(5.7,d*0.223))
        let depth=end+d*0.822
        let span=w*1.84
        let count=large ? 3:w>=20 ? 2:1
        let gap=min(4.6,w*0.094)
        let bay=(span-gap*Float(count-1))/Float(count)
        let loading=end-depth/2
        for i in 0..<count {
            let x = -span/2+bay/2+Float(i)*(gap+bay)
            let lift:Float=large ? (i==1 ? 13.9:10.4):8.65
            let height=vehicles ? lift:lift+3.1
            assemblyHall([x,loading],width:bay,depth:depth,height:height,number:i,vehicles:vehicles)
            if i>0 && depth>11 {
                let u=x-bay/2-gap/2
                let z=loading-depth*0.22
                block(u,z,8.3,gap+0.3,4.58,3.13,Finish.seam,top:Finish.ceramic,soffit:true)
                block(u,z,7.62,gap,4.65,1.49,Finish.curtain)
            }
        }
        let left = -w*0.884
        let right=(yard?.left ?? w*0.68)-((yard?.aisle ?? 5)>4 ? min(4.15,w*0.158):3.72)
        let width=right-left
        let x=(left+right)*0.5
        let back=d*0.057
        let front=d*(track ? 0.369:0.508)
        let gate=min(3.4,d*0.183)
        let apron=front+gate+min(2.9,d*0.121)
        tier=0
        block(x,(apron+back)/2,0.083,width+1.22,apron-back,0.083,Finish.pale,top:Finish.deck)
        visitorHall(x,back:back,front:front,width:width,gate:gate,vehicles:vehicles)
        if w>16 && d>17 {
            let link=x-width*0.24
            let z=(back+end)/2,span=back-end+1.5
            block(link,z,5.69,3.75,span,0.45,Finish.steel,soffit:true)
            block(link,z,8.16,3.47,span,2.47,Finish.curtain)
            block(link,z,8.54,3.79,span,0.39,Finish.ceramic,top:Finish.seam)
            tier=1
            for k:Float in [-1,1] {
                for v in stride(from:end,to:back,by:1.6) {block(link+k*1.746,v,8.19,0.135,0.082,2.61,Finish.alloy)}
            }
        }
        if let yard {dispatchApron(yard)}
        else {
            let span=w-right-1.55
            let core=Loop([right+span/2+0.58,d*0.279],[span/2-0.36,d*0.317],1.35)
            tier=0
            volume(core,0,datum-1.4,Finish.jade,roof:Finish.roof)
            fins(core,from:0.15,to:datum-1.42,spacing:0.97,width:0.14,depth:0.28,material:Finish.ceramic)
            frame(core,core.scaled(0.93),datum-1.4,datum-0.87,Finish.alloy,top:Finish.ceramic)
        }
        if track {provingLoop(x,from:apron+0.96,to:d-3.74,width:width)}
        if d>=17 {
            for s:Float in [-1,1] {
                streetPlanter(x+s*width*0.337,apron-0.63,width*0.211,base:0.083)
            }
        }
        tier=1
        for sign:Float in [-1,1] {
            let u=sign*(w-0.82)
            let length=vehicles && sign>0 ? d*0.783:d*1.759
            let z = -d*0.916+length/2
            block(u,z,0.133,1.28,length,0.133,Finish.pale,top:Finish.grass)
            for n in stride(from:z-length/2+1.78,to:z+length/2-0.65,by:5.12) {
                tree(u,n,min(5.83,w*0.31),0.133)
            }
        }
        if !track && w>15 {
            for u in stride(from:left+1.5,to:right-1,by:5.2) where abs(u-x)>3.55 {
                tree(u,d-2.18,4.24)
            }
        }
        tier=0
    }

    private mutating func assemblyHall(_ p:V2,width:Float,depth:Float,height:Float,number:Int,vehicles:Bool) {
        let x=p.x,z=p.y,y=height,front=z+depth/2
        tier=0
        block(x,z,y,width,depth,y,Finish.ceramic,top:Finish.seam)
        if width>17 && depth>10 {
            let skin=Loop([x,z],[width/2+0.045,depth/2+0.04],0.08,segments:1)
            fins(skin,from:4.86,to:y-2.44,spacing:1.41,width:0.081,depth:0.081,material:Finish.alloy)
            block(x,z,y-2.41,width+0.15,depth+0.14,0.16,Finish.steel)
            for side:Float in [-1,1] {
                let u=x+side*(width/2+0.06)
                block(u,z,4.31,0.253,depth*0.876,2.4,Finish.louvers)
                block(u,z,4.57,0.61,depth*0.9,0.25,Finish.alloy,soffit:true)
            }
        }
        block(x,z,y-0.92,width+0.13,depth+0.12,1.52,Finish.curtain)
        block(x,z,0.88,width+0.17,depth+0.14,0.88,Finish.steel)
        if !vehicles {block(x,z,y-4.05,width+0.12,depth+0.15,1.66,Finish.jade)}
        block(x,z,y+0.12,width+0.47,depth+0.52,0.33,Finish.alloy,top:Finish.pale,soffit:true)
        tier=1
        screen(x,z,y+0.12,width,depth,0.36,Finish.ceramic)
        let lanes=max(1,Int(width/7.65))
        let step=width/Float(lanes)
        for i in 0..<lanes {
            let u=x-width/2+step*(Float(i)+0.5)
            let door=min(step*0.65,4.51)
            if depth>12 {
                let plate="0"+String(number+1)+"   "+String(format:"%02d",i+1)
                nameplate(plate,.marine,at:[u,5.63,front+0.19],width:3.65,height:0.683)
            }
            block(u,front+0.162,4.52,door+0.58,0.358,4.52,Finish.graphite)
            block(u,front+0.368,4.23,door,0.076,4.23,Finish.shutter)
            block(u,front+0.412,3.41,door,0.08,0.61,Finish.curtain)
            block(u,front+0.91,4.89,door+1.24,1.96,0.246,Finish.alloy,top:Finish.pale,soffit:true)
            block(u,front+1.73,4.74,door,0.072,0.044,Finish.beacon)
            for s:Float in [-1,1] {post(u+s*(door/2+0.24),front+0.62,0,1.074,0.114,0xe9ab39,sides:6)}
        }
        // Alternating daylight strips and photovoltaic tables, with white
        // smoke vents and clear maintenance walks around the roof.
        let strips=max(2,Int(width/4.56))
        let pitch=(width-1.9)/Float(strips)
        let run=max(1,Int((depth-2.23)/4.56))
        let length=(depth-2.23)/Float(run)
        for i in 0..<strips {
            let u=x+(Float(i)-Float(strips-1)/2)*pitch
            if i%4==0 && depth>10 {
                for v in stride(from:z-depth/2+2.85,to:z+depth/2-1.48,by:4.62) {chiller(u,v,y+0.13,min(2.74,pitch-0.36))}
                continue
            }
            for j in 0..<run {
                let v=z+(Float(j)-Float(run-1)/2)*length
                let pv=(i+number)%3 != 0
                block(u,v,y+0.397,pitch-0.45,length-0.44,0.26,Finish.alloy,top:pv ? Finish.solar:Finish.skylight)
                tier=2
                block(u,v,y+0.419,0.091,length-0.44,0.035,Finish.pale)
                block(u,v,y+0.423,pitch-0.45,0.094,0.038,Finish.pale)
                tier=1
            }
        }
        tier=0
    }

    private mutating func visitorHall(_ x:Float,back:Float,front:Float,width:Float,gate:Float,vehicles:Bool) {
        let z=(back+front)/2,span=front-back
        let unit=min(1,0.64+width/94)
        let show:Float=6.8*unit,terrace=show+3.62*unit
        let roof=terrace+unit*(vehicles ? 7.57:Float(max(1,spec.floors-2))*3.7)
        let wall=Loop([x,z],[width*0.48,span/2],min(1.34,span*0.21))
        let upper=Loop([x,z],[width*0.5,span*0.543],min(0.73,span*0.13))
        let mid=Loop([x,z],[width*0.445,span*0.414],0.42)
        tier=0
        volume(wall,0.08,show,Finish.lobby)
        volume(upper,show-0.16,show+0.28,Finish.alloy,roof:Finish.deck,bottom:Finish.steel)
        volume(mid,show+0.27,terrace,Finish.curtain)
        volume(upper,terrace-0.12,roof,vehicles ? Finish.reflective:Finish.jade,roof:Finish.roof,bottom:Finish.alloy)
        frame(upper,upper.scaled(0.966),roof,roof+0.39,Finish.ceramic,top:Finish.pale)
        volume(upper.scaled(1.004),terrace-0.12,terrace+0.16,Finish.ceramic)
        fins(wall,from:0.14,to:show-0.13,spacing:1.91,width:0.075,depth:0.122,material:Finish.steel)
        fins(upper,from:terrace+0.16,to:roof,spacing:vehicles ? 1.54:0.98,width:vehicles ? 0.076:0.127,
             depth:vehicles ? 0.116:0.46,material:Finish.alloy)
        tier=1
        if width>15 {
            for u in stride(from:x-width*0.393,to:x+width*0.4,by:5.43) {
                post(u,z+span*0.473,show+0.27,terrace,0.14,Finish.alloy)
            }
            frame(upper,upper.scaled(0.993),show+0.27,show+1.31,Finish.guardGlass,top:Finish.steel)
        }
        let canopy=width*0.651
        let ht=min(show-0.47,4.51)
        let entry=Loop([x,front+gate*0.44],[canopy/2,gate*0.59],min(gate*0.17,0.45))
        volume(entry,ht-0.175,ht,Finish.alloy,roof:Finish.seam,bottom:Finish.ceramic)
        frame(entry,entry.scaled(0.984),ht-0.222,ht-0.174,Finish.beacon,top:Finish.alloy,bottom:Finish.beacon)
        door(x,front+0.042,min(4.37,width*0.347),0.09)
        for s:Float in [-1,1] {
            post(x+s*canopy*0.424,front+gate*0.824,0.084,ht-0.16,0.098,Finish.alloy)
            glow(x+s*canopy*0.366,front+gate*0.723,ht-0.24)
        }
        let badge=min(9.75,width*0.53)
        nameplate(vehicles ? "VOLT   EV":"PIXEL",vehicles ? .turquoise:.cobalt,
                  at:[x,show-0.098,front+span*0.043+0.179],width:badge,height:min(1.41,badge*0.179))
        if width>12 && span>5 {
            let plant=Loop([x,z],[width*0.267,span*0.279],0.38)
            frame(plant,plant.scaled(0.954),roof,roof+1.52,Finish.louvers,top:Finish.alloy)
            for i in -1...1 {chiller(x+Float(i)*width*0.153,z,roof,min(width*0.148,3.52))}
        }
        datum=roof;tier=0
    }

    private mutating func dispatchApron(_ yard:DispatchYard) {
        let pitch=DispatchYard.pitch,depth=DispatchYard.depth
        let width=yard.right-yard.left
        let center=(yard.right+yard.left)/2
        tier=0
        slab(center,(d+yard.top)*0.5,0.021,width+0.71,d-yard.top,0x414a52)
        for row in 0..<yard.rows {
            let z=yard.z(row),dir:Float=row.isMultiple(of:2) ? 1:-1
            let back=z-dir*(depth/2-0.04)
            slab(center,back,0.044,width,0.102,Finish.stripe)
            tier=1
            for i in 0...yard.columns {
                let x=yard.left+Float(i)*pitch
                slab(x,z,0.043,0.091,depth,Finish.stripe)
                if i<yard.columns {
                    slab(x+pitch/2,back+dir*0.27,0.047,1.26,0.112,0xf4bd54)
                }
            }
            if dir>0 {
                let lane=z+depth/2+DispatchYard.drive/2
                for u in stride(from:yard.left+1.7,to:yard.right-1,by:5.14) {
                    slab(u,lane,0.045,1.94,0.107,Finish.stripe)
                }
                for s:Float in [-1,1] {
                    let x=center+s*width*0.231
                    slab(x,lane-s*1.27,0.046,1.52,0.137,Finish.stripe)
                    tri([x+s*1.32,0.047,lane-s*1.27],[x+s*0.61,0.047,lane-s*1.7],
                        [x+s*0.61,0.047,lane-s*0.84],Finish.stripe)
                }
            }
            if yard.aisle>4 {
                let x=yard.right+yard.aisle/2
                slab(x,back,0.041,0.123,2.78,0xf2b448)
            }
        }
        if yard.aisle>4 && width>13 {
            let gate=yard.right+yard.aisle/2
            slab(gate,d-2.42,0.041,4.47,0.194,Finish.stripe)
            for side:Float in [-1,1] {
                let u=gate+side*2.53
                block(u,d-3.26,0.247,0.447,4.95,0.247,Finish.limestone)
                block(u,d-2.61,1.37,0.37,0.467,1.14,Finish.steel)
                block(u,d-2.61,1.43,0.39,0.48,0.13,0xf39f31)
                post(u,d-4.83,0.24,4.71,0.119,Finish.steel)
            }
            block(gate,d-4.81,4.9,5.56,1.723,0.206,Finish.alloy,soffit:true)
            nameplate("OUT",.turquoise,at:[gate,4.78,d-3.791],width:2.896,height:0.697)
            for z in stride(from:yard.top+0.86,to:d-4,by:16.3) {
                let u=yard.left-0.78
                post(u,z,0,5.97,0.084,Finish.steel)
                block(u,z,6.01,1.893,0.24,0.133,Finish.alloy,soffit:true)
                glow(u+0.72,z,5.81)
            }
        }
        tier=0
    }

    private mutating func provingLoop(_ x:Float,from a:Float,to b:Float,width:Float) {
        let z=(a+b)/2,r=(b-a)/2
        guard r>4.46 else{return}
        func loop(_ gap:Float)->Loop {
            Loop([x,z],[width/2-gap,r-gap],r-gap,segments:12)
        }
        tier=0
        volume(loop(0),0,0.094,Finish.pale,roof:Finish.asphalt)
        volume(loop(3.92),0.094,0.217,Finish.pale,roof:Finish.grass)
        for gap:Float in [0.17,3.63] {
            frame(loop(gap),loop(gap+0.114),0.094,0.116,Finish.stripe,top:Finish.stripe)
        }
        tier=1
        loop(1.98).along(3.22) { p,u in
            beam(xyz(p-u*0.79,0.132),xyz(p+u*0.79,0.132),0.11,0xf5be52)
        }
        // A raised pedestrian crossing connects the lobby to the sidewalk.
        // Separate the two directions with planted islands and connect the
        // test lane to the works road at its western end.
        slab(x,z,0.228,3.81,2*r-7.71,Finish.deck)
        slab(x,(d+b)/2,0.116,3.81,d-b,Finish.deck)
        slab(x,a-0.44,0.116,3.81,1.07,Finish.deck)
        for side:Float in [-1,1] {
            for i in 0..<7 {
                slab(x+(Float(i)-3)*0.509,z+side*(r-1.95),0.132,0.289,3.66,Finish.stripe)
            }
            for u in stride(from:Float(5.27),to:width/2-r+1.8,by:6.47) {
                tree(x+side*u,z,4.3+0.61*cos(u),0.217)
            }
        }
        let entry=x-width/2
        slab((entry-w)/2,z,0.13,w+entry+0.61,3.69,Finish.asphalt)
        slab(entry+1.82,z,0.136,4.03,3.69,Finish.asphalt)
        tier=0
    }
}
