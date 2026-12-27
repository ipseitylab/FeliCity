import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@MainActor @Suite(.serialized)
struct CameraSessionTests {
    private func studio() throws -> Studio {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(StopContinuityTests().bus())
        s.inspectMap()
        return s
    }
    private func settle(_ s: Studio) {
        for frame in 0..<110 { s.navigate(1.0 / 60, now: Double(frame) / 60) }
    }

    @Test func locatingVenuesAndHarborsEndsOldMotionButKeepsDrafts() throws {
        let s = try studio()
        let venue = BuildingAsset(.office, .local).makeLot(at: [120, 60], road: 0)
        s.changeTool(.road)
        s.anchors = [[-36, 42]]
        let epoch = s.modelEpoch, dirty = s.dirty
        for port in [false, true] {
            s.camera(.walk)
            s.setViewAngle(lens: 62)
            s.queuePointerZoom(-0.095, point: [560, 380], viewport: [980, 600], wheel: true)
            s.orbitByMouse(dx: 12, dy: 0)
            try #require(s.gestures.pending)
            if port { s.harborFocus(venue.center) } else { s.focusVenue(venue) }
            let target = s.viewRig.camera
            #expect(target.focus.plane == venue.center && target.mode == .orbit && s.cameraMode == .orbit)
            #expect(s.aerialReturn == nil && s.fov == 62 && target.fov == 62)
            #expect(!s.gestures.pending && s.cameraControls.anchor == nil)
            s.movePointerCamera(1 / 60)
            settle(s)
            #expect(s.viewRig.camera == target && s.anchors == [[-36, 42]])
            #expect(s.modelEpoch == epoch && s.dirty == dirty)
        }
    }

    @Test func tappingAnArrowDuringPanDoesNotAccelerateTheHeldKey() throws {
        let s = try studio()
        s.pressed = [2]
        for i in 0..<120 { s.navigate(1.0 / 120, now: Double(i) / 120) }
        let start = s.viewRig.camera
        s.navigate(1.0 / 120, now: 1)
        let before = s.viewRig.camera
        s.cameraControls.taps = [124]
        s.navigate(1.0 / 120, now: 1 + 1.0 / 120)
        let after = s.viewRig.camera
        #expect(after.yaw != before.yaw)
        #expect(abs(distance(after.focus, before.focus) - distance(before.focus, start.focus)) < 0.001)
    }

    @Test func movingOverTheMapSkipsDraftUpdatesButClickStillPicks() throws {
        let s = try studio()
        let screen = V2(520, 330), size = V2(1040, 660)
        let revision = s.draftID
        s.pointer(screen, size: size, cameraMoved: true)
        #expect(s.cursorScreen == screen && s.dimensions == size)
        #expect(s.draftID == revision && s.draft.cursor == nil)
        s.pointer(screen, size: size)
        #expect(s.draftID != revision && s.draft.cursor != nil)
    }

    @Test func cameraCommandsPreserveTheMapAndPendingConstruction() throws {
        let s = try studio()
        s.changeTool(.road)
        s.anchors = [[20, 8]]
        let epoch = s.modelEpoch, dirty = s.dirty
        s.setViewAngle(heading: 355, tilt: 40, distance: 950, lens: 60)
        s.runKey(.stepRight)
        s.runKey(.stepRight)
        settle(s)
        #expect(abs(s.viewRig.camera.heading - 85) < 0.001)
        s.runKey(.overhead)
        settle(s)
        #expect(abs(s.viewRig.camera.tilt - 90) < 0.001)
        s.runKey(.northUp)
        settle(s)
        s.runKey(.overhead)
        settle(s)
        #expect(s.viewRig.camera.heading == 0 && abs(s.viewRig.camera.tilt - 40) < 0.001)
        s.runKey(.levelView)
        s.runKey(.resetZoom)
        settle(s)
        #expect(s.viewRig.camera.range == 550 && s.fov == 47 && abs(s.viewRig.camera.tilt - 45) < 0.001)
        s.runKey(.stepLeft)
        s.orbitByMouse(dx: 3, dy: 4)
        s.movePointerCamera(1.0 / 60)
        #expect(s.cameraControls.glide == nil)
        s.stopMoving()
        let last = s.viewRig.camera
        settle(s)
        #expect(s.viewRig.camera == last && !s.gestures.pending)
        s.toggleEyeLevel(.free)
        s.setViewAngle(heading: -90, tilt: -95, lens: 10, altitude: 650)
        #expect(abs(s.viewRig.camera.tilt + 89) < 0.001 && s.viewRig.camera.eye.y == 650)
        #expect(s.fov == 24 && abs(s.viewRig.camera.heading - 270) < 0.001)
        s.back()
        #expect(s.viewRig.camera == last && s.anchors == [[20, 8]])
        #expect(s.modelEpoch == epoch && s.dirty == dirty)
    }

