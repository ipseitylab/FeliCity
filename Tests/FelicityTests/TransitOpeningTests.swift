import Testing
@testable import Felicity

struct TransitOpeningTests {
    @Test(arguments: [0, 8, 22])
    func downstreamBoardAndBookingsStartWithTheFirstOperatingRun(_ opening: Int) throws {
        // The two streets have no walking connection. Both residents leave
        // at minute zero and must board at the intermediate stop.
        let land = flatLab()
        var plan = Plan()
        for z: Float in [0, 1700] {
            try plan.make(.straight, [[-160, z], [160, z]], .preset(.street), land)
        }
        let graph = StreetGraph(plan, try Network(plan))
        var town = Town(sandbox: true)
        town.hour = opening
        town.lots = [
            Lot(id: 1, kind: .apartment, center: [0, 20], tangent: [1, 0], road: 1, index: 10, district: 0, born: -24),
            Lot(id: 2, kind: .stadium, center: [0, 1720], tangent: [1, 0], road: 2, index: 10, district: 0, born: -24)
        ]
        town.lots[0].residents = 2
        var people: Population = [Resident(42, 1, 0, 9000, 30000, 1, 90, 0),
                                  Resident(84, 1, 0, 9000, 30000, 1, 90, 0)]
        let restored = people.restoreIndexes(town.lots)
        try #require(restored)
        for id in [42, 84] { people.arrive(id, at: 1, day: 0) }
        let invited = people.invite(2, to: 2, hour: opening, purpose: .match, minimum: 0)
        try #require(invited.count == 2 && people.plannedVisits().allSatisfy { $0.leaveMinute == 0 })

        var line = Line(id: 1, mode: .bus, stops: [[-3200, 0], [0, 0], [0, 1700]], vehicles: 24, fare: 0)
        line.direction = .outboundOnly
        line.fleet = LineFleet(seats: 1, headway: 60, offset: 11, first: opening, last: (opening + 10) % 24)
        line.dispatches = line.timetable(Railway(), opening)
        town.lines = [line]
        let timetable = try #require(line.dispatches)
        try #require(timetable.arrivals[1] > Float(5 * timetable.interval))
        let first = Int64(opening * 3600 + 11)
        let rows = line.board(stop: 1, hour: opening, calendar: CityCalendar(), calls: [])
        #expect(rows.map(\.id.start) == [first, first + 60, first + 120])

        // The second rider must retry with a seat check after the first
        // fills the earliest run selected by the initial route search.
        let result = try MobilityIndex().perform(&people, graph: graph, traffic: Traffic(), town: town, prior: [])
        #expect(result.totals.transit == 2)
        #expect(result.calls.filter { $0.boarded > 0 }.map(\.start).sorted() == [first, first + 60])
    }

    @Test func railUndoAndRedoKeepSurvivingBorderSettingsAndTraffic() throws {
        let land = flatLab()
        var city = City(land: land, plan: Plan(), town: Town(sandbox: true))
        let marks = [-640, 0, 650].map { RailAnchor(point: [Float($0), 35], tier: .viaduct, design: .highSpeedHall) }
        let tool = TrackEngineer(land: land, lines: Railway(), maxSpeed: 350, trunk: .fast350)
        try city.town.openRail(tool.regionalDesign(marks, ends: .exitBoth), color: 0x3665aa, charge: false)
        let before = TransitSnapshot(city.town)
        try city.town.addMetro([[-240, -150], [240, -150]], tier: .subsurface,
                               land: land, net: Network(city.plan), colour: 0x111111, count: 3)
        let after = TransitSnapshot(city.town)
        try #require(city.town.gateways?.count == 2)
        city.town.gateways?[0].capacity = 53
        city.town.gateways?[0].lastOut = 46
        city.town.gateways?[1].enabled = false
        let current = city.town.gateways
        before.apply(&city)
        #expect(city.town.lines.count == 1 && city.town.gateways == current)
        city.town.gateways?[0].inbound = false
        let revised = city.town.gateways
        after.apply(&city)
        #expect(city.town.lines.count == 2 && city.town.gateways == revised)
        try city.town.validateTransit()
    }
}
