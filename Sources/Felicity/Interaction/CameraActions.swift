import AppKit
import simd

extension Studio {
    /// Change the current view without disturbing a pending placement,
    /// starting a municipal edit, or letting a scripted camera overwrite it.
    func adjustCamera(_ command: GameKey) {
        var start = viewRig.camera
        start.takeControl()
        var goal = cameraControls.glide?.end ?? start
        if goal.mode != start.mode { goal = start }
        let oldTilt = cameraControls.tiltBeforePlan
        var savedTilt: Float?
        switch command {
        case .northUp:
            goal.yaw = 0
            savedTilt = oldTilt
        case .stepLeft, .stepRight:
            goal.turn(yaw: command == .stepLeft ? -.pi / 4 : .pi / 4, pitch: 0)
            savedTilt = oldTilt
        case .overhead:
            if abs(goal.pitch - goal.pitchLimits.upperBound) < 0.001 {
                goal.pitch = oldTilt ?? (goal.mode == .orbit ? .pi / 4 : 0)
            } else {
                savedTilt = goal.pitch
                goal.pitch = goal.pitchLimits.upperBound
            }
        case .levelView:
            goal.pitch = goal.mode == .orbit ? .pi / 4 : 0
        case .resetZoom:
            if goal.mode == .orbit { goal.range = Camera.normalDistance }
            goal.fov = goal.mode == .walk ? 65 : 47
            savedTilt = oldTilt
        case .focusPointer:
            let point = motion?.0 ?? cursorScreen
            let size = motion?.1 ?? dimensions
            guard start.mode == .orbit, let point,
                  let target = start.zoomTarget(at: point, viewport: size, floor: built.geometry.floor)
            else { toast("camUnavailable"); return }
            goal.focus = target
            savedTilt = oldTilt
        default: return
        }
        if watch != nil { leaveVehicle(restore: false) }
        endShipCamera()
        stopMoving()
        cameraControls.tiltBeforePlan = savedTilt
        if start.mode == .orbit { goal.clearGround(built.geometry.floor) }
        if start != viewRig.camera { viewRig.camera = start; cameraMode = start.mode }
        if reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            publishCamera(goal)
            refreshNeeded = true
        } else if goal != start {
            cameraControls.glide = CameraGlide(from: start, to: goal)
        }
        projection.move()
    }

    /// The sliders are direct manipulation. Updating the thumb must not
    /// generate a second filtered input that fights the player's hand.
    func setViewAngle(heading: Float? = nil, tilt: Float? = nil, distance: Float? = nil,
                      lens: Float? = nil, altitude: Float? = nil) {
        var camera = viewRig.camera
        camera.takeControl()
        let previousPitch = cameraControls.tiltBeforePlan
        stopMoving()
        if tilt == nil { cameraControls.tiltBeforePlan = previousPitch }
        if let lens, lens.isFinite { camera.fov = clamp(lens, 24, 88) }
        if let altitude, altitude.isFinite, camera.mode == .free {
            camera.focus.y = clamp(altitude, -80, 2999)
        }
        if let heading, heading.isFinite {
            camera.yaw = heading.truncatingRemainder(dividingBy: 360) * .pi / 180
        }
        if let tilt, tilt.isFinite {
            camera.pitch = clamp(tilt * .pi / 180, camera.pitchLimits.lowerBound, camera.pitchLimits.upperBound)
        }
        if let distance, distance.isFinite, camera.mode == .orbit {
            camera.range = clamp(distance, watch == nil ? Camera.mapMinimum : Camera.trackedMinimum, Camera.maximumDistance)
        }
        if watch == nil { camera.clearGround(built.geometry.floor) }
        publishCamera(camera)
        refreshNeeded = true
    }

    func publishCamera(_ camera: Camera) {
        guard camera.valid else { return }
        if cameraMode != camera.mode { cameraMode = camera.mode }
        if viewRig.camera != camera { viewRig.camera = camera }
        if watch == nil && camera.mode != .rail && camera.fov != fov { fov = camera.fov }
        projection.move()
    }

    /// A panel can locate a site while a tour, vehicle watch or pointer
    /// gesture is active. End that motion without clearing the editor draft.
    func focusMap(_ camera: Camera) {
        var target = camera
        target.mode = .orbit
        target.pitch = clamp(target.pitch, Camera.orbitPitch.lowerBound, Camera.orbitPitch.upperBound)
        target.range = clamp(target.range, Camera.mapMinimum, Camera.maximumDistance)
        target.clearGround(built.geometry.floor)
        guard target.valid else { return }
        stopMoving()
        leaveVehicle(restore: false)
        endShipCamera()
        aerialReturn = nil
        publishCamera(target)
        refreshNeeded = true
        version &+= 1
    }

    func endShipCamera() {
        if marine.tracking != nil { marine.tracking = nil }
    }

    func tiltBy(_ degrees: Float) {
        setViewAngle(tilt: viewRig.camera.tilt + degrees)
    }

    func stepZoom(_ change: Float) {
        cameraControls.releaseAnchor()
        zoomCamera(change, discrete: true)
    }

    func queuePointerZoom(_ value: Float, point: V2, viewport: V2, wheel: Bool, precise: Bool = false) {
        guard value.isFinite, value != 0 else { return }
        let settings = bindings.camera
        let change = value * (wheel && settings.reverseWheel ? -1 : 1)
        if settings.cursorZoom && watch == nil && marine.tracking == nil && viewRig.camera.mode == .orbit {
            // Ignore small centroid changes during a pinch. If the user
            // points at another object, don't transfer queued travel to it.
            let moved = cameraControls.pointer.map { distance_squared($0, point) > 24 * 24 } ?? false
            if cameraControls.pointer == nil || cameraControls.viewport != viewport ||
                (moved && !cameraControls.holdingZoom) {
                if cameraControls.pointer != nil && !precise { gestures.cancelZoom() }
                cameraControls.pointer = point
                cameraControls.viewport = viewport
                cameraControls.targetZoom(from: viewRig.camera, floor: built.geometry.floor)
            }
        } else { cameraControls.releaseAnchor() }
        zoomCamera(change, discrete: wheel && !precise, precise: precise)
    }
}
