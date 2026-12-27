import Testing
@testable import Felicity

struct SiteHistoryTests {
    private func site(_ kind: Use) -> Lot {
        Lot(id: 1, kind: kind, center: .zero, tangent: [1, 0], road: 0, index: 0, district: 0, born: 0)
    }

    @Test func pricingUndoPreservesPrepaidStaysAndCurrentQuote() throws {
        var city = City(land: flatLab(), plan: Plan())
        let original = site(.hotel)
        var priced = original
        priced.lodging = HotelLedger(baseRate: 110, yieldPricing: true)
        let edit = Edit(sites: [original], after: [priced], balanceChange: 0)
        city.town.lots = [priced]
        try #require(edit.apply(&city, reverse: true))
        #expect(city.town.lots[0].lodging == nil)
        try #require(edit.apply(&city, reverse: false))
        var stay = try #require(city.town.lots[0].lodging)
        stay.quote = 125
        city.town.lots[0].stock = [.rooms: 20]
        let nights = stay.book(4, at: &city.town.lots[0], hour: 18)
        try #require(nights > 0)
        city.town.lots[0].lodging = stay
        let booked = city.town.lots[0]
        try #require(edit.apply(&city, reverse: true))
        var expected = booked
        expected.lodging?.baseRate = nil
        expected.lodging?.yieldPricing = false
        #expect(city.town.lots[0] == expected)
        try #require(edit.apply(&city, reverse: false))
        #expect(city.town.lots[0] == booked)
    }

    @Test func changingRideFareDoesNotRewindCash() throws {
        var city = City(land: flatLab(), plan: Plan())
        var original = site(.park)
        original.parkRide = ParkRide(kind: .teaGarden, northSouth: true, positive: true, along: 0.5, price: 8)
        var priced = original
        priced.parkRide?.price = 10
        let edit = Edit(sites: [original], after: [priced], balanceChange: 0)
        city.town.lots = [priced]
        city.town.lots[0].cash += 1_000
        try #require(edit.apply(&city, reverse: true))
        #expect(city.town.lots[0].cash == original.cash + 1_000)
        #expect(city.town.lots[0].parkRide?.price == 8)
    }

    @Test func undoDamagePreservesLaterServiceAndSettlement() throws {
        var city = City(land: flatLab(30), plan: Plan())
        city.town.lots = [site(.apartment)]
        city.town.lots[0].residents = 40
        let start = city
        city.triggerHazard(.meteor, at: .zero, radius: 68)
        var edit = Edit(start.land, city.land)
        edit.lots = (start.town.lots, city.town.lots, 0)
        edit.fire = FireEdit(start.town, city.town)
        let cases = city.town.lots[0].desk.patients
        try #require(cases > 1 && city.town.lots[0].damaged)
        city.town.lots[0].serviceRecord?.patients -= 1
        city.town.lots[0].serviceRecord?.mail = 12
        city.town.lots[0].cash += 800
        for undo in [true, false] {
            try #require(edit.apply(&city, reverse: undo))
            let current = city.town.lots[0]
            #expect(current.damaged == !undo)
            #expect(current.desk.patients == cases - 1 && current.desk.mail == 12)
            #expect(current.cash == start.town.lots[0].cash + 800)
        }
    }
}
