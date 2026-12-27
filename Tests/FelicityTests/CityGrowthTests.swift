import Foundation
import FelicityContracts
import Testing
@testable import Felicity

struct CityGrowthTests {
    @Test func thresholdsPreserveLegacyPoints() throws {
        var t = Town()
        for (xp, points) in [(0,0),(99,0),(100,1),(399,1),(400,2),(900,2),(1199,2),(1200,3),
                             (2999,3),(3000,4),(4499,4),(4500,5),(8100,9),(90000,100)] {
            t.xp = xp
            #expect(t.points == points)
            #expect(t.points >= xp / 900)
            #expect(t.nextPointXP > xp)
            #expect(Town.pointThreshold(t.earnedPoints) <= xp)
        }
        t.xp = 100
        try t.research(.gridTech)
        #expect(t.points == 0)
        #expect(throws: Violation.self) { try t.research(.gridTech) }
        t.xp = 400
        try t.research(.greenTech)
        #expect(t.points == 0)
    }

    @Test func constructionIsCreditedAfterCompletionAndOnce() throws {
        let c = try StopContinuityTests().bus()
        let n = try Network(c.plan, land: c.land)
        let g = StreetGraph(c.plan, n)
        var t = c.town
        try t.zone([-235, -20], as: .park, in: 0, net: n, streets: g, land: c.land, edition: .local)
        let lot = try #require(t.lots.first)
        #expect(t.xp == 0)
        for elapsed in 1...3 {
            try t.step(g, land: c.land)
            #expect(t.xp == (elapsed == 3 ? 10 : 0))
        }
        t.lots = []
        t.reconcile()
        try t.step(g, land: c.land)
        t.lots = [lot]
        try t.step(g, land: c.land)
        #expect(t.xp == 10 && t.growth?.buildings == 1)
        try t.zone([-125, -20], as: .park, in: 0, net: n, streets: g, land: c.land, edition: .local)
        for _ in 0..<3 { try t.step(g, land: c.land) }
        #expect(t.xp == 20 && t.growth?.buildings == 2)
        try t.validate()
    }

    @Test func peaksAndLegacyImportSurviveSaving() throws {
        var t = Town()
        t.population = 110
        var completed = CityGrowth(buildings: 2, wings: 1, upgrades: 2)
        t.settleGrowth(completed)
        #expect(t.xp == 190)
        t.population = 50
        t.settleGrowth(CityGrowth())
        let bytes = try JSONEncoder().encode(t)
        var copy = try JSONDecoder().decode(Town.self, from: bytes)
        #expect(copy.growth == t.growth)
        copy.population = 110
        copy.settleGrowth(completed)
        #expect(copy.xp == 190)
        copy.population = 119
        completed.upgrades += 1
        copy.settleGrowth(completed)
        #expect(copy.xp == 223)

        var raw = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        raw.removeValue(forKey: "growth")
        var legacy = try JSONDecoder().decode(Town.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(legacy.growth == nil)
        legacy.history = [LedgerPoint(people: 180, revenue: 500, expenses: 300)]
        legacy.seedGrowth()
        legacy.population = 130
        legacy.settleGrowth(CityGrowth())
        #expect(legacy.xp == 190 && legacy.growth?.residents == 180)
        legacy.population = 184
        legacy.settleGrowth(CityGrowth())
        #expect(legacy.xp == 194)
    }

    @Test func malformedHighWaterMarksAreRejected() throws {
        var t = Town()
        t.growth?.buildings = Int.max
        #expect(throws: Violation.self) { try t.validate() }
        t.growth = CityGrowth(residents: -2)
        #expect(throws: Violation.self) { try t.validate() }
    }

    @Test func researchHasReachableDependenciesAndRealEffects() throws {
        var t = Town()
        t.xp = 100_000
        for project in Research.allCases {
            let path = project.outstanding(in: Town())
            #expect(path.last == project && Set(path).count == path.count)
            #expect(!project.branches.isEmpty || project.benefit != nil)
            for node in project.outstanding(in: t) {
                try #require(t.canStudy(node))
                try t.research(node)
            }
            #expect(t.allows(project))
        }
        #expect(Research.metroRegion.outstanding(in: t).isEmpty)
        t.lines = [Line(id: 1, mode: .ferry, stops: [[-100, 0], [100, 0]]),
                   Line(id: 2, mode: .airline, stops: [[-1000, -100], [1000, -100]]),
                   Line(id: 3, mode: .walking, stops: [[-100, 0], [100, 0]])]
        t.development.remove(Research.airAndSea.rawValue)
        t.prepareTransit()
        let normal = t.lines.map { $0.dispatches?.expense ?? 0 }
        try #require(normal[0] > 0 && normal[1] > 0)
        try t.research(.airAndSea)
        t.prepareTransit()
        t.prepareTransit()
        #expect(t.lines[0].dispatches?.expense == normal[0] * 85 / 100)
        #expect(t.lines[1].dispatches?.expense == normal[1] * 85 / 100)
        #expect(t.lines[2].dispatches?.expense == normal[2])
    }

    @Test func daySeriesUsesRealReadingsAndKeepsNegativeChanges() {
        var town = Town()
        #expect(LedgerSeriesData(town, .net, days: 30).index(fraction: 1) == nil)
        town.hour = 40 * 24 + 11
        for i in 1...40 {
            town.history.append(LedgerPoint(people: i, revenue: Int64(i * 100), expenses: 3700))
        }
        let data = LedgerSeriesData(town, .net, days: 7)
        #expect(data.values == [-300, -200, -100, 0, 100, 200, 300])
        #expect(data.firstDay == 35 && data.low == -300 && data.high == 300)
        #expect(data.index(fraction: -2) == 0 && data.index(fraction: 0.5) == 3 && data.index(fraction: 2) == 6)
        #expect(data.index(fraction: .nan) == nil)
        #expect(LedgerSeriesData(town, .people, days: 1).values == [40])
        #expect(LedgerSeriesData(town, .expense, days: 720).values.count == 40)
    }
}
