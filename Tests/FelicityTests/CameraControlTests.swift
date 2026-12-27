import AppKit
import Foundation
import Metal
import Testing
import simd
@testable import Felicity

struct CameraControlTests {
    @Test func cursorStaysOnWorldPointThroughZoomAndReversal() throws {
        let ground = GroundSurface(Array(repeating: Float(0), count: Land.count))
        let size = V2(1440, 900)
        let cursor = V2(864, 532)
        for tilt: Float in [0.45, 0.83, .pi / 2] {
            for lens: Float in [24, 47, 88] {
                var camera = Camera(focus: [4, 0, -3], yaw: 0.44, pitch: tilt, range: 210, fov: lens)
                let start = camera
                let anchor = try #require(camera.zoomTarget(at: cursor, viewport: size, floor: ground))
                #expect(abs(anchor.y) < 0.001)
                for i in 0..<60 {
                    camera.dolly(i < 30 ? -0.07 : 0.07, anchor: anchor)
                    let observed = try #require(Projection(camera: camera, size: size).point(anchor))
                    #expect(distance(observed, cursor) < 0.01)
                    #expect(camera.valid)
                }
                #expect(distance(camera.eye, start.eye) < 0.002)
            }
        }
        let low = Camera(pitch: .pi / 36)
        #expect(low.zoomTarget(at: [730, 0], viewport: size, floor: ground) == nil)
        #expect(low.zoomTarget(at: [-1, 200], viewport: size, floor: ground) == nil)
        #expect(low.zoomTarget(at: cursor, viewport: .zero, floor: ground) == nil)
    }

    @Test func shallowZoomRaysKeepTheirGroundAnchorAcrossDistanceChanges() throws {
        let ground = GroundSurface(Array(repeating: Float(0), count: Land.count))
        let size = V2(1440, 900)
        // At the minimum tilt, the old ray march lost the outer cursor at
        // 300 m and the centre at 804 m, even on perfectly flat terrain.
        for range: Float in [299, 300, 803, 804, 1000] {
            let camera = Camera(focus: .zero, yaw: 0, pitch: Camera.orbitPitch.lowerBound, range: range)
            for cursor: V2 in [[720, 450], [1380, 450]] {
                let anchor = try #require(camera.zoomTarget(at: cursor, viewport: size, floor: ground))
                let observed = try #require(Projection(camera: camera, size: size).point(anchor))
                #expect(abs(anchor.y) < 0.001)
                #expect(distance(observed, cursor) < 0.01)
            }
            #expect(camera.zoomTarget(at: [720, 390], viewport: size, floor: ground) == nil)
        }
    }

    @Test func zoomAtGroundClearanceKeepsTheCursorFixedAndCanReverse() throws {
        let ground = GroundSurface(Array(repeating: Float(0), count: Land.count))
        let size = V2(1440, 900), cursor = V2(1380, 854)
        var camera = Camera(focus: .zero, yaw: 0, pitch: Camera.orbitPitch.lowerBound, range: 280)
        let anchor = try #require(camera.zoomTarget(at: cursor, viewport: size, floor: ground))
        for _ in 0..<180 {
            let previous = camera.range
            camera.dolly(-0.024, anchor: anchor, floor: ground)
            let observed = try #require(Projection(camera: camera, size: size).point(anchor))
            #expect(distance(observed, cursor) < 0.1)
            #expect(camera.eye.y >= 1.35 - 0.001)
            #expect(camera.range <= previous && camera.range >= Camera.mapMinimum)
        }
        #expect(abs(camera.eye.y - 1.35) < 0.05)
        let closest = camera.range
        camera.dolly(0.12, anchor: anchor, floor: ground)
        let observed = try #require(Projection(camera: camera, size: size).point(anchor))
        #expect(camera.range > closest && camera.eye.y > 1.35)
        #expect(distance(observed, cursor) < 0.1)
    }

