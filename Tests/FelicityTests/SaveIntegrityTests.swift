import FelicityContracts
import Foundation
import Metal
import Testing
@testable import Felicity

@Suite(.serialized)
struct SaveIntegrityTests {
    private func temporarySlot() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appending(path: "河湾 · City.fel")
    }

    @Test @MainActor func generatedCityKeepsItsAutosaveAfterSaveAsAndRecovery() async throws {
        let file = try temporarySlot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        studio.pickGenerated(.alder)
        try await waitForEdits(studio)
        let original = studio.autosaveLeaf
        try #require(original.hasSuffix("-Alder.fel"))
        studio.save(file, manual: true, dense: true)
        try await waitForEdits(studio)
        try #require(studio.message == "saved")
        let bytes = try Data(contentsOf: file)
        #expect(bytes[10] == UInt8(Archive.CompressionMode.dense.rawValue))
        let renamed = file.deletingLastPathComponent().appending(path: "桤木市 · 2.fel")
        try FileManager.default.moveItem(at: file, to: renamed)
        try studio.changeCity(City.start(sample: false))
        #expect(studio.autosaveLeaf == "Auto.fel")
        studio.openDocument([renamed])
        try await waitForEdits(studio)
        try #require(studio.message == "opened")
        #expect(studio.generatedExample == .alder && studio.autosaveLeaf == original)
        studio.bookmark()
        studio.save(renamed, manual: true)
        try await waitForEdits(studio)
        try #require(studio.message == "saved")
        try Data().write(to: renamed)
        studio.openDocument([renamed])
        try await waitForEdits(studio)
        #expect(studio.message == "restored" && studio.paused)
        #expect(studio.generatedExample == .alder && studio.autosaveLeaf == original)
    }

    @Test @MainActor func aTickDuringSaveBlocksReplacingTheLiveSession() async throws {
        let file = try temporarySlot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        studio.usesPlayerSettings = true
        #expect(!studio.needsSaveConfirmation)
        studio.city.tick += 1
        #expect(studio.needsSaveConfirmation && !studio.dirty)
        studio.usesPlayerSettings = false
        var replaced = false
        let tick = studio.city.tick
        studio.save(file, manual: true, resume: { replaced = true })
        studio.city.tick += 1
        try await waitForEdits(studio)
        #expect(!replaced && !studio.busy && studio.message == "savedSnapshot")
        #expect(try WorldFile.read(file).tick == tick)
        #expect(studio.savedProgress.tick == tick && studio.city.tick == tick + 1)
    }

    @Test func conflictingInlineAndPagedTransitStateIsRejected() throws {
        let file = try temporarySlot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var city = City(land: flatLab(), plan: Plan())
        city.town.metro = Railway(generation: 43)
        try WorldFile.write(city, to: file)
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        let i = try #require(parts.firstIndex { $0.tag == "TOWN" })
        var town = try PropertyListDecoder().decode(Town.self, from: parts[i].payload)
        town.metro = Railway(generation: 97)
        parts[i] = .init("TOWN", payload: try PropertyListEncoder().encode(town))
        try Archive.write(to: file, header: header) { parts[$0] }
        #expect(throws: Violation.self) { _ = try WorldFile.read(file) }
        let (restored, recovered) = try WorldFile.recover(file)
        #expect(recovered && restored.town.metro?.generation == 43)
    }

    @Test func openingAnUnchangedNetworkPreservesInFlightFreight() throws {
        let file = try temporarySlot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var city = try City.playable(sample: false)
        let route = HaulPath(corridors: [0], metres: 123, toll: 19, seconds: 35)
        let shipment = Shipment(source: 1, destination: 2, amount: 6, item: .food, due: 45, serial: 2,
                                journey: route, state: .inMotion, secondsLeft: 15, progress: 0.5)
        city.town.exchange.serial = 3
        city.town.exchange.incoming = [shipment]
        city.town.exchange.imported += shipment.amount
        try WorldFile.write(city, to: file, mode: .dense)
        let decoded = try WorldFile.read(file)
        let (playing, backup, world) = try WorldFile.recoverForPlay(file)
        try #require(!backup && decoded.plan == playing.plan && !world.streets.lanes.runs.isEmpty)
        #expect(decoded.town.exchange.incoming == [shipment])
        #expect(playing.town.exchange.incoming == decoded.town.exchange.incoming)
    }

    @Test func fiscalV1MigratesBothMirrorsWithoutReissuingAGrantOrRewritingTheOldFile() throws {
        let file = try temporarySlot()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let city = City(land: flatLab(), plan: Plan())
        try WorldFile.write(city, to: file)
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        let core = try #require(parts.firstIndex { $0.tag == "TOWN" })
        let fiscal = try #require(parts.firstIndex { $0.tag == "FISC" })
        var town = city.town
        // Previous peak 10,030 after the residents moved away, remaining cash 123 cents.
        town.funds = Data([0, 0, 0, 0, 123, 0, 0, 0, 0, 0, 0, 0, 0, 46, 39, 0, 0])
        parts[core] = .init("TOWN", payload: try PropertyListEncoder().encode(town))
        parts[fiscal] = .init("FISC", version: 1, payload: town.funds)
        try Archive.write(to: file, header: header) { parts[$0] }
        let old = try Data(contentsOf: file)
        let migrated = try WorldFile.read(file)
        var bank = try migrated.town.treasury
        #expect(migrated.town.funds.count == 14 && bank.granted && bank.cash == 123)
        let entry = try bank.close(population: Treasury.threshold, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        #expect(entry.grant == 0 && bank.cash == 123)
        #expect(try Data(contentsOf: file) == old)
        town.funds[4] = 124
        parts[core] = .init("TOWN", payload: try PropertyListEncoder().encode(town))
        try Archive.write(to: file, header: header) { parts[$0] }
        #expect(throws: Violation.self) { _ = try WorldFile.read(file) }
    }
}
