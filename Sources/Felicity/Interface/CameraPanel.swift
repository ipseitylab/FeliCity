import SwiftUI

struct CameraTabs: View {
    @ObservedObject var s: Studio
    private static let labels = ["camAnglesTab", "camViewsTab", "camStudioTab", "camTuneTab"]
    private static let icons = ["safari", "bookmark", "camera.aperture", "slider.horizontal.3"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.labels.indices, id: \.self) { i in
                Button { s.cameraPage = i } label: {
                    VStack(spacing: 4) {
                        Image(systemName: Self.icons[i]).font(.system(size: 14, weight: .semibold))
                        Text(s.text(Self.labels[i])).instrument(11, weight: .semibold)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity, minHeight: 43)
                }.buttonStyle(TouchPoint(on: i == s.cameraPage, hue: s.activity.tint, radius: 10))
            }
        }
    }
}

struct CameraPanel: View {
    @ObservedObject var s: Studio
    private var h: HUD { HUD(s: s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch s.cameraPage {
            case 1: ViewList(s: s)
            case 2: studio
            case 3:
                HStack {
                    h.title("camFlow", "slider.horizontal.3")
                    h.icon("keySettings", "keyboard") { s.settingsTab = 3; s.presentMenu(.settings) }
                }
                CameraPreferences(s: s)
                CameraLegend(s: s)
            default:
                controls
                CameraAngles(s: s)
                HStack(spacing: 5) {
                    h.chip("camHome", false) { s.runKey(.returnView) }.help(s.bindings.label(.returnView))
                    h.chip("saveView", false) { s.bookmark() }.help(s.bindings.label(.viewPin))
                    h.chip("camTakeShot", false) { s.savePanel(photo: true) }.help(s.bindings.label(.takeShot))
                }
                CameraLegend(s: s)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 5) {
            h.chip("orbit", s.cameraMode == .orbit) {
                if s.cameraMode != .orbit {
                    s.stopTour()
                    if s.eyeLevelActive { s.restoreAerial() }
                }
            }
            h.chip("free", s.cameraMode == .free) { s.toggleEyeLevel(.free) }.help(s.bindings.label(.freeFly))
            h.chip("keyFirstPerson", s.cameraMode == .walk) { s.toggleEyeLevel(.walk) }.help(s.bindings.label(.firstPerson))
            h.chip(s.cameraMode == .ride ? "camStop" : "ride", s.cameraMode == .ride) {
                if s.cameraMode == .ride { s.stopTour() } else { s.camera(.ride) }
            }
        }
    }

    @ViewBuilder private var studio: some View {
        h.feature("showInPhoto", $s.includeControls)
        h.chip("photo", true) { s.savePanel(photo: true) }
        h.feature("solarClock", h.municipal(\.environment.solarClock))
        if s.city.town.environment.solarClock {
            h.slider("latitude", h.municipal(\.environment.latitude), -67...67, 1, "°")
        } else {
            h.slider("sun", Binding(get: { s.sun * 180 / .pi }, set: { s.sun = $0 * .pi / 180 }), 0...180, 1, "°")
        }
        h.renderControl
        h.visualStudio
        h.feature("sound", Binding(get: { s.sound }, set: { s.setSound($0) }))
        if s.sound { h.slider("volume", $s.volume, 0...1, 0.05, "") }
        h.radioControls
    }
}

/// Only this section of the HUD needs to observe each presented pose.
private struct CameraAngles: View {
    @ObservedObject var s: Studio
    @ObservedObject var projection: MapProjection
    init(s: Studio) { self.s = s; projection = s.projection }
    private var h: HUD { HUD(s: s) }
    private var camera: Camera { s.viewRig.camera }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if s.cameraMode == .ride || s.cameraMode == .rail {
                h.chip("camStop", true) { s.stopTour() }
                Text(s.text("camGuided")).font(.caption).foregroundStyle(dim)
            }
            HStack(spacing: 13) {
                CameraCompass(heading: camera.heading) { s.setViewAngle(heading: $0) }
                    .accessibilityLabel(s.text("camHeading")).help(s.text("camDial"))
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        step(.stepLeft, "arrow.uturn.backward")
                        command("keyNorthUp", .northUp)
                        step(.stepRight, "arrow.uturn.forward")
                    }
                    HStack(spacing: 5) {
                        command("camPlan", .overhead, camera.tilt > 88.9)
                        command(camera.mode == .orbit ? "camLevel" : "camEyeLevel", .levelView)
                    }
                }
            }.padding(9).recess()
            h.slider("camHeading", Binding(get: { camera.heading }, set: { s.setViewAngle(heading: $0) }),
                     0...359, 1, "°").help(s.text("camHeadingHint"))
            h.slider("camIncline", Binding(get: { camera.tilt }, set: { s.setViewAngle(tilt: $0) }),
                     camera.mode == .orbit ? 5...90 : -89...89, 1, "°").help(s.text("camTiltHint"))
            distanceControl
            h.slider("lens", Binding(get: { camera.fov }, set: { s.setViewAngle(lens: $0) }), 24...88, 1, "°")
        }
    }

    private var distanceControl: some View {
        VStack(spacing: 3) {
            if camera.mode == .free {
                h.slider("camHeight", Binding(get: { camera.eye.y }, set: { s.setViewAngle(altitude: $0) }),
                         -80...2999, 1).help(s.text("camAltitudeHint"))
            } else if camera.mode == .orbit {
                h.row("camRange", camera.range < 1000 ? h.value(camera.range, 1) + " m" :
                        h.value(camera.range / 1000, 2) + " km")
            }
            HStack(spacing: 8) {
                h.icon("keyZoomOut", "minus") { s.stepZoom(0.2) }
                if camera.mode == .orbit {
                    let minimum = s.watch == nil ? Camera.mapMinimum : Camera.trackedMinimum
                    StepSlider(value: Binding(get: { -log(max(camera.range, 0.1)) },
                                              set: { s.setViewAngle(distance: exp(-$0)) }),
                               bounds: (-log(Camera.maximumDistance))...(-log(minimum)), step: 0.002)
                        .accessibilityLabel(s.text("camRange"))
                        .accessibilityValue(h.value(camera.range, 1) + " m")
                } else {
                    h.row("camZoom", s.bindings.label(.zoomOut) + " / " + s.bindings.label(.zoomIn))
                }
                h.icon("keyZoomIn", "plus") { s.stepZoom(-0.2) }
                step(.resetZoom, "arrow.counterclockwise")
            }.help(s.text("camZoomHintKeys"))
        }
    }
    private func step(_ key: GameKey, _ icon: String) -> some View {
        h.icon(key.title, icon) { s.adjustCamera(key) }
            .help(s.text(key.title) + "  " + s.bindings.label(key))
    }
    private func command(_ title: String, _ key: GameKey, _ on: Bool = false) -> some View {
        h.chip(title, on) { s.adjustCamera(key) }
            .help(s.text(key.title) + "  " + s.bindings.label(key))
    }
}

