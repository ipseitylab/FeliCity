import Foundation
import simd

extension Exterior {
    /// Each path has its own inclined steel arch and two abutments.
    /// A round belvedere joins all four approaches at the same elevation.
    mutating func meetingBridge() {
        slab(0,0,0.028,71.89,51.89,Finish.grass)
        let terrace=Loop(.zero,[29.743,21.131],16.416,segments:12)
        let water=Loop(.zero,[23.871,16.467],12.724,segments:12)
        volume(terrace,0.024,0.212,Finish.limestone,roof:Finish.deck)
        slab(0,21.265,0.197,9.44,9.369,Finish.limestone)
        frame(water.scaled(1.062),water,0.21,0.263,Finish.white,top:Finish.limestone)
        volume(water,0.189,0.229,Finish.slate,roof:Finish.pool)
        let hub:Float=6.56,level:Float=1.492
        let width:Float=1.918
        let opening=asin(width/hub)
        let bearing=atan(Float(11)/24)
        post(0,0,0.225,level-0.364,2.881,Finish.slate,sides:28)
        tube([0,0.39,0],[0,level-0.269,0],2.943,5.667,Finish.limestone,sides:28)
        post(0,0,level-0.314,level,hub,Finish.ceramic,sides:64,cap:Finish.limestone)
        ring(0,0,level+0.008,hub-0.532,0.124,Finish.brass,sides:56)
        ring(0,0,level+0.011,hub-0.751,0.034,Finish.brass,sides:56)
        for side:Float in [-1,1] {
            let metal=side>0 ? 0xd35e4b:Finish.ceramic
            let axis=V2(cos(bearing),side*sin(bearing))
            meetingSpan(axis,side,metal,hub,width,level)
            // Two inlaid rings cross, alternating over and under at the joints.
            for i in 0..<44 {
                let a=Float(i)*Float.pi/22,b=Float(i+1)*Float.pi/22
                let y=level+(sin(a)*side>0 ? 0.037:0.018)
                let x=1.426*side
                let p=V3(x,y,0),u=V3(cos(a),0,sin(a)),v=V3(cos(b),0,sin(b))
                quad(p+u*1.953,p+v*1.953,p+v*2.237,p+u*2.237,side>0 ? 0xd35e4b:Finish.brass)
            }
        }
        tier=1
        for i in 0...3 {
            let a=Float(i)*Float.pi/2
            let gap=(i%2==0 ? bearing:Float.pi/2-bearing)-opening
            let count=i%2==0 ? 2:10
            for j in 0..<count {
                let t=a-gap+2*gap*Float(j)/Float(count)
                let u=t+2*gap/Float(count)
                let p=V3(hub*cos(t),level,hub*sin(t))
                let q=V3(hub*cos(u),level,hub*sin(u))
                meetingRail(p,q)
            }
        }
        tier=0
        meetingPromenade(water)
        datum=level
    }

