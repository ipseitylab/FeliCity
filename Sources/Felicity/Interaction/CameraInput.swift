import AppKit
import SwiftUI
import simd

/// AppKit can deliver a late draw and then an early one on consecutive
/// refreshes. Average their duration only for navigation. The city and
/// traffic clocks must continue to measure real elapsed time.
struct CameraCadence {
    private var intervals=V4.zero
    private var index=0
    private var filtered:Float=0
    private var warm=false
    private var lastSample:Double?
    mutating func next(at now:Double)->Float {
        defer {lastSample=now}
        guard let previous=lastSample else{return 0}
        return sample(Float(now-previous))
    }
    mutating func sample(_ elapsed:Float)->Float {
        guard elapsed>0,elapsed<0.25 else {
            intervals = .zero
            index=0
            warm=false
            return 0
        }
        let step=min(elapsed,1/24)
        if intervals == .zero {intervals=V4(repeating:step)}
        intervals[index]=step
        index=(index+1)%4
        let average=simd_reduce_add(intervals)*0.25
        // A busy frame used to raise the next four steps equally, then
        // disappear in one step. Smooth both edges of that window. Do not
        // seed a long-running estimate with the very first draw interval.
        filtered=warm ? filtered+(average-filtered)*0.25:average
        if index==0 {warm=true}
        return filtered
    }
}

/// Consume accumulated pointer deltas once per frame, even if the mouse
/// reports only every other refresh. Settle the last fraction exactly.
struct CameraGestures {
    var pan=V2.zero,look=V2.zero
    var zoom:Float=0
    private var panTail=V2.zero,lookTail=V2.zero
    private var zoomTail:Float=0
    private var directZoom=false,directLook=false
    // Wheel notches arrive much farther apart than touch samples. Integrate
    // a short trapezoid for each one, so consecutive notches can overlap
    // without restarting the velocity or leaving a long exponential tail.
    private struct Notch {
        var amount:Float
        var age:Float=0
        func remaining(ramp:Float)->Float {
            let width:Float=0.1
            let end=width+ramp
            if age>=end {return 0}
            if age<ramp {return 1-age*age/(2*ramp*width)}
            if age<width {return 1-(age-ramp*0.5)/width}
            return (end-age)*(end-age)/(2*ramp*width)
        }
    }
    private var notches=[Notch]()
    init(pan:V2 = .zero,look:V2 = .zero,zoom:Float=0) {
        self.pan=pan;self.look=look;self.zoom=zoom
    }
    var pending:Bool {pan != .zero || look != .zero || zoom != 0}

    mutating func cancelZoom() {
        zoom=0;zoomTail=0;directZoom=false;notches.removeAll(keepingCapacity:true)
    }

    mutating func addZoom(_ amount:Float,discrete:Bool,precise:Bool=false) {
        guard amount.isFinite,amount != 0 else{return}
        if precise {
            if !directZoom {cancelZoom();directZoom=true}
            zoom+=amount
            return
        }
        let continuingWheel = !notches.isEmpty
        if directZoom || amount*zoom<0 || discrete != continuingWheel {cancelZoom()}
        // Never accumulate seconds of motion behind a fast swipe.
        let bound:Float=discrete ? 0.4:0.18
        let next=clamp(zoom+amount,-bound,bound)
        if discrete, next != zoom {
            if notches.last?.age==0 {notches[notches.count-1].amount+=next-zoom}
            else {notches.append(Notch(amount:next-zoom))}
        }
        zoom=next
    }

    mutating func addLook(_ turn:V2,precise:Bool=false) {
        if precise != directLook {look = .zero;lookTail = .zero;directLook=precise}
        if precise {look+=turn;return}
        // A direction change on one axis must not restart the other one.
        for i in 0..<2 where turn[i]*look[i]<0 {look[i]=0;lookTail[i]=0}
        look=simd_clamp(look+turn,V2(repeating:-60),V2(repeating:60))
    }

