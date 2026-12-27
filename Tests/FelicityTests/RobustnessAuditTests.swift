import FelicityContracts
import Foundation
import Metal
import Testing
@testable import Felicity

struct RobustnessAuditTests {
    private func scratch() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        return dir
    }

    @Test func largeSewageBacklogClearsWithoutLosingMass() throws {
        let lab = try MotorLab([.power, .treatment])
        var town = lab.city.town
        town.hour = 12
        town.treaties = GridExchange(road: 1, powerBuy: 90_000)
        town.environment.sewage = 50_000_000
        for _ in 0..<2 {
            try town.step(lab.graph, land: lab.city.land)
            let bill = try #require(town.reports)
            #expect(bill.processed > 0 && bill.endingSewage < bill.initialSewage)
            #expect(bill.residual == 0 && bill.bands.allSatisfy { $0.residual == 0 })
            #expect(bill.endingSewage == bill.initialSewage + bill.returns + (bill.runoff ?? 0) - bill[.sewer].used)
        }
        var debt: Int64 = 500
        let cap = ServiceDispatch.nodeLimit
        let demand = ServiceDispatch.sewerDemand(foul: cap - 1, capacity: 50, backlog: &debt)
        #expect(demand == cap && debt == 499)
    }

    @Test func playerAndMapTiesRespectDirectionAndContracts() throws {
        let lab = try MotorLab([])
        var t = lab.city.town
        let supplied = OutsideLink(id: 1, mode: .powerTie, road: 1, far: false, corridor: [[0,0],[10,0]])
        var player = OutsideLink(id: 2, mode: .pipeTie, road: 1, far: false)
        player.inbound = false
        t.gateways = [supplied, player]
        t.treaties = GridExchange(road: 1, powerBuy: 1000)
        let active = ServiceDispatch(lab.graph,t)
        #expect(active.electric.values.reduce(0) { $0 + $1.external } == 37_000_000)
        #expect(active.pipe.values.allSatisfy { $0.external == 0 })
        #expect(active.drain.values.reduce(0) { $0 + $1.external } == 1_200_000_000)
        t.treaties?.waterBuy = player.mode.throughput
        t.gateways?[1].enabled = false
        let disabled = ServiceDispatch(lab.graph,t)
        #expect(disabled.pipe.values.allSatisfy { $0.external == 0 })
        #expect(disabled.drain.values.allSatisfy { $0.external == 0 })
        t.treaties?.independent = true
        let explicit = ServiceDispatch(lab.graph,t)
        let water = Int64(player.mode.throughput) * 1_000_000
        #expect(explicit.pipe.values.reduce(0) { $0 + $1.external } == water)
        t.gateways?[1].enabled = true
        t.gateways?[1].inbound = true
        let combined = ServiceDispatch(lab.graph,t)
        #expect(combined.pipe.values.reduce(0) { $0 + $1.external } == water * 2)
    }

    @Test @MainActor func newDistrictCanBeSavedBeforePaintingAndClosesTickets() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        try s.changeCity(City(land: flatLab(), plan: Plan()))
        s.city.town.districts[0].cycles = CyclePolicy(cameras: true)
        s.city.town.surveyStreets(s.built.streets)
        let old = s.city.town.districts.count
        s.city.town.enforcement = EnforcementJournal(old)
        s.newDistrict()
        #expect(s.city.town.watch?.wards.count == old + 1)
        s.city.town.enforcement?.post(EnforcementCount(issued: 1, receipts: 400), old)
        let file = dir.appending(path: "district.fel")
        try WorldFile.write(s.city, to: file)
        let copy = try WorldFile.read(file)
        var journal = try #require(copy.town.enforcement)
        #expect(journal.today(old).issued == 1)
        let income = journal.close()
        #expect(income == 400 && journal.today(old).receipts == 400)
        #expect(copy.town.watch?.wards.count == copy.town.districts.count)
        s.busy = true
        #expect(throws: Violation("busy")) { try s.commitDetails([]) }
    }

    @Test func receiptsRemainReversibleAcrossCensusThreshold() throws {
        var city = City(land: flatLab(), plan: Plan())
        var bank = Treasury()
        _ = try bank.close(population: 10_000, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        let cash = bank.cash
        _ = try bank.close(population: 9_999, revenue: 0, expenses: 500, dailyEMA: 0, dailyCommitments: 0)
        city.town.funds = bank.encode()
        var history = History()
        var edit = Edit(Plan(),Plan())
        edit.cashDelta = -500
        try history.push(edit)
        try #require(history.move(&city, undo: true))
        #expect(city.town.balance == cash)
        try #require(history.move(&city, undo: false))
        #expect(city.town.balance == cash - 500)
        try #require(history.move(&city, undo: true))
        _ = try bank.close(population: 10_000, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        _ = try bank.close(population: 10_000, revenue: 0, expenses: bank.cash, dailyEMA: 0, dailyCommitments: 0)
        city.town.funds = bank.encode()
        #expect(!history.move(&city, undo: false))
        #expect(history.canRedo && city.town.balance == 0)
        edit.cashDelta = .min
        #expect(!edit.apply(&city, reverse: true))
        #expect(city.town.balance == 0)
    }

    @Test func preTradeInventoryChangesAreRecognizedExactlyOnce() throws {
        let lab = try MotorLab([.port, .warehouse])
        var town = lab.city.town
        town.exchange.imports = false
        town.lots[0].changeUnsettledStock(.fish, by: 8)
        town.lots[0].changeUnsettledStock(.fish, by: -2)
        town.lots[1].changeUnsettledStock(.metal, by: 2)
        let data = try PropertyListEncoder().encode(town.lots)
        town.lots = try PropertyListDecoder().decode([Lot].self, from: data)
        for hour in 12...13 {
            town.exchange.process(&town.lots, graph: lab.graph, hour: hour)
            let fish = try #require(town.lots[0].enterprise?.ledger)
            let recovery = try #require(town.lots[1].enterprise?.ledger)
            #expect(fish.assets == (hour == 12 ? 6 * Product.fish.value : 0))
            #expect(recovery.assets == (hour == 12 ? 2 * Product.metal.value : 0))
            #expect(town.lots.allSatisfy { $0.pendingStockValue == nil })
        }
    }

    @Test func interruptedMatchRetainsTicketsAndCannotOverbook() throws {
        var game = AthleticSeason()
        game.venue = 1
        game.tick(135, id: 2, quality: 75)
        game.reserved = 50
        game.attended = 1
        game.gate = Int64(game.ticket)
        game.venue = nil
        game.tick(136, id: 2, quality: 75)
        game.venue = 1
        game.tick(137, id: 2, quality: 75)
        #expect(game.reserved == 50 && game.attended == 1 && game.admitsSpectator)
        game.attended = 50
        #expect(!game.admitsSpectator)
        game.tick(138, id: 2, quality: 75)
        #expect(game.lastReport?.valid == true && game.valid)
    }

    @Test func landscapeExportDropsRailReferencesAndBoundsClimate() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        var city = City(land: flatLab(), plan: Plan())
        city.rig.camera.focus = [16384, 3, -16384]
        city.town.environment.latitude = -90
        city.town.environment.rainfall = 10
        city.town.gateways = [OutsideLink(id: 1, mode: .passengerRail, road: 0, far: false, railGate: 2)]
        let project = MapProject(mapFrom: city, title: "边界")
        let file = dir.appending(path: "edge.fel")
        try project.write(file)
        let map = try MapProject.read(file)
        #expect(map.manifest.start == [16377, -16377])
        #expect(map.manifest.latitude == -75 && map.manifest.rainfall == 2.5)
        #expect(map.backdrop?.city.town.gateways?.isEmpty != false)
        #expect(city.town.gateways?.count == 1)
    }

    @Test func trialIdentitySurvivesParentSymlink() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let real = dir.appending(path: "saves", directoryHint: .isDirectory)
        let alias = dir.appending(path: "alias", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        let slot = SavedCity.slotURL(real.appending(path: "Trial-1.2.fel"))
        #expect(SavedCity.isTrialSave(slot, folder: alias))
        #expect(!SavedCity.isTrialSave(slot, folder: dir))
    }

    @Test func malformedCountersAndTerrainHistory() throws {
        #expect(!Availability(exported: .max).valid && !Availability(outage: .max).valid)
        #expect(!Doorstep(patientID: .max).valid && !Doorstep(staffTime: .max).valid && !Doorstep(visits: .max).valid)
        #expect(!Fireground(resolved: .max).valid && !Fireground(airborne: .max).valid)
        for value: Float in [.nan, .infinity, 1e20] {
            var section = Section()
            section.corners = value
            #expect(!section.valid)
        }
        let land = flatLab()
        var city = City(land: land, plan: Plan())
        city.land.bed[0] += 2
        let edit = Edit(land,city.land)
        let revision = city.land.radioRevision
        try #require(edit.apply(&city, reverse: true))
        #expect(city.land.bed[0] == land.bed[0] && city.land.radioRevision > revision)
        let restored = city.land.radioRevision
        try #require(edit.apply(&city, reverse: false))
        #expect(city.land.bed[0] == land.bed[0] + 2 && city.land.radioRevision > restored)
    }

    @Test func gateCannotBorrowATurnFromAnotherJunction() throws {
        let sample = ApproachControlTests()
        let (_, world) = try sample.fixture()
        let path = try sample.left(world.streets)
        var traffic = Traffic()
        let added = traffic.add(path, origin: 1, to: 2, kind: 0, rate: 7, offset: 0, model: .estuary)
        try #require(added)
        let graph = world.streets.lanes
        #expect(traffic.matchesTurns(graph))
        var guide = try #require(traffic.running.first?.guide)
        let gate = try #require(guide.gates.first)
        let wrong = try #require(graph.turns.firstIndex { $0.junction != gate.junction })
        guide.gates[0].link = wrong
        traffic.running[0].guide = guide
        #expect(!traffic.matchesTurns(graph))
        var repaired = traffic
        let mapped = repaired.restoreTurns(graph)
        #expect(mapped && repaired.matchesTurns(graph))
        #expect(repaired.running[0].guide?.gates.first?.link == gate.link)
        guide.gates[0].junction = graph.junctions.count
        repaired.running[0].guide = guide
        let unresolvable = repaired.restoreTurns(graph)
        #expect(!unresolvable && !repaired.matchesTurns(graph))
        traffic.departures = traffic.running
        traffic.running.removeAll()
        #expect(!traffic.matchesTurns(graph))
    }
}