    private mutating func meetingSpan(_ axis:V2,_ side:Float,_ paint:Int,_ hub:Float,_ width:Float,_ level:Float) {
        let dist=length(V2(24,11)),start=sqrt(hub*hub-width*width)
        let normal=perp(axis)*side
        let lengthwise=dist-start
        // Continuous 3.84 m deck, with a smooth transition at the landing.
        func deck(_ x:Float,_ lateral:Float)->V3 {
            let t=(abs(x)-start)/lengthwise
            let y=level-(level-0.241)*t*(1.427-0.427*t)
            return xyz(axis*x+normal*lateral,y)
        }
        let drop=V3(0,0.314,0)
        for end:Float in [-1,1] {
            let footing=axis*(dist*end)+normal*2.477
            post(footing.x,footing.y,0.129,0.738,0.914,Finish.slate,sides:10,cap:Finish.brass)
            let n=16
            for i in 0..<n {
                let a=end*(start+lengthwise*Float(i)/Float(n))
                let b=end*(start+lengthwise*Float(i+1)/Float(n))
                let p=deck(a,width),q=deck(b,width)
                let s=deck(a,-width),r=deck(b,-width)
                quad(p,q,r,s,Finish.timber)
                quad(p-drop,q-drop,r-drop,s-drop,Finish.pale)
                for (u,v) in [(p,q),(s,r)] {
                    quad(u,v,v-drop,u-drop,paint)
                    tier=1
                    meetingRail(u,v)
                    tier=2
                    let light=V3(0,0.237,0)
                    tube(u-light,v-light,0.042,0.042,Finish.beacon,sides:4)
                    if i==n-1 {tube(v,v+V3(0,1.129,0),0.052,0.052,Finish.steel,sides:4)}
                    tier=0
                }
                if i==n-1 {quad(q,r,r-drop,q-drop,Finish.slate)}
            }
        }
        // The closed section narrows towards the crown. Sweep its four
        // corners in the arch plane to avoid open joints at the hangers.
        let rise:Float=side>0 ? 15.218:12.392
        let count=40
        func rib(_ i:Int,_ edge:Float,_ face:Float)->V3 {
            let f=Float(i)*2/Float(count)-1
            let parabola=1-f*f
            let radial=normalize(V2(2*rise*f,dist))
            let depth:Float=(1.328-0.366*parabola)*edge
            let x=dist*f+radial.x*depth
            let y=0.49+rise*parabola+radial.y*depth
            let offset:Float=2.477+parabola*5.971+face*(0.578-0.131*parabola)
            return xyz(axis*x+normal*offset,y)
        }
        for i in 0..<count {
            let a=rib(i,-0.5,-1),b=rib(i,0.5,-1),c=rib(i,0.5,1),d=rib(i,-0.5,1)
            let e=rib(i+1,-0.5,-1),f=rib(i+1,0.5,-1),g=rib(i+1,0.5,1),h=rib(i+1,-0.5,1)
            quad(a,b,f,e,paint)
            quad(d,c,g,h,paint)
            quad(b,c,g,f,side>0 ? 0xe58269:Finish.pearl)
            quad(a,d,h,e,Finish.brass)
            tier=1
            tube(a,e,0.079,0.079,Finish.beacon,sides:4)
            tube(d,h,0.069,0.069,Finish.brass,sides:4)
            if i%2==0,abs(i-count/2)>=5,i>0 {
                let x=dist*(Float(i)*2/Float(count)-1)
                let anchor=deck(x,width)
                let socket=lerp(a,d,0.512)
                tube(anchor,socket,0.058,0.058,Finish.steel,sides:5)
                tier=2
                tube(anchor,lerp(anchor,socket,0.107),0.115,0.085,Finish.charcoal,sides:5)
                tube(socket,lerp(socket,anchor,0.043),0.137,0.137,Finish.steel,sides:5)
                if i%4==0 {glow(anchor.x,anchor.z,anchor.y+0.433)}
            }
            tier=0
        }
    }

    private mutating func meetingRail(_ p:V3,_ q:V3) {
        let cap=V3(0,1.129,0)
        tube(p,p+cap,0.053,0.053,Finish.steel,sides:4)
        tube(p+cap,q+cap,0.057,0.057,Finish.cedar,sides:5)
        tier=2
        for y:Float in [0.237,0.518,0.812] {
            let r=V3(0,y,0)
            quad(p+r,q+r,q+r+V3(0,0.034,0),p+r+V3(0,0.034,0),Finish.steel)
        }
        tier=1
    }

