import Foundation
import simd

extension Exterior {
    mutating func radioFacility(_ type:ExchangeNode) {
        let high=type.profile.height
        switch type {
        case .municipalWiFi:hotspot()
        case .satelliteEarth:
            headHouse(x:0,z:-d*0.62,width:18,depth:6)
            dish([w*0.23,5,0.224*d],azimuth:0.43,elevation:0.72,radius:5.93)
            dish([-w*0.553,3.67,0.356*d],azimuth:1.23,elevation:0.97,radius:3.17)
            for x:Float in [-0.35,-0.13,0.09,0.31] {chiller(w*x,-d*0.62,3.73)}
        default:
            let panel=type == .urbanNR
            let n=type == .voiceGSM ? 4:3
            let root=V3(0,0,-d*0.26)
            if panel {
                tube(root,root+[0,high,0],0.525,0.22,Finish.steel,sides:14)
                post(0,root.z,0,0.81,1.33,Finish.concrete,sides:16)
            }else{lattice(n,root:root,height:high)}
            let rows=panel ? 1:2
            for row in 0..<rows {
                let y=high-2.9-Float(row)*4.37
                antennaRing(root+[0,y,0],broad:panel,count:type == .packetUMTS ? 6:3)
                if !panel {
                    tier=1
                    post(0,root.z,y-0.24,y-0.12,2.28,Finish.graphite,sides:16)
                    ring(0,root.z,y+0.92,2.217,0.084,Finish.alloy,sides:16)
                    for j in 0..<12 {
                        let a=Float(j)*Float.pi/6
                        post(sin(a)*2.21,root.z+cos(a)*2.21,y-0.16,y+0.92,0.042,Finish.steel,sides:5)
                    }
                    tier=0
                }
            }
            post(0,root.z,high-1.65,high+0.71,0.132,Finish.steel)
            post(0,root.z,high+0.71,high+1,0.157,Finish.beacon)
            glow(0,root.z,high+0.9)
            headHouse(x:0,z:d*0.489,width:w*1.15,depth:d*0.414)
            if !panel {dish(root+[1.31,high-10.66,0.54],azimuth:1.12,elevation:0.082,radius:1.08,base:false)}
        }
        tier=0
    }
    private mutating func headHouse(x:Float,z:Float,width:Float,depth:Float) {
        block(x,z,0.36,width+0.52,depth+0.52,0.36,Finish.concrete)
        block(x,z,3.48,width,depth,3.12,Finish.louvers,top:Finish.roof)
        block(x,z,3.71,width+0.22,depth+0.22,0.23,Finish.pale)
        tier=1
        block(x-width*0.27,z+depth/2,2.89,1.62,0.115,2.55,Finish.graphite)
        for k in 0..<4 {
            block(x+width*0.041+Float(k)*1.18,z+depth/2,2.93,1.01,0.14,2.3,Finish.shutter)
        }
        tier=2
        for k in 0..<3 {
            let offset=x+width/2-0.26-Float(k)*0.27
            post(offset,z+depth/2+0.125,0.3,3.4,0.054,Finish.alloy,sides:6)
        }
        tier=0
    }
}
extension Exterior {
    private mutating func lattice(_ n:Int,root:V3,height:Float) {
        let levels=Int(height/3.6)
        func corner(_ j:Int,_ f:Float)->V3 {
            let theta=2*Float.pi*Float(j)/Float(n)+0.8
            let r=mixF(n==4 ? 3.23:2.61,0.625,sqrt(f)*0.44+f*0.56)
            return root+V3(sin(theta)*r,f*height,cos(theta)*r)
        }
        for j in 0..<n {
            let a=corner(j,0)
            block(a.x,a.z,0.6,1.12,1.12,0.6,Finish.concrete)
            for i in 0..<levels {
                let low=Float(i)/Float(levels),high=Float(i+1)/Float(levels)
                let b=corner(j,low),c=corner(j,high)
                let e=corner(j+1,low),f=corner(j+1,high)
                let finish=n==4 && (i/2)%2==1 ? 0xae4531:Finish.pale
                tube(b,c,0.143-0.087*low,0.143-0.087*high,finish,sides:6)
                tube(b,f,0.056,0.042,finish,sides:4)
                tier=1
                tube(e,c,0.048,0.041,finish,sides:4)
                tube(c,f,0.062,0.062,Finish.steel,sides:4)
                tier=0
            }
        }
        tier=2
        for sign:Float in [-1,1] {post(sign*0.286,root.z,0,height-1,0.04,Finish.alloy,sides:5)}
        for y in stride(from:Float(0.44),to:height-1,by:0.43) {
            beam([-0.28,y,root.z],[0.28,y,root.z],0.08,Finish.steel,0.043)
        }
        tier=0
    }
private mutating func antennaRing(_ center:V3,broad:Bool,count:Int) {
        let depth:Float=broad ? 0.21:0.15
        let span:Float=broad ? 0.424:0.266
        let length:Float=broad ? 1.35:2.42
        let lever:Float=broad ? 0.95:2
        for j in 0..<count {
            let t=Float(j)*2*Float.pi/Float(count)+0.11
            let n=V3(sin(t),0,cos(t)),u=V3(cos(t),0,-sin(t)),v=V3(0,1,0)
            let panel=center+n*lever
            let low=panel-n*0.04,top=panel+v*length+n*0.071
            let a=low-u*span,b=low+u*span,c=top+u*span,d=top-u*span
            let r=n*depth
            quad(a,b,c,d,Finish.alloy);quad(a+r,b+r,c+r,d+r,Finish.pearl)
            quad(a,a+r,d+r,d,Finish.white);quad(b,b+r,c+r,c,Finish.white)
            quad(d,c,c+r,d+r,Finish.pale);quad(a,b,b+r,a+r,Finish.graphite)
            tier=1
            for y:Float in [0.22,length-0.25] {
                let start=center+v*y
                tube(start,start+n*(lever+0.04),0.061,0.061,Finish.graphite,sides:6)
            }
            if broad {
                let back=panel-n*0.217
                for k in -3...3 {
                    let p=back+Float(k)*u*0.096
                    tube(p+v*0.169,p+v*1.21,0.031,0.032,Finish.steel,sides:4)
                }
            }
            tier=2
            tube(low,low-v*0.23,0.039,0.039,Finish.charcoal,sides:6)
            tube(low-v*0.23,center-v*0.04,0.03,0.028,Finish.charcoal,sides:5)
            tier=0
        }
    }
    private mutating func dish(_ p:V3,azimuth a:Float,elevation e:Float,radius r:Float,base:Bool=true) {
        let u=V3(cos(a),0,-sin(a)),axis=V3(sin(a)*cos(e),sin(e),cos(a)*cos(e))
        let v=cross(axis,u)
        let cuts=base ? 36:14
        let rings=base ? 7:3
        func point(_ j:Int,_ k:Int)->V3 {
            let t=Float(j)*2*Float.pi/Float(cuts),s=Float(k)/Float(rings)
            return p+(cos(t)*u+sin(t)*v)*(s*r)+axis*(0.29*r*s*s)
        }
        for j in 0..<cuts {
            for k in 0..<rings {
                let a=point(j,k),b=point(j+1,k),c=point(j+1,k+1),d=point(j,k+1)
                let white=j%6==0 ? Finish.pearl:Finish.white
                if k==0 {tri(a,c,d,white)}else{quad(a,b,c,d,white)}
                if base && j%3==0 {
                    tier=1
                    tube(a-axis*0.052,d-axis*0.052,0.076,0.061,Finish.alloy,sides:5)
                    tier=0
                }
            }
            let a=point(j,rings),b=point(j+1,rings)
            quad(a,b,b-axis*(0.032*r),a-axis*(0.032*r),Finish.steel)
        }
        let feed=p+axis*r*0.82
        for j in 0..<4 {tube(point(j*cuts/4,rings),feed,0.013*r,0.008*r,Finish.graphite,sides:6)}
        tube(feed-axis*(r*0.084),feed+axis*(r*0.121),0.081*r,0.049*r,Finish.alloy,sides:12,cap:Finish.graphite)
        if base {
            post(p.x,p.z,0,0.38,r*0.693,Finish.concrete,sides:20)
            post(p.x,p.z,0.38,p.y-0.5,r*0.166,Finish.louvers,sides:16)
            let pivot=p-[0,r*0.29,0]
            for sign:Float in [-1,1] {
                let arm=p-axis*(r*0.062)+u*(r*0.275*sign)
                tube(pivot,arm,r*0.074,r*0.073,Finish.steel)
                tube(arm,arm+axis*r*0.18,r*0.119,r*0.136,Finish.alloy,sides:10)
            }
            ring(p.x,p.z,0.43,r*0.51,0.128,Finish.steel)
        }
    }
private mutating func hotspot(){
        block(0,0,0.08,2*w,2*d,0.08,Finish.tile)
        let plinth=Loop([0,-0.85],[4.26,2.13],1.69)
        volume(plinth,0.08,4.02,Finish.curtain,roof:Finish.slate)
        volume(Loop([0,-0.8],[5.16,3.13],1.935),4.02,4.28,Finish.pearl,roof:Finish.alloy)
        post(0,-0.8,4.21,6.12,0.166,Finish.steel)
        post(0,-0.8,6.12,7.03,0.394,Finish.white,sides:16)
        panels([0,-0.56],4.27,4)
        tier=1
        for s:Float in [-1,1] {
            block(3.21*s,3.54,0.58,3.08,0.76,0.42,Finish.cedar,top:Finish.timber)
            post(5.35*s,4.85,0.08,3.26,0.09,Finish.graphite)
            post(5.35*s,4.85,3.24,3.87,0.164,Finish.beacon)
            glow(5.35*s,4.85,3.34)
        }
        block(0,1.342,3.667,2.44,0.086,2.87,Finish.graphite)
        for i in 1...3 {
            let r=0.273*Float(i)
            func arc(_ j:Int)->V3 {
                let a=Float(j)*Float.pi/24
                return [r*sin(a),1.98+r*cos(a),1.431]
            }
            for k in -6..<6 {tube(arc(k),arc(k+1),0.054,0.054,0x8eeae6,sides:6)}
        }
        post(0,1.421,1.92,2.04,0.084,Finish.white)
        tier=0
    }
}
