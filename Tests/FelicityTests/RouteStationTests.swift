import Foundation
import FelicityContracts
import Testing
import simd
@testable import Felicity

struct RouteStationTests {
    private func approach() -> Move {
        let points: [V3] = [[-12_880, 3, 0], [0, 3, 0], [30, 3, 0], [31, 3, 0], [190, 3, 0]]
        var m = Move(route: points, road: 2, distance: 12_895, rate: 0, kind: 0,
                     length: points.metres, destination: 9, origin: 4, cursor: 2, progress: 0.5)
        m.driver = DriverState(id: 21)
        m.guide = Itinerary(user: .privateCar, distance: points.metres)
        return m
    }

    @Test func residualAtAStopLineCannotMoveOnlyTheBody() {
        var car = approach()
        let before = car
        car.rate = 0.0015616417
        for _ in 0..<10_000 { _ = car.advance(0.1) }
        #expect(car.distance == before.distance)
        #expect(car.position == before.position && car.cursor == before.cursor)
    }

    @Test func routeAndOdometerStayTogetherThroughSlowTraffic() {
        var car = approach()
        let before = car
        car.rate = 0.21
        for _ in 0..<6_000 { _ = car.advance(0.1) }
        #expect(car.cursor == 4)
        #expect(abs(car.distance - before.distance - 126) < 0.01)
        #expect(abs(car.distance - before.distance - (car.position.x - before.position.x)) < 0.01)
        car.rate = 20
        let arrived = car.advance(10)
        #expect(arrived)
        #expect(car.position == car.route.last && abs(car.distance - car.length) < 0.01)
    }

    @Test func previousBuildKeepsTheBodyAndRepairsOnlyMatchingStations() throws {
        var car = approach()
        let station = car.distance
        car.distance -= 16.5
        car.wait = 10_000
        car.stops = [3]
        func readLegacy(_ car: Move) throws -> Move {
            let data = try PropertyListEncoder().encode(car)
            return try TripPage.read(.init("TRIP", version: 1, payload: data), with: PropertyListDecoder())
        }
        let fixed = try readLegacy(car)
        #expect(fixed.distance == station && fixed.position == car.position)
        #expect(fixed.stops == car.stops && fixed.driver?.id == car.driver?.id)
        #expect(fixed.wait == car.wait && fixed.guide == car.guide)
        car.length += 200
        car.guide?.distance = car.length
        let differentScale = try readLegacy(car)
        #expect(differentScale.distance == car.distance)
    }

    @Test func oldPassKeepsItsLaneChangePhaseWhenRepairingTheStation() throws {
        for shift: Float in [-0.9,26.4] {
            var car=approach()
            car.distance -= shift
            car.driver?.weave=LaneExcursion(lane:12,lateral:3.3,enter:car.distance-6,until:car.distance+67,run:19)
            let original=car
            car.restoreLegacyStation()
            #expect(car.distance==car.routeStation)
            #expect(simd_distance(car.position,original.position)<0.001)
            let weave=try #require(car.driver?.weave)
            #expect(weave.valid && abs(weave.enter-(car.distance-6))<0.001)
            #expect(abs(weave.until-car.distance-67)<0.001)
            try car.validateArchive()
        }
    }

    @Test func savedRoundingCarriesThroughTheNextTrafficStep() throws {
        var car = approach()
        car.rate = 0.21
        _ = car.advance(0.1)
        let part = Archive.Part("TRIP", version: TripPage.version, payload: try PropertyListEncoder().encode(TripPage(car)))
        var restored = try TripPage.read(part, with: PropertyListDecoder())
        #expect(restored.distanceCarry != nil && restored.distanceCarry == car.distanceCarry)
        for _ in 0..<100 {
            _ = car.advance(0.1)
            _ = restored.advance(0.1)
        }
        #expect(restored.distance == car.distance && restored.position == car.position)
        restored.distanceCarry = 0.25
        #expect(throws: Violation.self) { try restored.validateArchive() }
    }

    @Test func oldVehicleInsideAJunctionRetainsOccupancyButStagingStillWaits() throws {
        let lab = try MotorLab([.tower, .office], step: 208)
        let graph = lab.graph.lanes
        let n = try #require(graph.turns.indices.first)
        let turn = graph.turns[n], link = graph.junctions[turn.junction].node.links[turn.local]
        for (line, staged, expected) in [(12_890, false, true), (12_898, false, false), (12_890, true, false)] {
            var car = approach()
            car.distance = 12_885
            car.guide?.gates = [SignalGate(junction: turn.junction, link: n, source: link.from, target: link.to,
                                           turn: turn.turn, line: Float(line), exit: 12_915, fee: 0)]
            car.driver?.stageStop = staged ? 12_895 : nil
            car.restoreLegacyStation()
            #expect(car.driver?.granted == expected && car.distance == 12_895)
        }
    }
}
