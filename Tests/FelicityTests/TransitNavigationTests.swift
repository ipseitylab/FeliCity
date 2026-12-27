import Metal
import Testing
@testable import Felicity

@MainActor @Suite(.serialized)
struct TransitNavigationTests {
    @Test func automaticDepotChangeReplacesTheRunningVehicleAndItsCapacity() throws {
        var lab = try MotorLab([.station, .station])
        lab.city.town.lots[0].fleet = FleetSelection(enabled: [.coachDuty: [.link16]])
        lab.city.town.lots[1].fleet = FleetSelection(enabled: [.coachDuty: [.shuttle8]])
        var line = Line(id: 4, mode: .bus, stops: [[-360, 0], [81, 0], [405, 0]])
        line.fleet = LineFleet(depot: 1)
        try line.attachPosts(on: lab.city.plan, network: Network(lab.city.plan))
        lab.city.town.lines = [line]
        lab.city.town.lineID = 5
        lab.city.town.prepareTransit(graph: lab.graph)
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()))
        try studio.changeCity(lab.city)
        studio.lineType = .bus
        studio.city.dispatch(studio.built.streets)
        let initial = try #require(studio.city.traffic.running.first { $0.line == line.id })
        try #require(initial.model == .link16 && initial.driver?.departure?.limit == 116)

        studio.transitEdit { $0.fleet?.depot = 2 }
        let updated = try #require(studio.city.town.lines.first)
        #expect(updated.fleet?.vehicle == nil && updated.body == .feeder8)
        #expect(updated.dispatches?.bookedCapacity == 39)
        #expect(!studio.city.traffic.running.contains { $0.line == line.id })
        studio.city.dispatch(studio.built.streets)
        let next = try #require(studio.city.traffic.running.first { $0.line == line.id })
        #expect(next.model == .shuttle8 && next.driver?.departure?.limit == 39)
    }

    @Test func locatingAStopCancelsQueuedMovementAndKeepsTheLineDraft() throws {
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()))
        try studio.changeCity(StopContinuityTests().bus())
        let line = try #require(studio.city.town.lines.first)
        let draft: [V2] = [[-180, 0], [80, 0]]
        studio.stops = draft
        studio.setViewAngle(lens: 62)
        studio.queuePointerZoom(-0.095, point: [780, 460], viewport: [1440, 900], wheel: true)
        studio.orbitByMouse(dx: 12, dy: 4)
        try #require(studio.gestures.pending)

        studio.selectTransitSite(1, line)
        let located = studio.viewRig.camera
        #expect(studio.transit.station == 1 && studio.stops == draft)
        #expect(located.mode == .orbit && located.focus.plane == line.stops[1])
        #expect(located.range == 292 && located.yaw == 0.26 && located.pitch == 0.89)
        #expect(located.fov == 62 && studio.fov == located.fov)
        #expect(!studio.gestures.pending && studio.cameraControls.pointer == nil)
        for _ in 0..<30 { studio.movePointerCamera(1 / 60) }
        #expect(studio.viewRig.camera == located)
    }
}
