import CivicCore
import Foundation
import Testing
import FelicityContracts
@testable import Felicity

/// The file layer has already verified all lengths, checksums and page numbers.
/// These tests exercise damage that is only visible to the world decoder.
@Suite(.serialized)
struct SnapshotConsistencyTests {
    private func withSlot(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "城湾 · Resume.fel"))
    }

    private func sample() -> City {
        var city = City(land: flatLab(), plan: Plan())
        city.tick = 731
        for id in 1...2 {
            city.town.lots.append(Lot(id: id, kind: .garage, center: [Float(id * 100), 20],
                                      tangent: [1, 0], road: 0, index: -1, district: 0, born: 1))
            city.traffic.parked[id] = Parking(pose: .zero, attitude: .zero, road: 0, release: id)
            city.roadFlow.append(LinkMeter())
        }
        city.town.nextID = 3
        city.traffic.penalties = [PenaltyNotice(actor: 1, ward: 0, kind: .shoulder),
                                  PenaltyNotice(actor: 2, ward: 1, kind: .illegalParking)]
        return city
    }

    private func decode(_ parts: [Archive.Part]) throws -> City {
        let reader = WorldFile.Reader()
        for part in parts { try reader.accept(part) }
        return try reader.assembled(tick: 731)
    }

    @Test func droppingARowFromTheFinalPageCannotSilentlyChangeTheCity() throws {
        try withSlot { url in
            let city = sample()
            try WorldFile.write(city, to: url, mode: .dense)
            var pages = [Archive.Part]()
            let header = try Archive.scan(url) { pages.append($0) }
            let encoder = PropertyListEncoder()
            let shortened = try [
                "LOTS": encoder.encode(Array(city.town.lots.prefix(1))),
                "BAYS": encoder.encode(city.traffic.parked.filter { $0.key == 2 }),
                "FINE": encoder.encode(Array((city.traffic.penalties ?? []).prefix(1))),
                "VOLS": city.roadFlow.prefix(1).withUnsafeBytes { Data($0) }
            ]
            for (tag, bytes) in shortened {
                let altered = pages.map { $0.tag == tag ? Archive.Part(tag, payload: bytes) : $0 }
                #expect(throws: Violation.self, "short \(tag)") { _ = try decode(altered) }
            }

            // Write a real damaged primary with a *new*, correct CRC and SHA.
            let damaged = pages.map { $0.tag == "LOTS" ? Archive.Part("LOTS", payload: shortened["LOTS"]!) : $0 }
            try Archive.write(to: url, header: .init(tick: 732, seed: header.seed, count: damaged.count)) { damaged[$0] }
            let bytes = try Data(contentsOf: url)
            #expect(try Archive.scan(url).tick == 732)
            let (copy, recovered) = try WorldFile.recover(url)
            #expect(recovered && copy.tick == 731 && copy.town.lots == city.town.lots)
            #expect(try Data(contentsOf: url) == bytes)
        }
    }

    @Test func legacyWithoutRowCountsStillLoadsAndKnownTablesCannotBypassInventory() throws {
        try withSlot { url in
            let city = sample()
            try WorldFile.write(city, to: url)
            var pages = [Archive.Part]()
            try Archive.scan(url) { pages.append($0) }
            let i = try #require(pages.firstIndex { $0.tag == "META" })
            var meta = try #require(try PropertyListSerialization.propertyList(from: pages[i].payload, format: nil) as? [String: Any])
            func replaceMeta() throws {
                pages[i] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
            }
            let declaredPages = try #require(meta["requiredPages"])
            meta.removeValue(forKey: "requiredPages")
            try replaceMeta()
            // Readers also accept a complete v1 table set with just the
            // row inventory. Its presence must still protect core tables.
            #expect(try decode(pages).town.lots == city.town.lots)
            for missing in ["FLOW", "WMET", "POPS", "PROP"] {
                let partial = pages.filter { $0.tag != missing }
                #expect(throws: Violation.self) { _ = try decode(partial) }
            }
            meta["requiredPages"] = declaredPages
            meta.removeValue(forKey: "recordCounts")
            try replaceMeta()
            pages.removeAll { $0.tag == "CAMR" }
            pages.append(.init("XFTR", version: 99, required: false, payload: Data([5])))
            #expect(try decode(pages).town.lots == city.town.lots)
            var inventory = try #require(meta["requiredPages"] as? [String: Int])
            inventory.removeValue(forKey: "FINE")
            meta["requiredPages"] = inventory
            try replaceMeta()
            let k = try #require(pages.firstIndex { $0.tag == "FINE" })
            pages[k] = .init("FINE", required: false, payload: pages[k].payload)
            #expect(throws: Violation.self) { _ = try decode(pages) }
            meta.removeValue(forKey: "requiredPages")
            pages[k] = .init("FINE", payload: pages[k].payload)
            try replaceMeta()
            #expect(try decode(pages).traffic.penalties == city.traffic.penalties)
        }
    }

    @Test func unsafeMunicipalTablesFailBeforeSimulationOrInspection() throws {
        let cases: [(String, (inout Town) -> Void)] = [
            ("tourist income", { $0.lots[0].visitorSales = .max }),
            ("negative hotel and event revenue", { $0.market.income = -1 }),
            ("unbounded hotel and event revenue", { $0.market.income = .max }),
            ("negative visitor count", { $0.market.visitors[.arena] = -1 }),
            ("unbounded visitor count", { $0.market.visitors[.arena] = .max }),
            ("reported profit", { $0.lots[0].profit = .min }),
            ("payroll", {
                var settlement = PlaceLedger(FelPlace())
                settlement.payroll = .max
                $0.lots[0].settlement = settlement
            }),
            ("household consumption", {
                var settlement = PlaceLedger(FelPlace())
                settlement.consumption = .max
                $0.lots[0].settlement = settlement
            }),
            ("school census", { $0.schoolReport = SchoolCensus(bands: [.max, 1, 0, 0]) }),
            ("bicycle accounts", {
                $0.cycleReport = CycleReport($0)
                $0.cycleReport?.total.storageCost = .max
                $0.cycleReport?.total.fieldCost = 1
            }),
            ("delivery day", { $0.orders = DeliveryDesk(daily: .max) }),
            ("delivery month", { $0.orders = DeliveryDesk(monthly: [.max, 1]) }),
            ("utility generation", { $0.turbinePower = [1: .infinity] }),
            ("outside traffic", { $0.gateways = [OutsideLink(id: 1, mode: .highwayGate, road: 1, far: false, lastIn: .max)] })
        ]
        let base = sample().town
        try base.validate()
        for (name, mutate) in cases {
            var town = base
            mutate(&town)
            #expect(throws: Violation.self, "\(name)") { try town.validate() }
        }
    }

    @Test func invalidConstructionCannotCreateAnUnsaveableLot() throws {
        let context = try MotorLab([])
        let graph = context.graph, land = context.city.land, network = try Network(context.city.plan)
        var town = context.city.town
        let cash = town.funds
        let bad: [V2] = [[.nan, 0], [.infinity, 1], [0, -.infinity], [0, .greatestFiniteMagnitude]]
        for point in bad {
            #expect(graph.closest(point) == nil)
            let preview = town.proposal(point, asset: BuildingAsset(.retail, .district), district: 0,
                                        net: network, streets: graph, land: land)
            #expect(!preview.valid && preview.base.isFinite)
            #expect(throws: Violation.self) {
                try town.zone(point, as: .retail, in: 0, net: network, streets: graph, land: land)
            }
        }
        #expect(town.lots.isEmpty && town.funds == cash && town.nextID == 1)
        #expect(graph.closest(.zero, limit: .greatestFiniteMagnitude) == graph.closest(.zero))
        town.nextID = 999_999_999
        #expect(throws: Violation.self) {
            try town.zone([0, 24], as: .retail, in: 0, net: network, streets: graph, land: land)
        }
        #expect(town.lots.isEmpty && town.funds == cash && town.nextID == 999_999_999)
        try town.validate()
    }

    @Test func anInvalidTripNeverConsumesAnIDOrLeavesAPartialVehicle() throws {
        let route = Journey(points: [[0, 3, 0], [35, 3, 0]], roads: [1], seconds: 5)
        var traffic = Traffic()
        traffic.nextVehicle = Traffic.maxArchiveVehicleID - 1
        var bad = route
        bad.points[1].x = .infinity
        let results = [
            traffic.add(route, origin: .min, to: 1, kind: 0),
            traffic.add(route, origin: 1, to: 2, kind: 0, rate: .nan),
            traffic.add(route, origin: 1, to: 2, kind: 0, offset: 2),
            traffic.add(route, origin: 1, to: 2, kind: 0, passenger: .max),
            traffic.add(route, origin: 1, to: 2, kind: 0, shipment: -1),
            traffic.add(bad, origin: 1, to: 2, kind: 0)
        ]
        #expect(!results.contains(true) && traffic.running.isEmpty)
        #expect(traffic.nextVehicle == Traffic.maxArchiveVehicleID - 1)
        let added = traffic.add(route, origin: -1, to: 2, kind: 0)
        #expect(added && traffic.nextVehicle == Traffic.maxArchiveVehicleID)
        let car = try #require(traffic.running.first)
        try car.validateArchive()
        traffic.running = []
        let full = traffic.add(route, origin: 1, to: 2, kind: 0)
        #expect(!full && traffic.running.isEmpty && traffic.validArchiveClock)
        traffic.nextVehicle = nil
        traffic.departures = [car]
        let reused = traffic.add(route, origin: 1, to: 2, kind: 0)
        #expect(!reused && traffic.running.isEmpty)
    }

    @Test func equalRowCountsCannotHideDifferentSimulationState() throws {
        var city = sample()
        let route = Journey(points: [[0, 3, 0], [35, 3, 0]], roads: [1], seconds: 5)
        let added = city.traffic.add(route, origin: 1, to: 2, kind: 0)
        try #require(added && city.traffic.running.first?.driver != nil)
        city.traffic.parkingLedger = GarageLedger(earned: 15)
        city.town.publicWorks = PublicWorks()
        let changes: [(inout City) -> Void] = [
            { $0.town.hour += 1 }, { $0.town.roadIncome += 1 },
            { $0.town.market.income += 1 }, { $0.town.market.eventTicket += 1 },
            { $0.town.market.visitors[.arena, default: 0] += 1 },
            { $0.town.publicWorks?.enabled.toggle() }, { $0.town.publicWorks?.next += 1 },
            { $0.traffic.arrivals += 1 }, { $0.traffic.parkingLedger?.earned += 1 },
            { $0.traffic.running[0].driver?.riders += 1 },
            { $0.traffic.running[0].driver?.feePaid += 1 }
        ]
        for change in changes {
            var altered = city
            change(&altered)
            #expect(altered.archiveRecordCounts == city.archiveRecordCounts)
            #expect(throws: Violation.self) { try WorldFile.verifySnapshot(altered, against: city) }
        }
    }

    @Test func aMissingPendingReceiptCannotEraseAPayment() throws {
        try withSlot { slot in
            var city = sample()
            city.traffic.parkingLedger = GarageLedger(charging: [1: 15, 2: 35], earned: 50)
            city.traffic.handoffs = [.init(id: 1, vehicle: 11, atDoor: true),
                                     .init(id: 2, vehicle: 11, atDoor: false)]
            try WorldFile.write(city, to: slot)
            var pages = [Archive.Part]()
            try Archive.scan(slot) { pages.append($0) }
            let index = try #require(pages.firstIndex { $0.tag == "FLOW" })
            let original = try PropertyListDecoder().decode(Traffic.self, from: pages[index].payload)
            for payment in [false, true] {
                var flow = original
                if payment { flow.parkingLedger?.charging.removeValue(forKey: 2) }
                else { flow.handoffs?.removeLast() }
                #expect(flow.validArchiveClock)
                pages[index] = .init("FLOW", payload: try PropertyListEncoder().encode(flow))
                #expect(throws: Violation.self) { _ = try decode(pages) }
            }
        }
    }

    @Test func malformedPendingReceiptsCannotBeAppliedToAnotherResidentOrOrder() throws {
        let cases: [(String, (inout Traffic) -> Void)] = [
            ("resident", { $0.transfers = [.init(actor: Int.max, destination: 1, interrupted: false, releaseBay: nil)] }),
            ("address", { $0.transfers = [.init(actor: 1, destination: Int.max, interrupted: false, releaseBay: nil)] }),
            ("delivery", { $0.handoffs = [.init(id: -1, vehicle: 1, atDoor: true)] }),
            ("freight", { $0.cargoReceipts = [.init(order: 1, vehicle: .max, returned: false)] }),
            ("duplicate freight", { $0.cargoReceipts = [.init(order: 7, vehicle: 5, returned: false),
                                                        .init(order: 7, vehicle: 6, returned: true)] }),
            ("duplicate parcel", { $0.handoffs = [.init(id: 1, vehicle: 3, atDoor: true),
                                                  .init(id: 1, vehicle: 3, atDoor: false)] }),
            ("inline penalty", { $0.penalties = [.init(actor: .max, ward: 0, kind: .shoulder)] }),
            ("parking", { $0.parkingLedger = GarageLedger(charging: [4: Int64(Int32.max) + 1]) }),
            ("service", { $0.reports = [.init(job: 0, interrupted: false)] }),
            ("conflicting service", { $0.reports = [.init(job: 5, interrupted: false), .init(job: 5, interrupted: true)] })
        ]
        try withSlot { url in
            try WorldFile.write(sample(), to: url)
            var pages = [Archive.Part]()
            try Archive.scan(url) { pages.append($0) }
            let index = try #require(pages.firstIndex { $0.tag == "FLOW" })
            let flow = try PropertyListDecoder().decode(Traffic.self, from: pages[index].payload)
            for (name, mutate) in cases {
                var invalid = flow
                mutate(&invalid)
                #expect(!invalid.validArchiveClock, "\(name)")
                pages[index] = .init("FLOW", payload: try PropertyListEncoder().encode(invalid))
                #expect(throws: Violation.self, "\(name)") { _ = try decode(pages) }
            }
        }
    }
}
