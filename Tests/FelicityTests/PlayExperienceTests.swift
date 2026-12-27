import FelicityContracts
import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Suite(.serialized) @MainActor
struct PlayExperienceTests {
    private func studio() throws -> Studio {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(StopContinuityTests().bus())
        s.paused = true
        s.changeManagement(1)
        s.lineType = .bus
        return s
    }

    @Test func makeMoveUndoAndCloseLine() throws {
        let s = try studio()
        let old = s.city.town.lines[0]
        let balance = s.city.town.balance
        s.regionalClick([-240, 33])
        s.regionalClick([-120, 33])
        s.runKey(.stepBack)
        #expect(s.stops.count == 1)
        s.runKey(.finish)
        #expect(s.stops.count == 1 && s.city.town.lines.count == 1 && !s.canUndo)
        s.regionalClick([0, 33])
        s.regionalClick([250, 33])
        s.runKey(.finish)
        try #require(s.city.town.lines.count == 2, "Couldn't open line \(s.message)")
        let second = s.city.town.lines[1]
        #expect(s.stops.isEmpty && s.transit.selected == second.id && s.canUndo)
        #expect(second.dispatches != nil && second.intact)
        #expect(s.city.traffic.running.contains { $0.line == old.id })
        s.transitEdit { $0.name = "海岸线" }
        s.city.town.lines[0].fare = 213
        s.runKey(.undo)
        try #require(s.city.town.lines.count == 1 && s.canRedo)
        #expect(s.city.town.lines[0].fare == 213)
        #expect(!s.city.traffic.running.contains { $0.line == second.id })
        #expect(!s.built.geometry.roadside.stops.contains { $0.services.contains { $0.line == second.id } })
        s.runKey(.redo)
        try #require(s.city.town.lines.count == 2 && s.transit.selected == second.id)
        #expect(s.city.town.lines[1].name == "海岸线")
        #expect(s.built.geometry.roadside.stops.contains { $0.services.contains { $0.line == second.id } })
        s.transit.relocating = 1
        s.back()
        #expect(s.transit.relocating == nil && s.panel)
        s.transit.relocating = 1
        s.regionalClick([-91, 33])
        let moved = s.city.town.lines[1]
        try #require(moved.stops != second.stops && moved.intact, "Couldn't move stop \(s.message)")
        s.transitEdit { $0.fare = 254 }
        s.runKey(.undo)
        #expect(s.city.town.lines[1].stops == second.stops)
        #expect(s.city.town.lines[1].fare == 254)
        s.runKey(.redo)
        #expect(s.city.town.lines[1].stops == moved.stops)
        s.rerouteNewLine()
        #expect(s.city.town.lines.count == 1 && s.city.town.lines[0].fare == 213)
        #expect(s.city.traffic.running.contains { $0.line == old.id })
        #expect(!s.city.traffic.running.contains { $0.line == second.id })
        s.runKey(.undo)
        try #require(s.city.town.lines.count == 2)
        #expect(s.city.town.lines[1].stops == moved.stops && s.city.town.lines[1].fare == 254)
        s.runKey(.redo)
        #expect(s.city.town.lineID > second.id && s.city.town.lines.count == 1)
        #expect(s.city.town.balance == balance && s.paused)
        try s.city.town.validateTransit()
    }

    @Test func finishAndBackspaceUseTheActiveEditor() throws {
        let s = try studio()
        s.lineType = .subway
        s.regionalClick([-250, -110])
        s.regionalClick([250, -110])
        try #require(s.transit.anchors.count == 2 && s.transit.edit)
        s.runKey(.stepBack)
        #expect(s.transit.anchors.count == 1 && s.transit.proposal == nil && s.transit.problem == nil)
        s.runKey(.finish)
        #expect(s.transit.anchors.count == 1 && s.city.town.lines.count == 1)
        s.lineType = .ferry
        s.regionalClick([200, 200])
        s.regionalClick([200, 200])
        #expect(s.stops.count == 1 && s.transit.anchors.isEmpty)
        s.runKey(.stepBack)
        #expect(s.stops.isEmpty)
    }

    @Test func railConstructionLeavesOtherServicesInMotion() throws {
        var c = try StopContinuityTests().bus()
        let before = TransitSnapshot(c.town)
        let n = try Network(c.plan, land: c.land)
        try c.town.addMetro([[-240, -150], [240, -150]], tier: .subsurface,
                            land: c.land, net: n, colour: 0x111111, count: 3)
        let after = TransitSnapshot(c.town)
        c.town.lines[0].name = "Uptown"
        before.apply(&c)
        #expect(c.traffic.running.contains { $0.line == 1 })
        #expect(c.town.lines.count == 1 && c.town.lines[0].name == "Uptown")
        after.apply(&c)
        #expect(c.town.lines.count == 2 && c.town.lines[0].name == "Uptown")
        #expect(c.traffic.running.contains { $0.line == 1 })
        try c.town.validateTransit()
    }

    @Test func thePreviewAndFinishedRadioStationMatch() async throws {
        let s = try studio()
        s.chooseCivic(.site)
        s.wholeRow = false
        for radio in ExchangeNode.stations {
            let asset = BuildingAsset(.telecom, radio.grade, radio: radio)
            s.chooseAsset(asset)
            let positions = (-17...17).map { V2(Float($0 * 20), -18) }
            let position = try #require(positions.first { s.projectSite($0).issue == nil })
            let quote = s.projectSite(position)
            let index = s.city.town.lots.count
            s.draft = Draft(cursor: position)
            s.click()
            try await waitForEdits(s)
            try #require(s.city.town.lots.count == index + 1, "Failed to place \(radio) \(s.message)")
            let lot = s.city.town.lots[index]
            #expect(quote.lot.engineer.phone == radio && lot.engineer.phone == radio)
            #expect(quote.cost == asset.totalPrice)
            #expect(lot.appearance == asset)
        }
    }
}
