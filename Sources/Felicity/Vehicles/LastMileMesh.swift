import simd
import Foundation

extension CoachMesh {
    mutating func lastMile() {
        let mat=AutoFinish.paint,dark=AutoFinish.carbon,metal=AutoFinish.alloy
        let n=[16,10,8,5][lod]
        if model == .deliveryBot {
            coachHull(0.564,0.189,1.586,-1.187,1.19,front:0.096,back:0.038,glass:0.953,rail:false,solid:true)
            box([0,0.289,0],[0.982,0.189,2.124],dark)
            if middle {lockerTrim()}
            if medium {
                for side:Float in [-1,1] {
                    let x:Float=side*0.558
                    for z:Float in [-0.736,0,0.736] {
                        box([x,0.877,z],[0.06,0.782,0.695],AutoFinish.trim)
                        box([x+side*0.021,0.872,z],[0.023,0.761,0.677],mat)
                        box([x+side*0.03,1.073,z],[0.038,0.094,0.677],AutoFinish.band)
                        if middle {
                            missionMark([x+side*0.034,0.854,z],r:0.149,side:side)
                            agency([x+side*0.037,0.656,z],side:side,length:0.376,height:0.061)
                            box([x+side*0.035,1.173,z-0.211],[0.032,0.054,0.091],0x31746b)
                        }
                    }
                    box([0,1.147,side*1.134],[0.837,0.218,0.132],dark)
                    for s:Float in [-1,1] {
                        let p=V3(0.351*s,0.567,side*1.187)
                        box(p,[0.193,0.067,0.052],side>0 ? AutoFinish.led:AutoFinish.tail)
                        bead([s*0.187,1.161,side*1.192],[0.062,0.058,0.041],AutoFinish.lens,steps:8)
                    }
                }
                tube([0,1.542,0.681],[0,1.72,0.681],0.138,dark,sides:n,cap:true)
                tube([0,1.668,0.681],[0,1.698,0.681],0.143,AutoFinish.led,sides:n)
                tube([0,1.493,-0.716],[0,1.618,-0.716],0.076,AutoFinish.amber,sides:n,cap:true)
            }
            wheels(track:1.021,axles:[-0.773,0.758],radius:0.233,tire:0.172,spokes:5)
            return
        }
        let scooter=model == .courierScooter
        let radius:Float=scooter ? 0.247:0.302
        let front:Float=0.71
        let rear:Float = -0.708
        let saddle:Float=scooter ? 0.718:0.797
        let frame=V3(0,saddle-0.123,-0.359)
        let neck=V3(0,0.911,0.457)
        let trim=AutoFinish.trim
        wheels(track:0,axles:[front,rear],radius:radius,tire:0.154,spokes:6)
        tube(frame,[0,0.287,0.024],0.119,dark,other:0.092,sides:n)
        tube([0,0.287,0.024],neck,0.099,mat,other:0.073,sides:n)
        bead(frame,[0.224,0.121,0.461],mat,steps:n)
        bead([0,saddle,-0.316],[0.193,0.081,0.368],trim,steps:n)
        if scooter {
            box([0,0.298,0.04],[0.331,0.09,0.496],dark)
            bead([0,0.718,0.514],[0.24,0.326,0.158],mat,steps:n)
        }else{
            bead([0,0.789,0.179],[0.211,0.214,0.359],mat,steps:n)
            box([0,0.474,0.016],[0.354,0.292,0.335],AutoFinish.grille)
        }
        tube(neck,[0,1.07,0.391],0.052,trim,sides:6)
        for s:Float in [-1,1] {
            let out=V3(0.096*s,0,0)
            tube(out+[0,radius,front],neck+out,0.037,metal,sides:8)
            tube(out+[0,radius,rear],frame+out,0.038,dark,sides:7)
            let handle=V3(s*0.341,1.076,0.306)
            tube([0,1.076,0.391],handle,0.023,metal,sides:7)
            if middle {
                tube(handle,handle+[s*0.064,0.163,0.087],0.014,trim,sides:4)
                bead(handle+[s*0.064,0.163,0.087],[0.074,0.049,0.031],metal,steps:7)
                tube(out+[0,radius+0.015,rear],frame+out+[0,0.033,-0.217],0.025,metal,sides:6)
                if !scooter && s>0 {
                    tube([0.19,0.301,-0.116],[0.196,0.441,-0.713],0.045,metal,other:0.067,sides:10,cap:true)
                }
            }
        }
        if medium {
            bead([0,0.966,0.556],[0.114,0.092,0.138],trim,steps:n)
            bead([0,0.973,0.671],[0.094,0.067,0.044],AutoFinish.led,steps:8)
            bead([0,saddle-0.072,-0.821],[0.106,0.036,0.059],AutoFinish.tail,steps:8)
            skin(n,4,mat){t,u in
                let a=mixF(0.641,2.513,t)
                let r=radius+0.039
                return V3((u-0.5)*0.206,radius+r*sin(a),front+r*cos(a))
            }
        }
        let pack=V3(0,saddle+0.258,-0.696)
        joint = -6
        box(pack,[0.586,0.461,0.526],mat)
        box(pack+[0,0.186,0],[0.606,0.072,0.536],AutoFinish.band)
        if medium {
            for s:Float in [-1,1] {
                missionMark(pack+V3(s*0.296,0.037,0),r:0.117,side:s)
                if middle {agency(pack+V3(s*0.297,-0.094,0),side:s,length:0.285,height:0.067)}
                box(pack+[0.291*s,-0.19,0],[0.017,0.023,0.527],AutoFinish.reflector)
            }
        }
        joint=0
        if middle {bikeEquipment(rear:rear,front:front,radius:radius,saddle:saddle,neck:neck,pack:pack,scooter:scooter)}
        rider(saddle:saddle,scooter:scooter)
    }
}
extension CoachMesh {
    mutating func lockerTrim(){
        let metal=AutoFinish.satin,trim=AutoFinish.trim,optic=AutoFinish.optic
        let dark=AutoFinish.blackGlass
        for side:Float in [-1,1]{
            let x:Float=side*0.589
            for z:Float in [-0.736,0,0.736]{
                let screen=V3(x,1.192,z-0.218)
                box(screen,[0.046,0.093,0.144],dark)
                box(screen+[side*0.022,0,0],[0.016,0.062,0.099],0x238d82)
                box(screen+[side*0.032,0.031,0],[0.007,0.009,0.071],AutoFinish.led)
                for h:Float in [0.618,1.175] {
                    let p=V3(x,h,z+side*0.279)
                    box(p,[0.022,0.062,0.033],metal)
                }
                if detail {
                    box([x,1.199,z+0.051],[0.041,0.065,0.188],dark)
                    box([x+side*0.018,1.202,z+0.051],[0.021,0.03,0.16],metal)
                    for i in 0..<6 {
                        let j=Float(i)*0.066
                        box([x+side*0.006,0.551,z+j-0.166],[0.008,0.009,0.043],AutoFinish.trim)
                    }
                }
            }
            // Two separate optical clusters, a light diffuser and a low skid.
            let z=side*1.202
            box([0,0.443,z-side*0.051],[0.886,0.115,0.108],trim)
            box([0,0.44,z+side*0.004],[0.827,0.031,0.021],side>0 ? metal:AutoFinish.tail)
            box([0,1.147,z+side*0.001],[0.831,0.191,0.014],dark)
            for sign:Float in [-1,1] {
                let p=V3(sign*0.187,1.158,z+side*0.013)
                let f=V3(0,0,side*0.015)
                tube(p-f,p,0.054,metal,sides:12,cap:true)
                tube(p,p+f,0.043,optic,sides:12,cap:true)
                tube(p+f,p+f*1.146,0.031,dark,sides:9,cap:true)
                bead(p+f+[0.007,0.01,0.006*side],[0.009,0.009,0.004],AutoFinish.chrome,steps:6)
                let lamp=V3(sign*0.342,0.846,side*1.169)
                box(lamp,[0.144,0.174,0.058],trim)
                for i in 0..<3{
                    let u=lamp+V3(0,Float(i-1)*0.043,0.031*side)
                    box(u,[0.117,0.022,0.014],i==2 ? AutoFinish.amber:side>0 ? AutoFinish.led:AutoFinish.tail)
                }
            }
            skin(1,1,AutoFinish.serviceCode){u,v in [side*(u-0.5)*0.418,0.887-v*0.129,side*1.196]}
            for i in 0..<7 {
                let x=Float(i-3)*0.054
                box([x,1.149,z+side*0.017],[0.017,0.042,0.016],0x50d0be)
            }
            let vent=V3(side*0.36,1.563,-0.211)
            box(vent,[0.139,0.056,0.825],metal)
            if detail{
                for j in 0..<15{
                    box(vent+[0,0.029,Float(j-7)*0.048],[0.118,0.009,0.021],trim)
                }
            }
        }
        let center=V3(0,1.705,0.681)
        tube(center,center+[0,0.047,0],0.14,metal,other:0.118,sides:22,cap:true)
        if detail {
            for i in 0..<16 {
                let a=Float(i)*Float.pi/8
                let n=V3(sin(a),0,cos(a))
                tube(center+n*0.132-[0,0.067,0],center+n*0.145-[0,0.067,0],0.017,optic,sides:7,cap:true)
            }
        }
    }
}
