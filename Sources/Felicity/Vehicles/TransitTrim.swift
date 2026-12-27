import Foundation
import simd

extension CoachMesh {
    /// Raised cable covers, screw heads, a grille over each fan and a separate
    /// roof rail. Distant vehicles retain a single opaque housing.
    private mutating func climatePack(_ o:V3,length:Float,width:Float) {
        let black=AutoFinish.carbon
        let n=detail ? 24:10
        let unit=min(width*0.308,length*0.186)
        for s:Float in [-1,1] {
            let hub=o+V3(0,0.031,s*length*0.217)
            tube(hub-[0,0.047,0],hub,unit*1.053,AutoFinish.alloy,sides:n,cap:true)
            tube(hub,hub+[0,0.008,0],unit,black,sides:n,cap:true)
            tube(hub,hub+[0,0.033,0],unit*0.287,AutoFinish.satin,sides:n,cap:true)
            if detail{
                for j in -5...5 {
                    let dx=Float(j)*unit/5.8
                    let v=V3(0,0,sqrt(max(0,unit*unit-dx*dx)))
                    let p=hub+[dx,0.024,0]
                    tube(p-v,p+v,0.006,AutoFinish.satin,sides:4)
                }
                for j in 0..<12 {
                    let a=Float(j)*Float.pi/6
                    let v=V3(cos(a),0,sin(a))
                    let u=V3(-sin(a),0,cos(a))
                    let shelf=hub+[0,0.014,0]
                    let p=shelf+v*unit*0.263
                    let q=shelf+v*unit*0.868
                    quad(p,p+u*0.021,q+u*0.14,q+u*0.027,0x4e5454)
                }
            }
            box(o+[s*width*0.439,0.016,0],[0.111,0.032,length*0.96],AutoFinish.satin)
            if detail {
                for j in 0..<14 {
                    let z=(Float(j)-6.5)*length/15
                    box(o+[s*width*0.439,0.033,z],[0.088,0.014,0.038],black)
                }
            }
        }
    }
    mutating func busDetail(_ a:Float,_ b:Float,top:Float,width x:Float,doors:[Float]) {
        let center=(a+b)*0.5,d=b-a,span=d*0.418
        climatePack([0,top+0.327,center],length:span,width:1.79)
        for sign:Float in [-1,1] {
            let edge=x*sign
            let extent=max(2,Int(d/1.17))
            let spacing=d/Float(extent)
            box([0.914*sign,top+0.062,center],[0.083,0.143,d-0.676],AutoFinish.satin)
            box([edge+0.028*sign,2.612,center],[0.028,0.063,d-0.411],AutoFinish.satin)
            for i in 0..<extent {
                let z=a+spacing*(Float(i)+0.5)
                if (sign<0 || model == .rapidBus) && doors.contains(where:{abs(z-$0)<0.82}) {continue}
                let pt=V3(edge,0.655,z)
                box(pt+[0.026*sign,0.251,0],[0.041,0.031,0.159],AutoFinish.satin)
                box(pt+[0.023*sign,-0.162,0],[0.019,0.047,0.164],AutoFinish.amber)
                if detail {
                    box(pt+[0.029*sign,-0.153,0],[0.016,0.012,0.063],AutoFinish.reflector)
                    box(pt+[0.011*sign,1.713,0],[0.016,0.028,spacing],AutoFinish.lens)
                }
            }
            let panelX=edge+0.025*sign
            for z in doors where z>a && z<b && (sign<0 || model == .rapidBus) {
                let p=V3(panelX+0.055*sign,2.678,z)
                if model != .rapidBus {box(p,[0.075,0.084,1.231],AutoFinish.blackGlass)}
                box(p+[0.044*sign,0.007,0],[0.026,0.026,0.489],AutoFinish.led)
            }
            // The belt sweeps up ahead of the rear axle.
            let n=detail ? 23:11
            skin(n,1,AutoFinish.transitLine){u,v in
                let z=mixF(a+0.317,b-0.343,u)
                let h=0.372+0.362*smooth((0.372-u)*3.41)
                return V3(edge+sign*0.007,h+v*0.093,z)
            }
            skin(n,1,AutoFinish.transitLine){u,v in
                let z=mixF(a+0.317,b-0.343,u)
                let h=0.276+0.362*smooth((0.372-u)*3.41)
                return V3(edge+sign*0.007,h+v*0.029,z)
            }
            if let location=signPanel(a,b,right:sign<0,doors:doors) {
                let z=location.x,size=location.y
                agency([panelX,0.821,z],side:sign,length:size,height:size*0.146)
                agency([panelX,0.646,z],side:sign,length:size*0.534,height:size*0.095,mat:AutoFinish.serviceCode)
            }
        }
    }
    func signPanel(_ a:Float,_ b:Float,right:Bool,doors:[Float])->V2? {
        var spans=busAxles.map{V2($0-0.604,$0+0.604)}
        if right || model == .rapidBus {spans+=doors.map{V2($0-0.741,$0+0.741)}}
        var start=a+0.417,point=V2.zero
        let end=b-0.417
        for gap in spans.sorted(by:{$0.x<$1.x})+[V2(end,end)] {
            let high=min(gap.x,end)
            let room=high-start-0.057
            if room>point.y {point=V2((start+high)/2,room)}
            start=max(gap.y,start)
            if start>=end {break}
        }
        return point.y>0.56 ? V2(point.x,min(point.y,1.192)):nil
    }
    mutating func busLights(_ h:Float,_ top:Float){
        let trim=AutoFinish.trim,line=AutoFinish.transitLine
        for sign:Float in [-1,1] {
            let y:Float=sign>0 ? 0.506:0.796
            box([0,y,h*sign],[1.173,0.113,0.067],trim)
            box([0,y+0.069,h*sign],[1.076,0.04,0.061],AutoFinish.satin)
            let back=V3(0.748*sign,0.467,-h+0.011)
            box(back,[0.352,0.151,0.073],trim)
            box(back-[0,0,0.037],[0.251,0.056,0.021],AutoFinish.tail)
            box([sign*0.817,top-0.23,-h+0.064],[0.361,0.072,0.139],AutoFinish.tail)
            box([sign*0.859,top-0.19,h-0.172],[0.261,0.054,0.101],AutoFinish.amber)
            if detail {
                let lamp=V3(sign*0.789,0.449,h+0.019)
                box(lamp,[0.209,0.074,0.049],AutoFinish.lens)
                box(lamp+[0,0,0.023],[0.187,0.047,0.021],AutoFinish.amber)
                for j in 0..<3{
                    let p=V3(sign*(0.716+Float(j)*0.138),0.673,h+0.053)
                    haloLens(p,sign:1,size:0.047,lit:j==1)
                }
                let mirror=V3(1.433*sign,2.358,h-0.041)
                box(mirror,[0.14,0.353,0.024],AutoFinish.optic)
                box(mirror+[0,0.071,0.164],[0.121,0.043,0.049],line)
            }
        }
        box([0,0.876,h-0.02],[2.101,0.048,0.07],line)
        box([0,0.802,h-0.023],[2.102,0.039,0.077],AutoFinish.satin)
        box([0,2.473,-h+0.023],[1.401,0.438,0.047],trim)
        box([0,2.552,-h-0.006],[1.238,0.254,0.043],AutoFinish.route)
        skin(1,1,AutoFinish.lettering){u,v in [1.069*(0.5-u),1.054-v*0.153,-h-0.034]}
        for i in 0..<5 {
            box([0,0.389+Float(i)*0.049,-h],[0.811,0.026,0.052],trim)
        }
    }
}
extension CoachMesh {
    mutating func railEquipment(_ x:Float,low:Float,height:Float,start:Float,end:Float,bullet:Bool) {
        let mid=(start+end)*0.5
        let length=end-start
        let trim=AutoFinish.trim,metal=AutoFinish.satin
        for sign:Float in [-1,1] {
            let base=V3(x*sign,low,0)
            // The upper livery line, rain channel, formation serial and
            // equipment access panels follow a common carriage section.
            box([x*sign*0.952,height-0.443,mid],[0.054,0.062,length-0.011],AutoFinish.transitLine)
            box([x*sign*0.87,height-0.181,mid],[0.074,0.039,length-0.013],metal)
            box([x*sign*0.95,low+0.421,mid],[0.031,0.084,length-0.016],trim)
            let label=base+[sign*0.011,0.861,mid]
            let serial=base+[sign*0.011,0.62,mid]
            agency(label,side:sign,length:1.643,height:0.213)
            agency(serial,side:sign,length:0.723,height:0.113,mat:AutoFinish.serviceCode)
            if detail {
                let count=max(4,Int(length/1.61))
                for i in 0..<count {
                    let f=(Float(i)+0.5)/Float(count)
                    let z=mixF(start+0.33,end-0.33,f)
                    let edge=x*sign*0.968
                    box([edge,low+0.321,z],[0.026,0.52,0.018],metal)
                    for j in 0..<(i%4==0 ? 5:1){
                        box([edge+0.011*sign,low+0.171+Float(j)*0.048,z-0.338],[0.041,0.017,0.493],trim)
                    }
                }
            }
            let z0=start+2.38,z1=model.long/2-model.forwardBogie
            for z in [z0,min(z1,model.long/2-2.11)] {
                let axle=V3(sign*1.117,0.451,z)
                box(axle,[0.217,0.296,2.848],AutoFinish.carbon)
                if detail {
                    for k:Float in [-1,1] {
                        let point=axle+[0.094*sign,0,k*1.029]
                        tube(point,point+[sign*0.061,0,0],0.152,metal,sides:12,cap:true)
                        let spring=point+[0,0.046,-0.436*k]
                        for i in 0..<4 {
                            let head=spring+[0,Float(i)*0.044,0]
                            tube(head,head+[0,0.021,0],0.116,AutoFinish.alloy,sides:9)
                        }
                    }
                }
            }
        }
        for z:Float in [-4.56,-0.12] {
            if z-1.477>=start && z+1.477<end {climatePack([0,height+0.313,z],length:2.68,width:1.707)}
        }
        for s:Float in [-1,1]{
            let roof=V3(s*0.891,height+0.069,0)
            tube(roof+[0,0,start+0.958],roof+[0,0,end-0.799],0.023,AutoFinish.satin,sides:6)
            if detail {
                for j in 0..<6 {
                    let p=roof+V3(0,0,mixF(start+1.076,end-0.951,Float(j)/5))
                    box(p-[0,0.041,0],[0.197,0.081,0.091],trim)
                }
            }
        }
    }
    mutating func bulletEquipment(_ shape:(Float,Float)->V3,quick:Bool) {
        let trim=AutoFinish.trim
        func place(_ a:Float,_ t:Float,_ r:Float)->V3 {
            shape(a,t)+V3(cos(a)*r,sin(a)*r,r*t)
        }
        let up=Float.pi/2
        for s:Float in [-1,1] {
            let a:Float=s>0 ? 0:Float.pi
            let start:Float=quick ? 0.543:0.547
            let reach:Float=quick ? 0.218:0.256
            func lamp(_ u:Float,_ v:Float,_ r:Float)->V3 {
                let t=start+reach*u
                let extent=0.083+0.091*sin(u*Float.pi)
                let angle=0.327-0.126*u+(v-0.5)*2*extent
                return place(a+s*angle,t,r)
            }
            skin(16,4,AutoFinish.lens){u,v in lamp(u,v,0.041)}
            skin(16,2,AutoFinish.led){u,v in lamp(u,0.74+v*0.137,0.054)}
            skin(15,1,AutoFinish.satin){u,v in lamp(u,0.132+v*0.064,0.049)}
            for i in 0..<(detail ? 5:3) {
                let q=0.453+Float(i)*0.096
                skin(3,1,AutoFinish.led){u,v in lamp(q+u*0.054,0.31+v*0.231,0.054)}
            }
            skin(17,1,trim){u,v in
                let angle=a+s*(0.072+u*0.051)
                return place(angle,0.096+0.408*u+v*0.0025,0.029)
            }
            if detail {
                let arc=(0...18).map{j->V3 in
                    let t=Float(j)/18
                    let phi=up+s*(1.3155-0.3675*t)
                    return place(phi,0.035+t*0.353,0.064)
                }
                edge(arc,0.019,AutoFinish.blackGlass)
                let wiper=(0...10).map{j in place(up+s*(0.181+Float(j)*0.051),0.341-Float(j)*0.006,0.073)}
                edge(wiper,0.015,AutoFinish.carbon)
                tube(place(up+s*0.163,0.389,0.051),wiper[5],0.014,AutoFinish.trim,sides:6)
                for j in 0..<5{
                    let shift:Float=0.056+Float(j)*0.015
                    skin(1,3,AutoFinish.satin){u,v in place(a-s*(0.537+0.367*v),shift+0.004*u,0.038)}
                }
            }
        }
        skin(22,1,AutoFinish.blackGlass){u,v in place(up+(u-0.5)*1.912,0.387+0.008*v,0.073)}
        skin(26,1,AutoFinish.satin){u,v in place(up+(u-0.5)*2.71,0.024+0.014*v,0.052)}
        let contour=(0...38).map{place(Float($0)*Float.pi/19,quick ? 0.916:0.886,0.018)}
        edge(contour,0.012,AutoFinish.satin)
    }
}
extension VehicleModel {
    var forwardBogie:Float {
        switch self {
        case .rapid350:7.58
        case .rapid300:5.96
        case .rapid250:4.51
        default:2.51
        }
    }
}
