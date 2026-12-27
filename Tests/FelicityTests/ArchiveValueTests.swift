import Foundation
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct ArchiveValueTests {
    /// The checksum and the storage format can be valid even when the
    /// next settlement or a native conversion would trap on a saved value.
    @Test func rejectsUnusableMunicipalValuesBeforePreparingTheCity() throws {
        let checks: [(String, (inout Town) -> Void)] = [
            ("payroll", { $0.employed = Int.max }),
            ("credit limit", { $0.revenue = Int64.max }),
            ("spending projection", { $0.ema = Int64.max }),
            ("mobility fee", { $0.parkingPrice = Int.max }),
            ("career progress", { $0.xp = Int.max }),
            ("street receipts", { $0.roadIncome = Int64.min }),
            ("income history", { $0.history = [LedgerPoint(people: 1, revenue: -1, expenses: Int64.max)] }),
            ("accounting", { $0.closing = TreasuryAudit(opening: Int64.min, closing: Int64.max) }),
            ("water", { $0.water = .nan }),
            ("wind", { $0.environment.wind.y = .infinity }),
            ("air", { $0.environment.air[5] = .greatestFiniteMagnitude }),
            ("street wear", { $0.wear[1] = .nan }),
            ("road fee", { $0.rules[1] = Control(toll: Int.max) }),
            ("signal clock", { $0.rules[2] = Control(signal: true, cycle: Int.max) }),
            ("irrigation", { $0.irrigation = [DrawWater(point: [.nan, 0], amount: 1, contaminant: 0)] }),
            ("utility ledgers", {
                var totals = NetworkTotals()
                totals.starting = Int64.max
                totals.initialSewage = 1
                $0.reports = totals
            }),
            ("garage fee", {
                var lot = Lot(id: 1, kind: .garage, center: .zero, tangent: [1, 0], road: 0, index: -1, district: 0, born: 1)
                lot.parking = ParkingModule(fee: Int.max)
                $0.nextID = 2
                $0.lots = [lot]
            })
        ]
        for (name, change) in checks {
            var town = Town()
            change(&town)
            #expect(throws: Violation.self, "\(name)") { try town.validate() }
        }
    }

    @Test func invalidTrafficStateIsRejectedBeforeTheNextTick() throws {
        let checks: [(String, (inout Traffic) -> Void)] = [
            ("search radius", { $0.options = TrafficOptions(parkSearch: Int.max) }),
            ("street totals", { $0.counts[1] = Int.max }),
            ("lifetime counts", { $0.strategic = MobilityStats(); $0.strategic?.lifetime = Int64.max }),
            ("queue duration", { $0.counters = FlowCounters(seconds: .infinity) }),
            ("paid fares", { $0.counters = FlowCounters(paid: Int64.max) })
        ]
        for (name, change) in checks {
            var traffic = Traffic()
            change(&traffic)
            #expect(!traffic.validArchiveClock, "\(name)")
        }
    }

    @Test func validChecksumsWithUnsafeAccountsRecoverThePreviousCity() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "海湾 · Coast.fel")
        var city = City(land: flatLab(), plan: Plan())
        city.tick = 701
        try WorldFile.write(city, to: url, mode: .compact)
        var records = [Archive.Part]()
        let header = try Archive.scan(url) { records.append($0) }
        let i = try #require(records.firstIndex { $0.tag == "TOWN" })
        var town = try PropertyListDecoder().decode(Town.self, from: records[i].payload)
        town.ema = Int64.max
        records[i] = .init("TOWN", payload: try PropertyListEncoder().encode(town))
        try Archive.write(to: url, header: .init(tick: 702, seed: header.seed, count: records.count)) { records[$0] }
        #expect(try Archive.scan(url).tick == 702)
        #expect(throws: Violation.self) { try WorldFile.read(url) }
        let (restored, recovered) = try WorldFile.recover(url)
        #expect(recovered && restored.tick == 701 && restored.town.ema == 0)
        #expect(try Archive.scan(url).tick == 702)
    }
}
