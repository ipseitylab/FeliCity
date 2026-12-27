import Foundation
import FelicityContracts
import Testing
@testable import Felicity

struct DeliveryBoundaryTests {
    private func shop() throws -> (City, Resident) {
        var c = try MotorLab([.retail, .apartment, .postHub, .apartment], step: 113).city
        c.town.lots[0].output = .medicine
        c.town.lots[0].inventory = 4
        c.town.lots[0].stock = [.medicine: 4]
        c.town.exchange.changes = 4
        let buyer = try #require(c.people.first { $0.home == 2 && $0.years >= 18 && $0.savings > 100_000 })
        return (c, buyer)
    }

    private func place(_ buyer: Resident, town: inout Town, desk: inout DeliveryDesk, vendor: Int = 0) -> Int? {
        let base = town.lots[2], home = town.lots[1]
        return desk.place(.localParcel, buyer: buyer, home: home, vendor: vendor, provider: base, town: &town)
    }

    @Test func delayedSettlementUsesTheFirstUnloadingSecond() throws {
        let (base, buyer) = try shop()
        for seconds in [120.0, 780.0, 780.5] {
            var city = base
            var desk = DeliveryDesk()
            let id = place(buyer, town: &city.town, desk: &desk)
            try #require(id == 1)
            desk.active[0].vehicle = 10
            desk.active[0].dispatched = 0
            city.town.hour = desk.active[0].ready
            city.town.orders = desk
            var driver = DriverState(id: 10)
            driver.deliveryID = 1
            driver.stopIndex = 1
            city.traffic.exactClock = seconds
            city.traffic.recordDrops(driver, finished: false)
            city.traffic.exactClock = 3600
            city.traffic.recordDrops(driver, finished: true)
            let receipts = try #require(city.traffic.handoffs)
            #expect(receipts.count == 1 && receipts.first?.deliveredAt == seconds)
            let data = try PropertyListEncoder().encode(receipts)
            city.traffic.handoffs = try PropertyListDecoder().decode([DeliveryReceipt].self, from: data)
            city.settleOrders()
            city.settleOrders()
            let result = try #require(city.town.orders?.balance)
            #expect(result.delivered == (seconds <= 780 ? 1 : 0))
            #expect(result.seconds == (seconds <= 780 ? seconds : 0))
            #expect(city.town.deliveryBalanced && city.town.exchange.inDelivery == 0)
        }
    }

    @Test func invalidOrdersCannotReserveStock() throws {
        var (city, buyer) = try shop()
        var desk = DeliveryDesk()
        buyer[4] = .max
        city.town.exchange.quotes = [.medicine: Quotation(price: 100_000_000)]
        #expect(city.town.exchange.validArchive)
        let previous = city.town.lots[0]
        for invalid in [Int.min, -1, city.town.lots.count, Int.max] {
            let order = place(buyer, town: &city.town, desk: &desk, vendor: invalid)
            #expect(order == nil)
        }
        let id = place(buyer, town: &city.town, desk: &desk)
        #expect(id == nil && desk == DeliveryDesk())
        #expect(city.town.lots[0] == previous && city.town.exchange.inDelivery == nil)
    }

    @Test func parcelOrdersLeavePreparedFoodAlone() throws {
        var (city, buyer) = try shop()
        var desk = DeliveryDesk()
        let food = PreparedFood(product: .food, portions: 7, expires: city.town.hour + 2)
        city.town.lots[0].pantry = food
        let id = place(buyer, town: &city.town, desk: &desk)
        try #require(id == 1)
        #expect(city.town.lots[0].pantry == food && desk.balance.discarded == 0)
    }

    @Test func parcelCostFollowsPaymentAcrossTradeClosings() throws {
        let (base, buyer) = try shop()
        let graph = StreetGraph(base.plan, try Network(base.plan))
        for delivered in [true, false] {
            var city = base, desk = DeliveryDesk()
            let id = place(buyer, town: &city.town, desk: &desk)
            try #require(id == 1)
            let ticket = try #require(desk.active.first)
            city.town.orders = desk
            // Isolate this sale from other customers and replenishment.
            city.town.lots[0].workers = 0
            var book = CivicJournal()
            city.town.businesses(&book, graph: graph)
            #expect(city.town.lots[0].enterprise?.ledger.assets == 0)
            #expect(city.town.exchange.inDelivery == 1)
            city.town.hour = ticket.ready
            city.town.orders?.active[0].vehicle = 10
            city.town.orders?.active[0].dispatched = 0
            city.traffic.handoffs = [.init(id: ticket.id, vehicle: 10, atDoor: delivered)]
            city.settleOrders()
            city.settleOrders()
            let data = try PropertyListEncoder().encode(city.town.lots)
            city.town.lots = try PropertyListDecoder().decode([Lot].self, from: data)
            city.town.businesses(&book, graph: graph)
            let statement = try #require(city.town.lots[0].enterprise?.ledger)
            #expect(statement.assets == (delivered ? -ticket.item.value : 0))
            #expect((statement.deliverySales ?? 0) == (delivered ? ticket.price : 0))
            #expect(statement.residual == 0 && city.town.deliveryBalanced)
            #expect(city.town.lots[0].stock[.medicine] == (delivered ? 3 : 4))
            #expect(city.town.exchange.stock(city.town.lots) == city.town.exchange.balance)
            city.town.hour += 1
            city.town.businesses(&book, graph: graph)
            #expect(city.town.lots[0].enterprise?.ledger.assets == 0)
            #expect(city.town.lots[0].enterprise?.ledger.deliverySales == nil)
        }
    }

