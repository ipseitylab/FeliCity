import Foundation
import FelicityContracts
import Metal
import Testing
import simd
@testable import Felicity

@Suite(.serialized) @MainActor
struct FirstDistrictTests {
    @Test func utilityTunnelsDoNotCountAsACommute() throws {
        let land=flatLab()
        var plan=Plan()
        for z:Float in [0,320] {
            try plan.make(.straight,[[-510,z],[510,z]],.preset(.street),land)
        }
        var net=try Network(plan,land:land)
        let separated=StreetGraph(plan,net)
        var c=City(land:land,plan:plan)
        for (use,pos) in [(Use.power,V2(-360,22)),(.waterworks,V2(-160,22)),(.retail,V2(190,22)),(.apartment,V2(-225,342))] {
            try c.town.zone(pos,as:use,in:0,net:net,streets:separated,land:land,edition:.local)
        }
        for _ in 0..<48 {try c.advanceClock(separated,network:net)}
        let isolated=try #require(c.town.lots.last)
        #expect(isolated.reliability>0.8 && isolated.residents>0)
        #expect(isolated.residents<=isolated.standardHomes/4 && c.town.employed==0)
        #expect(!DistrictStep.completed(in:c,streets:separated).contains(.jobs))
        try plan.make(.straight,[[0,-156],[0,476]],.preset(.street),land,existing:net)
        c.plan=plan
        net=try Network(plan,land:land)
        let joined=StreetGraph(plan,net)
        try c.renew(joined,previous:separated,network:net)
        #expect(DistrictStep.completed(in:c,streets:joined).contains(.jobs))
        for _ in 0..<24 {try c.advanceClock(joined,network:net)}
        #expect(c.town.population>isolated.residents && c.town.employed>0)
    }

    private func select(_ step: DistrictStep, in s: Studio) throws {
        s.presentMenu(.help)
        let progress = s.progress
        let balance = s.city.town.balance
        let wasPaused = s.paused
        s.selectGuideTool(step)
        try #require(s.menuPage == nil && s.hasSession)
        #expect(s.progress == progress)
        #expect(s.city.town.balance == balance)
        #expect(s.paused == wasPaused)
        #expect(!s.samplingMap && !s.showInformation && s.movingSite == nil)
    }

    @Test func buildMoveInSaveAndReopen() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "河谷 · First district.fel")
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.hasSession = false
        s.presentMenu(.help)
        s.selectGuideTool(.street)
        #expect(s.menuPage == .help && !s.hasSession)
        let valley = try #require(MapCatalogue.bundled().first { $0.id == "org.felicity.valley" })
        s.install(try MetropolitanSession(project: MapProject(valley)))
        try #require(s.hasSession && s.city.town.lots.map(\.kind) == [.cityHall,.financeBureau])
        #expect(DistrictStep.completed(in: s.city).isEmpty)
        s.paused = true
        s.showInformation = true
        s.sampleMap = true
        s.wholeRow = true
        try select(.street, in: s)
        try #require(s.tool == .road && s.mode == .straight && s.section.kind == .street)
        let roads = s.city.plan.roads.count
        let a = V2(-520, -40), b = V2(-160, -40)
        for point in [a, b] {
            s.draft = Draft(cursor: point)
            s.click()
            try await waitForEdits(s)
        }
        try #require(s.city.plan.roads.count > roads, "Paving failed \(s.message)")
        let street = try #require(s.city.plan.roads.last?.id)
        for (step, use) in [(DistrictStep.power, Use.power), (.water, .waterworks), (.homes, .apartment), (.jobs, .retail)] {
            try select(step, in: s)
            try #require(s.showBuilding && !s.wholeRow && s.selectedAsset == BuildingAsset(use, .local))
            let count = s.city.town.lots.count
            let plots = (1...16).flatMap { i in [a + V2(Float(i * 20), 17), a + V2(Float(i * 20), -17)] }
            let position = try #require(plots.first { p in
                let proposed = s.projectSite(p)
                return proposed.issue == nil && proposed.lot.road == street
            }, "No usable site for \(use)")
            s.draft = Draft(cursor: position)
            s.click()
            try await waitForEdits(s)
            try #require(s.city.town.lots.count == count + 1, "Placing \(use) failed \(s.message)")
            #expect(DistrictStep.completed(in: s.city).contains(step))
        }
        s.move(true)
        try await waitForEdits(s)
        #expect(!DistrictStep.completed(in: s.city).contains(.jobs))
        s.move(false)
        try await waitForEdits(s)
        try select(.moveIn, in: s)
        #expect(s.inspecting && s.city.town.population == 0)
        s.paused = false
        for _ in 0..<24 {
            _ = try s.city.advanceClock(s.built.streets, network: s.built.net)
            for _ in 0..<15 { s.city.tickTraffic(0.1, s.built.streets) }
        }
        let before = s.city.town
        try #require(before.population > 0 && before.employed > 0)
        #expect(before.water >= before.demand && before.power >= before.load)
        #expect(DistrictStep.completed(in: s.city) == Set(DistrictStep.allCases))
        s.draft = Draft(cursor: try #require(before.lots.first { $0.kind == .apartment }?.center))
        s.click()
        #expect(s.siteID == before.lots.first { $0.kind == .apartment }?.id)
        let snapshot = s.city
        s.save(file, manual: true)
        try await waitForEdits(s)
        try #require(!s.dirty && s.message == "saved")
        try WorldFile.verifySnapshot(WorldFile.read(file), against: snapshot)
        try s.changeCity(City.start(sample: false))
        s.presentMenu(.saves)
        s.openDocument([file])
        try await waitForEdits(s)
        #expect(s.menuPage == nil && s.hasSession && !s.dirty)
        #expect(s.city.town.population == before.population && s.city.town.employed == before.employed)
        #expect(s.city.town.lots == before.lots)
        #expect(DistrictStep.completed(in: s.city) == Set(DistrictStep.allCases))
        // The replay script opens this exact manual save in another process.
        // copyItem refuses an existing destination.
        if let directory = ProcessInfo.processInfo.environment["FEL_DISTRICT_OUTPUT"] {
            let target = URL(fileURLWithPath: directory, isDirectory: true).appending(path: "FirstDistrict.fel")
            try FileManager.default.copyItem(at: file, to: target)
            print("First district saved at hour \(before.hour), \(before.population) residents, \(before.employed) workers")
        }
    }
}