    private mutating func meetingPromenade(_ water:Loop) {
        // One shaded garden to sit in and two matching beds at the street.
        for side:Float in [-1,1] {
            let c=V2(side*14.46,20.904)
            let bed=Loop(c,[8.701,2.892],2.846,rotation:-side*0.218)
            volume(bed,0.021,0.574,Finish.limestone,roof:Finish.planted)
            for i in -1...1 {
                let p=c+V2(Float(i)*5.448,-side*Float(i)*1.202)
                tree(p.x,p.y,4.363+0.384*Float(i),0.541)
            }
            let bank=Loop([side*30.625,0],[3.216,8.524],3.149)
            volume(bank,0.017,0.571,Finish.white,roof:Finish.planted)
            for i in -1...1 {tree(31.19*side,Float(i)*5.46,5.374+sin(Float(i)),0.511)}
            for x:Float in [14.638,20.383,25.532,30.212] {
                tree(x*side,-22.673+(x-14.64)*0.396,5.112+sin(x))
            }
            tree(30.491*side,15.576,5.962)
            tier=1
            for plot in [bed,bank] {
                plot.scaled(0.848).along(1.173) {p,u in
                    let delta=u*0.432
                    let height=0.83+0.17*sin(p.x+p.y)
                    let pigment=cos(p.x*3+p.y)>0 ? 0xb65e68:0xe6b4ac
                    beam(xyz(p-delta,height),xyz(p+delta,height),0.551,Finish.canopy,0.268)
                    tier=2
                    beam(xyz(p-delta*0.647,height+0.062),xyz(p+delta*0.647,height+0.062),0.328,pigment,0.069)
                    tier=1
                }
            }
            for j in -1...1 {
                let p=V2(26.883*side,Float(j)*3.614)
                gardenSeat(p,[0,1],V2(side,0))
            }
            tier=0
        }
        tier=1
        for x:Float in [-11,-5.5,0,5.5,11] {
            for z:Float in [-22.128,-18.928] {
                post(x,z,0.023,3.577,0.124,Finish.cedar,sides:6)
                glow(x,z,3.333)
            }
            block(x,-20.528,3.744,0.276,4.213,0.273,Finish.timber)
        }
        for z:Float in [-22.127,-18.925] {
            block(0,z,3.536,23.676,0.234,0.347,Finish.cedar)
        }
        for i in -2...1 {
            let x=Float(i)*5.5+2.75
            gardenSeat([x,-20.59],[1,0],[0,-1])
            slab(x,-20.902,0.171,4.74,3.413,Finish.limestone)
        }
        tier=2
        for i in -21...21 {
            let x=Float(i)*0.56
            block(x,-20.53,3.928,0.175,4.552,0.229,Finish.timber)
            if i%3==1 {block(x,-20.53,4.163,0.947,4.398,0.243,Finish.canopy)}
        }
        tier=1
        water.scaled(1.071).along(4.001) {p,_ in
            if abs(abs(p.y)-abs(p.x)*11/24)>4.47 {
                post(p.x,p.y,0.246,0.921,0.084,Finish.slate,sides:5)
                post(p.x,p.y,0.914,1.01,0.129,Finish.beacon,sides:5)
                glow(p.x,p.y,0.969)
            }
        }
        // Two small groups of water lilies sit clear of the bridge shadows.
        tier=2
        for i in 0..<36 {
            let f=Float(i)
            let x=sin(f*2.13)*4.75+cos(f*1.797)
            let z:Float=(i%2==0 ? 12.81:-12.81)+sin(1.779*f)*1.793
            post(x,z,0.23,0.27,0.321+0.065*sin(f),0x5a9267,sides:7)
            if i%4<2 {
                for j in 0..<6 {
                    let a=Float(j)*Float.pi/3
                    let p=V3(x,0.28,z)
                    let q=V3(cos(a),0,sin(a))
                    let delta=V3(-q.z,0,q.x)*0.097
                    let tip=p+q*0.224+V3(0,0.185,0)
                    quad(p,p+q*0.094-delta,tip,p+q*0.094+delta,0xf3adc0)
                }
            }
        }
        tier=0
    }

    private mutating func gardenSeat(_ center:V2,_ u:V2,_ back:V2) {
        let a=center-u*1.345,b=center+u*1.345
        beam(xyz(a,0.67),xyz(b,0.67),0.537,Finish.timber,0.105)
        beam(xyz(a+back*0.272,1.162),xyz(b+back*0.272,1.162),0.108,Finish.cedar,0.32)
        for side:Float in [-1,1] {
            let p=center+u*side*0.896
            beam(xyz(p-back*0.227,0.575),xyz(p+back*0.263,0.575),0.144,Finish.slate,0.412)
            tube(xyz(p+back*0.233,0.527),xyz(p+back*0.277,1.11),0.042,0.042,Finish.steel,sides:4)
        }
    }
}