private struct CameraCompass: View {
    let heading: Float
    let turn: (Float) -> Void
    private let radius: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(.black.opacity(0.21))
            Circle().stroke(.white.opacity(0.16))
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(i == 0 ? StudioPalette.amber : .white.opacity(i.isMultiple(of: 6) ? 0.85 : 0.25))
                    .frame(width: i.isMultiple(of: 6) ? 2 : 1, height: i.isMultiple(of: 6) ? 6 : 3)
                    .offset(y: 4 - radius).rotationEffect(.degrees(Double(i) * 15))
            }
            Text("N").instrument(10, weight: .bold).foregroundStyle(StudioPalette.amber).offset(y: -24)
            Image(systemName: "location.north.fill").font(.system(size: 19)).foregroundStyle(accent)
                .rotationEffect(.degrees(Double(heading)))
            Circle().fill(accent).frame(width: 8, height: 8).offset(y: -radius)
                .rotationEffect(.degrees(Double(heading)))
        }.frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                let x = event.location.x - radius, y = radius - event.location.y
                if x * x + y * y > 64 { turn(Float(atan2(x, y)) * 180 / .pi) }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityValue("\(Int(heading.rounded()) % 360)°")
            .accessibilityAdjustableAction { direction in turn(heading + (direction == .increment ? 1 : -1)) }
    }
}
