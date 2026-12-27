import Foundation

public struct LanguagePack: Codable, Sendable {
  public enum Direction: String, Codable, Sendable { case ltr, rtl }
  public enum Argument: String, Codable, Sendable {
    case integer, decimal, money, date, time, length, text, select
  }
  public struct Message: Codable, Equatable, Sendable {
    public let pattern: String
    public let args: [String: Argument]
  }
  public let version: Int
  public let id, locale, namespace: String
  public let direction: Direction
  public let messages: [String: Message]

  /// Cocoa usually provides underscores while creator files use BCP 47.
  /// Prefer the most specific available title before falling back to English.
  public static func localizedName(_ names: [String: String], locale: String) -> String? {
    if let exact = names[locale] { return exact }
    func normalized(_ value: String) -> String {
      value.prefix { $0 != "@" && $0 != "." }.replacingOccurrences(of: "_", with: "-").lowercased()
    }
    func lookup(_ candidate: String) -> String? {
      if let direct = names[candidate] { return direct }
      return names.keys.filter { normalized($0) == candidate }.min().flatMap { names[$0] }
    }
    let tag = normalized(locale)
    var language = tag
    while let separator = language.lastIndex(of: "-") {
      if let localized = lookup(language) { return localized }
      language.removeSubrange(separator...)
    }
    if language == "zh" {
      // Apple and creator files may provide either a script, a region or
      // both. Prefer an explicit script, then infer it from the region.
      let pieces: [Substring] = tag.split(separator: "-")
      let subtags = pieces.dropFirst().prefix { $0.count > 1 }
      let script = subtags.first { $0 == "hans" || $0 == "hant" }
      let region = subtags.first { $0.count == 2 }
      if let region, let regional = lookup("zh-" + region) { return regional }
      if script == nil, let region {
        let traditional = region == "hk" || region == "tw" || region == "mo"
        if let title = lookup(traditional ? "zh-hant" : "zh-hans") { return title }
      }
      return lookup("zh") ?? lookup("zh-hans") ?? lookup("en")
    }
    if let localized = lookup(language) { return localized }
    return lookup("en")
  }

  /// A broken message prevents the whole overlay from being installed.
  public func validate(reference: LanguagePack? = nil, partial: Bool = false) throws {
    guard version == 1, qualified(id), qualified(namespace + ".key"),
      CompiledMessage.validLocale(locale), messages.count <= 65536, !messages.isEmpty,
      reference == nil || reference?.namespace == namespace
    else { throw Violation("Invalid pack header") }
    if let reference, !partial && Set(messages.keys) != Set(reference.messages.keys) {
      throw Violation("Catalog key drift")
    }
    for (key, value) in messages {
      guard qualified(key), key.hasPrefix(namespace + "."), !value.pattern.isEmpty,
        value.pattern.utf8.count <= 8192, value.args.count <= 32,
        reference == nil || reference?.messages[key]?.args == value.args
      else { throw Violation("Incompatible translation: \(key)") }
      do { _ = try CompiledMessage(value, locale: locale) }
      catch { throw Violation("Invalid message: \(key)") }
    }
  }
}

public struct Catalog: Sendable {
  public let english: LanguagePack
  public let base: LanguagePack
  public private(set) var overlay: LanguagePack?
  public init(english: LanguagePack, base: LanguagePack) throws {
    guard english.locale == "en" else { throw Violation("Missing English fallback") }
    try english.validate()
    try base.validate(reference: english, partial: true)
    self.english = english
    self.base = base
  }
  public mutating func install(_ data: Data) throws {
    guard data.count <= 8 << 20 else { throw Violation("Language pack too large") }
    let pack = try JSONDecoder().decode(LanguagePack.self, from: data)
    try pack.validate(reference: english, partial: true)
    overlay = pack
  }
  public func resolve(_ key: String) -> (message: LanguagePack.Message, locale: String)? {
    for pack in [overlay, base, english].compactMap({ $0 }) {
      if let m = pack.messages[key] { return (m, pack.locale) }
    }
    return nil
  }
  public var untranslated: [String] {
    Set(english.messages.keys).subtracting((overlay ?? base).messages.keys).sorted()
  }
}

public enum SampleAudit {
  public static func run() throws -> String {
    let table = try Budget.catalog()
    let descriptor = try Spec.read("bollard", as: Descriptor.self)
    let meshes = try descriptor.bakePost()
    guard let key = descriptor.budget?.rawValue, let cap = table[key] else {
      throw Violation("Missing cap")
    }
    try Lint.closed(meshes, cap: cap, bones: 0, materials: 1, textureBytes: 0)
    let en = try Spec.read("en", as: LanguagePack.self)
    let zh = try Spec.read("zh-Hans", as: LanguagePack.self)
    try zh.validate(reference: en)
    let catalog = try Catalog(english: en, base: zh)
    guard catalog.resolve(descriptor.titleKey)?.locale == "zh-Hans" else {
      throw Violation("Untranslated asset")
    }
    return
      "\(table.count) class budgets | \(descriptor.id) triangles \(meshes.map { $0.faces.count }) | \(en.messages.count) matching en/zh-Hans keys"
  }
}

/// Each extension owns an independent catalog. Overlapping prefixes would
/// make fallback ambiguous and allow an asset to replace the host's labels.
public struct LanguageRegistry: Sendable {
  private var catalogs = [String: Catalog]()
  public init() {}

  public mutating func register(english: LanguagePack, base: LanguagePack? = nil) throws {
    let namespace = english.namespace
    guard catalogs.count < 128, !catalogs.keys.contains(where: {
      $0 == namespace || $0.hasPrefix(namespace + ".") || namespace.hasPrefix($0 + ".")
    }) else { throw Violation("Language namespace conflict") }
    catalogs[namespace] = try Catalog(english: english, base: base ?? english)
  }

  public mutating func install(_ data: Data, namespace: String) throws {
    guard var catalog = catalogs[namespace] else { throw Violation("Unknown language namespace") }
    try catalog.install(data)
    catalogs[namespace] = catalog
  }

  public func format(_ key: String, _ arguments: [String: MessageValue] = [:], imperial: Bool? = nil) throws -> String {
    guard let owner = catalogs.first(where: { key.hasPrefix($0.key + ".") }) else {
      throw Violation("Unknown language namespace")
    }
    return try owner.value.format(key, arguments, imperial: imperial)
  }
}
