import Foundation
import FelicityContracts
import Testing
@testable import Felicity

@Suite(.serialized)
struct SaveBoundaryTests {
    private func slot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "City.fel")
    }

    private func replacingManifest(in parts: [Archive.Part], removing tag: String?, legacy: Bool = false) throws -> [Archive.Part] {
        var result = parts.filter { $0.tag != tag }
        let i = try #require(result.firstIndex { $0.tag == "META" })
        var meta = try #require(try PropertyListSerialization.propertyList(from: result[i].payload, format: nil) as? [String: Any])
        var required = try #require(meta["requiredPages"] as? [String: Int])
        if let tag { required.removeValue(forKey: tag) }
        if legacy { meta.removeValue(forKey: "requiredPages") }
        else { meta["requiredPages"] = required }
        result[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
        return result
    }

    @Test func modernManifestCannotOmitItsOwnRequiredTables() throws {
        let file = try slot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let city = try PlayableCity.parking.read()
        try #require(!city.people.isEmpty)
        try WorldFile.write(city, to: file, mode: .dense)
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        func publish(_ pages: [Archive.Part]) throws {
            try Archive.write(to: file, header: .init(tick: header.tick, seed: header.seed, count: pages.count), mode: .dense) { pages[$0] }
        }
        for tag in ["FLOW", "PHIS", "WMET", "PROP"] {
            let changed = try replacingManifest(in: parts, removing: tag)
            try #require(changed.count < parts.count)
            try publish(changed)
            #expect(throws: Violation.self, "Missing \(tag)") { _ = try WorldFile.read(file) }
        }
        // Cameras were always optional. A real legacy save can also lack
        // the complete required-page inventory and must remain readable.
        try publish(try replacingManifest(in: parts, removing: "CAMR", legacy: true))
        #expect(try WorldFile.read(file).people == city.people)
    }

    @Test func anInconsistentParkingIndexCannotSurviveLoadOrBeSilentlyDiscarded() throws {
        let file = try slot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var city = City(land: flatLab(), plan: Plan())
        let car = Parking(pose: .zero, attitude: .zero, road: 0, release: 5, owner: 7)
        city.traffic.parked[48] = car
        city.traffic.parkingLedger = GarageLedger(owners: [7: 48])
        try WorldFile.write(city, to: file)
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        let original = try Data(contentsOf: file)
        city.traffic.parkingLedger?.owners[77] = 999
        #expect(throws: Violation.self) { try WorldFile.write(city, to: file) }
        #expect(try Data(contentsOf: file) == original)
        let i = try #require(parts.firstIndex { $0.tag == "FLOW" })
        var flow = try PropertyListDecoder().decode(Traffic.self, from: parts[i].payload)
        flow.parkingLedger?.owners = [77: 999]
        parts[i] = .init("FLOW", payload: try PropertyListEncoder().encode(flow))
        try Archive.write(to: file, header: header) { parts[$0] }
        #expect(throws: Violation.self) { _ = try WorldFile.read(file) }
        flow.parked[48] = car
        flow.parkingLedger?.owners.removeAll()
        parts[i] = .init("FLOW", payload: try PropertyListEncoder().encode(flow))
        let legacy = try replacingManifest(in: parts, removing: "BAYS", legacy: true)
        try Archive.write(to: file, header: .init(tick: header.tick, seed: header.seed, count: legacy.count)) { legacy[$0] }
        let restored = try WorldFile.read(file)
        #expect(restored.traffic.parked[48] == car && restored.traffic.parkingLedger?.owners == [7: 48])
    }

    @Test func speedDefaultsStayWithTheGeneratedSceneInADenseFile() throws {
        let file = try slot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var city = City(land: flatLab(), plan: Plan())
        city.generatedExample = .valley
        city.plan.defaultLimit(85, for: .avenue)
        city.plan.defaultLimit(45, for: .street)
        try WorldFile.write(city, to: file, mode: .dense)
        let copy = try WorldFile.read(file)
        #expect(copy.generatedExample == .valley)
        #expect(copy.plan.speedDefaults == [.street: 45, .avenue: 85])
    }

    @Test func largeValidTablesCrossPageBoundariesWithoutChangingASingleEntry() throws {
        let file = try slot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var city = City(land: flatLab(), plan: Plan())
        city.town.fieldTraffic = [:]
        for i in 1...Plan.maxRoads {
            city.town.rules[i] = Control(speed: 30 + i % 91, toll: i * 2, cycle: 30 + i % 31, phaseOffset: i % 900)
            city.town.wear[i] = Float(i) / Float(Plan.maxRoads)
            city.town.fieldTraffic?[i] = i * 4
        }
        var ledger = GarageLedger()
        for i in 1...Traffic.maxBays { ledger.charging[i] = Int64(i % 65_536) }
        city.traffic.parkingLedger = ledger
        try city.town.validate()
        try #require(city.traffic.validArchiveClock)

        var parts = [Archive.Part]()
        for mode in [Archive.CompressionMode.rapid, .dense] {
            try WorldFile.write(city, to: file, mode: mode)
            parts.removeAll()
            _ = try Archive.scan(file) { parts.append($0) }
            for tag in ["TOWN", "FLOW"] {
                let pages = parts.filter { $0.tag == tag }
                try #require(pages.count > 1)
                #expect(pages.allSatisfy { $0.version == 2 && $0.payload.count <= Archive.maximumPart })
                #expect(pages.dropLast().allSatisfy { $0.payload.count == Archive.maximumPart })
            }
            let copy = try WorldFile.read(file)
            #expect(copy.town.rules == city.town.rules)
            #expect(copy.town.wear == city.town.wear)
            #expect(copy.town.fieldTraffic == city.town.fieldTraffic)
            #expect(copy.traffic.parkingLedger == ledger)
        }

        // Publish structurally valid archives with freshly computed checksums.
        // Even a valid bplist must be rejected if the page boundaries are wrong.
        func reject(_ pages: [Archive.Part]) throws {
            try Archive.write(to: file, header: .init(tick: 0, seed: 1, count: pages.count)) { pages[$0] }
            #expect(throws: Violation.self) { _ = try WorldFile.read(file) }
        }
        let k = try #require(parts.firstIndex { $0.tag == "TOWN" })
        let a = parts[k].payload, b = parts[k + 1].payload
        try #require(b.count < Archive.maximumPart)
        var skewed = parts
        skewed[k] = .init("TOWN", version: 2, payload: a.dropLast())
        skewed[k + 1] = .init("TOWN", version: 2, index: 1, payload: a.suffix(1) + b)
        try reject(skewed)
        try reject(try replacingManifest(in: parts, removing: nil, legacy: true))
        let last = try #require(parts.lastIndex { $0.tag == "FLOW" })
        var truncated = parts
        truncated.remove(at: last)
        try reject(truncated)
        let meta = try #require(parts.firstIndex { $0.tag == "META" })
        var values = try #require(try PropertyListSerialization.propertyList(from: parts[meta].payload, format: nil) as? [String: Any])
        var required = try #require(values["requiredPages"] as? [String: Int])
        required["TOWN"] = Int.max
        values["requiredPages"] = required
        var excessive = parts
        excessive[meta] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0))
        try reject(excessive)
    }
}
