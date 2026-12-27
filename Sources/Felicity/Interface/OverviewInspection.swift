import FelicityContracts
import Foundation
import simd

extension InterfaceCheck {
    static func overviewChecks(_ s: Studio, show: (String) async throws -> Void) async throws {
        s.inspectMap()
        let before = s.city.tick
        try await show("desk-hud")
        s.changeTool(.camera)
        s.panel = true
        for (index, name) in ["desk-angles", "desk-views", "desk-studio", "desk-tuning"].enumerated() {
            s.cameraPage = index
            try await show(name)
        }
        s.cameraPage = 0
        s.inspectMap()
        s.openDesk()
        guard let desk = s.desk, !s.simulationRunning else { throw Violation("Overview failed to pause") }
        try await show("desk-today")
        desk.select(.directory, in: s)
        try await show("desk-tools")
        desk.search(s.chinese ? "电" : "station", in: s)
        guard !desk.results.isEmpty else { throw Violation("Empty directory") }
        try await show("desk-search")
        desk.search("absent-place-987654321", in: s)
        try await show("desk-no-match")
        desk.open(.study(.techParks), in: s)
        try await show("desk-research")
        desk.open(.study(.metroRegion), in: s)
        try await show("desk-path")
        desk.select(.trends, in: s)
        try await show("desk-ledger")
        s.closeDesk()
        guard s.city.tick == before, s.paused else { throw Violation("Overview changed clock") }

        // Deliberately exercise large positive, negative and crossing values
        // in the isolated verification city. No player files are involved.
        s.city.town.hour = max(s.city.town.hour, 31 * 24)
        s.city.town.history = (0..<30).map { day in
            let income = Int64(9_500_000 + 310_000 * day)
            let spending = Int64(11_200_000 + 150_000 * day) + Int64(sin(Double(day) * 0.7) * 1_230_000)
            return LedgerPoint(people: 350 + day * 50, revenue: income, expenses: spending)
        }
        s.openDesk(.trends)
        try await show("desk-chart")
        s.closeDesk()
        s.changeTool(.road)
        s.anchors = [[12, -12]]
        s.openDesk()
        s.desk?.open(.activity(.earth), in: s)
        guard s.desk?.pending != nil else { throw Violation("Missing draft confirmation") }
        try await show("desk-draft")
        s.back()
        s.closeDesk()
        guard s.anchors.count == 1 else { throw Violation("Unfinished road lost") }
        s.cancel()
        if let valley = try MapCatalogue.bundled().first(where: { $0.id == "org.felicity.valley" }) {
            s.install(try MetropolitanSession(project: MapProject(valley)))
            s.openDesk()
            try await show("desk-new")
            s.closeDesk()
        }
        guard s.words.missing.isEmpty else { throw Violation("Overview localization \(s.words.missing)") }
    }
}
