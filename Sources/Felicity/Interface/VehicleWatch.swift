import SwiftUI
import simd

extension Move {
    func renderedPose(_ blend:Float)->(position:V3,direction:V2) {
        let rig=RoadCoupling(model)?.rig(self)
        let p=rig?.center ?? position,d=driver?.read{$0.pointee.steeringAxis} ?? rig?.axis ?? heading
        let old=driver?.previousDir ?? d
        let facing:V2
        if dot(old,d) < -0.75 {
            let angle=atan2(cross2(old,d),dot(old,d))*blend
            facing=old*cos(angle)+perp(old)*sin(angle)
        }else{facing=unit(lerp(old,d,blend))}
        return (lerp(driver?.previousPosition ?? p,p,blend),facing)
    }
    func trackingFocus(_ blend:Float,_ model:VehicleModel,consist:Int=1)->V3 {
        if model.isRail {
            var lead:Float=0
            model.consist(consist){_,station,_,_ in lead=max(lead,station)}
            return sampleVehicle((blend-1)*rate*0.1+lead)+V3(0,1.72,0)
        }
        let rise:Float
        switch model {
        case .patrolQuad,.cargoQuad:rise=0.282
        case .link16,.shuttle8,.city12,.tractorTrailer,.boxTruck,.voltTruck:rise=1.6
        case .airLift,.rescueRotor:rise=1.67
        default:rise=model.isCargo ? 1.006:0.868
        }
        return renderedPose(blend).position+V3(0,rise,0)
    }
}
struct VehicleWatch {
    let driver:Int
    let model:VehicleModel
    let paint:FleetPaint
    let restore:Camera
    let openPanel:Bool
    var slot:Int
    var turn:Float
    var readAt:Double=0
    func index(_ vehicles:[Move])->Int? {
        if vehicles.indices.contains(slot),vehicles[slot].driver?.id==driver {return slot}
        return vehicles.firstIndex{$0.driver?.id==driver}
    }

    /// Longer vehicles need a wider orbit. Keep its initial eye on the
    /// road side of the opposite kerb when the street is narrow.
    func initialCamera(focus:V3,lane key:Int?,graph:borrowing StreetGraph)->Camera {
        let range=clamp(1.77*model.long+2.35,4.4,47)
        var pitch:Float=model.aerial ? 0.173:0.335
        var angle:Float=2.382
        if model.long>10,!model.isRail,!model.aerial,let key,graph.lanes.lanes.indices.contains(key) {
            let lane=graph.lanes.lanes[key]
            if let street=graph.styles[lane.road] {
                let side=max(2.5,street.half+lane.offset*Float(lane.sign)-1)
                if range*cos(pitch)*sin(angle)>side {
                    pitch=0.49
                    angle=max(angle,.pi-asin(min(1,side/(range*cos(pitch)))))
                }
            }
        }
        return Camera(focus:focus,yaw:turn+angle,pitch:pitch,range:range,mode:.orbit,fov:37)
    }
}