    mutating func take(seconds:Float,smoothing:Float=0.024)->CameraGestures {
        guard seconds.isFinite,seconds>0 else{return CameraGestures()}
        func response(_ time:Float)->Float {time<=0 ? 1:1-exp(-seconds/time)}
        let direct=response(smoothing*0.6)
        // Split each filtered step across two draws. A mouse reporting at
        // half the display rate then produces equal steps at steady speed.
        // The queued total includes the tail: a cancellation or a reversal
        // must not replay an old step in the opposite direction.
        func portion(_ total:V2,tail:inout V2,limit:Float,fraction:Float,epsilon:Float=0.02)->V2 {
            let carried=dot(total,tail)>0 && length_squared(tail)<=length_squared(total) ? tail:.zero
            let raw=total-carried
            let distance=length(raw)
            let step=distance<epsilon ? raw:raw*min(fraction,limit/distance)
            tail=smoothing>0 && distance>=epsilon ? step*0.5:.zero
            let delta=carried+step-tail
            let amount=length(delta)
            return amount>limit ? delta*(limit/amount):delta
        }
        let scale=min(1,seconds*60)
        let limit:Float=0.06*scale
        let change:Float
        if directZoom {
            // Trackpad deltas already represent motion since the last
            // event. Consume the whole batch once at the next drawable.
            // Clamp a pathological burst without replaying it after lift.
            let travel=clamp(seconds*5,0.06,0.15)
            change=clamp(zoom,-travel,travel)
        } else if notches.isEmpty || smoothing<=0 {
            if !notches.isEmpty {notches.removeAll(keepingCapacity:true)}
            var tail=V2(zoomTail,0)
            change=portion([zoom,0],tail:&tail,limit:limit,fraction:direct,epsilon:0.00002).x
            zoomTail=tail.x
        } else {
            let ramp=min(0.08,smoothing*4/3)
            var remaining:Float=0
            for i in notches.indices {
                notches[i].age+=seconds
                remaining+=notches[i].amount*notches[i].remaining(ramp:ramp)
            }
            notches.removeAll{$0.age>=0.1+ramp}
            let progress=max(0,abs(zoom)-abs(remaining))
            change=copysign(min(progress,limit),zoom)
        }
        let turn:V2
        if directLook {
            let travel=clamp(seconds*1100,12,36)
            turn=look*(travel/max(travel,length(look)))
        } else {
            turn=portion(look,tail:&lookTail,limit:14*scale,fraction:direct)
        }
        let delta=CameraGestures(pan:portion(pan,tail:&panTail,limit:96*scale,fraction:response(smoothing)),
                                 look:turn,
                                 zoom:change)
        pan-=delta.pan
        look=directLook ? .zero:look-delta.look
        zoom=directZoom ? 0:zoom-delta.zoom
        directLook=false;directZoom=false
        return delta
    }
}

