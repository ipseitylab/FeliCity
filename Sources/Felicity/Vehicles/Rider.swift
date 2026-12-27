import Foundation
import simd

extension CoachMesh {
    /// A seated, clothed exterior. Matched shoulder and hip loops keep the
    /// silhouette smooth at the elbow, knee and cuff on close camera passes.
    private mutating func sleeve(_ a:V3,_ elbow:V3,_ hand:V3,_ r:Float,_ finish:Int,_ detail:Int) {
        let k=normalize(elbow-a),j=normalize(hand-elbow),turn=normalize(k+j)
        let axis=normalize(cross(turn,abs(turn.x)<0.81 ? V3(1,0,0):V3(0,1,0)))
        func location(_ t:Float)->V3{
            t<0.5 ? lerp(a,elbow,t*2):lerp(elbow,hand,t*2-1)
        }
        skin(detail,detail,finish){u,t in
            let tangent=t<0.5 ? normalize(lerp(k,turn,smooth((t-0.243)*3.89))):
                                 normalize(lerp(turn,j,smooth((t-0.5)*3.71)))
            let dir=normalize(cross(axis,tangent))
            let across=cross(tangent,dir)
            let angle=Float.pi*2*u
            let seam=0.014*pow(max(0,cos(angle*2)),9)
            let pleats=0.048*sin(t*61+3*sin(angle))*exp(-pow((t-0.488)*6,2))
            let radius=r*(1.08-0.42*t+0.083*sin(3*Float.pi*t)+pleats+seam)
            return location(t)+radius*(dir*cos(angle)+across*(sin(angle)*0.904))
        }
    }
    private mutating func helmet(_ center:V3,_ sides:Int,_ bright:Int){
        let trim=AutoFinish.trim
        func point(_ a:Float,_ t:Float,_ offset:Float=0)->V3 {
            let curve:Float=0.901+0.098*sin(t*Float.pi)-0.137*smooth((0.173-t)*5.8)
            let dome=sqrt(max(0,1-pow(max(0,t-0.536)/0.464,2.19)))
            let r=curve*dome
            let visor:Float=cos(a)
            let lip:Float=pow(max(0,visor),2.53)*smooth((0.42-t)*4.4)
            return center+V3((r*0.151+offset)*sin(a),(t-0.5)*0.321-0.043*lip,
                             (r*0.169+offset)*visor+0.026*lip-0.015*t)
        }
        let glass=AutoFinish.roofGlass
        skin(sides*2,sides,bright){u,v in point(u*Float.pi*2,v)}
        func glassPoint(_ u:Float,_ v:Float,_ offset:Float)->V3 {
            let a=1.414*(u*2-1)
            let f=abs(a)/1.414
            let lowest:Float=0.291+0.163*f*f
            let top:Float=0.707-0.117*f*f*f
            return point(a,mixF(lowest,top,v),offset)
        }
        skin(sides,5,glass){u,v in glassPoint(u,v,0.007)}
        if middle {
            for v:Float in [0,1] {
                edge((0...sides).map{glassPoint(Float($0)/Float(sides),v,0.008)},0.0055,trim)
            }
            edge((0...20).map{point(Float($0)*0.1*Float.pi,0,0.001)},0.011,trim)
            for s:Float in [-1,1] {
                let hinge=point(s*1.367,0.547,0.014)
                tube(hinge,hinge+V3(s*0.011,0,0),0.022,trim,sides:9,cap:true)
                if detail {
                    let cross=point(s*1.36,0.54,0.027)
                    tube(cross,cross+V3(s*0.006,0,0),0.011,AutoFinish.alloy,sides:7,cap:true)
                    edge((0...10).map{point(s*(1.447+Float($0)*0.168),0.374+0.019*Float($0),0.005)},0.008,AutoFinish.band)
                    skin(10,3,trim){u,v in point(s*(0.19+0.274*v),0.746+u*0.149,0.004)}
                    skin(5,2,trim){u,v in point(s*(0.107+0.387*u),0.127+v*0.053+0.033*u,0.006)}
                }
            }
        }
    }
    mutating func rider(saddle:Float,scooter:Bool) {
        let n=[18,10,6,4][lod],fine=detail
        let hip=V3(0,saddle+0.104,-0.163)
        let back=hip+V3(0,0.441,scooter ? 0.046:0.141)
        let head=back+V3(0,0.247,0.064)
        let jacket=AutoFinish.textile,trim=AutoFinish.trim
        let trouser=0x242e39
        func coat(_ a:Float,_ t:Float,_ seam:Float=0)->V3 {
            let waist=lerp(hip,back,min(1,t/0.872))
            let chest=smooth((t-0.354)/0.487)
            let arch=smooth((t-0.871)/0.13)
            let drape:Float=fine ? 0.006*sin(t*47+sin(a*2.51)*3):0
            let mid=0.833+0.126*chest+0.121*cos(t*3.72)*cos(t*3.72)
            let w:Float=0.189*mid+0.019*chest-arch*0.072+drape
            let d:Float=0.134*mid+0.007*chest+drape-0.023*arch
            return waist+V3(sin(a)*(w+seam),t*0.036-0.026*cos(a)-0.014+0.034*arch,
                             cos(a)*(d+seam)+0.025*t*t)
        }
        skin(n*2,n,jacket){u,v in coat(2*Float.pi*u,v)}
        tube(back+V3(0,0,0.034),head-V3(0,0.058,0),0.107,trim,other:0.082,sides:n,cap:true)
        bead(hip,[0.163,0.132,0.181],trouser,steps:n)
        helmet(head,n,AutoFinish.paint)
        if middle {
            for t:Float in [0,0.693] {
                skin(26,2,t==0 ? AutoFinish.leather:AutoFinish.reflector){u,v in
                    coat(u*2*Float.pi,t+v*0.048,0.012)
                }
            }
            edge((0...16).map{coat(0,0.037+0.93*Float($0)/16,0.012)},0.005,trim)
            if fine{
                for s:Float in [-1,1] {
                    edge((0...16).map{coat(s*0.621,0.129+0.8*Float($0)/16,0.008)},0.0034,AutoFinish.band)
                    skin(5,3,trim){u,v in coat(s*(0.416+0.561*u),0.227+0.144*u+v*0.026,0.013)}
                }
                let old=joint
                joint = -6
                skin(10,3,AutoFinish.lettering){u,v in coat(Float.pi*(0.801+u*0.398),0.631-v*0.101,0.013)}
                joint=old
            }
        }
        for s:Float in [-1,1] {
            let knee=V3(s*0.211,saddle-0.041,0.193)
            let ankle=V3(s*0.179,0.414,scooter ? 0.037:-0.063)
            let elbow=back+V3(s*0.261,-0.192,0.098)
            let hand=V3(s*0.315,1.085,0.302)
            let shoulder=back+V3(s*0.179,0.004,0.017)
            if middle {
                bead(shoulder,[0.085,0.087,0.083],jacket,steps:fine ? 12:7)
                sleeve(shoulder,elbow,hand,0.072,jacket,n)
                sleeve(hip+V3(s*0.105,0,0),knee,ankle,0.095,trouser,n)
                bead(knee,[0.078,0.093,0.079],trouser,steps:n)
                bead(elbow,[0.061,0.064,0.067],jacket,steps:n)
                let a=normalize(hand-elbow)
                tube(hand-a*0.073,hand-a*0.022,0.052,AutoFinish.leather,sides:n)
                let c=normalize(shoulder-elbow)
                tube(elbow+c*0.106,elbow+c*0.132,0.079,AutoFinish.reflector,sides:n)
            }else{
                tube(shoulder,elbow,0.081,jacket,other:0.063,sides:n,cap:true)
                tube(elbow,hand,0.066,jacket,other:0.043,sides:n)
                tube(hip+V3(s*0.096,0,0),knee,0.113,trouser,other:0.081,sides:n,cap:true)
                tube(knee,ankle,0.089,trouser,other:0.057,sides:n,cap:true)
            }
            let toe=ankle+V3(0,-0.018,0.039)
            bead(toe,[0.062,0.065,0.148],AutoFinish.leather,steps:middle ? 12:6)
            if middle {
                tube(ankle,ankle+V3(0,0.108,0.03),0.064,AutoFinish.leather,other:0.073,sides:n)
                bead(toe-V3(0,0.047,0),[0.067,0.026,0.152],trim,steps:10)
            }
            bead(hand,[0.058,0.062,0.071],AutoFinish.leather,steps:middle ? 9:5)
            if detail {
                for i in 0..<4 {
                    let tip=hand+V3(s*Float(i-2)*0.021,0,0.041)
                    tube(tip+V3(0,0.014,0),tip-V3(0,0.061,-0.003),0.013,trim,sides:6,cap:true)
                }
                bead(knee+[s*0.041,0,0.041],[0.041,0.082,0.042],AutoFinish.carbon,steps:8)
            }
        }
    }
}
extension CoachMesh {
    mutating func bikeEquipment(rear:Float,front:Float,radius:Float,saddle:Float,neck:V3,pack:V3,scooter:Bool){
        let dark=AutoFinish.carbon,silver=AutoFinish.satin,bright=AutoFinish.chrome
        let flag=AutoFinish.amber
        let arm=V3(0.096,0,0)
        let pivot=V3(0,0.264,0.029)
        let motor=V3(0,0.487,-0.035)
        for s:Float in [-1,1] {
            let out=arm*s
            let center=out+V3(0,radius,rear)
            let bracket=out+[0,saddle-0.136,-0.438]
            tube(pivot+out,center,0.037,silver,sides:8)
            tube(bracket,center,0.018,bright,sides:8)
            let stand=V3(s*0.138,saddle-0.106,-0.711)
            tube(stand,bracket,0.013,silver,sides:7)
            tube(stand,stand-[0,0.146,0.175],0.014,dark,sides:6)
            if detail {
                let d=normalize(bracket-center)
                let radial=cross(d,V3(1,0,0))
                let spring=(0...72).map{v in
                    let u=Float(v)/72
                    let a=u*Float.pi*13.5
                    return lerp(center,bracket,0.157+u*0.66)+V3(cos(a)*0.039,0,0)+radial*(sin(a)*0.039)
                }
                edge(spring,0.0067,scooter ? silver:0x872a19,sides:5)
            }
            let lamp=V3(s*0.181,0.918,0.541)
            tube(lamp-[s*0.081,0,0],lamp,0.014,dark)
            bead(lamp,[0.043,0.024,0.028],flag,steps:8)
            let tail=V3(s*0.182,saddle-0.129,-0.818)
            tube(tail-[s*0.086,0,0],tail,0.011,dark)
            bead(tail,[0.043,0.022,0.022],flag,steps:7)
            let shoe=V3(s*0.224,0.331,scooter ? 0.019:-0.029)
            tube(shoe,shoe-[s*0.201,0,0],0.019,silver,sides:8)
            let fork=V3(s*0.094,radius,front)
            tube(fork,lerp(fork,neck+out,0.441),0.042,dark,sides:10)
            let grip=V3(s*0.337,1.078,0.311)
            tube(grip+[s*0.032,0,0],grip-[s*0.103,0,-0.021],0.031,AutoFinish.leather,sides:8,cap:true)
            if detail {
                tube(grip+[s*0.006,0.017,0.075],grip-[s*0.142,0,-0.046],0.008,bright,sides:6)
                let cable=(0...10).map{j in
                    let t=Float(j)*0.1
                    return lerp(grip,neck,t)+V3(0,0,sin(t*Float.pi)*0.09)
                }
                edge(cable,0.004,dark)
                if !scooter {
                    let housing=motor+V3(s*0.198,0,0)
                    tube(motor,housing,0.123,silver,sides:15,cap:true)
                    tube(housing,housing+[s*0.019,0,0],0.098,dark,sides:12,cap:true)
                    for j in 0..<6 {
                        let a=Float.pi*Float(j)/3
                        let p=housing+V3(0,sin(a)*0.105,cos(a)*0.105)
                        tube(p,p+V3(s*0.011,0,0),0.009,bright,sides:5,cap:true)
                    }
                }
            }
        }
        box([0,saddle-0.188,-0.861],[0.334,0.143,0.022],dark)
        if detail {
            skin(1,1,AutoFinish.plate){u,v in [0.296*(0.5-u),saddle-0.132-v*0.107,-0.874]}
            bead([0,1.03,0.356],[0.103,0.081,0.08],AutoFinish.blackGlass,steps:11)
        }
        let old=joint
        joint = -6
        box(pack-[0,0.246,0],[0.538,0.029,0.521],dark,base:true)
        for s:Float in [-1,1] {
            tube(pack+[s*0.194,-0.241,-0.191],pack+[s*0.137,-0.376,0.018],0.014,silver)
            if detail {
                for k:Float in [-1,1] {
                    let pt=pack+V3(s*0.286,-0.223,k*0.26)
                    tube(pt,pt+[0,0.391,0],0.014,dark,sides:6)
                }
                box(pack+[s*0.161,0.102,-0.271],[0.03,0.128,0.013],dark)
                box(pack+[s*0.16,0.096,-0.284],[0.038,0.051,0.017],silver)
                box(pack+[s*0.131,0.236,-0.021],[0.028,0.014,0.49],AutoFinish.trim)
            }
        }
        skin(1,1,AutoFinish.lettering){u,v in pack+V3(0.475*(0.5-u),0.049-v*0.114,-0.273)}
        joint=old
    }
}