    @Test func mealBatchCostsOneWholesaleUnitAcrossMultipleOrders() throws {
        var (city, first) = try shop()
        let graph = StreetGraph(city.plan, try Network(city.plan))
        let second = try #require(city.people.first { $0.home == 4 && $0.years >= 18 && $0.savings > 100_000 })
        city.town.lots[0].output = .food
        city.town.lots[0].stock = [.food: 4]
        let seller = city.town.lots[0]
        var desk = DeliveryDesk()
        for buyer in [first, second] {
            let home = try #require(city.town.lots.first { $0.id == buyer.home })
            let id = desk.place(.hotMeal, buyer: buyer, home: home, vendor: 0, provider: seller, town: &city.town)
            try #require(id != nil)
        }
        city.town.orders = desk
        #expect(city.town.lots[0].pantry?.portions == Product.food.portions - 2)
        #expect(city.town.exchange.consumed == 1)
        city.town.lots[0].workers = 0
        var book = CivicJournal()
        city.town.businesses(&book, graph: graph)
        #expect(city.town.lots[0].enterprise?.ledger.assets == -Product.food.value)
        city.town.hour += 1
        city.town.businesses(&book, graph: graph)
        #expect(city.town.lots[0].enterprise?.ledger.assets == 0)
        #expect(city.town.exchange.stock(city.town.lots) == city.town.exchange.balance)
    }

    @Test func unusablePreparedFoodCannotHideStockAtAnotherShop() throws {
        var town = try MotorLab([.apartment, .retail, .retail], step: 200).city.town
        let home = town.lots[0]
        town.lots[1].output = .food
        town.lots[2].output = .food
        town.lots[1].pantry = PreparedFood(product: .food, portions: 2, expires: town.hour)
        let market = OrderMarket(town)
        #expect(market.vendor(.hotMeal, near: home, town: town, seed: 1) == 1)
        town.hour += 1
        #expect(!OrderMarket(town).stock.contains(.hotMeal))
        town.lots[2].stock = [.food: 1]
        let fresh = OrderMarket(town)
        #expect(fresh.vendor(.hotMeal, near: home, town: town, seed: 1) == 2)
        town.lots[1].pantry = PreparedFood(product: .bread, portions: 2, expires: town.hour + 1)
        #expect(OrderMarket(town).vendor(.hotMeal, near: home, town: town, seed: 1) == 2)
        town.lots[1].stock = [.food: 1]
        #expect(OrderMarket(town).vendor(.hotMeal, near: home, town: town, seed: 1) == 1)
    }

    @Test func rejectedStockCostCannotUseFoodOrChargeForAParcel() throws {
        var (city, buyer) = try shop()
        var desk = DeliveryDesk()
        let floor: Int64 = -1_000_000_000_000
        city.town.lots[0].pendingStockValue = floor
        let id = place(buyer, town: &city.town, desk: &desk)
        try #require(id == 1)
        desk.active[0].vehicle = 10
        desk.active[0].dispatched = 0
        city.town.hour = desk.active[0].ready
        city.town.orders = desk
        city.traffic.handoffs = [.init(id: 1, vehicle: 10, atDoor: true)]
        let people = city.people
        city.settleOrders()
        #expect(city.people == people && city.town.orders?.balance.cancelled == 1)
        #expect(city.town.lots[0].pendingStockValue == floor && city.town.lots[0].stock[.medicine] == 4)
        #expect(city.town.deliveryBalanced && city.town.exchange.stock(city.town.lots) == city.town.exchange.balance)
        city.town.lots[0].output = .food
        city.town.lots[0].stock = [.food: 4]
        let seller = city.town.lots[0], home = city.town.lots[1]
        desk = city.town.couriers
        let meal = desk.place(.hotMeal, buyer: buyer, home: home, vendor: 0, provider: seller, town: &city.town)
        #expect(meal == nil && city.town.lots[0] == seller && city.town.exchange.consumed == 0)
    }

