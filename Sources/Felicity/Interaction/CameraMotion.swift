import simd
import Foundation

extension Camera {
    static let orbitPitch: ClosedRange<Float> = (Float.pi / 36)...(Float.pi / 2)
    static let eyePitch: ClosedRange<Float> = (-Float.pi * 89 / 180)...(Float.pi * 89 / 180)
    static let maximumDistance: Float = 25_000
    static let normalDistance: Float = 550
    static let mapMinimum: Float = 8
    static let trackedMinimum: Float = 1.85
    var pitchLimits: ClosedRange<Float> { mode == .orbit ? Self.orbitPitch : Self.eyePitch }
    var heading: Float {
        let degrees = (yaw * 180 / .pi).truncatingRemainder(dividingBy: 360)
        return degrees < 0 ? degrees + 360 : degrees
    }
    var tilt: Float { pitch * 180 / .pi }

    mutating func turn(yaw horizontal: Float, pitch vertical: Float) {
        guard horizontal.isFinite, vertical.isFinite else { return }
        yaw = (yaw + horizontal).truncatingRemainder(dividingBy: 2 * .pi)
        pitch = clamp(pitch + vertical, pitchLimits.lowerBound, pitchLimits.upperBound)
    }

    /// Intersect the cursor ray with the terrain once per zoom gesture.
    /// A ray above a shallow horizon must never pull the camera across the map.
    func zoomTarget(at screen: V2, viewport size: V2, floor: GroundSurface) -> V3? {
        guard mode == .orbit, size.x > 1, size.y > 1, screen.x >= 0, screen.y >= 0,
              screen.x <= size.x, screen.y <= size.y else { return nil }
        let pixel = (screen * 2 - size) * (tan(fov * .pi / 360) / size.y)
        let ray = normalize(forward + right * pixel.x - up * pixel.y)
        guard ray.y < -0.045 else { return nil }
        let start = eye, limit = min(47_000, max(32, range * 3.5))
        var a: Float = 0, b: Float = 0
        // At a shallow angle a step reduces the clearance by as little
        // as 3%. Keep marching until even distant, grazing rays converge.
        for _ in 0..<256 {
            let p = start + ray * b
            let clearance = p.y - floor.height(p.plane)
            if clearance <= 0 {
                guard b > 0 else { return nil }
                for _ in 0..<16 {
                    let mid = (a + b) / 2, q = start + ray * mid
                    if q.y > floor.height(q.plane) { a = mid } else { b = mid }
                }
                let aim = start + ray * ((a + b) / 2)
                guard simd_reduce_max(abs(aim.plane)) < WorldScale.half else { return nil }
                return aim
            }
            a = b
            guard b < limit else { return nil }
            b = min(limit, b + max(0.3, clearance * 0.72))
        }
        return nil
    }

    /// Scale both the camera position and the focal point around a fixed
    /// target. They stay collinear with the same screen pixel at every scale.
    mutating func dolly(_ step: Float, anchor: V3? = nil, minimum: Float = Camera.mapMinimum,
                        flight: Float = 32, floor: GroundSurface? = nil, from origin: Camera? = nil) {
        guard step.isFinite, step != 0 else { return }
        let factor = exp(clamp(step, -12, 12))
        switch mode {
        case .orbit:
            // Leaving a close vehicle view must never jump back to the
            // normal map minimum on the first tick of a zoom gesture.
            let lower = range > 0 ? min(range, minimum) : minimum
            let distance = clamp(range * factor, lower, Self.maximumDistance)
            if let anchor, range > 0, distance != range {
                // Lifting just the eye slides the target down the screen.
                // Stop on the zoom line at the last legal pose instead.
                let start = self
                let basis = origin.flatMap { $0.range > 0 ? $0 : nil } ?? start
                func position(_ r: Float) -> Camera {
                    var pose = start
                    // Always scale from the initial focus. Adding tiny
                    // deltas to large map coordinates accumulates drift.
                    if r == start.range { return pose }
                    pose.focus = anchor + (basis.focus - anchor) * (r / basis.range)
                    pose.range = r
                    return pose
                }
                func allowed(_ pose: Camera) -> Bool {
                    var bounded = pose
                    bounded.constrainPosition()
                    return bounded.focus == pose.focus && (floor.map { pose.groundLift($0) } ?? 0) == 0
                }
                var target = position(distance)
                if !allowed(target), allowed(start) {
                    var safe = range, blocked = distance
                    for _ in 0..<14 {
                        let mid = (safe + blocked) / 2
                        if allowed(position(mid)) { safe = mid } else { blocked = mid }
                    }
                    target = position(safe)
                }
                self = target
            } else {
                range = distance
            }
        case .walk:
            fov = clamp(fov * factor, 24, 88)
        default:
            focus -= forward * (step * flight)
        }
        constrainPosition()
        if let floor { clearGround(floor) }
    }

    /// Ground-plane drag. At the centre of the viewport one point of
    /// pointer travel is one screen point regardless of FOV and resolution.
    mutating func panViewport(_ delta: V2, height: Float, sensitivity: Float = 1) {
        guard height > 1, delta.x.isFinite, delta.y.isFinite else { return }
        let scale = 2 * max(1, range) * tan(fov * .pi / 360) / height * sensitivity
        let ground = perp(right.plane) * (delta.y / max(0.28, abs(sin(pitch))))
        focus -= xyz((right.plane * delta.x + ground) * scale, 0)
        constrainPosition()
    }

