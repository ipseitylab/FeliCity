import FelicityContracts

extension LedgerPoint {
    var valid: Bool {
        (0...Population.limit).contains(people) &&
        (0...100_000_000_000_000_000).contains(revenue) &&
        (0...100_000_000_000_000_000).contains(expenses)
    }
}

/// Four high-water marks, independent of simulation time, lot IDs, undo
/// history and the number of buildings demolished over the city's lifetime.
struct CityGrowth: Codable, Equatable, Sendable {
    var residents = 0
    var buildings = 0
    var wings = 0
    var upgrades = 0

    var valid: Bool {
        (0...Population.limit).contains(residents) && (0...Town.lotLimit).contains(buildings) &&
        (0...Town.lotLimit).contains(wings) && (0...4 * Town.lotLimit).contains(upgrades)
    }

    mutating func include(_ lot: borrowing Lot) {
        if lot.wing != nil { wings += 1 } else { buildings += 1 }
        upgrades += max(0, (lot.license?.grade ?? 1) - 1)
    }

    mutating func award(_ other: Self) -> Int {
        let increase = max(0, other.residents - residents)
            + 10 * max(0, other.buildings - buildings)
            + 12 * max(0, other.wings - wings)
            + 24 * max(0, other.upgrades - upgrades)
        residents = max(residents, other.residents)
        buildings = max(buildings, other.buildings)
        wings = max(wings, other.wings)
        upgrades = max(upgrades, other.upgrades)
        return increase
    }
}

extension Town {
    /// Older saves already paid for projects at placement, including sites
    /// still under construction. Use the best retained census as the floor.
    mutating func seedGrowth() {
        var start = CityGrowth()
        start.residents = max(population, history.lazy.map(\.people).max() ?? 0)
        for lot in lots { start.include(lot) }
        growth = start
    }

    mutating func settleGrowth(_ completed: CityGrowth) {
        if growth == nil { seedGrowth() }
        var current = completed
        current.residents = population
        xp += growth?.award(current) ?? 0
    }
}
