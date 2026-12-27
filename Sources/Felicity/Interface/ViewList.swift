import SwiftUI

struct ViewList: View {
    @ObservedObject var s: Studio
    @State private var editing: Int?
    @State private var name = ""
    @State private var confirmation: Choice?
    @FocusState private var typing: Bool
    private var h: HUD { HUD(s: s) }

    private enum Choice: Equatable {
        case clear
        case replace(Int)
        case remove(Int)
    }

    private var duration: Binding<Int> {
        Binding(get: { s.viewRig.secondsPerView ?? 6 }, set: { value in
            s.viewRig.secondsPerView = clamp(value, 2, 30)
            s.dirty = true
            s.version &+= 1
        })
    }
    private var loop: Binding<Bool> {
        Binding(get: { s.viewRig.playOnce != true }, set: { value in
            s.viewRig.playOnce = !value
            s.dirty = true
            s.version &+= 1
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                h.title("railcam", "point.topleft.down.to.point.bottomright.curvepath")
                Text("\(s.marks.count) / 16").instrument(12).foregroundStyle(dim)
            }
            if s.marks.count < 2 {
                Text(s.text("camSavedHint")).font(.caption).foregroundStyle(dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                h.intSlider("camDuration", duration, 2...30, 1, " s")
                h.feature("camRepeat", loop)
            }
            HStack {
                h.chip("saveView", s.marks.count < 2) { s.bookmark() }
                    .disabled(s.marks.count >= 16).help(s.bindings.label(.viewPin))
                if s.cameraMode == .rail {
                    h.chip("camStop", true) { s.stopTour() }
                } else {
                    h.chip("camPlay", s.marks.count >= 2) { s.camera(.rail) }
                        .disabled(s.marks.count < 2)
                }
            }
            ForEach(Array(s.marks.enumerated()), id: \.offset) { index, pose in
                item(index, pose)
            }
            if !s.marks.isEmpty {
                if confirmation == .clear {
                    confirm("camConfirmClear", "clearViews") { s.clearMarks() }
                } else {
                    h.chip("clearViews", false) { editing = nil; confirmation = .clear }
                }
            }
        }.onChange(of: s.marks.count) { _, _ in editing = nil; confirmation = nil }
    }

    private func item(_ index: Int, _ pose: Camera) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Button { s.restore(index) } label: {
                    HStack {
                        Image(systemName: "bookmark.fill").foregroundStyle(accent)
                        Text(s.viewLabel(index)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(h.value(pose.eye.y, 0) + " m").monospacedDigit().foregroundStyle(dim)
                    }.frame(minHeight: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).help(s.viewLabel(index))
                h.icon("camRename", editing == index ? "chevron.up" : "ellipsis") {
                    confirmation = nil
                    if editing == index { editing = nil; return }
                    editing = index
                    name = s.viewRig.viewNames?[index] ?? ""
                }
            }.instrument(12, weight: .semibold)
            if editing == index {
                HStack {
                    TextField(s.text("camRename"), text: $name).textFieldStyle(.roundedBorder)
                        .focused($typing).onSubmit { save(index) }
                        .onExitCommand { editing = nil; confirmation = nil }
                    h.icon("camChangeName", "checkmark") { save(index) }
                }
                HStack {
                    h.icon("camEarlier", "arrow.up") { move(index, by: -1) }.disabled(index == 0)
                    h.icon("camLater", "arrow.down") { move(index, by: 1) }.disabled(index == s.marks.count - 1)
                    Spacer()
                    h.icon("camReplace", "arrow.triangle.2.circlepath.camera") { confirmation = .replace(index) }
                    h.icon("camRemove", "trash") { confirmation = .remove(index) }
                }
                if confirmation == .replace(index) {
                    confirm("camConfirmReplace", "camReplace") { s.replaceView(index) }
                } else if confirmation == .remove(index) {
                    confirm("camConfirmRemove", "camRemove") { s.editView(index, moveBy: nil) }
                }
            }
        }.padding(8).recess(11, selected: editing == index)
    }

    private func move(_ index: Int, by step: Int) {
        s.editView(index, moveBy: step)
        confirmation = nil
        editing = index + step
    }

    private func save(_ index: Int) {
        s.labelView(index, name)
        typing = false
        editing = nil
        confirmation = nil
    }

    private func confirm(_ title: String, _ action: String, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(s.text(title)).font(.callout).foregroundStyle(StudioPalette.amber)
            HStack {
                h.chip("cancel", false) { confirmation = nil }
                h.chip(action, false) { perform(); confirmation = nil }
            }
        }
    }
}
