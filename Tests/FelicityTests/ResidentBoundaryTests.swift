import CivicCore
import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct ResidentBoundaryTests {
    // A sparse but legal number. Saturating an invalid 64-bit ID would
    // operate on this person's real account.
    private let high = Int(Int32.max)
    private func residents() -> Population {
        [Resident(1, 1, 0, 8_000, 250_000, 2, 90, 0),
         Resident(.max, 1, 0, 9_000, 125_000, 2, 55, 0)]
    }

    @Test func outOfRangeIdentifiersCannotAliasARealResident() {
        let original = residents()
        #expect(original.audit(serial: high))
        #expect(original.find(high) == 1 && original.find(Int.max) == nil)
        for invalid in [high + 1, Int.max, 0, -1, Int.min] {
            var people = original
            #expect(people.collect(.init(actor: invalid, ward: 0, kind: .shoulder), day: 7) == 0)
            people.charge(invalid, cents: 150, on: 7)
            let treated = people.treat(invalid, change: 10, on: 7)
            let bought = people.payOrder(buyer: invalid, courier: 1, total: 200, wage: 50, on: 7, meal: true)
            let delivered = people.payOrder(buyer: 1, courier: invalid, total: 200, wage: 50, on: 7, meal: false)
            #expect(!treated && !bought && !delivered)
            people.arrive(invalid, at: 2, day: 7, fare: 25)
            #expect(people == original && people.locationRevision == original.locationRevision)
        }
    }

    @Test func rejectedValuesDoNotChangeMoneyHistoryOrLocation() {
        let original = residents()
        var people = original
        people.arrive(1, at: .max, day: 1, fare: 100)
        people.arrive(1, at: 2, day: .max, fare: 100)
        people.arrive(1, at: 2, day: 1, fare: .max)
        people.arrive(1, at: 2, day: 1, status: .max)
        people.arrive(1, at: 2, day: 1, fare: -1)
        people.arrive(2, at: 2, day: 1)
        people.charge(1, cents: .max, on: 2)
        let treatment = people.treat(1, change: 3, on: -1)
        let payment = people.payOrder(buyer: high, courier: 1, total: 90, wage: 50, on: .max, meal: true)
        #expect(!treatment && !payment)
        #expect(people == original)
        #expect(people.locationRevision == original.locationRevision)
    }

    @Test func exactBoundaryRemainsUsableAndSnapshotIsIndependent() {
        let original = residents()
        var people = original
        let treatment = people.treat(high, change: 1, on: 7)
        let payment = people.payOrder(buyer: high, courier: 1, total: 102, wage: 2, on: 7, meal: true)
        #expect(treatment && payment)
        people.arrive(high, at: 7, day: 8, fare: 100)
        #expect(people[1].savings == 124_798 && people[0].savings == 250_002)
        #expect(people[1].fitness == 56 && people.card(high)?.location == 7)
        #expect(people.locationRevision == 1 && people.audit(serial: high))
        #expect(original[1].savings == 125_000 && original[1].fitness == 55)
        #expect(original.events(high).isEmpty)
    }

    @Test func civicVisitsAndDriverPayRejectNarrowingBeforeMutating() {
        let original = residents()
        var people = original
        for bad in [Int.min, -1, high + 1, Int.max] {
            let paid = people.payDriver(bad, net: 50, tax: 1, day: 2)
            let taxed = people.payDriver(high, net: 50, tax: bad, day: 2)
            let dated = people.payDriver(high, net: 50, tax: 1, day: bad)
            let amount = people.payDriver(high, net: bad, tax: 1, day: 2)
            #expect(!paid && !taxed && !dated && !amount)
            let admission = people.debitVisit(high, amount: 150, day: bad, event: 20)
            let event = people.debitVisit(high, amount: 150, day: 1, event: bad)
            let empty = people.invite(1, to: 2, hour: bad, purpose: .match, minimum: 0)
            let invalidPlace = people.invite(1, to: bad, hour: 2, purpose: .care, minimum: 1)
            let invalidPrice = people.invite(1, to: 2, hour: 2, purpose: .departure, minimum: bad)
            let returned = people.returnTrip(bad, from: 2, at: 2)
            let badTime = people.returnTrip(high, from: 2, at: bad)
            #expect(admission == 0 && event == 0 && empty.isEmpty && invalidPlace.isEmpty && invalidPrice.isEmpty)
            #expect(!returned && !badTime && people == original)
        }
        let credited = people.payDriver(high, net: 50, tax: 1, day: 2)
        let debited = people.debitVisit(high, amount: 150, day: 3, event: 21)
        #expect(credited && debited == 150 && people[1].savings == 124_900)
        #expect(people[0] == original[0] && original[1].savings == 125_000)
    }

    @Test func parkingAndFaresConserveCentsAtBothAccountLimits() throws {
        var city = City(land: flatLab(), plan: Plan())
        city.people = residents()
        city.people[0][4] = .min + 70
        var cards = try [#require(city.people.card(1)), #require(city.people.card(high))]
        cards[1].travel = .max - 90
        try city.people.load(.init("PHIS", payload: cards.withUnsafeBytes { Data($0) }))
        let before = city.people
        city.people.arrive(1, at: 4, day: 8, fare: 71)
        city.people.arrive(high, at: 4, day: 8, fare: 91)
        #expect(city.people == before && city.people.locationRevision == before.locationRevision)
        city.traffic.parkingLedger = GarageLedger(charging: [1: 250, high: 100, 3: 50], earned: 400)
        city.town.roadIncome = 400
        city.postTravelExpenses()
        #expect(city.traffic.garages.charging.isEmpty && city.traffic.garages.earned == 160)
        #expect(city.town.roadIncome == 160 && city.people[0].savings == Int64(Int32.min))
        #expect(city.people.card(1)?.travel == 70 && city.people.card(high)?.travel == Int32.max)
        #expect(city.people[1].savings == before[1].savings - 90)
        let paid = city.people
        city.postTravelExpenses()
        #expect(city.people == paid && city.town.roadIncome == 160 && city.traffic.garages.earned == 160)
    }

    @Test func fullWidthCardValuesAreSafeToInspect() {
        var card = FelCard()
        card.nextDay = 1
        card.income = .max
        card.pension = .max
        card.welfare = .max
        card.tax = .min
        card.utilities = .min
        let resident = residents()[0]
        let view = CityExperience().individual(resident, card: card)
        #expect(view.valid && view.benefits.x == 1)
        card.tax = .max
        card.rent = .max
        card.utilities = .max
        card.income = 1
        let debt = CityExperience().individual(resident, card: card)
        #expect(debt.valid && debt.benefits.x == 0)
    }
}