    @Test func pointerZoomSettingsReverseAndClearResidualMotion() throws {
        let s = try studio()
        let point = V2(540, 411), viewport = V2(980, 600)
        s.queuePointerZoom(-0.6, point: point, viewport: viewport, wheel: true)
        try #require(s.cameraControls.anchor != nil)
        s.queuePointerZoom(0.1, point: point, viewport: viewport, wheel: true)
        #expect(abs(s.gestures.zoom - 0.1) < 0.0001)
        s.stopMoving()
        s.bindings.camera.cursorZoom = false
        s.bindings.camera.reverseWheel = true
        let before = s.viewRig.camera
        s.queuePointerZoom(0.1, point: point, viewport: viewport, wheel: true)
        #expect(s.cameraControls.anchor == nil)
        for _ in 0..<80 { s.movePointerCamera(1.0 / 120) }
        #expect(s.viewRig.camera.focus == before.focus && s.viewRig.camera.range < before.range)
        s.queuePointerZoom(0.1, point: point, viewport: viewport, wheel: false)
        for _ in 0..<80 { s.movePointerCamera(1.0 / 120) }
        #expect(abs(s.viewRig.camera.range - before.range) < 0.01)
        #expect(!s.gestures.pending && s.cameraControls.pointer == nil)
    }

    @Test func pinchIgnoresSmallPointerWobbleAndRetargetsWithoutOldMotion() throws {
        let s = try studio()
        let point = V2(440, 310), viewport = V2(980, 600)
        s.queuePointerZoom(-0.02, point: point, viewport: viewport, wheel: false)
        let anchor = try #require(s.cameraControls.anchor)
        for i in 0..<30 {
            s.queuePointerZoom(-0.01, point: point + V2(i.isMultiple(of: 2) ? -7 : 7, 4),
                               viewport: viewport, wheel: false)
            s.movePointerCamera(1 / 120)
            #expect(s.cameraControls.anchor == anchor)
            let p = try #require(Projection(camera: s.viewRig.camera, size: viewport).point(anchor))
            #expect(distance(p, point) < 0.05)
        }
        let next = point + V2(80, -20)
        s.queuePointerZoom(-0.01, point: next, viewport: viewport, wheel: false)
        #expect(s.cameraControls.pointer == next && s.cameraControls.anchor != anchor)
        #expect(abs(s.gestures.zoom + 0.01) < 0.00001)
    }

    @Test func overlappingOrbitReprojectsThePinchAndJumpCancelsIt() throws {
        let s = try studio()
        let point = V2(560, 380), viewport = V2(980, 600)
        s.queuePointerZoom(-0.095, point: point, viewport: viewport, wheel: true)
        let original = try #require(s.cameraControls.anchor)
        s.orbitByMouse(dx: 6, dy: -3)
        s.movePointerCamera(1 / 60)
        let current = try #require(s.cameraControls.anchor)
        let p = try #require(Projection(camera: s.viewRig.camera, size: viewport).point(current))
        #expect(current != original && distance(p, point) < 0.05)
        s.jumpTo([200, 80])
        let arrived = s.viewRig.camera
        for _ in 0..<12 { s.movePointerCamera(1 / 60) }
        #expect(s.viewRig.camera == arrived && !s.gestures.pending && s.cameraControls.anchor == nil)
    }

