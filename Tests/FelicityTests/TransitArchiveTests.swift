import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

@Suite(.serialized)
struct TransitArchiveTests {
    private func route() throws -> Line {
        var line = Line(id: 7, mode: .bus, stops: [[0, 0], [250, 0], [500, 0], [750, 0]])
        line.fleet = LineFleet(skipped: [1], offset: 3600)
        line.dispatches = line.timetable(Railway(), 8)
        try #require(line.dispatches != nil)
        return line
    }

    @Test func timetableUsesAnOrderedSubsetOfRealStops() throws {
        var line = try route()
        try #require(line.valid && line.dispatches?.stopIDs == [0, 2, 3])
        // The end platforms can be closed. A timetable need not include
        // the first or last stop, nor use the full set of station indices.
        line.dispatches = TransitReport(hour: 8, interval: 300, active: 2, journey: 125.5,
                                        stopIDs: [1, 2], arrivals: [0, 125.5])
        #expect(line.valid)
        let invalid: [(String, (inout TransitReport) -> Void)] = [
            ("empty", { $0.stopIDs = []; $0.arrivals = [] }),
            ("one stop", { $0.stopIDs = [0]; $0.arrivals = [0] }),
            ("negative", { $0.stopIDs = [-1, 1] }),
            ("out of bounds", { $0.stopIDs = [0, 4] }),
            ("overflow", { $0.stopIDs = [0, .max] }),
            ("repeated", { $0.stopIDs = [2, 2] }),
            ("reverse", { $0.stopIDs = [2, 1] }),
            ("missing time", { $0.arrivals = [0] }),
            ("wrong origin", { $0.arrivals = [1, 125.5] }),
            ("different terminal time", { $0.arrivals = [0, 125] }),
            ("zero section", { $0.stopIDs = [0, 2, 3]; $0.arrivals = [0, 0, 125.5] }),
            ("backwards", { $0.stopIDs = [0, 2, 3]; $0.arrivals = [0, 150, 125.5] }),
            ("invalid time", { $0.arrivals = [0, .nan] }),
            ("phase", { $0.phaseSecond = $0.interval }),
            ("capacity", { $0.bookedCapacity = -1 })
        ]
        for (name, change) in invalid {
            var next = line
            change(&next.dispatches!)
            #expect(!next.valid, "accepted \(name)")
        }
    }

    @Test func counterBoundsPrecedeTheNextDispatchAndSettlement() throws {
        let original = try route()
        let invalid: [(String, (inout Line) -> Void)] = [
            ("service clock", { $0.lastService = .min }),
            ("passenger total", { $0.riders = .max }),
            ("profit", { $0.profit = .min }),
            ("smoothed income", { $0.dispatches?.revenuePerHour = .max }),
            ("smoothed load", { $0.dispatches?.loadPerHour = .greatestFiniteMagnitude }),
            ("utilisation", { $0.dispatches?.utilisation = 1.01 }),
            ("wait", { $0.dispatches?.waiting = -1 }),
            ("bookings", { $0.dispatches?.boardings = .max }),
            ("transfers", { $0.dispatches?.changes = 1 }),
            ("fares", { $0.dispatches?.receipts = .max }),
            ("subsidy", { $0.dispatches?.expense = -1 }),
            ("peak", { $0.dispatches?.peak = -1 }),
            ("negative boardings", { $0.dispatches?.boardings = -1 }),
            ("negative stop count", { var row = Ridership(); row.board = -1; $0.readings = [row] }),
            ("stop counters", { var row = Ridership(); row.volume = .max; $0.readings = [row] })
        ]
        for (name, mutate) in invalid {
            var line = original
            mutate(&line)
            #expect(!line.valid, "accepted \(name)")
        }
    }

