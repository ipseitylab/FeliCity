import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct AssetTitleTests {
    @Test func longUnicodeFilenamesImportWithoutSplittingTheTitle() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Fixtures/Community.json")
        let name = String(repeating: "𠮷", count: 31) + "海🚉江湾"
        let url = folder.appending(path: name + ".json")
        try FileManager.default.copyItem(at: source, to: url)
        let input = try PackAsset.input(url, key: "city")
        #expect(input.title == String(name.prefix(32)))
        #expect(input.title.utf8.count == 127)
        let pack = try AssetPack(id: "test.names", revision: 1, title: input.title, assets: [input])
        try PackAsset.validate(pack, reference: Words().en)
        #expect(try Data(contentsOf: url) == Data(contentsOf: source))
    }

    @Test func derivedTitlesFollowTheSameLimitsAsTheirManifests() throws {
        let cluster = "e\u{301}"
        #expect(AssetTitle.fitting("河" + cluster, characters: 2, bytes: 5) == "河")
        #expect(AssetTitle.fitting("海岸\nCoast", characters: 40, bytes: 128) == "海岸 Coast")
        #expect(AssetTitle.map("   \t", fallback: "Harbor") == "Harbor")
        var map = SurveySheet.legacy.manifest
        let name = AssetTitle.map(String(repeating: "🇨🇳", count: 64))
        #expect(name.count == 40 && name.utf8.count == 320)
        map.names = ["zh-Hans": name, "en": "Coast"]
        try map.validate()
    }
}