/// Ramp up analytically over display time. A release stops at the precise
/// rendered position instead of drifting across a nearby edit handle.
struct CameraInput {
    private(set) var velocity=V3.zero
    private var angular=V3.zero
    var moving:Bool {velocity != .zero || angular != .zero}
    mutating func stop(){velocity = .zero;angular = .zero}
    mutating func aim(_ keys:Set<UInt16>,seconds:Float,rate:Float,zoom:Float)->V3 {
        func axis(_ a:UInt16,_ b:UInt16)->Float {
            (keys.contains(a) ? 1:0)-(keys.contains(b) ? 1:0)
        }
        let target=V3(axis(124,123)*rate,axis(125,126)*rate,axis(27,24)*zoom)
        for i in 0..<3 where angular[i]*target[i]<=0 {angular[i]=0}
        let tick=clamp(seconds,0,1/24)
        let decay=exp(-tick*32)
        let delta=(angular-target)*((1-decay)/32)+target*tick
        angular=target+(angular-target)*decay
        return delta
    }
    mutating func offset(_ keys:Set<UInt16>,camera:Camera,seconds:Float,walking:Float=5,
                         flight:Float=32,multiplier:Float=1)->V3 {
        func axis(_ a:UInt16,_ b:UInt16)->Float {
            (keys.contains(a) ? 1:0)-(keys.contains(b) ? 1:0)
        }
        let r=camera.right
        let ahead=camera.mode == .free ? camera.forward:xyz(-perp(r.plane),0)
        let wish=r*axis(2,0)+ahead*axis(13,1)+V3(0,camera.mode == .walk ? 0:axis(14,12),0)
        let speed:Float=(camera.mode == .walk ? walking:camera.mode == .free ? flight:max(3.5,camera.range*0.64))*multiplier
        let target=wish*(speed/max(1,length(wish)))
        guard target != .zero else{velocity = .zero;return .zero}
        if dot(target,velocity)<0 {velocity = .zero}
        let step=clamp(seconds,0,1/24)
        let response:Float=24
        let decay=exp(-step*response)
        let delta=(velocity-target)*((1-decay)/response)+target*step
        velocity=target+(velocity-target)*decay
        return delta
    }
}

