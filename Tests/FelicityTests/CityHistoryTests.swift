import Metal
import Testing
@testable import Felicity

struct CityHistoryTests {
    @Test @MainActor func undoDemolitionDoesNotBuildOverNewHousing() async throws {
        let land = flatLab(3)
        var plan = Plan()
        try plan.make(.straight, [[-350, 0], [350, 0]], .preset(.street), land)
        let net = try Network(plan, land: land), graph = StreetGraph(plan, net)
        var city = City(land: land, plan: plan, town: Town(sandbox: true))
        let area = PlanningArea(id: 1, outline: Boundary(ring: [[-200,-60], [200,-60], [200,60], [-200,60]]),
                                district: 0, base: .apartment, edition: .local, credits: 12)
        _ = try city.town.regulate(area, land: land)
        city.town.hour = 12
        _ = city.town.developSites(net, graph, land: land)
        let first = try #require(city.town.lots.first)
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        try studio.changeCity(city)
        studio.chooseCivic(.demolish)
        studio.townClick(first.center)
        try await waitForEdits(studio)
        try #require(studio.canUndo && !studio.city.town.lots.contains { $0.id == first.id })
        studio.city.town.hour = 18
        _ = studio.city.town.developSites(net, graph, land: land)
        let occupied = studio.city.town.lots
        try #require(occupied.contains { Plot(first).overlaps(Plot($0)) })
        let balance = studio.city.town.balance
        studio.move(true)
        try await waitForEdits(studio)
        #expect(studio.message == "plotOccupied")
        #expect(studio.city.town.lots == occupied && studio.city.town.balance == balance)
        #expect(studio.canUndo && !studio.canRedo)
    }

    @Test func redoDistinguishesNewObstaclesFromAnExistingOverlap() throws {
        var city = City(land: flatLab(), plan: Plan())
        let original = BuildingAsset(.retail, .local).makeLot(id: 1, at: .zero, road: 0)
        var copy = original
        copy.id = 2
        city.town.lots = [original, copy]
        city.town.nextID = 3
        var history = History()
        try history.push(Edit(sites: [], after: [copy], balanceChange: 0), nextLotID: 3)
        try #require(history.move(&city, undo: true))
        var newer = original
        newer.id = 3
        city.town.lots.append(newer)
        city.town.nextID = 4
        #expect(!history.move(&city, undo: false))
        #expect(city.town.lots == [original, newer] && history.canRedo)
        city.town.lots[1].center.x += 150
        try #require(history.move(&city, undo: false))
        #expect(city.town.lots.map(\.id) == [1, 2, 3])
    }

    @Test func workshopTransformUndoKeepsNewIncomeInventoryAndOccupants() throws {
        let first = BuildingAsset(.mixed, .district).makeLot(road: 0)
        let second = BuildingAsset(.retail, .local).makeLot(id: 2, at: [60, 0], road: 0)
        let moved = [first, second].map { original in
            var lot = original
            lot.center.y += 42
            lot.tangent = [0, 1]
            lot.road = 12
            lot.index = 7
            lot.district = 2
            lot.tint = 0x604020
            lot.foundationOffset = 0.5
            return lot
        }
        var city = City(land: flatLab(), plan: Plan())
        city.town.lots = moved
        city.town.nextID = 3
        var history = History()
        try history.push(Edit(sites: [first, second], after: moved, balanceChange: 0))
        city.town.lots[0].residents = 5
        city.town.lots[1].cash += 1800
        city.town.lots[1].stock = [.grain: 34]
        city.town.exchange.mined = 34
        let reconciled = city.town.reconcile()
        try #require(reconciled)
        let active = city.town.lots
        try #require(history.move(&city, undo: true))
        var original = [first, second]
        original[0].residents = 5
        original[1].cash += 1800
        original[1].stock = [.grain: 34]
        #expect(city.town.lots == original && city.town.population == 5)
        #expect(city.town.exchange.changes == nil)
        try #require(history.move(&city, undo: false))
        #expect(city.town.lots == active && city.town.exchange.changes == nil)
    }

    @Test func undoAndRedoSettingsKeepLaterSettlementAndInventory() throws {
        var city = City(land: flatLab(), plan: Plan())
        let original = Lot(id: 1, kind: .waterworks, center: .zero, tangent: [1, 0],
                           road: 0, index: 0, district: 0, born: 0)
        var configured = original
        configured.plant = Engineering(capacity: 55)
        var history = History()
        try history.push(Edit(sites: [original], after: [configured], balanceChange: 0))
        city.town.lots = [configured]
        city.town.nextID = 2
        city.town.lots[0].cash += 4_000
        city.town.lots[0].delivery = Availability(storage: 1_357)
        city.town.lots[0].stock = [.grain: 25]
        city.town.exchange.imported = 25
        var expected = city.town.lots[0]
        expected.plant = nil
        try #require(history.move(&city, undo: true))
        #expect(city.town.lots == [expected])
        #expect(city.town.exchange.changes == nil)

        city.town.lots[0].damaged = true
        expected.damaged = true
        expected.plant = configured.plant
        try #require(history.move(&city, undo: false))
        #expect(city.town.lots == [expected])
        #expect(city.town.exchange.changes == nil)
    }

    @Test func precinctUndoMatchesLotsByIDAndNeverRecreatesMissingSites() throws {
        var city = City(land: flatLab(), plan: Plan())
        let sites = [2, 1].map { id in
            Lot(id: id, kind: .works, center: [Float(id * 60), 0], tangent: [1, 0],
                road: 0, index: 0, district: 0, born: 0)
        }
        let farms = sites.map { site in
            var farm = site
            farm.precinct = .farms
            farm.output = .grain
            return farm
        }
        city.town.nextID = 3
        city.town.lots = farms.reversed()
        city.town.lots[0].workers = 2
        city.town.lots[1].workers = 3
        var history = History()
        try history.push(Edit(sites: sites, after: farms, balanceChange: 0))
        try #require(history.move(&city, undo: true))
        #expect(city.town.lots.map(\.workers) == [2, 3])
        #expect(city.town.lots.allSatisfy { $0.output == nil && $0.precinct == .unassigned })
        city.town.lots.removeLast()
        let remaining = city.town.lots
        #expect(!history.move(&city, undo: false))
        #expect(history.canRedo && city.town.lots == remaining)
    }

    @Test @MainActor func undoAndRedoImpactRefreshTerrainAndWater() async throws {
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        try studio.changeCity(City(land: flatLab(30), plan: Plan()))
        studio.page = 3
        studio.radius = 68
        studio.hazard = .meteor
        studio.armed = true
        studio.regionalClick(.zero)
        let crater = studio.city.land.h(.zero)
        try #require(crater < 30 && studio.built.geometry.floor.height(.zero) == crater)
        for undo in [true, false] {
            let water = studio.waterRevision
            studio.move(undo)
            try await waitForEdits(studio)
            let height: Float = undo ? 30 : crater
            #expect(studio.city.land.h(.zero) == height)
            #expect(studio.built.geometry.floor.height(.zero) == height)
            #expect(studio.waterRevision > water)
            #expect((studio.city.town.market.alert == nil) == undo)
        }
    }
}
