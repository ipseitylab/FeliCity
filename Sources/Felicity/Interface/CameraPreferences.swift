import SwiftUI

/// Same bindings in the live camera inspector and the keyboard preferences.
struct CameraPreferences: View {
    @ObservedObject var s: Studio

    private func reset() {
        var keys = s.bindings
        let defaults = KeyBindings()
        keys.angularSpeed = defaults.angularSpeed
        keys.walkSpeed = defaults.walkSpeed
        keys.reversedLook = defaults.reversedLook
        keys.camera = CameraTuning()
        s.stopMoving()
        s.bindings = keys
    }

    var body: some View {
        let h = HUD(s: s)
        VStack(alignment: .leading, spacing: 12) {
            h.intSlider("camSpeed", $s.bindings.camera.movement, 25...250, 5)
            h.intSlider("keySensitivity", $s.bindings.angularSpeed, 20...160, 2, "°/s")
            h.intSlider("camDragSpeed", $s.bindings.camera.rotation, 25...250, 5)
            h.intSlider("camZoomSpeed", $s.bindings.camera.zoom, 25...250, 5)
            h.intSlider("camDamping", $s.bindings.camera.dampening, 0...80, 2, " ms")
            h.intSlider("camFlight", $s.bindings.camera.flight, 5...160, 1, " m/s")
            h.slider("keyStride", Binding(get: { Float(s.bindings.walkSpeed) / 10 },
                set: { s.bindings.walkSpeed = Int(($0 * 10).rounded()) }), 1...8, 0.1, " m/s")
            h.feature("camCursorZoom", $s.bindings.camera.cursorZoom)
            h.feature("camReverseWheel", $s.bindings.camera.reverseWheel)
            h.feature("keyReverseLook", $s.bindings.reversedLook)
            h.chip("camResetTuning", false, reset)
        }
    }
}

struct CameraLegend: View {
    @ObservedObject var s: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            shortcuts("menuMove", [.moveForward, .moveLeft, .moveBack, .moveRight])
            shortcuts("keyLook", [.turnLeft, .lookUp, .lookDown, .turnRight])
            shortcuts("camHeight", [.descend, .ascend])
            shortcuts("camZoom", [.zoomOut, .zoomIn, .resetZoom])
            Divider()
            Text(s.text("camPrecision"))
            Text(s.text("camTapHint"))
            Text(s.text("camDragHint"))
        }.font(.system(size: 12)).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
    }

    private func shortcuts(_ key: String, _ actions: [GameKey]) -> some View {
        HStack {
            Text(s.text(key))
            Spacer()
            ForEach(actions, id: \.self) { action in
                Text(s.bindings.label(action)).font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 22, minHeight: 20)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .help(s.text(action.title))
            }
        }
    }
}
