import Foundation
import FelicityContracts
import Testing
@testable import Felicity

struct TripPageTests {
    private func sample(count: Int = 6) -> Move {
        let path = (0..<count).map { i in
            V3(Float(i) * 0.125, Float(i % 29) * 0.625, i == 0 ? -0.0 : -Float(i) * 0.8125)
        }
        var move = Move(route: path, road: 1, rate: 2, kind: 9, length: 500,
                        destination: 21, origin: 11, alignment: (0..<count).map { $0 % 11 - 1 })
        move.driver = DriverState(id: 41)
        move.driver?.footOffset = -0.25
        move.progress = 0.375
        move.stops = [min(3, count - 1)]
        return move
    }

    @Test(arguments: [2, 173, TripPage.limit])
    func legacyAndPackedRoutesRetainPositions(count: Int) throws {
        let before = sample(count: count)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let packed = try encoder.encode(TripPage(before))
        let legacy = try encoder.encode(before)
        let decoder = PropertyListDecoder()
        for (version, payload) in [(UInt16(1), legacy), (TripPage.version, packed)] {
            let result = try TripPage.read(.init("TRIP", version: version, payload: payload), with: decoder)
            #expect(result.route == before.route && result.alignment == before.alignment)
            #expect(result.stops == before.stops && result.position == before.position)
            #expect(result.driver?.id == 41 && result.driver?.footOffset == -0.25)
            if version == TripPage.version {
                #expect(result.route[0].z.bitPattern == before.route[0].z.bitPattern)
            }
        }
        if count == TripPage.limit {
            #expect(packed.count < legacy.count)
            #expect(packed.count <= Archive.maximumPart)
        }
    }

    @Test func rejectPartialOrNonfiniteTripColumns() throws {
        let encoder = PropertyListEncoder()
        let decoder = PropertyListDecoder()
        let bytes = try encoder.encode(TripPage(sample()))
        let plist = try PropertyListSerialization.propertyList(from: bytes, format: nil)
        let original = try #require(plist as? [String: Any])
        for (key, invalid) in [("points", Data(count: 23)), ("points", Data(count: 12)),
                               ("points", Data(repeating: 255, count: 24)),
                               ("roads", Data(count: 7)), ("roads", Data(count: (TripPage.limit + 1) * 4))] {
            var altered = original
            altered[key] = invalid
            let malformed = try PropertyListSerialization.data(fromPropertyList: altered, format: .binary, options: 0)
            let part = Archive.Part("TRIP", version: TripPage.version, payload: malformed)
            #expect(throws: Violation.self) { try TripPage.read(part, with: decoder) }
        }
        #expect(throws: Violation.self) {
            try TripPage.read(.init("TRIP", version: 3, payload: bytes), with: decoder)
        }
        var bad = sample()
        bad.alignment[0] = Int.min
        #expect(throws: Violation.self) { try TripPage(bad) }
        #expect(throws: Violation.self) { try TripPage(sample(count: TripPage.limit + 1)) }
    }

    @Test func identityAndCounterChecksPrecedeTheSimulation() throws {
        var trip = sample()
        var traffic = Traffic()
        traffic.running = [trip]
        try traffic.restoreVehicleIDs()
        #expect(traffic.nextVehicle == 42)
        traffic.running.append(trip)
        #expect(throws: Violation.self) { try traffic.restoreVehicleIDs() }
        traffic.running.removeLast()
        traffic.nextVehicle = 25
        #expect(throws: Violation.self) { try traffic.restoreVehicleIDs() }
        trip.driver?.id = Int.max
        #expect(throws: Violation.self) { try trip.validateArchive() }
        var census = Census()
        census.settlement = Accounts()
        census.settlement?.opening = .min
        census.settlement?.tax = .max
        #expect(!census.validCounters)
    }
}
