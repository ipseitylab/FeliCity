import simd
import Foundation

extension PersonMesh {
    mutating func cityBike(_ frame:CycleFrame) {
        let shared=frame.mode == .shared
        let a=frame.rear,b=frame.bottom,c=frame.front,s=frame.saddle
        let k=frame.steeringAxis
        let seat=lerp(b,s,0.748)
        let crown=k+V3(0,0.04,-0.011),neck=k+V3(0,-0.119,0.039)
        roadWheel(frame,front:false);roadWheel(frame,front:true)
        let n=close ? 10:middle ? 7:4
        cord(b,s,0.016,Hardware.chrome,0,sides:n)
        cord(b,seat,0.025,Hardware.lacquer,0,sides:n)
        cord(neck,crown,0.033,Hardware.lacquer,0,sides:n)
        if shared {
            // Low step-through and a protected drivetrain. Local hire bikes
            // have a front basket, skirt panel and rear-wheel smart lock.
            pipe(b+V3(0,0.144,-0.029),[0,0.313,0.116],k,0.042,Hardware.lacquer,0)
            pipe(b,[0,0.282,0.207],neck,0.03,Hardware.lacquer,0)
        } else {
            cord(b,neck,0.029,Hardware.lacquer,0,sides:n)
            cord(seat,lerp(neck,crown,0.66),0.022,Hardware.lacquer,0,sides:n)
            if middle {
                for i in 0...3 {
                    let v=Float(i)
                    cord(lerp(b,neck,0.45+v*0.054),lerp(b,neck,0.479+v*0.054),0.03,i<2 ? 0xd7d9d4:Hardware.accent,0,sides:n)
                }
            }
        }
        let pivot=frame.steeringAxis
        let dash=V3(0,frame.grip(1).y-0.033,pivot.z-0.029)
        cord(pivot,dash,0.018,Hardware.graphite,3,sides:n)
        cord(dash,dash+V3(0,0.014,0.062),0.024,Hardware.accent,3,sides:n)
        for sign:Float in [-1,1] {
            let rear=a+V3(0.057*sign,0,0),front=c+V3(0.049*sign,0,0)
            cord(rear,seat,0.0116,Hardware.lacquer,0,sides:n)
            cord(rear,b,0.014,Hardware.lacquer,0,sides:n)
            pipe(front,front+V3(sign*0.013,0.197,-0.088),neck,0.0178,shared ? Hardware.lacquer:Hardware.accent,3)
            let grip=frame.grip(sign)
            pipe(dash+V3(0,0.011,0.061),dash+V3(sign*0.198,0.023,0.083),grip,0.0134,Hardware.chrome,3)
            cord(grip-V3(0.069*sign,0,0),grip+V3(0.071*sign,0,0),0.019,Hardware.rubber,3,sides:n)
            if middle {
                cord(grip+V3(0.061*sign,0,0),grip+V3(0.073*sign,0,0),0.0194,Hardware.accent,3)
                let clamp=grip-V3(sign*0.081,0,0)
                pipe(clamp,clamp+V3(sign*0.013,-0.039,0.064),grip+V3(0.033*sign,-0.068,0.043),0.006,Hardware.nickel,3)
                pipe(clamp,[sign*0.021,0.817,0.54],k,0.0036,Hardware.rubber,3)
                cord(rear,a+V3(0.084*sign,0,0),0.01,Hardware.chrome,0)
                if shared {
                    cord(rear,a+V3(0.027*sign,0.172,-0.298),0.0039,Hardware.nickel,0)
                    cord(front,c+V3(0.024*sign,0.089,0.327),0.0039,Hardware.nickel,3)
                    let cheek=a+V3(sign*0.047,0.196,0)
                    panel(cheek+[0,-0.08,-0.133],cheek+[0,-0.08,0.156],cheek+[0,0.104,0.132],cheek+[0,0.102,-0.117],Hardware.accent,0)
                    for i in 0..<3 {
                        let q=cheek+V3(0.003*sign,0,Float(i-1)*0.045)
                        cord(q+[0,0,0],q+[0,0.069,0.024],0.013,Hardware.lacquer,0,sides:4)
                    }
                }
            }
        }
        if lod<3 {
            // Saddle nose, rolled edge, seat rails and front reflector.
            casing([[-0.119,0.016,0.009,-0.024],[-0.085,0.087,0.031,-0.016],
                    [-0.047,0.099,0.034,-0.017],[0.048,0.044,0.021,-0.027],
                    [0.135,0.022,0.014,-0.018],[0.146,0.004,0.006,-0.018]],Hardware.graphite,0,offset:s)
            oval(k+[0,0.061,0.033],[0.031,0.037,0.042],Hardware.graphite,3,7)
            oval(k+[0,0.061,0.068],[0.026,0.025,0.011],Hardware.lamp,3,7)
            oval(s+[0,-0.104,-0.022],[0.031,0.016,0.012],Hardware.tail,0,7)
            // Crank arms orbit the bottom bracket while the pedals remain
            // level. Shoes are placed relative to these two same anchors.
            for i in 0...1 {
                let sign:Float=i==0 ? -1:1
                let x=sign*0.087
                let p=frame.pedal(sign,0)
                cord(b+V3(x,0,0),p+V3(x-p.x,0,0),0.013,Hardware.graphite,4,sides:n)
                cord(p-V3(0.056*sign,0,0),p+V3(0.052*sign,0,0),0.016,Hardware.rubber,5+i,sides:6)
                if middle {
                    for z:Float in [-0.029,0.029] {
                        cord(p+V3(-0.045,0,z),p+V3(0.041,0,z),0.007,Hardware.graphite,5+i)
                    }
                }
            }
            let f=V3(0.073,0,0)
            cord(b-f,b+f,0.034,Hardware.graphite,0,sides:n)
            if middle {
                hoop(b+f,0.081,[0.007,0.011],Hardware.graphite,4,count:24,around:4)
                for i in 0..<5 {
                    let a=2*Float.pi*Float(i)/5
                    cord(b+f,b+f+V3(0,0.081*cos(a),0.081*sin(a)),0.0073,Hardware.chrome,4)
                }
                for sign:Float in [-1,1] {
                    cord(a+f+V3(0,sign*0.033,0),b+f+V3(0,sign*0.088,0),0.0055,Hardware.graphite,0)
                }
            }
        }
        if shared {hireKit(frame)}
        else if middle {
            let p=V3(-0.067,0.594,0.084)
            cord(p,p+[0,0.134,0],0.035,0x86959e,0,sides:9)
            oval(p+[0,0.134,0],[0.034,0.018,0.034],Hardware.chrome,0,8)
            cord(p+[0,0.14,0],p+[0,0.166,0],0.014,Hardware.graphite,0)
        }
    }

private mutating func hireKit(_ rig:CycleFrame) {
        let r=rig.radius
        let back=rig.rear,front=rig.front
        hoop(back,r+0.026,[0.037,0.006],Hardware.lacquer,0,count:rollSegments/2,around:4,arc:-1.49...1.24)
        hoop(front,r+0.024,[0.031,0.006],Hardware.lacquer,3,count:rollSegments/2,around:4,arc:-1.38...0.57)
        let hub=rig.bottom+V3(0.067,0,0)
        casing([[-0.488,0.016,0.029,0.023],[-0.398,0.02,0.037,0.029],
                [-0.106,0.028,0.061,0.032],[0.024,0.026,0.085,0.005],[0.086,0.018,0.018,-0.012]],Hardware.lacquer,0,offset:hub)
        let key=back+V3(0,0.238,0.176)
        oval(key,[0.082,0.091,0.069],Hardware.graphite,0,close ? 13:6)
        oval(key+[0,0.044,0.019],[0.086,0.053,0.067],Hardware.accent,0,7)
        let anchor=V3(0,0.821,0.587)
        let width:Float=0.186,len:Float=0.138
        let low:Float=0.727,high:Float=0.978
        func corner(_ i:Int,_ height:Float)->V3 {
            let t=(height-low)/(high-low)
            return [width*(i%3==0 ? -1:1)*(0.821+t*0.179),height,anchor.z+len*(i<2 ? -1:1)*(0.824+0.176*t)]
        }
        panel(corner(0,low),corner(1,low),corner(2,low),corner(3,low),Hardware.graphite,3)
        for i in 0..<4 {
            let j=(i+1)%4
            let p=corner(i,low),q=corner(j,low),u=corner(i,high),v=corner(j,high)
            cord(u,v,0.012,Hardware.accent,3)
            cord(p,u,0.01,Hardware.graphite,3)
            if middle {
                let bars=close ? 11:5
                for k in 1..<bars {
                    let f=Float(k)/Float(bars)
                    cord(lerp(p,q,f),lerp(u,v,f),0.0031,Hardware.graphite,3,sides:4)
                }
                for k in 1...3 {
                    let f=Float(k)/4
                    cord(lerp(p,u,f),lerp(q,v,f),0.0031,Hardware.graphite,3,sides:4)
                }
            }else{panel(p,q,v,u,Hardware.accent,3)}
        }
        if lod<3 {
            let mounting=anchor+V3(0,-0.093,-0.079)
            cord(mounting,rig.steeringAxis,0.026,Hardware.graphite,3)
            let top=anchor.z+len
            panel([-0.087,0.802,top],[0.087,0.802,top],[0.091,0.928,top+0.011],[-0.091,0.928,top+0.011],Hardware.lacquer,3)
            panel([-0.056,0.82,top+0.006],[0.056,0.82,top+0.006],[0.056,0.855,top+0.016],[-0.056,0.855,top+0.016],Hardware.lamp,3)
            let hinge=rig.bottom+V3(-0.043,-0.01,-0.141)
            let foot=hinge+V3(-0.118,-0.285,-0.059)
            cord(hinge,foot,0.0121,Hardware.graphite,7)
            oval(foot,[0.028,0.012,0.026],Hardware.rubber,7,7)
        }
        if close {
            let tag=V3(0.003,1.042,0.359)
            let x=V3(0.039,0,0),z=V3(0,0,0.044)
            panel(tag-x-z,tag+x-z,tag+x+z,tag-x+z,0xe8e8d9,3)
            for j in 0..<7 {for i in 0..<7 where hashF(851+j*37+i)>0.54 {
                let p=tag+V3(Float(j-3)*0.0098,0.001,Float(i-3)*0.011)
                let a=x*0.115,b=z*0.118
                panel(p-a-b,p+a-b,p+a+b,p-a+b,0x243436,3)
            }}
            oval(back+[0,0.154,-0.318],[0.023,0.041,0.013],Hardware.tail,0,8)
            for side:Float in [-1,1] {
                let pin=key+V3(0.083*side,0.018,0)
                oval(pin,[0.004,0.021,0.023],Hardware.chrome,0,7)
                oval(pin+V3(0.004*side,0,0),[0.002,0.017,0.019],Hardware.graphite,0,7)
            }
        }
    }
    mutating func standingScooter(_ rig:CycleFrame) {
        let neck=rig.steeringAxis
        let front=rig.front,back=rig.rear
        roadWheel(rig,front:true)
        roadWheel(rig,front:false)
        casing([[-0.423,0.056,0.024,0.12],[-0.316,0.097,0.029,0.121],
                [0.264,0.097,0.029,0.121],[0.36,0.049,0.027,0.146]],Hardware.lacquer,0,power:0.428)
        panel([-0.093,0.155,-0.329],[0.093,0.155,-0.329],[0.093,0.155,0.317],[-0.093,0.155,0.317],Hardware.rubber,0)
        hoop(back,0.149,[0.036,0.008],Hardware.accent,0,count:14,around:4,arc:-1.18...0.997)
        let foot=lerp(neck,front,0.837)
        pipe([0,0.131,0.227],[0,0.19,0.419],foot,0.032,Hardware.lacquer,0)
        let bar=V3(0,rig.grip(1).y,rig.grip(1).z)
        cord(foot,bar,0.021,Hardware.lacquer,3,sides:9)
        for s:Float in [-1,1] {
            cord(front+V3(s*0.041,0,0),foot,0.016,Hardware.accent,3)
            cord(back+V3(s*0.041,0,0),[s*0.058,0.12,-0.326],0.018,Hardware.lacquer,0)
            let grip=rig.grip(s)
            cord(grip,bar,0.014,Hardware.graphite,3)
            cord(grip-V3(0.085*s,0,0),grip+V3(0.048*s,0,0),0.019,Hardware.rubber,3)
        }
        if middle {
            oval(bar+[0,-0.029,0.013],[0.044,0.075,0.036],Hardware.graphite,3,10)
            oval(bar+[0,-0.026,0.046],[0.034,0.018,0.01],Hardware.lamp,3,9)
            oval(back+[0,0.082,-0.129],[0.027,0.024,0.01],Hardware.tail,0,9)
            pipe(rig.grip(-1)+[0.037,0,0],[-0.073,1.039,0.422],neck,0.0039,Hardware.rubber,3)
            let collar=lerp(foot,bar,0.196)
            cord(collar,collar+[0,0.038,-0.006],0.026,Hardware.accent,3,sides:9)
            for s:Float in [-1,1] {
                let x=s*0.098
                cord([x,0.123,-0.291],[x,0.123,0.247],0.005,Hardware.reflector,0)
            }
        }
    }
}
