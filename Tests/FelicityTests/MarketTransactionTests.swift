import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct MarketTransactionTests {
    @Test func proportionalBudgetsDoNotOverflowOrRoundUp() {
        let share = HouseholdMarket.Share(money: .max, attraction: 5)
        #expect(share.budget(for: 3) == 5_534_023_222_112_865_484)
        #expect(share.budget(for: 0) == 0 && share.budget(for: .max) == Int64.max)
        for amount: Int64 in [0, 1, 2, 3, 199, 99_999_999] {
            for appeal: Int64 in 0...17 {
                let group = HouseholdMarket.Share(money: amount, attraction: 13)
                #expect(group.budget(for: appeal) == amount * appeal / max(13, appeal))
            }
        }
    }

    @Test func proportionalBudgetsMeetTheExactQuotientBounds() throws {
        // Reproducible wide inputs plus boundary values in each argument.
        // Check q*d <= n < (q+1)*d independently of the division under test.
        var state: UInt64 = 971
        func sample() -> Int64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int64(state >> 1)
        }
        let edges: [Int64] = [0, 1, 2, 199, 200, 201, .max - 1, .max]
        for i in 0..<65_536 {
            var money = sample(), weight = sample(), appeal = sample()
            let edge = edges[(i / 4) % edges.count]
            switch i % 4 {
            case 0: weight = edge
            case 1: appeal = edge
            case 2: money = edge
            default: break
            }
            let q = HouseholdMarket.Share(money: money, attraction: weight).budget(for: appeal)
            guard q >= 0, q <= money else { throw Violation("budget range at sample \(i)") }
            if weight == 0 || appeal == 0 {
                guard q == 0 else { throw Violation("empty weight at sample \(i)") }
            } else {
                let numerator = UInt128(money) * UInt128(appeal)
                let d = UInt128(max(appeal, weight))
                guard UInt128(q) * d <= numerator, numerator < (UInt128(q) + 1) * d
                else { throw Violation("fractional cent at sample \(i)") }
            }
            // The grocery budget receives the remainder of the five rounded
            // shares. No cent may disappear for a valid district purse.
            let purse = money % 100_000_000_000_000_001
            let parts = HouseholdMarket.Need.allCases.map { $0.allocation(purse) }
            guard parts.allSatisfy({ $0 >= 0 }), parts.reduce(0,+) == purse
            else { throw Violation("household allocation at sample \(i)") }
        }
        let full = HouseholdMarket.Share(money: .max, attraction: .max)
        #expect(full.budget(for: .min) == 0)
        #expect(HouseholdMarket.Share(money: .min, attraction: .max).budget(for: 1) == 0)
        #expect(HouseholdMarket.Share(money: 1, attraction: .min).budget(for: 1) == 0)
    }

    private func accountableTown(cash: Int64 = 2_000_000_000) throws -> Town {
        var town = Town()
        town.population = Treasury.threshold
        var t = Treasury()
        _ = try t.close(population: town.population, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        _ = try t.close(population: town.population, revenue: cash, expenses: t.cash, dailyEMA: 0, dailyCommitments: 0)
        town.funds = t.encode()
        return town
    }

    @Test func everyTradePostsTheExactFeeOnce() throws {
        for price: Int64 in [1, 199, 200, 201, 9_999, 1_000_000] {
            for quantity in [1, 3, 1_000] {
                var t = try accountableTown()
                let cash = t.balance
                t.market.prices[2] = price
                let value = price * Int64(quantity)
                let fee = value / 200
                try t.order(2, quantity: quantity)
                #expect(t.balance == cash - value - fee && t.market.holdings[2] == quantity)
                #expect(t.market.cost[2] == value + fee && t.market.volume == value)
                try t.order(2, quantity: -quantity)
                #expect(t.balance == cash - 2 * fee && t.market.holdings[2] == 0)
                #expect(t.market.cost[2] == 2 * fee && t.market.volume == 2 * value)
                #expect(t.market.valid && t.balance + t.market.cost[2] == cash)
            }
        }
    }

    @Test func failedTradesNeverPublishAnUnsaveableState() throws {
        let limit: Int64 = 1_000_000_000_000_000_000
        func rejected(_ t: inout Town, _ quantity: Int, sector: Int = 0) {
            let bank = t.funds, market = t.market
            #expect(throws: Violation.self) { try t.order(sector, quantity: quantity) }
            #expect(t.funds == bank && t.market.holdings == market.holdings)
            #expect(t.market.cost == market.cost && t.market.volume == market.volume)
        }
        var town = try accountableTown()
        rejected(&town, 0)
        rejected(&town, .min)
        rejected(&town, 1, sector: .max)
        rejected(&town, -1)
        town.market.holdings[0] = 1_000_000_000
        rejected(&town, 1)
        town.market.holdings = []
        rejected(&town, 1)
        town.market = Market()
        town.market.cost = []
        rejected(&town, 1)
        town.market = Market()
        town.market.prices[0] = .min
        rejected(&town, -1)
        town.market = Market()
        town.market.volume = limit
        rejected(&town, 1)
        town.market.volume = 0
        town.market.cost[0] = limit
        rejected(&town, 1)
        town.market.holdings[0] = 1
        town.market.cost[0] = -limit
        rejected(&town, -1)
        town = try accountableTown(cash: Town.cashRange.upperBound)
        town.market.holdings[0] = 1
        rejected(&town, -1)
        town = try accountableTown(cash: 10_049)
        rejected(&town, 1)
        town = try accountableTown(cash: 10_050)
        try town.order(0, quantity: 1)
        #expect(town.balance == 0 && town.market.holdings[0] == 1)
    }
}
