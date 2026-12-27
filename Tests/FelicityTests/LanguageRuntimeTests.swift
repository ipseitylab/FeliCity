import Foundation
import Testing
import FelicityContracts
@testable import Felicity

@Test func everyPresetFieldAndChoiceHasTwoLabels() throws {
  let words = try Words()
  for (name, fields) in EditorKit.catalog.editors {
    let surface = try #require(EditorPreset.Surface(rawValue: name))
    for (field, spec) in fields {
      for input in spec.choices ?? [String(spec.minimum ?? 0)] {
        let preset = EditorPreset(id: "sample.test", editor: surface, names: ["en": "Demo"],
                                  settings: [field: input])
        for chinese in [false, true] {
          let summary = words.presetSettings(preset, chinese: chinese)
          #expect(!summary.isEmpty && !summary.contains("[world."))
        }
      }
    }
  }
  #expect(words.missing.isEmpty)
}

@Test func bundledPackLabelsMatchActualAssetsInBothLanguages() throws {
  let words = try Words()
  let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Sources/Felicity/Resources")
  for name in ["CityKit", "Waterfront"] {
    let url = base.appending(path: name + ".felpack")
    let pack = try AssetPack(validating: Data(contentsOf: url))
    let item = InstalledPack(pack, folder: base)
    #expect(item.title(words: words, chinese: true) != item.title(words: words, chinese: false))
    for entry in pack.manifest.entries {
      let zh = item.title(entry, words: words, chinese: true)
      let en = item.title(entry, words: words, chinese: false)
      #expect(!zh.isEmpty && !en.isEmpty && zh != en)
      let asset = try PackAsset.decode(pack, entry: entry, reference: words.en)
      if case let .map(project) = asset {
        #expect(zh == project.manifest.name("zh-Hans") && en == project.manifest.name("en"))
      }
      if case let .preset(kit) = asset {
        #expect(zh == kit.preset.title(locale: "zh-Hans") && en == kit.preset.title(locale: "en"))
      }
    }
  }
  #expect(words.missing.isEmpty)
}

@Test func startupErrorsUseIndependentLocalizedFallbacks() throws {
  #expect(StartupIssue.classify(Violation("gpu")) == .graphics)
  #expect(StartupIssue.classify(Violation("badFile")) == .world)
  #expect(StartupIssue.classify(StartupIssue.language) == .language)
  #expect(StartupIssue.classify(Violation("unknown")) == .unknown)
  for value in StartupIssue.allCases {
    #expect(!value.message(chinese: true).isEmpty)
    #expect(!value.message(chinese: false).isEmpty)
    #expect(value.message(chinese: true) != value.message(chinese: false))
  }
  let words = try Words()
  for chinese in [false, true] {
    for scene in PlayableCity.allCases {
      for key in [scene.title] + scene.views { _ = words.text(key, chinese) }
    }
  }
  #expect(words.missing.isEmpty)
}

@Test func runtimeLanguageDiagnosticsAndReplacement() throws {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: url) }
  func write(_ text: String) throws {
    try Data("""
    {"version":1,"id":"creator.test","locale":"ar","namespace":"world","direction":"rtl",
    "messages":{"world.valley":{"pattern":"\(text)","args":{}}}}
    """.utf8).write(to: url,options:.atomic)
  }
  try write("الوادي")
  var words = try Words().replacingOverlay(at: url)
  #expect(words.text("valley",false) == "الوادي")
  #expect(words.active(false).direction == .rtl)
  #expect(words.text("city",true) == "城市")
  #expect(words.text("city",false) == "City")
  try write("{missing}")
  #expect(throws: (any Error).self) { try words.replacingOverlay(at:url) }
  #expect(words.text("valley",false) == "الوادي")
  try write("الوادي 2")
  let original = words
  #expect(words.hasSameSelection(as: original))
  words = try words.replacingOverlay(at: url)
  #expect(!words.hasSameSelection(as: original))
  #expect(words.text("valley",true) == "الوادي 2")
  _ = words.text("unregistered",true)
  _ = words.text("unregistered",false)
  #expect(words.missing == ["world.unregistered"])
  let report = try #require(JSONSerialization.jsonObject(with: words.diagnosticReport(true)) as? [String:Any])
  #expect(report["translated"] as? Int == 1)
  #expect((report["untranslated"] as? [String:Any])?.count == words.en.messages.count - 1)
  words.overlay = nil
  #expect(words.source == nil && words.missing.isEmpty)
}