    @Test func regionalAndLocalPassengersMustEachBalanceInBothDirections() throws {
        var town = Town()
        town.lines = [try route()]
        for direction: Int32 in [0, 1] {
            func call(_ index: Int32, _ board: Int32, _ leave: Int32, _ load: Int32,
                      _ regionalIn: Int32, _ regional: Int32) -> StationCall {
                StationCall(FelCall(start: 28800, line: 7, back: direction, stop: direction == 0 ? index : 2 - index,
                                    boarded: board, alighted: leave, aboard: load, changing: 0, waited: 0,
                                    earned: 0, spare: (regional << 16) | regionalIn))
            }
            let start = call(0, 3, 0, 3, 1, 1), end = call(2, 0, 3, 0, 0, 0)
            // One local leaves, one regional boards. Stored order is arbitrary.
            town.calls = [end, start, call(1, 1, 1, 3, 1, 2)]
            try town.validateBoardings()
            for middle in [call(1, 0, 0, 3, 0, 3), call(1, 0, 0, 3, 0, 0),
                           call(1, 1, 1, 3, 1, 0), call(1, 3, 3, 3, 0, 1)] {
                town.calls = [start, middle, end]
                #expect(throws: Violation("badMetro")) { try town.validateBoardings() }
            }
        }
    }

    @Test func railOpeningSkipsOccupiedIdsAndRejectsBadEditsBeforePayment() throws {
        let marks = [-640, 0, 650].map { RailAnchor(point: [Float($0), 35], tier: .viaduct, design: .highSpeedHall) }
        let tool = TrackEngineer(land: flatLab(), lines: Railway(), maxSpeed: TransitBody.fast350.ratedSpeed, trunk: .fast350)
        let plan = try tool.regionalDesign(marks, ends: .exitBoth)
        var town = Town(sandbox: true)
        town.lines = [try route()]
        town.lineID = 7
        try town.validate()
        let id = try town.openRail(plan, color: 0x3665aa, charge: false)
        #expect(id == 8 && town.lineID == 9 && town.lines.map(\.id) == [7, 8])
        try town.validate()
        try town.validateTransit()
        for (cursor, color, fleet, title) in [(999_999_999, 1, 1, ""), (1, -1, 1, ""), (1, 1, 31, ""),
                                              (1, 1, 1, String(repeating: "沿", count: 81))] {
            var draft = Town(sandbox: true)
            draft.lineID = cursor
            let funds = draft.funds
            #expect(throws: Violation("badMetro")) {
                _ = try draft.openRail(plan, title: title, color: color, fleet: fleet)
            }
            #expect(draft.funds == funds && draft.lineID == cursor)
            #expect(draft.lines.isEmpty && draft.metro == nil && draft.gateways == nil)
        }
    }

    @Test func malformedLineNeverReplacesALiveCityAndInvalidPrimaryFallsBack() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "末班车.fel")
        var city = City(land: flatLab(), plan: Plan())
        city.town.lines = [try route()]
        city.town.lineID = 8
        city.tick = 300
        try WorldFile.write(city, to: url, mode: .dense)
        let original = try Data(contentsOf: url)
        var parts = [Archive.Part]()
        let header = try Archive.scan(url) { parts.append($0) }
        var bad = city
        bad.town.lines[0].dispatches?.stopIDs = [0, 2, 4]
        #expect(throws: Violation("badMetro")) { try WorldFile.write(bad, to: url) }
        try #require(try Data(contentsOf: url) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [url.lastPathComponent])

        // Re-encode all checksums. Only the world decoder can catch this.
        let i = try #require(parts.firstIndex { $0.tag == "LINE" })
        parts[i] = .init("LINE", payload: try PropertyListEncoder().encode(bad.town.lines))
        try Archive.write(to: url, header: header) { parts[$0] }
        let damaged = try Data(contentsOf: url)
        #expect(try Archive.scan(url) == header)
        #expect(throws: Violation("badMetro")) { _ = try WorldFile.read(url) }
        let (restored, recovered) = try WorldFile.recover(url)
        #expect(recovered)
        try WorldFile.verifySnapshot(restored, against: city)
        #expect(try Data(contentsOf: url) == damaged)
        #expect(try Data(contentsOf: Archive.generations(url)[1]) == original)
    }
}
