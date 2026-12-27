import AppKit
import SwiftUI
import FelicityContracts

extension Studio {
  func selectLanguage(at url: URL) {
    let snapshot = words
    loadContent("assetLoading") {
      try snapshot.replacingOverlay(at: url)
    } apply: { [self] next in
      guard words.hasSameSelection(as: snapshot) else { return }
      words = next
      menuChange?()
      version += 1
      toast("languageLoaded")
    } failed: { [self] error in
      toast((error as? Violation)?.description == "fileChanged" ? "fileChanged" : "languageInvalid")
    }
  }

  func watchLanguage(_ url: URL?) async {
    guard let url else { return }
    // Start from the version we actually parsed. The file may have been
    // replaced between activation and the first watcher iteration.
    var rejected: FileStamp?
    while !Task.isCancelled && words.source == url {
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
      guard !busy, let current = try? await prepareContent({ FileStamp(url) }),
            !Task.isCancelled, words.source == url, current != words.sourceStamp, current != rejected
      else { continue }
      let snapshot = words
      do {
        let loaded = try await prepareContent { try snapshot.replacingOverlay(at: url) }
        guard !Task.isCancelled, !busy, words.hasSameSelection(as: snapshot) else { continue }
        rejected = nil
        words = loaded
        menuChange?()
        version += 1
      } catch is CancellationError { return }
      catch {
        guard !Task.isCancelled, !busy, words.hasSameSelection(as: snapshot) else { continue }
        if (error as? Violation)?.description == "fileChanged" { continue }
        rejected = current
        toast("languageEditError")
      }
    }
  }

  func exportLanguageReport() {
    let picker = NSSavePanel()
    picker.allowedContentTypes = [.json]
    picker.nameFieldStringValue = "FeliCity-\(words.active(chinese).locale).json"
    guard picker.runModal() == .OK, let url = picker.url else { return }
    do {
      try words.diagnosticReport(chinese).write(to: url, options: .atomic)
      toast("reportExported")
    } catch { toast("saveError") }
  }
}

struct LanguagePanel: View {
  @ObservedObject var s: Studio
  @State private var files = [URL]()
  @State private var expanded = false
  private var directory: URL {
    SavedCity.folder.appending(path: "Languages", directoryHint: .isDirectory)
  }
  @State private var refresh = 0

  private nonisolated static func languages(in directory: URL) -> [URL] {
    guard let entries = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]) else { return [] }
    var files = [URL]()
    for case let url as URL in entries {
      if Task.isCancelled { return [] }
      guard url.pathExtension.lowercased() == "json", FileStamp(url).regular else { continue }
      files.append(url)
      if files.count == 128 { break }
    }
    return files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
  }

  var body: some View {
    let h = HUD(s: s)
    let pack = s.words.active(s.chinese)
    DisclosureGroup(s.text("loadLanguage"), isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 8) {
        Text(pack.id + " · " + pack.locale).foregroundStyle(accent).textSelection(.enabled)
        h.row("languageCoverage", "\(pack.messages.count) / \(s.words.en.messages.count)")
        h.row("languageMisses", String(s.words.missing.count))
        HStack {
          h.chip("loadLanguage", false) { s.readFile("loadLanguage") }
          h.chip("languageReport", false) { s.exportLanguageReport() }
        }
        if s.words.overlay != nil {
          h.chip("languageReset", false) {
            s.words.overlay = nil
            s.menuChange?()
            s.version += 1
          }
        }
        HStack {
          h.chip("languageFolder", false) {
            do {
              try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
              NSWorkspace.shared.open(directory)
            } catch { s.toast("saveError") }
          }
          h.chip("languageRefresh", false) { refresh &+= 1 }
        }
        if !files.isEmpty {
          Menu(s.text("languageInstalled")) {
            ForEach(files, id: \.self) { file in
              Button(file.lastPathComponent) { s.selectLanguage(at: file) }
            }
          }
        }
      }.padding(.top, 6)
    }.task(id: expanded ? refresh : nil) {
      guard expanded else { return }
      let folder = directory
      if let result = try? await prepareContent({ Self.languages(in: folder) }), !Task.isCancelled {
        files = result
      }
    }
  }
}