@MainActor final class MapProjection:ObservableObject {
    func move(){objectWillChange.send()}
}
extension Studio {
    /// Keep the camera out of the simulation's edit sequence. A worker may
    /// finish on any frame, including while a key is held at a map boundary.
    var viewRig:CameraRig {
        get{city.rig}
        set {
            guard newValue != city.rig else{return}
            updatingView=true
            city.rig=newValue
            updatingView=false
        }
    }
    func stopMoving() {
        elevationHold=nil
        heldKeys.removeAll()
        pressed.removeAll()
        cameraInput.stop()
        cameraControls=CameraControls()
        gestures=CameraGestures()
    }
    var manuallyTranslating:Bool {
        let input=pressed.union(cameraControls.taps)
        return !input.isDisjoint(with:[0,1,2,12,13,14])
    }
    func movePointerCamera(_ dt:Float) {
        guard gestures.pending,dt>0 else{return}
        cameraControls.glide=nil
        let tune=bindings.camera
        let delta=gestures.take(seconds:dt,smoothing:Float(tune.dampening)/1000)
        var cam=viewRig.camera
        cam.takeControl()
        if delta.look != .zero {
            cam.orbit(dx:delta.look.x,dy:delta.look.y)
            if delta.look.y != 0 {cameraControls.tiltBeforePlan=nil}
        }
        if delta.pan != .zero {
            endShipCamera()
            let height=motion?.1.y ?? dimensions.y
            if cam.mode == .orbit {
                cam.panViewport(delta.pan,height:height>1 ? height:850,sensitivity:Float(tune.movement)*0.01)
            }else{cam.orbit(dx:delta.pan.x,dy:delta.pan.y)}
        }
        if delta.zoom != 0 {
            // When a pan or rotation overlaps a pinch, reacquire the ray
            // in the new pose. Never drag the view back to the old focus.
            if watch != nil || marine.tracking != nil {cameraControls.releaseAnchor()}
            if cameraControls.pointer != nil && cameraControls.zoomPose != cam {
                cameraControls.targetZoom(from:cam,floor:built.geometry.floor)
            }
            cam.dolly(delta.zoom,anchor:cameraControls.anchor,
                      minimum:watch==nil ? Camera.mapMinimum:Camera.trackedMinimum,flight:Float(tune.flight),
                      floor:watch==nil ? built.geometry.floor:nil,from:cameraControls.zoomOrigin)
            if cameraControls.pointer != nil {cameraControls.zoomPose=cam}
        }else if watch==nil {cam.clearGround(built.geometry.floor)}
        if gestures.zoom==0 && !cameraControls.holdingZoom {cameraControls.releaseAnchor()}
        guard cam != viewRig.camera else{return}
        publishCamera(cam)
        if let point=motion {
            motion=(point.0,point.1,point.2,true)
        }else if let p=cursorScreen,!eyeLevelActive,watch==nil {
            motion=(p,dimensions,bypassSnap,true)
        }
    }
    func navigate(_ dt:Float,now:Double) {
        guard dt>0,!pressed.isEmpty || cameraControls.pending || cameraInput.moving ||
                cameraMode == .ride || cameraMode == .rail else{return}
        var next=viewRig
        let taps=cameraControls.taps
        let keys=pressed.union(taps)
        let translating=manuallyTranslating
        cameraControls.taps.removeAll(keepingCapacity:true)
        cameraControls.newKeys.removeAll(keepingCapacity:true)
        if !keys.isEmpty {
            cameraControls.glide=nil
            if translating {
                if watch != nil {leaveVehicle(restore:false);next=viewRig}
                endShipCamera()
            }
            next.camera.takeControl()
            // Preserve an isolated tap between frames without accelerating
            // a held key when a second key is tapped.
            let tick=clamp(pressed.isEmpty && !taps.isEmpty ? max(dt,1/30):dt,0,1/24)
            let tune=bindings.camera
            let rate=Float(bindings.angularSpeed)*Float.pi/180*cameraControls.angularFactor
            let speed=Float(tune.zoom)*0.0145*cameraControls.angularFactor
            let turn=cameraInput.aim(keys,seconds:tick,rate:rate,zoom:speed)
            if turn.x != 0 || turn.y != 0 {
                next.camera.turn(yaw:turn.x,pitch:turn.y)
                if turn.y != 0 {cameraControls.tiltBeforePlan=nil}
            }
            if turn.z != 0 {
                next.camera.dolly(turn.z,minimum:watch==nil ? Camera.mapMinimum:Camera.trackedMinimum,flight:Float(tune.flight))
            }
            let shift=cameraInput.offset(keys,camera:next.camera,seconds:tick,walking:Float(bindings.walkSpeed)/10,
                                         flight:Float(tune.flight),multiplier:Float(tune.movement)*0.01*cameraControls.factor)
            if next.camera.mode == .walk {
                if shift != .zero {next.camera.focus=pavement.step(from:next.camera.focus,by:shift)}
            }else if shift != .zero {
                next.camera.focus+=shift
                next.camera.constrainPosition()
            }
            if watch==nil && next.camera != viewRig.camera {next.camera.clearGround(built.geometry.floor)}
            if pressed.isEmpty {cameraInput.stop()}
        }else if var glide=cameraControls.glide {
            guard glide.current==next.camera else{cameraControls.glide=nil;return}
            next.camera=glide.advance(dt,floor:built.geometry.floor)
            cameraControls.glide=glide.finished ? nil:glide
        }else{
            cameraInput.stop()
            if next.camera.mode == .ride || next.camera.mode == .rail {
                next.update(dt,plan:city.plan,floor:built.geometry.floor)
            }
        }
        guard next != viewRig,next.camera.valid else{return}
        viewRig=next
        publishCamera(next.camera)
        // Map-locked overlays are inexpensive to re-project. Rebuilding a
        // multi-road CAD preview is coalesced to the most recent cursor.
        if (tool == .road || showBuilding || onCampus || atPort || onBikes || drawingDistrict || stroke != nil),let p=cursorScreen,
            motion==nil,!busy,now-lastCameraPick>1/24 || pressed.isEmpty && !cameraInput.moving {
            lastCameraPick=now
            if tool == .road && !largeEdit && (!anchors.isEmpty || [.replace,.erase,.roundabout].contains(mode)) {
                coalescePreview=true
                pointer(p,size:dimensions,bypass:bypassSnap)
                coalescePreview=false
            }else{pointer(p,size:dimensions,bypass:bypassSnap)}
        }
    }
}
