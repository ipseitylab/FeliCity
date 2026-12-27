import simd

extension Sailing {
    /// The turning basin is a navigation reference. During berthing, the
    /// visible hull moves sideways from there to the crane tracks.
    func renderedPose(_ dock:Wharf,blend:Float)->(center:V3,heading:V2) {
        let track=pose(dock)
        let pos=xyz(track.point,level)
        return ((apron ?? 0)>0 ? pos:lerp(previous ?? pos,pos,blend),track.heading)
    }
    var watchHeight:Float {hull.mast*0.28}
}

extension Harbor {
    func shipAt(_ screen:V2,camera:Camera,size:V2,blend:Float)->Sailing? {
        guard size.y>1,!services.isEmpty else{return nil}
        let scale=tan(camera.fov * .pi/360)/size.y
        let offset=(screen*2-size)*scale
        let ray=camera.forward+camera.right*offset.x-camera.up*offset.y
        var nearest:Float=12000,result:Sailing?
        for boat in services {
            guard let dock=parts.first(where:{$0.id==boat.berth}) else{continue}
            let pose=boat.renderedPose(dock,blend:blend)
            let eye=camera.eye-pose.center
            let depth = -dot(eye,camera.forward)
            guard depth>0,depth<boat.hull.length*110 else{continue}
            let pad=min(6,depth*scale*8)
            let half=V3(boat.hull.length*0.49,boat.watchHeight,boat.hull.beam*0.5)+pad
            let side=perp(pose.heading)
            let origin=V3(dot(eye.plane,pose.heading),eye.y-boat.watchHeight,dot(eye.plane,side))
            let dir=V3(dot(ray.plane,pose.heading),ray.y,dot(ray.plane,side))
            var entry:Float=0.18,exit=nearest
            for i in 0..<3 {
                if abs(dir[i])<0.00001 {
                    if abs(origin[i])>half[i] {exit = -1;break}
                    continue
                }
                let a=(-half[i]-origin[i])/dir[i],b=(half[i]-origin[i])/dir[i]
                entry=max(entry,min(a,b));exit=min(exit,max(a,b))
            }
            if entry<=exit {nearest=entry;result=boat}
        }
        return result
    }
}

extension Studio {
    func inspectShip(_ ship:Sailing,locate:Bool=false){
        guard let dock=city.town.harbor?.parts.first(where:{$0.id==ship.berth}) else{return}
        if !atPort {openHarbor(dock.port)}
        marine.port=dock.port;marine.berth=dock.id;marine.bay=ship.bay
        harborMode(.portRoutes);panel=true
        if locate {harborFocus(ship.pose(dock).point,range:max(90,ship.hull.length*1.65))}
    }
    func toggleShipWatch(){
        if marine.tracking != nil {abortPort();return}
        guard let ship=chosenShip else{return}
        stopMoving();inspectShip(ship,locate:true)
        marine.tracking=ship.id
        trackShip()
    }
    func trackShip(){
        guard let id=marine.tracking else{return}
        let shown=displayCity
        guard atPort,viewRig.camera.mode == .orbit,!manuallyTranslating,
              let dock=pier,let ship=shown.town.harbor?.services.first(where:{$0.id==id && $0.berth==dock.id && $0.bay==selectedDock})
        else{marine.tracking=nil;return}
        let blend=clamp(Float(shown.traffic.residual ?? 0)*10,0,1)
        let target=ship.renderedPose(dock,blend:blend).center+V3(0,ship.watchHeight,0)
        if viewRig.camera.focus != target {viewRig.camera.focus=target;projection.move()}
    }
}
