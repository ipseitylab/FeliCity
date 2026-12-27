import Foundation
import simd

extension PersonMesh {
    mutating func head() {
        let head=BindingPair(2),n=radial
        let hair=Cloth.hair
        features()
        if close {
            if wardrobe == .coat || wardrobe == .grandfather || wardrobe == .grandmother {
                for s:Float in [-1,1]{
                    var prev=V3(0,0,0)
                    for i in 0...16 {
                        let a=Float(i)*Float.pi/8
                        let point=V3((0.036+0.027*cos(a))*s,1.622+0.017*sin(a),0.118-0.006*cos(a))
                        if i>0{cord(prev,point,0.00148,0x36322f,2)}
                        prev=point
                    }
                    cord([s*0.062,1.63,0.112],[s*0.089,1.612,-0.003],0.00191,0x242a2c,2)
                }
                cord([-0.011,1.628,0.126],[0.011,1.628,0.126],0.0022,0x282a2c,2)
            }
        }
        if wardrobe.helmet {
            if wardrobe == .cycleHelmet || wardrobe == .cycleStudent || wardrobe == .openHelmet {
                grid(close ? 24:12,5,hair,head,closed:false){u,v in
                    let a=Float.pi+(u-0.5)*4.62
                    let base=mixF(1.534+0.073*abs(sin(a))+0.009*sin(a*9),1.708,v)
                    let r=0.082+0.01*sin(v*Float.pi)
                    return [r*sin(a),base,(r+0.019)*cos(a)-0.009]
                }
            }
            return
        }
        let long=style==1 && !wardrobe.elder,fringe=style==3 && !wardrobe.elder && !wardrobe.student
        let cap=style==2 || wardrobe == .boy
        func hairline(_ angle:Float)->Float {
            let sides=smooth((cos(angle)+0.28)*1.108)
            let temple=pow(abs(sin(angle)),7)
            let offset:Float=(fringe || long ? -0.011:0.003)
            let sweep:Float=fringe || long ? -0.010:0.015
            let part=max(0,cos(angle))*sin(3*angle-0.58)
            let curve=1.541+0.138*sides+0.006*sin(angle*3)-0.009*temple
            return curve+part*sweep+offset
        }
        func hairPoint(_ theta:Float,_ v:Float,_ extra:Float)->V3 {
            let edge=acos(clamp((hairline(theta)-1.63)/0.137,-1,1))
            let b=mixF(edge,0.016,v)
            let sweep:Float=fringe ? -0.481:long ? -0.36:0.58
            let angle=theta+v*sweep,c=cos(angle)
            let comb=(0.0034*cos(8*theta-v*4)+0.0014*sin(theta*21+v*8))*(1-v)
            let front=max(0,c)
            let volume=0.005+comb+extra+front*(cap ? 0:0.002+0.013*sin(Float.pi*v))
            let radius=sin(b)
            return [(0.088+volume)*radius*sin(angle),1.63+(0.118+volume)*cos(b),
                    (0.112+volume)*radius*c-0.004-0.009*smooth(v*1.7)]
        }
        grid(close ? 46:18,close ? 12:6,hair,head){u,v in hairPoint(u*Float.pi*2,v,0)}
        if !cap && close {
            for i in 0..<79 {
                let a=Float(i)*Float.pi*2/79,seed=hashF(i+style*71)
                let dye=i%4==1 ? Cloth.strand:i%5==0 ? Cloth.brow:Cloth.hair
                let length:Float=0.55+0.44*hashF(389*i+1)
                grid(2,7,dye,head,closed:false){u,t in
                    let width:Float=(0.068+0.036*seed)*sin(0.17+t*2.91)
                    let r=(0.003+0.008*seed)*sin(u*Float.pi)*sin(t*Float.pi)
                    let curl=0.064*sin(t*Float.pi)*(hashF(i*17+3)-0.5)
                    return hairPoint(a+width*(2*u-1)+curl,t*length-0.012-0.017*seed,r)
                }
            }
        }
        if long || fringe {
            let drop:Float=wardrobe == .girl ? 1.482:long ? 1.396:1.48
            grid(close ? 42:12,9,hair,head,closed:false){u,t in
                let a=Float.pi+(u-0.5)*3.76
                let w:Float=0.104+0.007*sin(a*10+t*4)-0.011*t
                let z:Float=0.12+0.006*cos(21*a+t)-0.017*t
                let y=mixF(drop+0.012*sin(a*9),1.68,t)
                return [sin(a)*w,y,cos(a)*z-0.011]
            }
        }
        if fringe {
            oval([0,1.634,-0.115],[0.048,0.054,0.057],hair,2,n)
            oval([0,1.531,-0.146],[0.047,0.12,0.041],hair,2,n)
        }
        if cap {
            loft([[1.66,0.105,0.121,-0.005],[1.679,0.107,0.124,-0.005],[1.725,0.096,0.118,-0.009],
                  [1.761,0.067,0.076,-0.009],[1.77,0.001,0.001,-0.008]],0,Cloth.lapel,head,n)
            oval([0,1.661,0.11],[0.09,0.005,0.076],Cloth.lapel,2,n)
        }
    }
    mutating func tailoring(_ profile:[V4],_ hem:Float) {
        let weight:(V3)->BindingPair={p in BindingPair(0,1,smooth((p.y-0.93)/0.26))}
        let refine=close
        // Interpolate on the same body sections used by the shell. Curved
        // lapels, stitched darts and pocket flaps follow the individual coat.
        func front(_ x:Float,_ y:Float,_ overlap:Float)->V3 {
            let i=profile.firstIndex(where:{$0.x>=y}) ?? profile.count-1
            let low=profile[max(0,i-1)],high=profile[i]
            let r=lerp(low,high,clamp((y-low.x)/max(0.001,high.x-low.x),0,1))
            let q=pow(clamp(abs(x)/r.y,0,0.995),2/0.89)
            let z=r.w+r.z*pow(1-q,0.445)
            return [x,y,z+overlap]
        }
        func strip(_ mesh:inout PersonMesh,_ a:V2,_ b:V2,_ c:V2,_ d:V2,_ shade:Int,_ rise:Float=0.0065) {
            let width=max(distance(a,b),distance(c,d))
            let columns=width<0.01 ? 1:width<0.05 ? (refine ? 3:2):(refine ? 5:2)
            mesh.grid(columns,refine ? 9:4,shade,BindingPair(1),weights:weight,closed:false){u,v in
                let p=lerp(lerp(a,b,u),lerp(d,c,u),v)
                return front(p.x,p.y,rise+0.0017*sin(u*Float.pi))
            }
        }
        if style==2 {
            oval([0,1.432,-0.083],[0.131,0.085,0.093],Cloth.lapel,1,radial)
            loft([[1.412,0.117,0.099,0],[1.478,0.095,0.093,0],[1.489,0.073,0.081,0]],
                 0,Cloth.seam,BindingPair(1),radial,power:0.83,texture:0.033)
            for s:Float in [-1,1] {
                let a=front(0.053*s,1.435,0.015),b=front(0.036*s,1.319,0.024)
                cord(a,b,0.0039,Cloth.knit,1)
                cord(b,b-V3(0,0.078,0.004),0.0038,Cloth.knit,1)
                cord(b-V3(0,0.078,0.004),b-V3(0,0.099,0.004),0.004,Cloth.metal,1)
                strip(&self,[s*0.122,hem+0.053],[s*0.133,hem+0.056],[s*0.079,1.121],[s*0.07,1.119],Cloth.lapel)
            }
        }else{
            let collar:Float=style==1 ? 1.375:1.444
            let bottom:Float=style==0 ? 1.141:1.187
            let shirt=style==0 ? 0xb4b7b2:style==1 ? 0x423436:0xdbd0bc
            strip(&self,[-0.009,bottom],[0.009,bottom],[0.083,collar],[-0.083,collar],shirt,0.008)
            for s:Float in [-1,1] {
                let p=V2(s*0.009,bottom),q=V2(s*0.105,1.338),b=V2(s*0.069,1.379)
                strip(&self,p,p+V2(s*0.007,0),q,b,Cloth.lapel,0.013)
                strip(&self,[s*0.052,1.313],[s*0.121,1.372],[s*0.078,collar],[s*0.069,collar],Cloth.fold,0.018)
                if close {
                    strip(&self,p,p+V2(s*0.0026,0),b+V2(s*0.0026,0),b,Cloth.seam,0.02)
                    strip(&self,[s*0.033,1.008],[s*0.128,1.017],[s*0.135,1.048],[s*0.033,1.041],Cloth.fold)
                    strip(&self,[s*0.032,1.006],[s*0.128,1.014],[s*0.128,1.018],[s*0.032,1.01],Cloth.lapel,0.009)
                }
            }
            strip(&self,[-0.005,hem+0.012],[0.002,hem+0.012],[0.002,bottom],[-0.005,bottom],Cloth.lapel)
            if style==1 {
                scarf(front)
            }else{
                if style==0 && close {
                    for s:Float in [-1,1] {
                        strip(&self,[s*0.014,1.422],[s*0.039,1.367],[s*0.086,1.429],[s*0.041,1.469],0xc7cac7,0.023)
                    }
                    strip(&self,[-0.002,1.174],[0.003,1.174],[0.003,1.413],[-0.002,1.413],0x878c8a,0.013)
                    for i in 0..<4 {
                        oval(front(0.001,1.213+0.051*Float(i),0.016),[0.004,0.004,0.002],0xedeee8,1,8)
                    }
                }
                loft([[1.421,0.087,0.082,0.004],[1.465,0.079,0.09,0.014],[1.479,0.05,0.061,0.009]],
                     0,shirt,BindingPair(1),radial,power:0.812)
            }
            if close {
                for k in 0..<3 {
                    let y=hem+0.071+Float(k)*0.061
                    oval(front(0.009,y,0.007),[0.006,0.006,0.003],Cloth.belt,0,8)
                }
                if style==0 {
                    strip(&self,[0.064,1.278],[0.128,1.281],[0.128,1.294],[0.064,1.291],Cloth.seam,0.014)
                }
            }
        }
        if close {
            for s:Float in [-1,1] {
                strip(&self,[s*0.084,hem+0.009],[s*0.086,hem+0.009],[s*0.113,1.286],[s*0.111,1.286],Cloth.seam,0.005)
            }
        }
    }
    mutating func equipment() {
        let style3=style==3
        let w:Float=style3 ? 0.109:0.144
        let a:Float=style3 ? 1.031:0.982
        let d:Float=style3 ? 0.074:0.098
        let z:Float=style3 ? -0.172:-0.192
        let top:Float=style3 ? 1.349:1.397
        let body=wardrobe.student ? 0x324e6d:style3 ? 0x744833:Cloth.bag
        loft([[a,0.01,0.012,z],[a+0.012,w*0.95,d*0.91,z],[a+0.05,w,d,z],
              [top-0.068,w,d,z],[top-0.016,w*0.81,d*0.79,z],[top,0.002,0.001,z]],
             0,body,BindingPair(15),radial,power:0.53,texture:0.035)
        if !middle{return}
        for s:Float in [-1,1] {
            let x=0.127*s
            let path:[V3]=[[x,1.209,-0.115],[x,1.38,-0.129],[x,1.432,-0.062],[x,1.435,0.026],
                [x,1.405,0.101],[x,1.382,0.121],[s*0.143,1.256,0.119],[s*0.184,1.169,-0.073],[x,1.096,z]]
            for j in 1..<path.count {
                cord(path[j-1],path[j],style3 ? 0.014:0.019,body,1, sides:7)
            }
            if close {oval([x,1.337,0.133],[0.018,0.011,0.005],Cloth.metal,1,7)}
        }
        let rear=z-d
        loft([[a+0.033,w*0.81,0.009,rear],[a+0.054,w*0.88,0.034,rear],[a+0.153,w*0.84,0.021,rear]],
             0,style3 ? 0x53352b:0x292e32,BindingPair(15),12,power:0.58)
        cord([-w*0.73,a+0.153,rear-0.017],[w*0.73,a+0.153,rear-0.017],0.004,Cloth.metal,15)
    }
}

