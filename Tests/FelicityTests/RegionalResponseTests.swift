import FelicityContracts
import Foundation
import simd
import Testing
@testable import Felicity

struct RegionalResponseTests {
    private func scene(regional: Bool = true, services: [Use] = []) throws -> (City, StreetGraph, RoadIncident) {
        let land = flatLab()
        var plan = Plan()
        try plan.make(.straight, [[-420, 0], [420, 0]], .preset(.avenue), land)
        if regional { plan.roads[0].group = 399_999 }
        let graph = StreetGraph(plan, try Network(plan, land: land))
        var city = City(land: land, plan: plan)
        city.town.hour = 94
        for (i, kind) in services.enumerated() {
            let x = Float(i * 60 - 180)
            let node = graph.nodes[try #require(graph.closest([x, 0]))]
            var site = Lot(id: i + 1, kind: kind, center: [x, 19], tangent: [1, 0], road: node.road,
                           index: node.index, district: 0, born: 0)
            site.reliability = 1
            site.workers = kind.jobs
            city.town.lots.append(site)
        }
        city.town.nextID = services.count + 1
        city.town.reconcile()
        let from = try #require(graph.closest([-315, 0]))
        let to = try #require(graph.closest([315, 0]))
        let ride = try #require(graph.drive(from, to, profile: TravelProfile()))
        let added = city.traffic.add(ride, origin: 0, to: 0, kind: 0, rate: 13, model: .cirrus)
        try #require(added)
        let car = try #require(city.traffic.running.first)
        let lane = try #require(car.currentLane)
        let crash = RoadIncident(id: 1, road: 1, corridor: graph.lanes.lanes[lane].corridor, lane: lane,
                                 point: car.position, tangent: car.dir, hour: 94, cause: .laneDeparture,
                                 severity: 0.73, stopping: 55, actor: car.driver?.id)
        city.town.register(crash)
        city.traffic.crashes = 1
        return (city, graph, crash)
    }

    @Test func localTowClearsLaneWhileMedicalCallRemainsOpen() throws {
        var (city, graph, crash) = try scene(regional: false, services: [.hospital, .maintenance])
        let car = try #require(city.traffic.running.first)
        #expect(crash.obstructs(car) == 0)
        city.town.accidents?[0].towed = true
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: file) }
        try WorldFile.write(city, to: file)
        city = try WorldFile.read(file)
        let pending = try #require(city.town.accidents?.first)
        #expect(pending.cleared && !pending.completed && !pending.medical && pending.regionalAid == nil)
        #expect(pending.obstructs(car) == nil && city.town.blockedLanes.isEmpty)
        #expect(ServiceRoads(graph, city.town).flows[crash.corridor].blocked == 0)
        var book = CivicJournal()
        try city.departments(graph, book: &book)
        var works = try #require(city.town.publicWorks)
        let assigned = works.operations.filter { $0.caseID == crash.id }
        #expect(assigned.count == 1 && assigned.first?.kind == .paramedic)
        var audit = WorksAudit()
        let more = works.demands(&city.town, graph, book: &audit)
        #expect(!more.contains { $0.incident == crash.id })
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.publicWorks?.statistics.saved == assigned.first?.amount)
        #expect(city.town.accidents?.first?.completed == true)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.accidents == nil && city.town.roadIncome == 0)
    }

    @Test func uncoveredRegionalCrashReopensWithoutRemovingTheDriver() throws {
        var (city, graph, crash) = try scene()
        var book = CivicJournal()
        let car = try #require(city.traffic.running.first)
        #expect(crash.obstructs(car) == 0)
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.blockedLanes == [crash.lane])
        #expect(city.town.roadIncome == 0)
        #expect(city.town.publicWorks?.statistics.missing[.wrecker] == 1)
        #expect(ServiceRoads(graph, city.town).flows[crash.corridor].blocked != 0)
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.publicWorks?.statistics.regionalResponses == 1)
        #expect(city.town.publicWorks?.statistics.saved == 2)
        #expect(city.town.roadIncome == -RoadIncident.aidFee)
        #expect(city.town.blockedLanes.isEmpty)
        #expect(ServiceRoads(graph, city.town).flows[crash.corridor].blocked == 0)
        #expect(city.town.accidents?.first?.obstructs(car) == nil)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.accidents == nil)
        for _ in 0..<95 { city.tickTraffic(1, graph) }
        #expect(city.traffic.arrivals == 1 && city.traffic.meter.removed == 0)
        #expect(city.traffic.running.isEmpty)
    }

    @Test func inFlightMedicRetainsTheCaseAcrossSaveAndSettlesOnlyOnce() throws {
        var (city, graph, crash) = try scene(services: [.hospital])
        city.town.hour = 96
        var works = PublicWorks()
        works.next = 2
        works.operations = [ServiceRun(id: 1, kind: .airMedic, provider: 1, destination: 0, road: 1,
            origin: city.town.lots[0].center, goal: crash.point.plane, start: 95, seconds: 8_500,
            amount: 2, caseID: crash.id)]
        city.town.publicWorks = works
        var book = CivicJournal()
        try city.departments(graph, book: &book)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        let released = try #require(city.town.accidents?.first)
        #expect(released.cleared && released.towed && !released.medical && !released.completed)
        #expect(city.town.publicWorks?.statistics.saved == 0)
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: file) }
        try WorldFile.write(city, to: file)
        city = try WorldFile.read(file)
        #expect(city.town.accidents?.first == released)
        #expect(city.town.publicWorks?.operations.first?.caseID == crash.id)
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.publicWorks?.statistics.regionalResponses == nil)
        #expect(city.town.publicWorks?.operations.count == 1)
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.publicWorks?.statistics.answered[.airMedic] == 1)
        #expect(city.town.publicWorks?.statistics.saved == 2)
        #expect(city.town.publicWorks?.operations.isEmpty == true)
        #expect(city.town.roadIncome == -RoadIncident.aidFee)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.accidents == nil)
    }

    @Test func localCrewsRespectPaintedDistrictAndTakePriority() throws {
        var (city, graph, crash) = try scene(services: [.hospital, .maintenance])
        for i in city.town.lots.indices { city.town.lots[i].campus = CivicBuilding(serves: [2]) }
        city.town.coverage = DistrictMap(cells: [DistrictMap.key(crash.point.plane): 1])
        var jobs = PublicWorks(), audit = WorksAudit()
        let calls = jobs.demands(&city.town, graph, book: &audit).filter { $0.incident == crash.id }
        var pool = ResponsePool(city.town, graph, active: [])
        #expect(calls.count == 2)
        for call in calls {
            #expect(call.district == 1)
            #expect(pool.dispatch(call, lots: city.town.lots, number: 1) == nil)
        }
        city.town.coverage = DistrictMap(cells: [DistrictMap.key(crash.point.plane): 2])
        city.town.hour += 1
        var book = CivicJournal()
        try city.departments(graph, book: &book)
        #expect(city.town.publicWorks?.operations.filter { $0.caseID == crash.id }.count == 2)
        city.town.hour += 1
        try city.departments(graph, book: &book)
        #expect(city.town.accidents?.first?.completed == true)
        #expect(city.town.publicWorks?.statistics.regionalResponses == nil)
        #expect(city.town.roadIncome == 0)
    }

    @Test func cityRoadKeepsOriginalMutualAidAndStaleLanesAreNotBilled() throws {
        var (city, graph, crash) = try scene(regional: false)
        var book = CivicJournal()
        city.town.hour += 71
        try city.departments(graph, book: &book)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.blockedLanes == [crash.lane] && city.town.roadIncome == 0)
        city.town.hour += 1
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.accidents == nil && city.town.roadIncome == -RoadIncident.aidFee)
        graph.regionalRoads.insert(crash.road)
        crash.corridor += 1
        crash.hour = city.town.hour - 2
        city.town.register(crash)
        try city.departments(graph, book: &book)
        city.traffic.evaluateRoads(&city.town, graph: graph, seed: false)
        #expect(city.town.accidents == nil && city.town.roadIncome == -RoadIncident.aidFee)
    }

    @Test func unsafeDispatchIdentifiersAreRejectedBeforeArithmetic() throws {
        let (city, _, crash) = try scene()
        let run = ServiceRun(id: 1, kind: .wrecker, provider: 1, destination: 0, road: crash.road,
            origin: .zero, goal: crash.point.plane, start: 95, seconds: 500, amount: 1, caseID: crash.id)
        #expect(run.valid)
        for key in [\ServiceRun.caseID, \.destination, \.provider, \.start, \.person] {
            var invalid = run
            invalid[keyPath: key] = Int.max
            var town = city.town
            town.publicWorks = PublicWorks(operations: [invalid], next: 2)
            #expect(throws: Violation.self) { try town.validate() }
        }
        var works = PublicWorks()
        works.statistics.regionalResponses = Int.max
        #expect(!works.valid)
    }

    @Test func dispatchAuditBoundsAreCheckedBeforeArithmetic() {
        #expect(WorksAudit(opening: 10, generated: 4, recycled: 1, fuel: 2, disposed: 3, closing: 8).validArchive)
        #expect(!WorksAudit(opening: .max, generated: 1).validArchive)
        #expect(!WorksAudit(opening: .min, closing: .min).validArchive)
        #expect(!WorksAudit(responseSeconds: .infinity).validArchive)
        #expect(!WorksAudit(responseSeconds: .nan).validArchive)
        #expect(!WorksAudit(responseSeconds: -1).validArchive)
        #expect(!WorksAudit(regionalResponses: 257).validArchive)
        #expect(!WorksAudit(saved: -1).validArchive)
        #expect(!WorksAudit(waiting: .max).validArchive)
    }

    @Test func invalidDispatchLedgersAndDuplicateCrashRecordsCannotBeSaved() throws {
        let (city, _, crash) = try scene()
        for key in [\WorksAudit.opening, \.generated, \.recycled, \.fuel, \.disposed, \.closing] {
            var ledger = WorksAudit(opening: 10, closing: 10)
            ledger[keyPath: key] = Int64.max
            var town = city.town
            town.publicWorks = PublicWorks(statistics: ledger)
            #expect(throws: Violation.self) { try town.validate() }
        }
        var town = city.town
        town.publicWorks = PublicWorks(statistics: WorksAudit(opening: 10, closing: 9))
        #expect(throws: Violation.self) { try town.validate() }
        town.publicWorks = nil
        var other = crash
        other.id += 1
        town.accidents = [crash, other]
        #expect(throws: Violation.self) { try town.validate() }
        other.corridor += 1
        other.id = crash.id
        town.accidents = [crash, other]
        #expect(throws: Violation.self) { try town.validate() }
    }
}
