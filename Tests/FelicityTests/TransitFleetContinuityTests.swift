import CivicCore
import Testing
@testable import Felicity

struct TransitFleetContinuityTests {
    private func service(_ mode: TransitKind, section: Section) throws -> (City, Network, StreetGraph) {
        let land = flatLab(2)
        var plan = Plan()
        try plan.make(.straight, [[-215, 0], [220, 0]], section, land)
        let network = try Network(plan, land: land)
        let graph = StreetGraph(plan, network)
        var line = Line(id: 1, mode: mode, stops: [[-114, 2], [120, 3]])
        line.fleet = LineFleet()
        try line.attachPosts(on: plan, network: network)
        var city = City(land: land, plan: plan, town: Town(sandbox: true))
        city.town.lines = [line]
        city.reviewTransit(graph, network: network)
        try #require(city.town.lines[0].dispatches != nil)
        return (city, network, graph)
    }

    @Test func emissionsReviewUsesNewAutomaticStockAndPreservesPinnedStock() throws {
        var (city, _, graph) = try service(.bus, section: .preset(.street))
        city.town.vehicles = FleetSelection(enabled: [.coachDuty: [.city12]])
        var pinned = city.town.lines[0]
        pinned.id = 2
        pinned.fleet?.vehicle = .cityBus
        city.town.lines.append(pinned)
        var law = TrafficLaw()
        law[.bus] = .electricOnly
        city.town.council = CouncilPolicy(law: law)
        city.validateTrips(graph)
        let automatic = city.town.lines[0]
        #expect(automatic.body == .batteryBus && automatic.intact && automatic.dispatches != nil)
        #expect(automatic.fleet?.vehicle == nil)
        #expect(city.town.lines[1].body == .cityBus && city.town.lines[1].dispatches == nil)
        city.dispatch(graph)
        #expect(city.traffic.running.map(\.line) == [1])
        city.town.council = nil
        city.validateTrips(graph)
        #expect(city.town.lines.allSatisfy { $0.body == .cityBus && $0.intact && $0.dispatches != nil })
    }

    @Test(arguments: [true, false])
    func depotChangeRespectsThePlatformSideAndRecoversWithoutRoadEdits(_ island: Bool) throws {
        var section = Section.busRapidTransit(elevated: false)
        if island {
            section = .preset(.street)
            section.parts = [Strip(.brtLane, direction: -1), Strip(.brtPlatform, width: 5.7), Strip(.brtLane)]
        }
        var (city, network, graph) = try service(.brt, section: section)
        let metres = try #require(city.town.lines[0].legMetres)
        city.town.vehicles = FleetSelection(enabled: [.coachDuty: [.link16]])
        city.town.prepareTransit(graph: graph)
        let changed = city.town.lines[0]
        #expect(changed.body == .articulated16)
        #expect(changed.intact == !island && (changed.dispatches == nil) == island)
        #expect((changed.callsAt?.first?.problem == .postDoors) == island)
        #expect(MobilityIndex.services(city.town, graph).isEmpty == island)
        city.reviewTransit(graph, network: network)
        city.town.vehicles = nil
        city.town.prepareTransit(graph: graph)
        let restored = city.town.lines[0]
        #expect(restored.intact && restored.dispatches != nil && restored.body == .brtExpress)
        #expect(restored.legMetres == metres)
        #expect(MobilityIndex.services(city.town, graph).count == 2)
        city.town.vehicles = FleetSelection(enabled: [.coachDuty: [.link16]])
        city.town.prepareTransit()
        #expect((city.town.lines[0].dispatches == nil) == island)
    }

    @Test func pausedTransitCoverageReflectsElevatorsAndScreening() throws {
        let land = flatLab(2)
        var plan = Plan()
        try plan.make(.straight, [[-600, 0], [600, 0]], .preset(.street), land)
        let network = try Network(plan, land: land)
        let graph = StreetGraph(plan, network)
        var town = Town(sandbox: true)
        try town.addMetro([[-140, 30], [140, 30]], tier: .deepBore,
                          land: land, net: network, colour: 0x128575, count: 3)
        let station = try #require(town.lines[0].route?.stops.first)
        town.prepareTransit(graph: graph)
        _ = town.coverage(graph)
        let initial = PassengerAccess.displayed(town, graph)
        try #require(!initial.isEmpty)
        town.metro?.stations[station]?.elevators = false
        let stairs = PassengerAccess.displayed(town, graph)
        #expect(stairs != initial && stairs == PassengerAccess.entrances(town, graph))
        _ = town.coverage(graph)
        town.council = CouncilPolicy(stationSecurity: true)
        let waiting = PassengerAccess.displayed(town, graph)
        #expect(waiting != stairs && waiting == PassengerAccess.entrances(town, graph))
        _ = town.coverage(graph)
        town.screeners = SecurityRoll(filled: town.metroWatch().posts)
        let staffed = PassengerAccess.displayed(town, graph)
        #expect(staffed != waiting && staffed == PassengerAccess.entrances(town, graph))
    }

    @Test func platformQueueFollowsDwellEditsAtFixedHeadway() throws {
        var town = Town(sandbox: true)
        town.hour = 8
        var line = Line(id: 1, mode: .bus, stops: [[0, 0], [150, 0], [300, 0], [450, 0]])
        line.fleet = LineFleet(dwell: 10, headway: 600, offset: 0)
        town.lines = [line]
        town.prepareTransit()
        let start = Int64(town.hour * 3600)
        let calls = [
            StationCall(FelCall(start: start, line: 1, back: 0, stop: 2, boarded: 6, alighted: 0,
                                aboard: 6, changing: 0, waited: 60, earned: 0, spare: 0)),
            StationCall(FelCall(start: start, line: 1, back: 0, stop: 3, boarded: 0, alighted: 6,
                                aboard: 0, changing: 0, waited: 0, earned: 0, spare: 0))
        ]
        town.calls = calls
        try town.validateBoardings()
        let post = StopPost(road: 1, side: 1, origin: [300, 0, 0], front: [1, 0], canopy: true,
                            services: [.init(line: 1, ordinal: 3, paint: 0)])
        var queue = PlatformQueue()
        let original = try #require(town.lines[0].dispatches)
        queue.refresh(calls, hour: town.hour, lines: [1: town.lines[0]])
        let oldArrival = Double(start) + Double(original.arrivals[2])
        #expect(queue.count(post, at: oldArrival) == 6)
        town.lines[0].fleet?.dwell = 60
        town.prepareTransit()
        let revised = try #require(town.lines[0].dispatches)
        try #require(town.calls == calls && revised.interval == original.interval)
        queue.refresh(calls, hour: town.hour, lines: [1: town.lines[0]])
        let arrival = Double(start) + Double(revised.arrivals[2])
        #expect(queue.count(post, at: oldArrival) == 0)
        #expect(queue.count(post, at: arrival) == 6)
        #expect(queue.count(post, at: arrival + 30) == 3)
    }
}