    @Test func glideClearsAnInterveningHillAndArrivesAtTheRequestedPose() {
        let hill = GroundSurface((0..<Land.count).map { i -> Float in
            max(0, 18 - 0.8 * distance(Land.point(i), [-38, 92]))
        })
        let start = Camera(focus: .zero, yaw: 0, pitch: 0.1, range: 100)
        var end = start
        end.turn(yaw: .pi / 4, pitch: 0)
        for fps: Float in [30, 60, 120] {
            var glide = CameraGlide(from: start, to: end)
            for _ in 0..<240 {
                let pose = glide.advance(1 / fps, floor: hill)
                #expect(pose == glide.current)
                #expect(pose.eye.y - hill.height(pose.eye.plane) >= 1.35 - 0.001)
                if glide.finished { break }
            }
            #expect(glide.finished && glide.current == end)
        }
    }

    @Test func nearBorderProjectionIsIndependentOfMapOrigin() throws {
        let size = V2(2160, 1280)
        let local = Camera(focus: .zero, yaw: 0.77, pitch: 0.22, range: 0, mode: .walk)
        var remote = local
        remote.focus = [16000, 26, -15900]
        let a = Projection(camera: local, size: size), b = Projection(camera: remote, size: size)
        let dot = V3(1.125, -0.375, -1.5)
        let p = try #require(a.point(dot))
        let q = try #require(b.point(dot + remote.focus))
        #expect(distance(p, q) < 0.0001)
        #expect(a.mixParameter(dot, dot * 2, 0.3) == b.mixParameter(dot + remote.focus, dot * 2 + remote.focus, 0.3))
    }

    @Test func onePointDragUsesWindowAndLens() throws {
        for h: Float in [600, 960, 1800] {
            let size = V2(h * 1.5, h)
            for range: Float in [8, 100, 4000] {
                for lens: Float in [24, 47, 88] {
                    var c = Camera(focus: .zero, yaw: 0.55, pitch: 0.7, range: range, fov: lens)
                    c.panViewport([1, 1], height: h)
                    let after = try #require(Projection(camera: c, size: size).point(.zero))
                    #expect(distance(after, size / 2 + V2(1, 1)) < 0.01)
                }
            }
        }
    }

