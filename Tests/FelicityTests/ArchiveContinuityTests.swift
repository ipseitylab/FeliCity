import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

@Suite(.serialized)
struct ArchiveContinuityTests {
    private func withSlot(_ body: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir.appending(path: "居民与通信.fel"))
    }

    private func aggregateCity() -> City {
        var city = City(land: flatLab(), plan: Plan())
        var lot = Lot(id: 1, kind: .apartment, center: [100, 20], tangent: [1, 0],
                      road: 0, index: -1, district: 0, born: 0)
        lot.residents = 1
        city.town.lots = [lot]
        city.town.nextID = 2
        let settled = city.town.reconcile()
        #expect(settled)
        return city
    }

    @Test func aSaveCannotSettleOrReplaceAnExistingRegister() throws {
        try withSlot { url in
            var city = City(land: flatLab(), plan: Plan())
            for tick in 1...3 {
                city.tick = UInt64(tick)
                try WorldFile.write(city, to: url)
            }
            let files = Archive.generations(url)
            let original = try files.map { try Data(contentsOf: $0) }
            city.people = [Resident(1, 1, 0, 9_000, 250_000, 2, 90, 0)]
            city.census.serial = 1
            city.census.arrivals = 1
            #expect(throws: Violation("badFile")) { try WorldFile.write(city, to: url) }
            var history = aggregateCity()
            history.census.serial = 1
            history.census.arrivals = 1
            history.census.departures = 1
            #expect(throws: Violation("badFile")) { try WorldFile.write(history, to: url) }
            let after = try files.map { try Data(contentsOf: $0) }
            #expect(after == original)
        }
    }

    @Test func aggregateOnlyScenarioInitializesTheRegisterOnce() throws {
        try withSlot { url in
            let city = aggregateCity()
            try WorldFile.write(city, to: url)
            let restored = try WorldFile.read(url)
            #expect(city.people.isEmpty)
            #expect(restored.people.count == 1 && restored.census.net == 1)
            #expect(restored.town.funds == city.town.funds)
            try WorldFile.write(restored, to: url)
            try WorldFile.verifySnapshot(WorldFile.read(url), against: restored)
        }
    }

    @Test func legacyLotPopulationSurvivesMigrationWithoutTouchingTheOriginal() throws {
        try withSlot { url in
            let city = aggregateCity()
            try WorldFile.write(city, to: url)
            var parts = [Archive.Part]()
            let h = try Archive.scan(url) { part in
                if !["CITZ", "POPS", "PHIS", "STUD"].contains(part.tag) { parts.append(part) }
            }
            let i = try #require(parts.firstIndex { $0.tag == "META" })
            var meta = try #require(try PropertyListSerialization.propertyList(from: parts[i].payload, format: nil) as? [String: Any])
            for key in ["recordCounts", "requiredPages", "radioTripCount", "airfieldCounts"] { meta[key] = nil }
            parts[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
            let old = url.deletingLastPathComponent().appending(path: "旧城.fel")
            try Archive.write(to: old, header: .init(tick: h.tick, seed: h.seed, count: parts.count)) { parts[$0] }
            let original = try Data(contentsOf: old)
            let migrated = try WorldFile.read(old)
            #expect(migrated.people.count == 1 && migrated.census.net == 1)
            #expect(migrated.town.funds == city.town.funds)
            try WorldFile.write(migrated, to: url, mode: .dense)
            try WorldFile.verifySnapshot(WorldFile.read(url), against: migrated)
            #expect(try Data(contentsOf: old) == original)
        }
    }

    @Test func airportRouteAndAircraftCountsCannotOffsetEachOther() throws {
        try withSlot { url in
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Sources/Felicity/Resources/Practice/07-Airport.fel")
            let city = try WorldFile.read(source)
            try WorldFile.write(city, to: url)
            var parts = [Archive.Part]()
            let header = try Archive.scan(url) { parts.append($0) }
            try #require(parts.contains { $0.tag == "AIRP" })
            let i = try #require(parts.firstIndex { $0.tag == "META" })
            var meta = try #require(try PropertyListSerialization.propertyList(from: parts[i].payload, format: nil) as? [String: Any])
            var counts = try #require(meta["airfieldCounts"] as? [Int])
            try #require(counts == city.airfieldCounts && counts.count >= 2 && counts[0] > 0)
            counts[0] -= 1
            counts[1] += 1
            func rewrite(_ counts: [Int]?) throws {
                meta["airfieldCounts"] = counts
                parts[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
                try Archive.write(to: url, header: header) { parts[$0] }
            }
            try rewrite(counts)
            #expect(throws: Violation("invalidCampus")) { _ = try WorldFile.read(url) }
            try rewrite(nil)
            let migrated = try WorldFile.read(url)
            #expect(migrated.airfieldCounts == city.airfieldCounts)
        }
    }

    private func journeys(_ count: Int) -> City {
        var city = City(land: flatLab(), plan: Plan())
        city.radio.hour = city.town.hour
        city.radio.trips = (1...count).map { i in
            FelRadioTrip(actor: Int32(i), origin: 1, destination: 2, depart: -10, finish: 4180,
                         mode: 0, viaX: -0.0, viaZ: .leastNonzeroMagnitude,
                         first: FelRadioRide(), second: FelRadioRide())
        }
        return city
    }

    @Test func radioReplayComparesOrderTimeAndCoordinateBits() throws {
        try withSlot { url in
            let city = journeys(2)
            for mode in [Archive.CompressionMode.rapid, .compact, .dense] {
                try WorldFile.write(city, to: url, mode: mode)
                let saved = try WorldFile.read(url)
                try WorldFile.verifySnapshot(saved, against: city)
                #expect(saved.radio.trips.first?.viaX.bitPattern == 0x80000000)
                #expect(saved.radio.trips.last?.viaZ.bitPattern == 1)
                var altered = saved
                altered.radio.trips[0].viaX = 0
                #expect(throws: Violation("badFile")) { try WorldFile.verifySnapshot(altered, against: city) }
                altered = saved
                altered.radio.trips[1].finish += 1
                #expect(throws: Violation("badFile")) { try WorldFile.verifySnapshot(altered, against: city) }
                altered = saved
                altered.radio.trips.swapAt(0, 1)
                #expect(throws: Violation("badFile")) { try WorldFile.verifySnapshot(altered, against: city) }
            }
        }
    }

    @Test func shortenedOrMissingRadioPageIsDetectedAndLegacyPagesMigrate() throws {
        try withSlot { url in
            let city = journeys(8194)
            try WorldFile.write(city, to: url)
            var pages = [Archive.Part]()
            let header = try Archive.scan(url) { pages.append($0) }
            let end = try #require(pages.lastIndex { $0.tag == "CELL" })
            try #require(pages[end].index == 1)
            let bytes = pages[end].payload.dropLast(MemoryLayout<FelRadioTrip>.stride)
            var short = pages
            short[end] = .init("CELL", required: false, index: 1, payload: bytes)
            func write(_ parts: [Archive.Part]) throws {
                let metadata = Archive.Header(tick: header.tick, seed: header.seed, count: parts.count)
                try Archive.write(to: url, header: metadata) { parts[$0] }
                #expect(try Archive.scan(url) == metadata)
            }
            try write(short)
            #expect(throws: Violation("badFile")) { _ = try WorldFile.read(url) }
            try write(pages.filter { $0.tag != "CELL" })
            #expect(throws: Violation("badFile")) { _ = try WorldFile.read(url) }

            let i = try #require(pages.firstIndex { $0.tag == "META" })
            var meta = try #require(try PropertyListSerialization.propertyList(from: pages[i].payload, format: nil) as? [String: Any])
            for invalid in [-1, 0, Population.limit + 1, Int.max] {
                meta["radioTripCount"] = invalid
                pages[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
                try write(pages)
                #expect(throws: Violation("badFile")) { _ = try WorldFile.read(url) }
            }
            meta["radioTripCount"] = nil
            pages[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
            try write(pages)
            let legacy = try WorldFile.read(url)
            try WorldFile.verifySnapshot(legacy, against: city)
            try WorldFile.write(legacy, to: url)
            var migrated: Int?
            try Archive.scan(url) { page in
                if page.tag == "META" {
                    let value = try PropertyListSerialization.propertyList(from: page.payload, format: nil) as? [String: Any]
                    migrated = value?["radioTripCount"] as? Int
                }
            }
            #expect(migrated == 8194)
        }
    }
}
