import Foundation
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct EmbeddedMapTests {
    @Test(arguments: [false, true])
    func inMemoryMapMatchesStandaloneProject(authored: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "河畔 · Riverside.felmap")
        let map: MapProject
        if authored {
            var city = try City.start(sample: true)
            city.land.bed[43] = 20
            city.decor.sites = [ObjectSite(kind: .tree, point: [1, 4])]
            map = MapProject(mapFrom: city, title: "河畔 · Riverside")
        } else {
            var manifest = SurveySheet.legacy.manifest
            manifest.form = .heightfield
            manifest.heights = 1025
            map = MapProject(manifest, raw: (0..<(1025 * 1025)).map { UInt16(truncatingIfNeeded: $0) })
        }
        try map.write(file)
        let original = try MapProject.read(file)
        let bytes = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        let pack = try AssetPack(id: "test.river", revision: 1, title: "河畔 · Riverside",
                                 assets: [.init(key: "land", title: "Riverside", kind: .map, data: bytes)])
        let catalog = try Words()
        let entry = try #require(pack.manifest.entries.first)
        guard case .map(let embedded) = try PackAsset.decode(pack, entry: entry, reference: catalog.en)
        else { Issue.record("Map entry was not decoded"); return }
        #expect(embedded.manifest == original.manifest && embedded.samples == original.samples)
        #expect((embedded.backdrop != nil) == authored)
        #expect(embedded.backdrop?.city.plan == original.backdrop?.city.plan)
        #expect(embedded.backdrop?.city.land.bed == original.backdrop?.city.land.bed)
        #expect(embedded.backdrop?.city.decor.sites == original.backdrop?.city.decor.sites)
        var damaged = bytes
        damaged[damaged.endIndex - 1] ^= 1
        let broken = try AssetPack(id: "test.river", revision: 2, title: "Riverside",
                                   assets: [.init(key: "land", title: "Riverside", kind: .map, data: damaged)])
        #expect(throws: Violation.self) { try PackAsset.validate(broken, reference: catalog.en) }
        #expect(throws: Violation.self) { try MapProject.unpack(bytes.dropLast()) }
    }
}
