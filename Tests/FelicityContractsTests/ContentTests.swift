import Foundation
import Testing

@testable import FelicityContracts

@Test func denseMapManifestFitsOneArchivePage() throws {
  let path = (0..<1024).map { SIMD2<Float>(Float($0) - 5400.1235, -13040.457) }
  let channels = Array(repeating: ChannelSurvey(path, width: 40), count: 16)
  let route = BorderRoute(.pipeTie, stride(from: 0, to: path.count, by: 16).map { path[$0] })
  let map = MapManifest("delta", names: ["en": "Delta"], form: .estuary,
                        routes: Array(repeating: route, count: 48), channels: channels)
  let data = try map.json()
  #expect(data.count <= Archive.maximumPart)
  #expect(try MapManifest.decode(data) == map)
}

@Test func referenceContent() throws {
  _ = try SampleAudit.run()
  let asset = try Spec.read("bollard", as: Descriptor.self)
  let lods = try asset.bakePost()
  #expect(lods.map { $0.faces.count } == [60, 36, 20, 8])
  #expect(try Budget.catalog().count == 10)
}

@Test func rejectMeshFaults() throws {
  let cap = try #require(Budget.catalog()["prop"])
  let lods = try Spec.read("bollard", as: Descriptor.self).bakePost()
  func check(_ models: [Mesh], bytes: Int = 0) throws {
    try Lint.closed(models, cap: cap, bones: 0, materials: 1, textureBytes: bytes)
  }
  #expect(throws: Violation.self) { try check(Array(lods.dropLast())) }
  #expect(throws: Violation.self) { try check(lods, bytes: 131073) }
  var bad = lods
  bad[0].faces[0].x = 800
  #expect(throws: Violation.self) { try check(bad) }
  bad = lods
  bad[0].faces.removeLast()
  #expect(throws: Violation.self) { try check(bad) }
  bad = lods
  bad[0].faces.append(lods[0].faces[0])
  #expect(throws: Violation.self) { try check(bad) }
  bad = lods
  let offset = lods[0].vertices.count
  bad[0].vertices += lods[3].vertices.map { $0 * 0.2 + SIMD3(0, 0.2, 0) }
  bad[0].faces += lods[3].faces.map { $0 &+ SIMD3(repeating: offset) }
  #expect(throws: Violation.self) { try check(bad) }
}

@Test func languageOverlay() throws {
  let en = try Spec.read("en", as: LanguagePack.self)
  let zh = try Spec.read("zh-Hans", as: LanguagePack.self)
  try zh.validate(reference: en)
  var partial = zh.messages
  partial.removeValue(forKey: "city.advisor.ready")
  let base = LanguagePack(
    version: 1, id: zh.id, locale: zh.locale, namespace: zh.namespace,
    direction: zh.direction, messages: partial)
  #expect(throws: Violation.self) { try base.validate(reference: en) }
  var catalog = try Catalog(english: en, base: base)
  func overlay(_ args: [String: LanguagePack.Argument]) throws -> Data {
    let pack = LanguagePack(
      version: 1, id: "harbor.zh", locale: "zh-Hant", namespace: "city", direction: .ltr,
      messages: ["city.population": .init(pattern: "居民人數 {count}", args: args)])
    return try JSONEncoder().encode(pack)
  }
  try catalog.install(overlay(["count": .integer]))
  #expect(catalog.resolve("city.population")?.locale == "zh-Hant")
  #expect(catalog.resolve("city.fiscal.founding")?.locale == "zh-Hans")
  #expect(catalog.resolve("city.advisor.ready")?.locale == "en")
  #expect(catalog.resolve("unbound.key") == nil)
  #expect(catalog.untranslated.count == 7)
  #expect(throws: Violation.self) { try catalog.install(overlay(["count": .text])) }
  #expect(catalog.resolve("city.population")?.locale == "zh-Hant")
}