    @Test func oneTrackpadGestureKeepsItsAnchorAcrossCoalescedDraws() throws {
        let s = try studio()
        let point = V2(440, 310), viewport = V2(980, 600)
        let start = s.viewRig.camera.range
        s.cameraControls.holdingZoom = true
        for i in 0..<40 {
            s.queuePointerZoom(-0.012, point: point + V2(2 * Float(i), 0),
                               viewport: viewport, wheel: true, precise: true)
            if i % 4 == 3 {
                s.movePointerCamera(1 / 30)
                #expect(s.cameraControls.pointer == point && !s.gestures.pending)
                let ratio = s.viewRig.camera.range / start
                #expect(abs(log(ratio) + 0.012 * Float(i + 1)) < 0.00001)
            }
        }
        s.cameraControls.releaseAnchor()
        let stopped = s.viewRig.camera
        s.movePointerCamera(1 / 30)
        #expect(s.viewRig.camera == stopped)
    }

    @Test func movingTranslatedPresetViewsKeepsTheCitySavable() throws {
        let s = try studio()
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = base.appendingPathExtension("fel")
        defer {
            try? FileManager.default.removeItem(at: base)
            try? FileManager.default.removeItem(at: file)
        }
        let label = "Route\n" + String(repeating: "👩🏽‍🚒", count: 40)
        let pack: [String: Any] = [
            "version": 1, "id": "creator.views", "locale": "en", "namespace": "world", "direction": "ltr",
            "messages": ["world.practiceplan": ["pattern": label, "args": [String: String]()]]
        ]
        try JSONSerialization.data(withJSONObject: pack).write(to: base)
        s.words = try s.words.replacingOverlay(at: base)
        s.clearMarks()
        s.bookmark()
        s.bookmark()
        s.example = .junction
        s.retainsExampleViews = true
        s.labelView(1, "My view")
        s.editView(0, moveBy: 1)
        let names = try #require(s.viewRig.viewNames)
        #expect(names[0] == "My view" && names[1].hasPrefix("Route 👩🏽‍🚒"))
        #expect(s.viewRig.validArchive && names[1].utf8.count <= 192)
        try WorldFile.write(s.city, to: file)
        #expect(try WorldFile.read(file).rig.viewNames == names)
    }

    @Test func bookmarkOrderingNamingTourAndArchive() throws {
        let s = try studio()
        s.clearMarks()
        s.bookmark()
        let first = s.viewRig.camera
        s.labelView(0, "  滨河\n码头  ")
        s.setViewAngle(heading: 123, tilt: 22, distance: 95)
        let second = s.viewRig.camera
        s.bookmark()
        s.labelView(1, "Central")
        s.editView(1, moveBy: -1)
        #expect(s.marks == [second, first] && s.viewRig.viewNames == ["Central", "滨河 码头"])
        s.camera(.rail)
        s.navigate(0.04, now: 5)
        #expect(s.cameraMode == .rail)
        let before = s.viewRig.camera.eye
        s.back()
        #expect(s.cameraMode == .orbit && s.viewRig.camera.eye == before)
        s.restore(1)
        s.replaceView(0)
        #expect(s.marks == [first, first])
        s.editView(0, moveBy: nil)
        #expect(s.viewRig.viewNames == ["滨河 码头"] && s.viewLabel(0).contains("滨河"))
        s.viewRig.secondsPerView = 8
        s.viewRig.playOnce = true
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: url) }
        try WorldFile.write(s.city, to: url)
        let reopened = try WorldFile.read(url)
        #expect(reopened.rig == s.viewRig)
        for _ in 0..<17 { s.bookmark() }
        #expect(s.marks.count == 16 && s.message == "camViewLimit" && s.viewRig.validArchive)
        s.clearMarks()
        #expect(s.viewRig.marks.isEmpty && s.viewRig.viewNames == nil && s.viewRig.validArchive)
    }
}