    mutating func constrainPosition() {
        let edge = WorldScale.half
        focus = simd_clamp(focus, V3(-edge, -80, -edge), V3(edge, 2999, edge))
    }

    /// Keep a low orbit above the terrain. Do not change a deliberate
    /// below-grade free flight, a pedestrian's deck, or a tracked vehicle.
    fileprivate func groundLift(_ floor: GroundSurface) -> Float {
        guard mode == .orbit, range > 0, eye.y < 230 else { return 0 }
        return max(0, floor.height(eye.plane) + 1.35 - eye.y)
    }
    mutating func clearGround(_ floor: GroundSurface) {
        focus.y += groundLift(floor)
    }

    /// Interrupt a guided trip at its visible pose instead of taking
    /// another sample from the track during the same frame.
    mutating func takeControl() {
        guard mode == .rail || mode == .ride else { return }
        if range >= Self.mapMinimum && Self.orbitPitch.contains(pitch) {
            mode = .orbit
        } else {
            let location = eye
            mode = .free
            range = 0
            focus = location
            constrainPosition()
        }
    }
}

struct CameraGlide {
    let start: Camera
    let end: Camera
    let duration: Float
    private(set) var current: Camera
    private var elapsed: Float = 0
    private var obstacles: [(progress: Float, lift: Float)] = []
    var finished: Bool { elapsed >= duration }

    init(from: Camera, to: Camera) {
        start = from
        current = from
        end = to
        let delta = to.yaw - from.yaw
        let rotation = abs(atan2(sin(delta), cos(delta)))
        let zoom = abs(log(max(1, to.range) / max(1, from.range)))
        let pan = distance(from.focus, to.focus) / max(12, min(from.range, to.range))
        // A narrow lens amplifies an orbit. Give the first eased step
        // room to build speed even when only 24–30 draws fit in a second.
        let magnification = max(1, sqrt(47 / min(from.fov, to.fov)))
        let turning = max(0.34, rotation / 2.65, abs(to.pitch - from.pitch) / 2.45)
        duration = min(1.45, max(turning * magnification, zoom / 3.4, pan / 2.8))
    }

    private func pose(_ t: Float) -> Camera {
        var pose = start
        let delta = end.yaw - start.yaw
        pose.yaw = start.yaw + atan2(sin(delta), cos(delta)) * t
        pose.pitch = mixF(start.pitch, end.pitch, t)
        pose.fov = mixF(start.fov, end.fov, t)
        pose.focus = lerp(start.focus, end.focus, t)
        if start.range != end.range && start.range > 0 && end.range > 0 {
            pose.range = start.range * exp(log(end.range / start.range) * t)
        }
        return pose
    }

    mutating func advance(_ seconds: Float, floor: GroundSurface? = nil) -> Camera {
        if elapsed == 0, let floor, start.mode == .orbit {
            // Ease over an intervening hill rather than suddenly rising on
            // contact. The per-frame check also covers narrow terrain peaks.
            obstacles.removeAll(keepingCapacity: true)
            for i in 1..<48 {
                let t = Float(i) / 48
                let lift = pose(t).groundLift(floor)
                if lift > 0 { obstacles.append((t, lift)) }
            }
        }
        elapsed = min(duration, elapsed + clamp(seconds, 0, 1 / 24))
        let t = smooth(elapsed / duration)
        current = finished ? end : pose(t)
        if let floor {
            var rise: Float = 0
            for (peak, lift) in obstacles {
                let progress = t < peak ? t / peak : (1 - t) / (1 - peak)
                rise = max(rise, lift * smooth(progress))
            }
            current.focus.y += rise
            current.clearGround(floor)
        }
        return current
    }
}

/// A short tap can start and end between two submitted frames. Preserve
/// that intent, but never replay held keys after losing focus.
struct CameraControls {
    var newKeys = Set<UInt16>()
    var taps = Set<UInt16>()
    var precision = false, fast = false
    var tiltBeforePlan: Float?
    var glide: CameraGlide?
    var pointer: V2?
    var viewport = V2.zero
    private(set) var anchor: V3?
    private(set) var zoomOrigin: Camera?
    var zoomPose: Camera?
    var holdingZoom = false
    var factor: Float { precision ? 0.24 : fast ? 2.3 : 1 }
    var angularFactor: Float { precision ? 0.25 : fast ? 1.6 : 1 }
    var pending: Bool { !taps.isEmpty || glide != nil }

    mutating func finishKey(_ token: UInt16) {
        if newKeys.remove(token) != nil { taps.insert(token) }
    }
    mutating func targetZoom(from camera: Camera, floor: GroundSurface) {
        guard let pointer else { return }
        zoomOrigin = camera
        zoomPose = camera
        anchor = camera.zoomTarget(at: pointer, viewport: viewport, floor: floor)
    }
    mutating func releaseAnchor() {
        holdingZoom = false
        pointer = nil
        anchor = nil
        zoomOrigin = nil
        zoomPose = nil
        viewport = .zero
    }
}
