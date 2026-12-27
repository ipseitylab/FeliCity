import AppKit
import FelicityContracts
import QuartzCore
import UniformTypeIdentifiers

/// The simulation can advance without any player edits. Track both clocks
/// so a paused city isn't rewritten every interval, and a running one is.
struct SaveProgress: Equatable {
    var edit: UInt64 = 0
    var tick: UInt64 = 0
    var hour: Int = 0
}

extension Studio {
    var progress: SaveProgress {
        SaveProgress(edit: editGeneration, tick: city.tick, hour: city.town.hour)
    }

    func shouldAutosave(at now: Double) -> Bool {
        hasSession && autosaveMinutes > 0 && now - autosave >= Double(autosaveMinutes) * 60 &&
        !busy && !saving && !low && !showMaps && menuPage == nil && progress != savedProgress
    }

    func fileMessage(_ error: Error, writing: Bool) -> String {
        if let code = (error as? POSIXError)?.code {
            switch code {
            case .ENOSPC, .EDQUOT: return "saveNoSpace"
            case .EROFS, .EACCES, .EPERM: return writing ? "saveReadOnly" : "openDenied"
            case .ENOENT: return writing ? "saveError" : "saveMissing"
            default: break
            }
        }
        if let code = (error as? CocoaError)?.code {
            switch code {
            case .fileWriteOutOfSpace: return "saveNoSpace"
            case .fileWriteNoPermission, .fileWriteVolumeReadOnly: return "saveReadOnly"
            case .fileReadNoPermission: return "openDenied"
            case .fileReadNoSuchFile, .fileNoSuchFile: return writing ? "saveError" : "saveMissing"
            default: break
            }
        }
        if let issue = error as? Violation {
            if issue.description == "fileChanged" { return "fileChanged" }
            if issue.description == "saveOtherSlot" { return "saveOtherSlot" }
            if issue.description == "capacity" { return "capacity" }
        }
        return writing ? "saveError" : "badFile"
    }

    var needsSaveConfirmation: Bool {
        hasSession && (dirty || (usesPlayerSettings && progress != savedProgress))
    }

    /// Saving is the default. A cancelled panel, failed write, or edit made
    /// while writing leaves the player in the current city.
    func confirmReplace(protecting pending: URL? = nil, resume: @escaping @MainActor () -> Void) -> Bool {
        guard !saving && !busy else { toast("waitForIO"); return false }
        guard needsSaveConfirmation else { return true }
        let alert = NSAlert()
        alert.messageText = text("unsavedCity")
        alert.informativeText = text("unsavedDetail")
        alert.addButton(withTitle: text("save"))
        alert.addButton(withTitle: text("cancel")).keyEquivalent = "\u{1B}"
        alert.addButton(withTitle: text("discardCity")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: savePanel(protecting: pending, resume: resume); return false
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func savePanel(photo: Bool = false, protecting pending: URL? = nil, resume: (@MainActor () -> Void)? = nil) {
        guard hasSession, !busy, !saving else { toast("waitForIO"); return }
        let panel = NSSavePanel()
        panel.title = text(photo ? "photo" : "save")
        panel.nameFieldStringValue = photo ? "FeliCity.png" : "FeliCity.fel"
        panel.allowedContentTypes = photo ? [.png] : [UTType(filenameExtension: "fel") ?? .data]
        let dense = NSButton(checkboxWithTitle: text("denseSave"), target: nil, action: nil)
        if !photo {
            dense.state = .off
            dense.sizeToFit()
            panel.accessoryView = dense
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if photo {
            if includeControls, let content = NSApp.keyWindow?.contentView { controlsImage = Verification.controls(content) }
            capture = url
        } else { save(url, manual: true, dense: dense.state == .on, protecting: pending, resume: resume) }
    }

    func save(_ url: URL, manual: Bool, dense: Bool = false, protecting pending: URL? = nil,
              resume: (@MainActor () -> Void)? = nil) {
        guard hasSession, !saving && !busy else { return }
        let snapshot = city, captured = progress
        saving = true
        if resume != nil { busy = true }
        Task {
            var ready = false
            do {
                try await Task.detached(priority: manual ? .userInitiated : .utility) {
                    if let pending, SavedCity.sameSlot(url, pending) { throw Violation("saveOtherSlot") }
                    if !manual {
                        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    }
                    try WorldFile.write(snapshot, to: url, mode: manual ? (dense ? .dense : .compact) : .rapid)
                }.value
                savedProgress = captured
                if manual {
                    ready = captured.edit == editGeneration && (resume == nil || captured == progress)
                    if ready { dirty = false }
                    if usesPlayerSettings { SavedCity.record(url, in: .standard) }
                    toast(ready ? "saved" : "savedSnapshot")
                }
                if usesPlayerSettings, menuPage != nil { Task { await refreshSaves() } }
                autosave = CACurrentMediaTime()
            } catch {
                // Do not retry a failed autosave on every frame.
                if !manual { autosave = CACurrentMediaTime() }
                toast(fileMessage(error, writing: true))
            }
            saving = false
            if resume != nil { busy = false }
            if ready { resume?() }
        }
    }

    func open() {
        guard !busy && !saving && !showMaps else { return }
        let panel = NSOpenPanel()
        panel.title = text("open")
        panel.allowedContentTypes = [UTType(filenameExtension: "fel") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { openCity(url) }
    }
}
