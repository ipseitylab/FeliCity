import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct ResidentParkingArchiveTests {
    private func sample() throws -> City {
        var city = City(land: flatLab(), plan: Plan())
        var lot = Lot(id: 1, kind: .apartment, center: [100, 20], tangent: [1, 0],
                      road: 0, index: -1, district: 0, born: 0)
        lot.residents = 2
        city.town.lots = [lot]
        city.town.nextID = 2
        guard city.town.reconcile(), lot.spaces > 2 else { throw Violation("fixture") }
        city.census.arrivals = 2
        city.census.serial = 2
        city.people = [Resident(1, 1, 0, 9000, 100, 2, 95, 0), Resident(2, 1, 0, 9100, 100, 2, 95, 0)]
        var cards = [FelCard(), FelCard()]
        for i in cards.indices {
            cards[i].household = 1
            cards[i].residence = 1
            cards[i].location = 1
            cards[i].parked = Int64(4096 + i)
            cards[i].homeBay = cards[i].parked
        }
        try city.people.load(.init("PHIS", payload: cards.withUnsafeBytes { Data($0) }))
        guard city.people.restoreIndexes(city.town.lots) else { throw Violation("fixture") }
        return city
    }

    @Test func curbClaimsSurviveSnapshotsAndRecoveryIsIdempotent() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "车位.fel")
        var city = try sample()
        let curb = -(1_000_000_000 << 32)
        let booked = city.people.reserveForDriver(1, key: curb)
        let repeated = city.people.reserveForDriver(1, key: curb)
        #expect(booked && repeated && city.people.taken(curb) && !city.people.taken(4096))
        try WorldFile.write(city, to: file, mode: .dense)
        let saved = try WorldFile.read(file)
        #expect(saved.people == city.people && saved.people.taken(curb))
        var live = saved.people
        let conflict = live.reserveForDriver(2, key: curb)
        #expect(!conflict && live == saved.people && live.taken(4097))
        for _ in 0..<3 {
            let recovered = live.reserveForDriver(1, key: 0)
            #expect(recovered && live.card(1)?.parked == 4096 && live.validReservations)
        }
        let reused = live.reserveForDriver(2, key: curb)
        #expect(reused && live.validReservations && live.card(2)?.parked == Int64(curb))
        #expect(saved.people.card(1)?.parked == Int64(curb) && saved.people.validReservations)
    }

    @Test func duplicateClaimsFailBeforeRotationAndRecoverFromAChecksummedFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "Claims.fel")
        var city = try sample()
        for tick in 1...3 {
            city.tick = UInt64(tick)
            try WorldFile.write(city, to: file)
        }
        let slots = Archive.generations(file)
        let original = try slots.map { try Data(contentsOf: $0) }
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        let index = try #require(parts.firstIndex { $0.tag == "PHIS" })
        for key: Int64 in [-49_370_012, 4096, 8192] {
            var broken = city
            var cards = try [#require(city.people.card(1)), #require(city.people.card(2))]
            cards[0].parked = key
            cards[1].parked = key
            let page = Archive.Part("PHIS", payload: cards.withUnsafeBytes { Data($0) })
            try broken.people.load(page)
            #expect(throws: Violation.self) { try WorldFile.write(broken, to: file) }
            let unchanged = try slots.map { try Data(contentsOf: $0) }
            #expect(unchanged == original)
            parts[index] = page
        }
        try Archive.write(to: file, header: header) { parts[$0] }
        #expect(try Archive.scan(file) == header)
        let (restored, fallback) = try WorldFile.recover(file)
        #expect(fallback && restored.people == city.people && restored.people.validReservations)
    }
}
