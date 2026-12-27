import simd
import Foundation

/// Fire anchors are measured on the actual placed envelope. The front
/// and roof outlets share the same points used by water trajectories.
struct IncidentScene {
    var point,roof,front:V3
    var radius:Float
    var axis:V2
    init(_ fire:FireSite,_ geometry:Geometry,_ parcel:Lot?) {
        let p=fire.point
        let datum=geometry.floor.height(p)
        point=xyz(p,datum);roof=point;front=point;axis=[1,0];radius=fire.radius
        guard let lot=parcel else{return}
        axis=lot.tangent
        let blocks=geometry.cityMesh
        var y=datum
        var height=Float(lot.occupiedFloors)*3.39
        var width=lot.footprint.x,depth=lot.footprint.y
        let envelope=blocks.library.sites.first(where:{distance_squared($0.origin.xyz3.plane,p)<0.1})
        if let shell=envelope {
            y=shell.origin.y
            if let building=blocks.library.keys.values.first(where:{$0.spans.x==shell.spans.x}) {
                height=building.height*shell.axis.w
            }else if shell.origin.w>0 {height=shell.origin.w}
            width*=shell.axis.z;depth*=shell.axis.z
        }else if let plan=blocks.stock.first(where:{$0.finish.z==UInt32(truncatingIfNeeded:lot.id)}) {
            y=plan.base.y;height=plan.profile.x
            width=abs(plan.plan.z);depth=abs(plan.plan.w)
        }
        radius=clamp(min(width,depth)*0.36,1.7,17.5)
        point.y=y
        roof=xyz(p,y+height*0.91)
        front=xyz(p+perp(axis)*(depth*0.39)+axis*(width*0.11),y+min(height*0.67,24))
        guard let shell=envelope else{return}
        // Select a point ON an exterior wall and a broad upper slab using
        // the same local triangles that drive the installed meshlets.
        let mesh=blocks.library.mesh,start=Int(shell.spans.x)
        var bestFront:Float = -.infinity,bestRoof:Float = -.infinity
        for i in stride(from:start,to:start+Int(shell.spans.y)-2,by:3) {
            let a=mesh[i].xyz3,b=mesh[i+1].xyz3,c=mesh[i+2].xyz3
            let n=cross(b-a,c-a),area=length(n)
            guard area>1.72 else{continue}
            let center=(a+b+c)/3
            let v=shell.world(center)
            let plane=n/area
            let inward=abs(center.x)*0.48
            if abs(plane.y)>0.83 && v.y>y+height*0.46 {
                let score=v.y+min(130,area)*0.047-length(center.plane)*0.184
                if score>bestRoof {bestRoof=score;roof=v}
            }
            if abs(plane.z)>0.69 && v.y>y+1.5 && v.y<y+33 {
                let score=center.z-inward-abs(v.y-(y+min(height*0.67,24)))*0.83+min(42,area)*0.07
                if score>bestFront {bestFront=score;front=v+xyz(perp(axis),0)*0.094}
            }
        }
    }
}
struct BlazeEmitter {
    var base,spray,behaviour:V4
}
struct IncidentStage {
    var sites=[Int:IncidentScene]()
    var revision:UInt64=0
    var effects=[BlazeEmitter]()
    var gear=[CoachVertex]()
    mutating func gather(_ city:City,_ geometry:Geometry,_ version:UInt64) {
        effects.removeAll(keepingCapacity:true)
        gear.removeAll(keepingCapacity:true)
        guard let fires=city.town.environment.fires,!fires.sites.isEmpty else{
            sites.removeAll(keepingCapacity:true);return
        }
        if revision != version {sites.removeAll(keepingCapacity:true);revision=version}
        let eye=city.rig.camera.eye
        let now=city.town.hour
        var recent=Set<Int>()
        let pending=Set((city.town.publicWorks?.operations ?? []).compactMap{$0.alarm})
        for s in fires.sites where s.burning || now-(s.extinguished ?? now)<2 || pending.contains(s.id) {
            guard distance_squared(s.point,eye.plane)<4200*4200 else{continue}
            let scene:IncidentScene
            if let entry=sites[s.id] {scene=entry}
            else {
                let parcel=s.forest ? nil:city.town.lots.first{$0.id==s.lot}
                scene=IncidentScene(s,geometry,parcel)
                sites[s.id]=scene
            }
            recent.insert(s.id)
            if !s.burning && now-(s.extinguished ?? now)>=2 {continue}
            let hot=s.burning ? s.heat:0
            let scale=s.burning ? 1:Float(2-(now-(s.extinguished ?? now)))*0.124
            if s.forest {
                let count=min(28,4+Int(s.radius*0.31))
                for j in 0..<count {
                    let t=Float(j)*2.399963
                    let r=scene.radius*0.81*sqrt(Float(j)/Float(count))
                    let p=s.point+r*V2(cos(t),sin(t))
                    let y=geometry.floor.height(p)
                    if y<0.16 || city.land.fluid(p).x>0.12 {continue}
                    flame(xyz(p,y),min(11.3,3.2+scene.radius*0.08),hot,scale,id:s.id*41+j)
                }
            }else{
                flame(scene.roof,scene.radius,hot,scale,id:s.id*41)
                flame(scene.front,scene.radius*0.39,hot,scale,id:s.id*41+1)
            }
        }
        if sites.count>recent.count+12 {sites=sites.filter{recent.contains($0.key)}}
        guard !recent.isEmpty || !sites.isEmpty else{return}
        effects.sort{length_squared($0.base.xyz3-eye)>length_squared($1.base.xyz3-eye)}
        let blend=clamp(Float(city.traffic.residual ?? 0)*10,0,1)
        for m in city.traffic.running where (m.driver?.dwell ?? 0)>0 && m.driver?.assignment?.handler == .fireEngine {
            guard let task=m.driver?.taskID,let model=m.model,
                  let alarm=city.town.publicWorks?.operations.first(where:{$0.id==task})?.alarm,
                  let scene=sites[alarm],distance_squared(eye,m.position)<2680*2680 else{continue}
            let pose=m.renderedPose(blend)
            let method=model.suppression
            let elapsed=method.seconds-(m.driver?.dwell ?? 0)
            let destination=model.aerial ? scene.roof:scene.front
            let wet=fires.sites.contains{$0.id==alarm && $0.burning}
            operate(model,at:pose.position,forward:pose.direction,end:destination,
                    elapsed:elapsed,range:distance(eye,pose.position),water:wet)
        }
    }
    mutating func flame(_ p:V3,_ radius:Float,_ heat:Float,_ density:Float,id:Int) {
        effects.append(BlazeEmitter(base:V4(p,0),spray:V4(radius,heat,density,hashF(id)),behaviour:.zero))
    }
mutating func operate(_ model:VehicleModel,at anchor:V3,forward:V2,end target:V3,
                          elapsed:Float,range:Float,water:Bool) {
        let method=model.suppression
        let t=elapsed/method.seconds
        let up=V3(0,1,0)
        let heading=length_squared(forward)>0.66 ? unit(forward):V2(0,1)
        var source=anchor
        var width:Float=0.123,arch:Float=3
        if model.aerial {
            let z:Float=method == .drone ? 0.123:method == .heli ? -0.32:-0.11
            source=anchor+xyz(heading*z,0.103)
            width=method == .heli ? 1.01:method == .lift ? 0.77:0.19
            arch=0.25
        }else{
            var mesh=CoachMesh(equipment:model,lod:range<115 ? 0:range<308 ? 1:2)
            let reach=smooth((t-0.024)/0.315)*(1-smooth((t-0.831)/0.157))
            let truck=xyz(heading,0)
            let orthogonal=cross(up,truck)
            if method == .ladder {
                let pivot=anchor+up*3.54-truck*3.19
                let want=target-pivot
                let delta=unit(want.plane)
                let yaw=atan2(heading.x*delta.y-heading.y*delta.x,dot(heading,delta))*smooth((t-0.04)/0.23)*(1-smooth((t-0.84)/0.139))
                let y=atan2(max(0,want.y-0.85),max(0.01,length(want.plane)))
                let elevation=clamp(y+0.18,0.32,1.37)*reach
                let axis=(truck*cos(yaw)-orthogonal*sin(yaw))*cos(elevation)+up*sin(elevation)
                let span=mixF(8.24,clamp(length(want)*0.76,8.24,38.5),reach)
                let side=normalize(cross(up,axis))
                let tip=mesh.boom(pivot,axis:axis,crossbar:side,reach:span)
                for sign:Float in [-1,1] {
                    let start=pivot-0.395*up+truck*1.35+orthogonal*(0.66*sign)
                    let stop=pivot+axis*2.62+side*(0.41*sign)
                    mesh.tube(start,start+(stop-start)*0.56,0.106,AutoFinish.paint,sides:8)
                    mesh.tube(start+(stop-start)*0.54,stop,0.074,AutoFinish.chrome,sides:7)
                    for u:Float in [-1,1] {
                        let foot=anchor+truck*(u*2.388-1.141)
                        let r=smooth(t/0.119)*(1-smooth((t-0.903)/0.088))
                        let pad=foot+orthogonal*((1.224+1.31*r)*sign)
                        mesh.tube(foot+up*0.8,pad+up*0.8,0.16,AutoFinish.satin,sides:4)
                        mesh.tube(pad+up*1.15,pad+up*(0.59-0.49*r),0.118,AutoFinish.trim,sides:9)
                        mesh.tube(pad+up*(0.54-0.49*r),pad+up*(0.67-0.49*r),0.286,AutoFinish.amber,sides:8,cap:true)
                    }
                }
                let direction=normalize(target+up*1.03-tip)
                mesh.monitor(tip,axis:direction);source=tip+direction*0.633
                arch=clamp(length(target-tip)*0.108,0.38,4.1)
            }else{
                let pivot=anchor-truck*0.67+up*3.72
                let d=target-pivot
                arch=clamp(length(d)*0.194,0.44,8.8)
                let direction=normalize(d+up*(4*arch))
                mesh.monitor(pivot,axis:direction);source=pivot+direction*0.633
            }
            gear+=mesh.vertices
        }
        let rate=(method.delivery(elapsed+0.16)-method.delivery(elapsed-0.16))*method.seconds/0.32
        if water && rate>0.007 {
            effects.append(BlazeEmitter(base:V4(source,Float(method.rawValue+1)),spray:V4(target,width),behaviour:V4(arch,rate,elapsed,method.seconds)))
        }
    }
}
