import Foundation
import FelicityContracts
import Synchronization

private final class LanguageIssues: Sendable {
  let keys = Mutex<Set<String>>([])
  func record(_ id: String) {
    keys.withLock { if $0.count < 1024 { $0.insert(String(id.prefix(160))) } }
  }
}

struct Words: Sendable {
  /// The bundle is immutable. Only cache a fully validated pair, so that a
  /// failed or cancelled first read never poisons subsequent sessions.
  private struct Library: Sendable {
    let en, zh: LanguagePack
    let enFormats, zhFormats: [String: CompiledMessage]

    init() throws {
      func read(_ id: String) throws -> LanguagePack {
        guard let url = Bundle.module.url(forResource: id, withExtension: "json", subdirectory: "Resources") else {
          throw StartupIssue.language
        }
        let bytes = try FileSnapshot.read(url, limit: AssetPack.Kind.language.byteLimit)
        return try JSONDecoder().decode(LanguagePack.self, from: bytes)
      }
      do {
        en = try read("en")
        zh = try read("zh-Hans")
        guard en.locale == "en", zh.locale == "zh-Hans" else { throw StartupIssue.language }
        try en.validate()
        try zh.validate(reference: en)
      } catch is CancellationError { throw CancellationError() }
      catch { throw StartupIssue.language }
      enFormats = Words.formats(en)
      zhFormats = Words.formats(zh)
    }
  }
  private static let bundled = Mutex<Library?>(nil)
  private let library: Library
  var en: LanguagePack { library.en }
  var zh: LanguagePack { library.zh }
  private var overlayFormats = [String: CompiledMessage]()
  private var issues = LanguageIssues()
  private(set) var source: URL?
  private(set) var sourceStamp: FileStamp?

  /// Only a selection that is still active may publish a delayed file read.
  func hasSameSelection(as previous: Words) -> Bool { issues === previous.issues }

  var overlay: LanguagePack? {
    didSet {
      source = nil
      sourceStamp = nil
      overlayFormats = overlay.map(Self.formats) ?? [:]
      issues = LanguageIssues()
    }
  }

  private static func formats(_ pack: LanguagePack) -> [String: CompiledMessage] {
    var compiled = [String: CompiledMessage]()
    for (id, message) in pack.messages where !message.args.isEmpty || message.pattern.utf8.contains(39) || message.pattern.utf8.contains(123) {
      compiled[id] = try? CompiledMessage(message, locale: pack.locale)
    }
    return compiled
  }

  init() throws {
    library = try Self.bundled.withLock { stored in
      if let stored { return stored }
      let loaded = try Library()
      stored = loaded
      return loaded
    }
  }

  func text(_ key: String, _ chinese: Bool, _ values: [String: MessageValue] = [:]) -> String {
    let id = "world." + key.lowercased()
    // A community translation must not attribute a local build to a
    // release team or replace the signed application's name.
    if id == "world.name" { return BuildOrigin.current.name }
    if let message = overlay?.messages[id], !BuildOrigin.localizedIdentity.contains(id) {
      if let format = overlayFormats[id] {
        if let rendered = try? format.format(values) { return rendered }
      } else if values.isEmpty && message.args.isEmpty { return message.pattern }
      // An installed pack can still fail for particular arguments. Record
      // the issue but keep the built-in fallback readable in the HUD.
      issues.record(id)
    }
    // Each pack is already validated and the two key sets match. Checking
    // the small format table avoids rescanning every label on every frame.
    if let format = (chinese ? library.zhFormats : library.enFormats)[id] {
      if let rendered = try? format.format(values) { return rendered }
    } else if values.isEmpty, let message = (chinese ? library.zh : library.en).messages[id], message.args.isEmpty {
      return message.pattern
    }
    issues.record(id)
    return "[\(id)]"
  }

  func active(_ chinese: Bool) -> LanguagePack { overlay ?? (chinese ? zh : en) }
  var missing: [String] { issues.keys.withLock { $0.sorted() } }

  func diagnosticReport(_ chinese: Bool) throws -> Data {
    struct Report: Encodable {
      var pack: String, locale: String, fallback: String
      var translated: Int, total: Int
      var missingOrInvalidCalls: [String]
      var untranslated: [String: LanguagePack.Message]
    }
    let current = active(chinese)
    let report = Report(pack: current.id, locale: current.locale, fallback: (chinese ? zh : en).locale,
      translated: current.messages.count, total: en.messages.count, missingOrInvalidCalls: missing,
      untranslated: en.messages.filter { current.messages[$0.key] == nil })
    let writer = JSONEncoder()
    writer.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try writer.encode(report)
  }

  /// Validate a snapshot, then publish the entire directory and compiled
  /// messages together. A malformed edit never removes the last good version.
  func replacingOverlay(at url: URL) throws -> Words {
    let before = FileStamp(url)
    let bytes = try FileSnapshot.read(url, limit: AssetPack.Kind.language.byteLimit)
    let pack = try JSONDecoder().decode(LanguagePack.self, from: bytes)
    try pack.validate(reference: en, partial: true)
    var copy = self
    copy.overlay = pack
    try Task.checkCancellation()
    guard before == FileStamp(url) else { throw Violation("fileChanged") }
    copy.source = url
    copy.sourceStamp = before
    return copy
  }
}