    @Test func aFailedMealRetryCannotDiscardTheSameBatchTwice() throws {
        var (city, buyer) = try shop()
        var desk = DeliveryDesk()
        city.town.hour = 20
        city.town.lots[0].output = .food
        city.town.lots[0].stock = [:]
        city.town.lots[0].inventory = 0
        city.town.lots[0].pantry = PreparedFood(product: .food, portions: 5, expires: 19)
        let provider = city.town.lots[0], home = city.town.lots[1]
        for _ in 0..<2 {
            let id = desk.place(.hotMeal, buyer: buyer, home: home, vendor: 0, provider: provider, town: &city.town)
            #expect(id == nil && desk == DeliveryDesk() && city.town.lots[0] == provider)
        }
        city.town.lots[0].stock = [.food: 1]
        city.town.lots[0].inventory = 1
        let id = desk.place(.hotMeal, buyer: buyer, home: home, vendor: 0, provider: provider, town: &city.town)
        try #require(id == 1)
        #expect(desk.balance.discarded == 5 && city.town.exchange.consumed == 1)
        #expect(city.town.lots[0].pantry?.portions == Product.food.portions - 1)
    }

    @Test func largeLifetimeIDsBelongToPeopleNotOrderSerials() throws {
        var (city, buyer) = try shop()
        var desk = DeliveryDesk()
        buyer[0] = .max
        let id = place(buyer, town: &city.town, desk: &desk)
        try #require(id == 1 && desk.valid)
        desk.active[0].courier = Int(Int32.max) - 1
        #expect(desk.valid)
        var driver = DriverState(id: 1, deliveryID: 1, courierID: Int(Int32.max))
        #expect(driver.validDrops)
        driver.courierID = Int(Int32.max) + 1
        #expect(!driver.validDrops)
        driver.courierID = nil
        driver.deliveryID = 2_000_000_000
        #expect(!driver.validDrops)
    }

    @Test func anArchivedOrderCannotAlsoBePending() throws {
        let (city, buyer) = try shop()
        var town = city.town
        var desk = DeliveryDesk()
        let id = place(buyer, town: &town, desk: &desk)
        try #require(id == 1 && desk.valid)
        let order = try #require(desk.active.first)
        desk.archive(order, hour: town.hour)
        #expect(!desk.valid)
        desk.active = []
        #expect(desk.valid)
        desk.archive(order, hour: town.hour)
        #expect(!desk.valid)
    }

    @Test func refusedSettlementCannotDebitABuyerOrLoseAParcel() throws {
        let (base, buyer) = try shop()
        var city = base
        var desk = DeliveryDesk()
        let id = place(buyer, town: &city.town, desk: &desk)
        try #require(id == 1)
        desk.active[0].vehicle = 10
        desk.active[0].dispatched = 0
        city.town.hour = desk.active[0].ready
        city.town.lots[0].doorstepSales = 1_000_000_000_000
        city.town.orders = desk
        city.traffic.handoffs = [.init(id: 1, vehicle: 10, atDoor: true)]
        let prior = city.people
        city.settleOrders()
        city.settleOrders()
        #expect(city.people == prior && city.town.lots[0].doorstepSales == 1_000_000_000_000)
        #expect(city.town.lots[0].stock[.medicine] == 4 && city.town.exchange.inDelivery == 0)
        #expect(city.town.exchange.stock(city.town.lots) == city.town.exchange.balance)
        #expect(city.town.deliveryBalanced && city.town.orders?.balance.cancelled == 1)
        #expect(city.town.orders?.balance.paid == 0 && city.town.orders?.history.count == 1)
    }

    @Test func midnightIsPostedOnceEvenAcrossAReopen() throws {
        var city = City(land: flatLab(), plan: Plan())
        city.town.hour = 48
        city.town.orders = DeliveryDesk(monthly: [4], daily: 7)
        city.settleOrders()
        #expect(city.town.orders?.monthly == [4, 7])
        let slot = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: slot) }
        try WorldFile.write(city, to: slot)
        var restored = try WorldFile.read(slot)
        restored.settleOrders()
        #expect(restored.town.orders == city.town.orders)
        restored.town.hour += 24
        restored.settleOrders()
        #expect(restored.town.orders?.monthly == [4, 7, 0])
    }

    @Test func missingInventoryIsDetectedBeforeTheNextHour() throws {
        var (city, _) = try shop()
        city.town.exchange.posted = BusinessAudit()
        try city.town.validate()
        city.town.lots[0].stock[.medicine] = 3
        #expect(throws: Violation.self) { try city.town.validate() }
    }
}
