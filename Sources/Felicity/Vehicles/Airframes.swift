import Foundation
import simd

extension CoachMesh {
    private mutating func rotor(_ hub:V3,_ radius:Float,count:Int,material:Int=AutoFinish.carbon) {
        let steps=detail ? 6:middle ? 3:1
        for i in 0..<count {
            let a=2*Float.pi*Float(i)/Float(count)+0.29
            let along=V3(cos(a),0,sin(a))*radius,side=V3(-sin(a),0,cos(a))*radius
            func section(_ f:Float,_ t:Float)->V3{
                let twist:Float=0.028-0.022*f
                let chord:Float=radius>3 ? 0.026:0.054
                let offset:Float=0.044*pow(f,4)+chord*t*(1-0.56*f*f*f)
                return hub+along*f+side*offset+V3(0,radius*(0.012*f*f+t*twist*0.456),0)
            }
            for j in 0..<steps {
                let u=mixF(0.04,0.933,Float(j)/Float(steps)),v=mixF(0.04,0.933,Float(j+1)/Float(steps))
                quad(section(u,-1),section(u,1),section(v,1),section(v,-1),material)
            }
            if medium {
                quad(section(0.933,-1),section(0.933,1),section(1,1),section(1,-1),0xe7ac38)
            }
        }
    }
    private mutating func drone(){
        let scale=model.long,sensor=model == .patrolQuad
        let mat=AutoFinish.paint,dark=AutoFinish.carbon,alloy=AutoFinish.alloy
        let y=scale*(sensor ? 0.235:0.349)
        let body=V3(0,y,0)
        bead(body,scale*V3(0.201,0.092,0.291),mat,steps:[18,12,8,6][lod])
        if medium {
            bead(body+V3(0,0.021,0),scale*V3(0.212,0.051,0.314),AutoFinish.band,steps:10)
            if sensor {
                let eye=V3(0,y-0.102,0.201)
                bead(eye,[0.101,0.103,0.094],alloy,steps:10)
                tube(eye,eye+V3(0,-0.034,0.124),0.073,AutoFinish.lens,sides:12,cap:true)
                tube(eye,eye+V3(0,-0.039,0.136),0.047,AutoFinish.glass,sides:10,cap:true)
                if !middle {box([0,y+0.114,0],[0.14,0.059,0.254],AutoFinish.beacon)}
            }
        }
        if middle {quadEquipment(body,scale:scale,patrol:sensor)}
        if model == .cargoQuad {
            box([0,0.281,0],[0.514,0.369,0.593],mat)
            box([0,0.424,0],[0.53,0.081,0.609],AutoFinish.band)
            for s:Float in [-1,1] {
                missionMark([0.261*s,0.252,0],r:0.148,side:s)
            }
        }
        for i in 0..<4 {
            let sx:Float=i&1==1 ? 1:-1,sz:Float=i&2==2 ? 1:-1
            let corner=V3(sx,0,sz)*scale
            let mount=body+corner*0.376
            tube(body+corner*0.098,mount,scale*0.04,dark,other:scale*0.021,sides:middle ? 10:5)
            let disk=mount+V3(0,scale*0.131,0)
            tube(mount-V3(0,0.026,0),disk,scale*0.044,alloy,other:scale*0.031,sides:middle ? 12:6,cap:true)
            if middle {
                let u=body+corner*0.118,v=body+corner*0.246
                tube(u,v,scale*0.043,mat,other:scale*0.031,sides:10)
                tube(mount-corner*0.088,mount,scale*0.031,AutoFinish.satin,other:scale*0.027,sides:8)
                pod(mount,top:disk,radius:scale*0.046,out:normalize(corner),forward:sz>0)
            }
            joint=Float(6+i)
            rotor(disk,scale*0.232,count:3)
            joint=0
            if medium {
                let foot=corner*0.214
                tube(body+corner*0.136,foot,scale*0.017,dark,sides:6)
                tube(foot,foot+V3(0,0,sz*0.042),scale*0.02,AutoFinish.tyre,sides:6)
                bead(mount,scale*V3(0.048,0.022,0.048),sz>0 ? AutoFinish.led:AutoFinish.tail,steps:6)
            }
        }
    }
    mutating func airframe(){
        if model.isDrone { drone();return }
        let lift=model.isLift
        let mat=AutoFinish.paint,glass=AutoFinish.glass,dark=AutoFinish.carbon,metal=AutoFinish.alloy
        let rings=[52,28,16,8][lod],spans=[32,22,12,7][lod]
        let tail:Float=lift ? -3.91:-3.021
        let bow:Float=lift ? 3.228:3.461
        let rearWidth:Float=lift ? 0.148:0.266
        // A broad cabin around a flat patient deck contracts into a separate
        // tail boom. The canopy follows the same stations as the fuselage.
        func shell(_ angle:Float,_ t:Float,_ bias:Float=0)->V3 {
            let p=mixF(tail,bow,t)
            let back=smooth(clamp(t/(lift ? 0.382:0.315),0,1))
            let z=clamp((t-0.571)/0.429,0,1)
            let tip=sqrt(max(0.00001,1-pow(z,2.45)))
            let x=(0.991*back+rearWidth*(1-back))*(0.995+0.042*sin(t*Float.pi))*tip
            let y=(0.216+0.983*back)*tip
            let axis:Float=1.666+(lift ? 0.164:0.397)*(1-back)-0.38*z*z
            let a=cos(angle),b=sin(angle)
            let mx:Float=a>=0 ? 1:-1,my:Float=b>=0 ? 1:-1
            let section=0.718+0.278*z
            return V3((x+bias)*pow(abs(a),section)*mx,axis+(y+bias)*pow(abs(b),b<0 ? section-0.153:section)*my,p)
        }
        skin(rings,spans,mat){u,v in shell(u*2*Float.pi,v)}
        tube([0,shell(0,0).y,tail-0.011],[0,shell(0,0).y,tail+0.062],rearWidth,mat,sides:18,cap:true)
        let size=middle ? 14:medium ? 8:4
        for s:Float in [-1,1]{
            let base:Float=s>0 ? 0:Float.pi
            skin(size,size,glass){u,t in
                let frac=mixF(0.762,0.974-0.012*u,t)
                let angle=mixF(-0.023+0.121*t,1.518-0.128*t,u)
                return shell(base+s*angle,frac,0.029)
            }
            if medium {
                var checkpoints:[Float]=lift ? [0.301,0.473,0.643,0.749]:[0.269,0.492,0.608,0.749]
                if !middle {checkpoints=[checkpoints[0],0.566,0.749]}
                for i in 1..<checkpoints.count {
                    let a=checkpoints[i-1]+0.007,b=checkpoints[i]-0.007
                    func window(_ t:Float,_ f:Float,_ depth:Float)->V3 {
                        let tt=mixF(a,b,t)
                        let angle=mixF(-0.097,0.771-0.134*(1-tt),f)
                        return shell(base+s*angle,tt,depth)
                    }
                    skin(5,5,glass){u,v in window(u,v,0.026)}
                    if middle {
                        edge((0...8).map {window(Float($0)/8,0,0.032)},0.019,dark)
                        edge((0...8).map {window(0,Float($0)/8,0.032)},0.028,dark)
                        let p=shell(base-s*0.157,b-0.022,0.027)
                        box(p,[0.028,0.042,0.151],metal)
                        if detail {
                            let z=checkpoints[i]
                            edge((0...12).map {shell(base+s*mixF(-0.72,0.744,Float($0)/12),z,0.009)},0.008,AutoFinish.seam)
                        }
                    }
                }
                skin(spans,2,AutoFinish.band){u,v in
                    let a = -0.445+v*0.123+0.46*pow(abs(u*2-1),3.4)
                    return shell(base+s*a,0.02+0.959*u,0.021)
                }
                skin(spans,1,AutoFinish.secondary){u,v in
                    let a = -0.508+v*0.044+0.46*pow(abs(u*2-1),3.4)
                    return shell(base+s*a,0.02+0.956*u,0.022)
                }
                missionMark(shell(base-s*0.204,0.384,0.027),r:0.166,side:s)
                if middle {
                    joint = -1
                    skin(11,4,AutoFinish.lettering){u,v in
                        let a:Float = -0.158-v*0.113
                        return shell(base+s*a,0.568+s*(0.5-u)*0.202,0.035)
                    }
                    skin(5,3,AutoFinish.serviceCode){u,v in
                        let a:Float = -0.097-v*0.064
                        return shell(base+s*a,0.192+s*(0.5-u)*0.098,0.031)
                    }
                    joint = -4
                    skin(8,5,AutoFinish.crest){u,v in
                        let a:Float = -0.072-v*0.244
                        return shell(base+s*a,0.383+s*(0.5-u)*0.052,0.067)
                    }
                    joint=0
                }
                if middle {
                    let pt=shell(base-s*0.573,0.819,0.024)
                    bead(pt,[0.113,0.074,0.161],AutoFinish.led,steps:8)
                    if !lift {
                        let a=V3(s*0.326,2.805,-0.449)
                        bead(a,[0.392,0.321,1.312],mat,steps:size)
                        tube(a+[0,0,-0.61],a+[0,0.127,-1.371],0.264,dark,other:0.178,sides:13,cap:true)
                    }
                }
            }
            if lift {
                // Separate lift rotors sit on two swept fore and aft beams.
                let root=V3(s*0.838,2.06,-0.229)
                let tip=V3(s*3.27,2.284,-0.413)
                let foil=V3(0,0,0.863)
                quad(root-foil*0.74,tip-foil*0.341,tip+foil*0.34,root+foil*0.74,mat)
                tube(root,tip,0.189,mat,other:0.119,sides:10)
                tube([s*3.27,2.26,-2.713],[s*3.27,2.26,2.689],0.134,mat,other:0.148,sides:10,cap:true)
                for q:Float in [-1,1]{
                    let p=V3(s*3.27,2.26,q*2.41)
                    let up=V3(0,0.314,0)
                    tube(p-up*0.414,p+up,0.209,dark,other:0.151,sides:middle ? 15:8,cap:true)
                    if middle {pod(p,top:p+up,radius:0.211,out:[s,0,0],forward:q>0)}
                    joint=Float(2+(s>0 ? 1:0)+(q>0 ? 2:0))
                    rotor(p+up,1.906,count:4)
                    joint=0
                    if medium {
                        bead(p+up,[0.168,0.131,0.168],mat,steps:10)
                        bead(p+V3(s*0.202,0,0),[0.053,0.046,0.077],s>0 ? AutoFinish.led:AutoFinish.tail,steps:6)
                    }
                }
                let a=V3(s*0.124,1.824,tail+0.474),b=V3(s*1.433,3.18,tail+0.132)
                quad(a+[0,0,0.913],b+[0,0,0.483],b,a,mat)
                tube(a,b,0.111,mat,other:0.068,sides:7)
            }
            if medium {
                let skid=V3(s*1.112,0.062,0)
                for z:Float in [-1.193,1.256] {
                    let v=V3(0,0,z)
                    tube(skid+v,[s*0.562,0.798,z-0.237],0.066,dark,sides:8)
                }
                edge([skid+[0,0.096,-1.908],skid+[0,0,-1.593],skid+[0,0,1.717],skid+[0,0.077,1.943],skid+[0,0.244,2.138]],0.062,dark,sides:8)
            }
        }
        if middle {
            let location:Float=lift ? 0.429:0.716
            let span:Float=lift ? 0.492:0.338
            func seat(_ x:Float,_ z:Float,_ bias:Float)->V3 {
                let t=location+z/(bow-tail)
                let a=Float.pi/2-(x<0 ? -1:1)*pow(abs(x),1.388)
                return shell(a,t,bias)
            }
            joint = -5
            for i in 0..<3 {
                let a=Float(i)*Float.pi/3
                skin(12,4,AutoFinish.secondary){u,v in
                    let x=(u*2-1)*span,z=(v-0.5)*0.428*span
                    return seat(x*cos(a)-z*sin(a),z*cos(a)+x*sin(a),0.021+Float(i)*0.003)
                }
            }
            skin(8,2,AutoFinish.emblem){u,v in seat((v-0.5)*0.114*span,(u-0.5)*1.32*span,0.034)}
            joint=0
            for s:Float in [-1,1] {
                let b:Float=s>0 ? 0:Float.pi
                let c=shell(b+s*0.722,0.261,0.025)
                bead(c,[0.061,0.057,0.099],s>0 ? AutoFinish.tail:0x228872,steps:9)
                if detail {
                    let a=shell(b+s*0.919,0.547,0.011)
                    tube(a,a+[0,0.183,-0.036],0.017,dark,sides:6,cap:true)
                    let skid=V3(s*1.124,0.159,0.379)
                    tube(skid+[0,0.114,-0.732],skid+[0,0.114,0.419],0.035,metal,sides:7)
                    for z:Float in [-0.669,0.316] {
                        let p=skid+V3(0,0.114,z)
                        tube(p,p+V3(-0.42*s,0.276,0),0.021,dark,sides:7)
                    }
                    for i in 0..<7 {
                        let t=0.222+Float(i)*0.008
                        edge((0...4).map{shell(b+s*(0.214+Float($0)*0.066),t,0.012)},0.011,dark,sides:5)
                    }
                }
            }
        }
        if !lift {
            let end=tail-4.318
            let start=V3(0,2.052,tail+0.312),tip=V3(0,2.568,end)
            tube(start,tip,0.391,mat,other:0.146,sides:size+4,cap:true)
            if medium {
                for s:Float in [-1,1] {
                    let v=V3(s*0.07,0,0)+tip
                    quad(v+[0,-0.416,-0.053],v+[0,1.56,-0.318],v+[0,1.718,0.164],v+[0,0,1.355],mat)
                    let p=V3(0,2.376,end+1.344)
                    quad(p,p+[s*1.642,0.148,-0.363],p+[s*1.713,0.151,0.136],p+[0,0,0.604],mat)
                }
                let aft=tip+[0.277,0.437,0.058]
                tube(aft+[-0.511,0,0],aft,0.133,metal,sides:10,cap:true)
                joint=10
                for j in 0..<5 {
                    let a=Float(j)*Float.pi*0.4
                    let v=V3(0,cos(a),sin(a)),w=V3(0,-sin(a),cos(a))*0.067
                    quad(aft-w,aft+v*0.774-w,aft+v*0.774+w,aft+w,dark)
                }
                joint=0
                bead(tip+[0,1.645,-0.066],[0.064,0.062,0.091],AutoFinish.tail,steps:6)
            }
            let hub=V3(0,3.812,0)
            tube([0,2.781,0],hub,0.241,metal,other:0.124,sides:middle ? 16:8,cap:true)
            bead(hub,[0.38,0.142,0.38],mat,steps:size)
            joint=1
            rotor(hub,5.276,count:5)
            joint=0
            if middle {
                for i in 0..<6 {
                    let a=Float(i)*Float.pi/3
                    let r=V3(cos(a),0,sin(a))
                    tube(hub+r*0.417,hub+r*0.251-[0,0.689,0],0.027,metal,sides:5)
                }
            }
        }
        if medium {
            let camera=V3(0,0.57,2.391)
            bead(camera,[0.189,0.174,0.208],dark,steps:middle ? 14:8)
            tube(camera,camera+[0,-0.103,0.242],0.12,AutoFinish.lens,sides:10,cap:true)
            joint = -1
            bead([0,2.811,0.869],[0.102,0.113,0.091],AutoFinish.beacon,steps:8)
            joint=0
        }
    }
}