    @Test func angularAndZoomControlsAgreeAtDifferentRefreshRates() {
        var reference: V3?
        for fps in [30, 60, 90, 120, 144] {
            var input = CameraInput()
            let tick = 1 / Float(fps)
            var accumulated = V3.zero
            for _ in 0..<fps {
                accumulated += input.aim([124, 126, 24], seconds: tick, rate: 1.2, zoom: 1.45)
            }
            #expect(accumulated.x > 1 && accumulated.y < -1 && accumulated.z < -1)
            if let reference { #expect(distance(reference, accumulated) < 0.00002) }
            reference = accumulated
            let stop = input.aim([], seconds: tick, rate: 1.2, zoom: 1.45)
            #expect(stop == .zero && !input.moving)
            let reverse = input.aim([123, 125, 27], seconds: tick, rate: 1.2, zoom: 1.45)
            #expect(reverse.x < 0 && reverse.y > 0 && reverse.z > 0)
        }
    }

    @Test func inputBurstsAndStallsNeverCauseASingleFrameJump() {
        var clock = CameraCadence()
        #expect(clock.next(at: 0) == 0)
        #expect(clock.next(at: 1) == 0)
        #expect(abs(clock.next(at: 1 + 1.0 / 60) - 1.0 / 60) < 0.00001)
        for fps: Float in [30, 60, 120] {
            var queue = CameraGestures(pan: [-578, 260], look: [180, -40], zoom: -1.7)
            var sum = CameraGestures()
            for _ in 0..<200 {
                let part = queue.take(seconds: 1 / fps, smoothing: 0.024)
                #expect(length(part.pan) < 96.01 && length(part.look) < 20.01 && abs(part.zoom) < 0.096)
                sum.pan += part.pan
                sum.look += part.look
                sum.zoom += part.zoom
            }
            #expect(!queue.pending)
            #expect(distance(sum.pan, [-578, 260]) < 0.001)
            #expect(distance(sum.look, [180, -40]) < 0.001)
            #expect(abs(sum.zoom + 1.7) < 0.0001)
        }
    }

    @Test func safeOrbitLimitsAndShortestPathAcrossNorth() {
        var from = Camera(yaw: 359 * .pi / 180, pitch: .pi / 2, range: 3200)
        var to = from
        to.turn(yaw: .pi / 2, pitch: 1)
        #expect(!to.canReproject(from: from, aspect: 1.6))
        to.yaw = .pi / 180
        to.range = 8
        var move = CameraGlide(from: from, to: to)
        var previous = from
        for _ in 0..<180 {
            let pose = move.advance(1.0 / 120)
            #expect(min(pose.heading, 360 - pose.heading) < 1.01)
            #expect(pose.valid && pose.range <= previous.range && pose.range >= 8)
            previous = pose
        }
        #expect(move.finished && move.current == to)
        from.turn(yaw: .pi, pitch: -9)
        #expect(abs(from.tilt - 5) < 0.001)
        from.dolly(-10)
        #expect(from.range == 8)
        from.dolly(11)
        #expect(from.range == 25_000)
        from.range = 2.2
        from.dolly(0.01)
        #expect(from.range > 2.2 && from.range < 2.23)
        from.focus = [80_000, 50_000, -80_000]
        from.constrainPosition()
        #expect(from.valid && abs(from.focus.x) == WorldScale.half)
    }

    @Test func tourStopsWithoutRewindingOrLosingPerspective() {
        let plan = Plan(roads: [Road(id: 1, path: [[-100, 1, 0], [0, 1, 0], [100, 1, 0]],
                                     section: .preset(.avenue))], nextID: 2)
        let land = flatLab()
        var rig = CameraRig(camera: Camera(focus: [75, 1, 2]))
        rig.set(.ride, plan: plan, land: land)
        #expect(abs(rig.camera.focus.x - 75) < 0.1)
        rig.update(1.65, plan: plan, floor: land.bed)
        let end = rig.camera
        rig.update(0.04, plan: plan, floor: land.bed)
        #expect(rig.camera.mode == .free)
        #expect(distance(rig.camera.eye, end.eye) < 0.3)
        let start = Camera(), last = Camera(focus: [121, 22, 63], yaw: 1.8, pitch: 1.12, range: 92)
        rig.marks = [start, last]
        rig.secondsPerView = 2
        rig.playOnce = true
        rig.set(.rail, plan: plan, land: land)
        rig.update(1, plan: plan, floor: land.bed)
        var takeover = rig.camera
        takeover.takeControl()
        #expect(takeover.mode == .orbit && takeover.eye == rig.camera.eye)
        rig.update(1.01, plan: plan, floor: land.bed)
        #expect(rig.camera == last)
    }

    @Test func tuningSurvivesNewBindingsAndDetectsInvalidSaves() throws {
        let data = Data(#"{"angularSpeed":63,"walkSpeed":40,"custom":{"moveForward":{"code":7,"shifted":false}},"unbound":[],"reversedLook":true}"#.utf8)
        var bindings = try JSONDecoder().decode(KeyBindings.self, from: data)
        bindings.preserveAssignments()
        #expect(bindings.valid && bindings[.overhead] == nil && bindings[.moveForward] == KeyStroke(7))
        #expect(bindings.camera == CameraTuning())
        #expect(bindings.action(KeyStroke(69)) == .zoomIn && bindings.action(KeyStroke(78)) == .zoomOut)
        bindings.camera.zoom = 155
        bindings.camera.dampening = 0
        bindings.camera.cursorZoom = false
        let bytes = try JSONEncoder().encode(bindings)
        #expect(try JSONDecoder().decode(KeyBindings.self, from: bytes) == bindings)
        bindings.camera.flight = 500
        #expect(!bindings.valid)
        var rig = CameraRig(marks: [Camera()])
        let legacy = try JSONDecoder().decode(CameraRig.self, from: JSONEncoder().encode(rig))
        #expect(legacy.validArchive && legacy.secondsPerView == nil && legacy.viewNames == nil)
        rig.viewNames = []
        #expect(!rig.validArchive)
        rig.viewNames = ["invalid\nname"]
        #expect(!rig.validArchive)
        rig.viewNames = ["河谷"]
        rig.secondsPerView = 1
        #expect(!rig.validArchive)
    }
}