extension Studio {
    func followVehicle(_ key:Int) {
        let traffic=displayTraffic
        guard let i=traffic.running.firstIndex(where:{$0.driver?.id==key}) else{toast("tripEnded");return}
        let m=traffic.running[i]
        let service=city.town.lines.first{$0.id==m.line}
        guard let model=m.bodyModel(line:service,town:city.town) else{toast("tripEnded");return}
        let blend=clamp(Float(traffic.residual ?? 0)*10,0,1)
        let focus=m.trackingFocus(blend,model,consist:service?.consist ?? 1)
        let turn=atan2(m.dir.x,-m.dir.y)
        let paint=m.look ?? m.driver?.assignment?.duty.paint ?? .privateUse
        let state=VehicleWatch(driver:key,model:model,paint:paint,restore:watch?.restore ?? city.rig.camera,
                             openPanel:watch?.openPanel ?? panel,slot:i,turn:turn)
        trip=nil;stopMoving();panel=false
        cameraMode = .orbit
        viewRig.camera=state.initialCamera(focus:focus,lane:m.currentLane,graph:built.streets)
        watch=state;version+=1
    }
    func leaveVehicle(restore:Bool=true){
        guard let state=watch else{return}
        if restore {
            viewRig.camera=state.restore
            cameraMode=state.restore.mode;fov=state.restore.fov
        }else if viewRig.camera.fov != fov {fov=viewRig.camera.fov}
        panel=state.openPanel;watch=nil;version+=1
    }
    func trackVehicle(_ now:Double,_ dt:Float){
        guard var q=watch else{return}
        let traffic=displayTraffic
        guard let i=q.index(traffic.running) else{
            leaveVehicle();toast("tripEnded");return
        }
        if manuallyTranslating {leaveVehicle(restore:false);return}
        q.slot=i
        let m=traffic.running[i]
        let cars=m.line==0 ? 1:city.town.lines.first{$0.id==m.line}?.consist ?? 1
        let mix=clamp(Float(traffic.residual ?? 0)*10,0,1)
        var cam=city.rig.camera
        let p=m.renderedPose(mix)
        cam.focus=m.trackingFocus(mix,q.model,consist:cars)
        if length_squared(p.direction)>0.5 && m.rate>0.41 {
            let heading=atan2(p.direction.x,-p.direction.y)
            let angle=heading-q.turn
            let delta=atan2(sin(angle),cos(angle))*(1-exp(-dt*4.82))
            cam.yaw=(cam.yaw+delta).truncatingRemainder(dividingBy:2 * .pi)
            q.turn+=delta
        }
        if cam != viewRig.camera {viewRig.camera=cam}
        if now-q.readAt>0.25 && !paused {q.readAt=now;version+=1}
        watch=q
    }
}
struct FollowLink:View {
    @ObservedObject var s:Studio
    let id:Int
    var body:some View {
        Button{s.followVehicle(id)}label:{
            Label(s.text("followVehicle"),systemImage:"video.fill")
                .instrument(12).frame(maxWidth:.infinity,minHeight:29)
        }.buttonStyle(TouchPoint(on:s.watch?.driver==id,hue:StudioPalette.sky))
    }
}
struct WatchCard:View{
    @ObservedObject var s:Studio
    let track:VehicleWatch
    var body:some View {
        let traffic=s.displayTraffic
        if let i=track.index(traffic.running) {
            let m=traffic.running[i]
            let unit=s.director.speedUnit
            HStack(spacing:12){
                Button{s.exhibit = .vehicle(track.model,track.paint)}label:{
                    ModelArt(track.model,track.paint).frame(width:89,height:64)
                }.buttonStyle(.plain)
                VStack(alignment:.leading,spacing:5){
                    HStack{
                        Text(s.text(track.model.label)).instrument(13,weight:.bold)
                        Spacer()
                        Text("#\(track.driver)").instrument(11).foregroundStyle(dim)
                    }
                    HStack{
                        Image(systemName:"speedometer").foregroundStyle(StudioPalette.aqua)
                        Text(unit.reading(m.rate)+" "+unit.symbol).instrument(12).monospacedDigit()
                        Spacer()
                        Text("\(Int(max(0,m.length-m.distance))) m").instrument(11).foregroundStyle(dim)
                    }
                    if let pace=m.driver?.pace {
                        HStack(spacing:4){
                            if let sign=pace.posted {
                                Text(s.text("limit")+" "+unit.label(Int((sign*3.6).rounded())))
                                Spacer(minLength:2)
                            }
                            Text(s.text("paceTarget")+" "+unit.reading(pace.target))
                        }.instrument(11).monospacedDigit().foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.85)
                        let accelerating=m.rate+0.6<pace.target && (m.driver?.acceleration ?? 0)>0.15
                        Text(s.text(accelerating && pace.freeFlow ? "paceRising":pace.reason.rawValue))
                            .instrument(11,weight:.medium).foregroundStyle(StudioPalette.aqua).lineLimit(1)
                    }
                    if let trip=m.highway {
                        let route=trip.through ? "#\(trip.from) → #\(trip.to)":"#\(max(trip.from,trip.to))"
                        Text(s.text(trip.label)+"  "+route).instrument(11).foregroundStyle(StudioPalette.aqua)
                    }
                    if let state=m.driver,let job=state.cab {
                        HStack{
                            Text(s.text(state.cabPhase))
                            Spacer()
                            Text(String(format:"₣ %.2f",Double(job.quote)/100))
                        }.instrument(11).foregroundStyle(StudioPalette.amber)
                    }
                    ProgressView(value:Double(clamp(m.distance/max(0.01,m.length),0,1))).tint(StudioPalette.aqua)
                }.frame(width:159)
                VStack(spacing:3){
                    BadgeButton(symbol:"xmark",title:s.text("endFollow"),extent:26){s.leaveVehicle()}
                    BadgeButton(symbol:"mappin.and.ellipse",title:s.text("stayHere"),extent:26){s.leaveVehicle(restore:false)}
                }
            }.padding(.horizontal,11).padding(.vertical,8).cockpit(16)
        }
    }
}
extension Studio {
    /// Used only by a click in Inspect. Pick the projected extent of a body,
    /// giving the front-most vehicle priority at a grade separation.
    func vehicleAt(_ target:V2)->Int? {
        let camera=city.rig.camera
        guard camera.range<410,dimensions.y>1 else{return nil}
        let projection=Projection(camera:camera,size:dimensions)
        let eye=camera.eye
        let focal=dimensions.y/(2*tan(camera.fov * .pi/360))
        let traffic=displayTraffic
        let blend=clamp(Float(traffic.residual ?? 0)*10,0,1)
        var best=Float.infinity,person:Int?
        for m in traffic.running {
            guard let key=m.driver?.id,let model=m.model else{continue}
            let pose=m.renderedPose(blend)
            if distance_squared(pose.position,eye)>490*490 {continue}
            let n=m.line==0 ? 1:city.town.lines.first{$0.id==m.line}?.consist ?? 1
            let center=m.trackingFocus(blend,model,consist:n)
            let depth=dot(center-eye,camera.forward)
            if depth<0.21 || depth>=best {continue}
            let run=xyz(pose.direction,0)*model.long*0.416
            guard let a=projection.point(center-run),let b=projection.point(center+run) else{continue}
            let k=clamp(dot(target-a,b-a)/max(1e-5,length_squared(b-a)),0,1)
            let r=ContactFrame.calibrated[model]?.halfWidth ?? 1
            let size=max(4.7,focal*max(0.653,r*1.23)/depth)
            if length_squared(target-lerp(a,b,k))<size*size {person=key;best=depth}
        }
        return person
    }
}
