import simd
import Foundation

extension CoachMesh {
    mutating func wideBody(_ f:TransportShape) {
        let rings=[58,39,21,12][lod],cuts=[83,48,26,13][lod]
        // More stations at each cap preserve the curvature of the radome.
        skin(rings,cuts,AutoFinish.ceramic){u,v in
            let t=0.5-0.5*cos(v*Float.pi)
            return f.body(t,u*2*Float.pi)
        }
        for sign:Float in [-1,1] {
            glazing(f,side:sign)
            transportWing(f,side:sign)
            transportTail(f,side:sign)
            for (i,x) in f.engineX.enumerated() {
                turbofan(f,side:sign,position:x,index:i)
            }
        }
        gearTrucks(f)
        if medium {
            let nozzle=f.body(0,0)-V3(0,f.vertical*0.088,0)
            tube(nozzle+[0,0,0.178],nozzle-[0,0,0.011],f.radius*0.132,AutoFinish.satin,other:f.radius*0.098,sides:12,cap:true)
            tube(nozzle,nozzle-[0,0,0.023],f.radius*0.079,AutoFinish.carbon,sides:12,cap:true)
            let at=f.body(0.51,0)
            bead(at,[0.141,0.116,0.104],AutoFinish.beacon,steps:7)
            if middle {
                bead(f.body(0.414,0),[0.512,0.232,1.199],AutoFinish.ceramic,steps:11)
                for k:Float in [0.327,0.569,0.672,0.8] {
                    let p=f.body(k,0)
                    quad(p-[0,0,0.26],p+[0,0.359,-0.191],p+[0,0.379,0.013],p+[0,0,0.221],AutoFinish.satin)
                }
            }
        }
    }
    private mutating func glazing(_ f:TransportShape,side s:Float) {
        let back:Float=f.short ? 0.872:0.904
        let mask=f.type == .pacificCargo
        // At each height intersect the glazing with the tapered hull.
        // Azimuth tends to zero at the centre mullion so both panels meet,
        // including on the lower cockpit of the double-deck aircraft.
        func cockpit(_ u:Float,_ v:Float,_ offset:Float)->V3 {
            let lip:Float=f.twin ? -0.061:f.short ? 0.127:0.156
            let depth:Float=f.twin ? 0.232:f.short ? 0.412:0.319
            let y=lip+depth*(1-v)+(1-u)*0.049-0.022*sin(Float.pi*u)
            let base=back+(v-0.6)*0.006+(f.short ? 0.016:0.012)*pow(2*v-1,4)*(1-u)
            let start=f.body(base,Float.pi/2).y
            let taper=f.body(base,0).y-start
            let a=acos(clamp((f.axis+f.vertical*y-start)/taper,-1,1))
            let theta=s*a*(1-u)
            let goal=f.axis+f.vertical*y
            var lo=base,hi:Float=1
            for _ in 0..<17 {
                let middle=(lo+hi)/2
                if f.body(middle,theta).y>goal {lo=middle}else{hi=middle}
            }
            let p=f.body((lo+hi)/2,theta,offset)
            return p+[0,0,offset*u]
        }
        if mask && medium {
            skin(22,6,0x14212a){u,v in cockpit(1.077*u-0.077,1.29*v-0.16,0.028)}
        }
        skin(middle ? 24:9,middle ? 8:4,AutoFinish.blackGlass){u,v in cockpit(u,v,0.048)}
        if middle {
            for u:Float in [0,0.255,0.544,1] where u != 1 || s>0 {
                let path=(0...9).map{cockpit(u,Float($0)/9,0.059)}
                edge(path,u==1 ? 0.049:0.035,mask ? AutoFinish.trim:AutoFinish.ceramic)
            }
            for v:Float in [0,1] {edge((0...26).map{cockpit(Float($0)/26,v,0.057)},0.024,AutoFinish.trim)}
        }
        if detail {
            let wiper=(0...7).map{cockpit(0.96-Float($0)*0.0412,0.892,0.071)}
            edge(wiper,0.014,AutoFinish.carbon,sides:5)
            tube(cockpit(0.594,1.12,0.058),wiper[4],0.016,AutoFinish.trim,sides:6)
            let seam=(0...30).map{i in f.body(0.977-0.021*Float(i)/30,s*Float(i)*Float.pi/30,0.013)}
            edge(seam,0.009,0x949fa7,sides:4)
        }
        if !medium {return}
        let band:Float=f.twin ? 1.989:f.cargo ? 1.45:1.816
        func ribbon(_ u:Float,_ v:Float,_ r:Float)->V3 {
            let wave=0.776*pow(1-u,5.2)+0.106*sin(4.3*u)-0.062
            return f.body(0.019+0.94*u,s*(band-wave+v*0.136),r)
        }
        skin(middle ? 60:30,2,AutoFinish.transitLine){u,v in ribbon(u,v,0.037)}
        skin(middle ? 49:24,1,0x9eafb4){u,v in ribbon(u,1.29+v*0.22,0.029)}
        if !middle {return}
        if !f.cargo {
            let deck:[Float]=f.twin ? [f.deck,1.036]:[f.deck]
            for (tier,angle) in deck.enumerated() {
                let doors=tier==0 ? f.cabinDoors:[0.249,0.435,0.715,0.861]
                let low:Float=tier==0 ? 0.198:0.232
                let n=Int(f.size*(0.881-low)/(f.short ? 0.675:0.703))
                for i in 0..<n {
                    let t=mixF(low,0.881,Float(i)/Float(n))
                    if doors.contains(where:{abs(t-$0)*f.size<0.854}) {continue}
                    let h:Float=f.type == .oceanJet ? 0.238:0.183
                    portal(f,s,t,angle,h:h,w:h*0.714)
                }
                for x in doors {hatch(f,s,x,angle+0.116,width:1.119,height:1.972)}
            }
        }else{
            hatch(f,s,0.876,1.28,width:1.16,height:2.006)
            if s>0 {
                let t:Float=f.type.folding ? 0.711:0.274
                hatch(f,s,t,1.389,width:4.45,height:3.16)
                for z:Float in [0.299,0.732] {
                    hatch(f,-s,z,2.236,width:2.848,height:1.69)
                }
            }
            if detail {
                for i in 0..<9 {
                    let x=0.473+Float(i)*0.0126
                    skin(2,2,AutoFinish.transitLine){u,v in
                        f.body(x+u*0.0054+v*0.0083,s*(0.922+v*0.319),0.018)
                    }
                }
            }
        }
        if detail {
            for t:Float in [0.179,0.337,0.683,0.904] {
                let path=(0...30).map{f.body(t,s*Float($0)*Float.pi/30,0.012)}
                edge(path,0.007,0xbac2c3,sides:3)
            }
            for theta:Float in [1.412,2.178] {
                let p=f.body(0.936,s*theta,0.071)
                tube(p,p+V3(-s*0.161,0,0.44),0.026,AutoFinish.chrome,other:0.011,sides:5)
            }
        }
    }
    private mutating func portal(_ f:TransportShape,_ sign:Float,_ x:Float,_ angle:Float,h:Float,w:Float) {
        let center=f.body(x,sign*angle,0.051)
        func rim(_ theta:Float,_ factor:Float)->V3 {
            let t=x+sin(theta)*w*factor/f.size
            return f.body(t,sign*(angle+cos(theta)*h*factor/f.vertical),0.044)
        }
        // A common smooth normal on both sides of the bezel avoids a
        // starburst of flat triangle highlights in every cabin window.
        func pane(_ p:V3,_ mat:Int){
            let theta=atan2(-p.x/f.radius,(p.y-f.axis)/f.vertical)
            let t=p.z/f.size+0.5
            let radial=f.body(t,theta+0.002)-f.body(t,theta-0.002)
            let run=f.body(t+0.0005,theta)-f.body(t-0.0005,theta)
            vertex(p,normalize(cross(radial,run)),mat)
        }
        let n=detail ? 11:6
        let glass=AutoFinish.blackGlass
        for j in 0..<n {
            let t=Float(j)*2*Float.pi/Float(n),u=Float(j+1)*2*Float.pi/Float(n)
            let a=rim(t,1),b=rim(u,1)
            pane(center,glass);pane(a,glass);pane(b,glass)
            if detail {
                let c=rim(u,1.15),d=rim(t,1.15)
                for p in [a,b,c,a,c,d] {pane(p,AutoFinish.satin)}
            }
        }
    }
    private mutating func hatch(_ f:TransportShape,_ s:Float,_ x:Float,_ angle:Float,width:Float,height:Float) {
        let dx=width/f.size*0.5,h=height/f.vertical*0.5
        for t:Float in [-1,1] {
            let points=(0...11).map{j in f.body(x+dx*t,s*(angle+h*(Float(j)/5.5-1)),0.052)}
            edge(points,0.017,0x485259,sides:4)
            tube(f.body(x-dx,s*(angle+t*h),0.052),f.body(x+dx,s*(angle+t*h),0.052),0.018,0x5d686d,sides:4)
        }
        let p=f.body(x+0.218*dx,s*(angle+h*0.18),0.07)
        tube(p,p+[0,0,0.206],0.029,AutoFinish.trim,sides:6)
        if width<1.42 {portal(f,s,x,angle-0.15,h:0.148,w:0.113)}
    }
}
