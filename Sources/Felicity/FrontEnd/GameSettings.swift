import SwiftUI
import AppKit

struct GameSettings: View {
    @ObservedObject var s: Studio
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func t(_ key: String) -> String { s.text(key) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker(t("menuSettings"), selection: $s.settingsTab) {
                Text(t("menuGeneral")).tag(0)
                Text(t("menuDisplay")).tag(1)
                Text(t("menuAudio")).tag(2)
                Text(t("keySettings")).tag(3)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch s.settingsTab {
                    case 1: display
                    case 2: audio
                    case 3: KeyboardSettings(s:s)
                    default: general
                    }
                }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button(t(s.settingsTab==3 ? "keyReset":"menuDefaults")) {
                    if s.settingsTab==3 {s.listen(for:nil);s.bindings=KeyBindings()}
                    else {
                        s.words.overlay = nil
                        var defaults=GamePreferences()
                        defaults.controls=s.bindings
                        s.apply(defaults)
                    }
                }
                Spacer()
                Button(t("menuDone")) {
                    if s.hasSession { s.leaveMenu() } else { s.presentMenu() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(s.listeningKey != nil)
            }.controlSize(.large)
        }.toggleStyle(.switch)
    }

    private var general: some View {
        Group {
            setting("menuLanguage", "globe") {
                Picker(t("menuLanguage"), selection: Binding(get: { s.chinese }, set: { value in
                    if s.chinese != value { s.switchLanguage() }
                })) {
                    Text("简体中文").tag(true)
                    Text("English").tag(false)
                }.labelsHidden().frame(width: 177)
            }
            LanguagePanel(s: s)
            Divider()
            setting("menuAutosave", "clock.arrow.circlepath") {
                Picker(t("menuAutosave"), selection: $s.autosaveMinutes) {
                    ForEach(GamePreferences.intervals, id: \.self) { minutes in
                        if minutes == 0 { Text(t("menuOff")).tag(0) }
                        else { Text("\(minutes) " + t("minutes")).tag(minutes) }
                    }
                }.labelsHidden().frame(width: 177)
            }
            setting("guides", "scope") { toggle("guides", $s.guides) }
            setting("showInPhoto", "camera") { toggle("showInPhoto", $s.includeControls) }
            OriginPanel(s:s)
        }
    }

    private var display: some View {
        Group {
            Label(s.renderer.device.name, systemImage: "cpu").foregroundStyle(.secondary)
            setting("upscale", "viewfinder") {
                Picker(t("upscale"), selection: $s.scaler) {
                    ForEach(Upscale.allCases, id: \.self) { value in Text(t(value.rawValue)).tag(value) }
                }.labelsHidden().frame(width: 200)
            }
            setting("menuFrameRate", "speedometer") {
                Picker(t("menuFrameRate"), selection: $s.frameLimit) {
                    ForEach(GamePreferences.frames, id: \.self) { limit in
                        Text(limit == 0 ? t("menuAdaptive") : "\(limit) FPS").tag(limit)
                    }
                }.labelsHidden().frame(width: 200)
            }
            Divider()
            setting("menuMotion", "circle.dotted") {
                toggle("menuMotion", reduceMotion ? .constant(true) : $s.reduceMotion).disabled(reduceMotion)
            }
            Button { NSApp.mainWindow?.toggleFullScreen(nil) } label: {
                Label(t("screen"), systemImage: "arrow.up.left.and.arrow.down.right")
            }.controlSize(.large)
        }
    }

    private var audio: some View {
        Group {
            setting("sound", "speaker.wave.2") {
                toggle("sound", Binding(get: { s.sound }, set: { s.setSound($0) }))
            }
            volume("volume", $s.volume).disabled(!s.sound)
            Divider()
            setting("radioChannel", "radio") {
                Picker(t("radioChannel"), selection: $s.radioChannel) {
                    ForEach(RadioChannel.allCases, id: \.self) { value in Text(t(value.rawValue)).tag(value) }
                }.labelsHidden().frame(width: 200)
            }
            setting("radioOverride", "exclamationmark.triangle") { toggle("radioOverride", $s.emergencyRadio) }
            volume("radioVolume", $s.radioVolume).disabled(!s.sound)
            Text(t("menuAudioNote")).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func setting<Content: View>(_ key: String, _ symbol: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 21).foregroundStyle(accent)
            Text(t(key))
            Spacer()
            content()
        }.frame(minHeight: 30)
    }
    private func toggle(_ key: String, _ binding: Binding<Bool>) -> some View {
        Toggle(t(key), isOn: binding).labelsHidden()
    }
    private func volume(_ key: String, _ binding: Binding<Float>) -> some View {
        HStack(spacing: 14) {
            Text(t(key)).frame(width: 145, alignment: .leading)
            Slider(value: binding, in: 0...1, step: 0.01).accessibilityLabel(t(key))
            Text(binding.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
}