extension PersonMesh {
    mutating func scarf(_ front:(Float,Float,Float)->V3) {
        // Two diagonal wraps with a turned edge, a tucked end and a free
        // folded end. Each layer sits on the existing chest and neckline.
        let neck=BindingPair(1),fine=close
        let tints=[0x885644,0x9c6753,0x865547]
        for k in 0..<2 {
            let side:Float=k==0 ? -1:1
            grid(fine ? 12:5,fine ? 13:6,tints[k],neck,closed:false){u,v in
                let bend=sin(v*Float.pi)
                let x=side*(0.049+0.025*bend-0.029*v)+(u-0.5)*(0.073+0.012*v)
                let y=1.213+0.05*side+v*(0.219-0.05*side)+0.016*u
                let roll=sin(9.1*u+2.3*v)*0.0052+cos(15*u-v)*0.003
                return front(x,y,0.034+Float(k)*0.008+roll)
            }
        }
        for k in 0..<3 {
            let side:Float=k%2==0 ? -1:1
            grid(fine ? 41:16,fine ? 8:4,tints[k],neck){u,v in
                let a=2*Float.pi*u
                let cross=0.02*side*sin(a+0.15)+0.004*sin(5*a)
                let y=1.375+Float(k)*0.035+v*0.047+cross+0.026*(1-cos(a))
                let bulge=0.008*sin(v*Float.pi)+0.004*cos(6*a+v*4)
                let w=0.115-0.015*Float(k)+bulge
                let z=0.138-0.025*Float(k)+bulge
                return [sin(a)*w,y,0.023+cos(a)*z]
            }
        }
    }
}
