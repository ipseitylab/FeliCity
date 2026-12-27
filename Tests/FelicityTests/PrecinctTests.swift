import Testing
import Foundation
@testable import Felicity

@Suite(.serialized)
struct PrecinctTests {
    private func site(_ kind: Use, _ id: Int, _ x: Float = 0) -> Lot {
        var l = Lot(id: id, kind: kind, center: [x, 0], tangent: [1, 0], road: 1, index: 1, district: 0, born: 0)
        l.quality = 1
        l.reliability = 1
        l.workers = kind.jobs
        return l
    }

    @Test func roomNightsAreConsumedOnceAndKeepTheirPrice() throws {
        var town = Town()
        town.hour = 14
        town.population = 180_000
        town.lots = [site(.hotel, 1), site(.hotel, 2, 1450), site(.park, 3), site(.artMuseum, 4),
                     site(.retail, 5), site(.office, 6)]
        for i in 0...1 { town.lots[i].stock = [.rooms: 90] }
        town.exchange.changes = 180
        let tax = town.venueTickets()
        let centre = try #require(town.lots[0].lodging)
        let remote = try #require(town.lots[1].lodging)
        #expect(centre.appeal.min() > 0 && remote.appeal.max() == 0)
        #expect(centre.arrivals > remote.arrivals)
        #expect(centre.occupied == centre.arrivals && town.market.guests == centre.occupied + remote.occupied)
        #expect(tax + (town.lots[0].visitorSales ?? 0) + (town.lots[1].visitorSales ?? 0) == centre.gross + remote.gross)
        #expect(town.exchange.balance == town.exchange.stock(town.lots))
        let price = Int64(town.market.roomPrice * 100)
        #expect(Int64(town.exchange.consumed) * price == centre.gross + remote.gross)
        let stocks = town.exchange.consumed
        var traded = town
        let graph = StreetGraph(Plan(), try Network(Plan()))
        traded.exchange.process(&traded.lots, graph: graph, hour: traded.hour)
        let account = try #require(traded.lots[0].enterprise?.ledger)
        #expect(account.assets == -(centre.gross / price) * Product.rooms.value)
        #expect(account.residual == 0 && traded.exchange.balance == traded.exchange.stock(traded.lots))
        town.hour = 23
        town.market.roomPrice = 350
        town.lots[0].lodging?.baseRate = 70
        let extra = town.venueTickets()
        #expect(extra == 0 && town.exchange.consumed == stocks)
        #expect(town.lots[0].lodging?.occupied == centre.occupied)
        #expect(town.lots[0].lodging?.quote == 70 && town.lots[1].lodging?.quote == 350)
        var departures = 0
        for day in 1...3 {
            town.hour = day * 24 + 11
            _ = town.venueTickets()
            departures += town.lots[0].lodging?.checkouts ?? 0
        }
        #expect(departures == centre.occupied && town.market.guests == 0)
        var invalid = centre
        invalid.departures.x = -1
        #expect(!invalid.valid)
    }

    @Test func admissionsRespondToWeatherPricingAndGateAccess() throws {
        var town = Town()
        town.hour = 15
        town.population = 50_000
        town.environment.temperature = 21
        town.lots = [site(.park, 1), site(.leisure, 2), site(.artMuseum, 3)]
        for i in town.lots.indices { town.lots[i].precinct = .zoo }
        town.market.admission = [.zoo: 5]
        let sales = town.venueTickets()
        let report = try #require(town.market.parks?[.zoo])
        #expect(report.gates == 1 && report.attractions == 2 && report.visitors > 0)
        #expect(sales == Int64(500 * report.visitors) && sales == report.receipts)
        town.environment.wet = 1
        #expect(town.venueTickets() < sales)
        town.market.admission = [.zoo: 80]
        #expect(town.venueTickets() == 0)
        town.market.admission = [.zoo: 5]
        town.lots[0].damaged = true
        #expect(town.venueTickets() == 0 && town.market.visitors[.zoo] == nil)
        #expect(town.market.valid)
    }

    @Test func leagueAdmissionNeedsArrivalAndReturnsHome() throws {
        var city = try City.alder()
        city.town.hour = 12
        let venue = try #require(city.town.lots.firstIndex { $0.kind == .works })
        city.town.lots[venue].kind = .stadium
        city.town.lots[venue].reliability = 1
        let scheduled = city.town.scheduleEvent(.stadiumGame, after: 4)
        #expect(scheduled)
        city.town.hour += 1
        city.eventTrips()
        let show = try #require(city.town.market.performance)
        let actor = try #require(show.reserved.first)
        let person = try #require(city.people.find(actor))
        let cash = city.people[person].savings
        #expect(city.people.plannedVisits().contains { $0.actor == actor && $0.destination == show.venue })
        city.people.arrive(actor, at: show.venue, day: 0)
        var ledger = CivicJournal()
        city.admitAudience(&ledger)
        #expect(city.people[person].savings == cash && ledger.collections == 0)
        city.town.hour = 16
        city.admitAudience(&ledger)
        let initial = ledger.collections
        city.admitAudience(&ledger)
        #expect(city.people[person].savings == cash - Int64(show.price * 100))
        #expect(initial == ledger.collections && initial == Int64(show.price * 100 * 24))
        _ = city.town.venueTickets()
        #expect(city.town.market.attendance > 0 && city.town.market.valid)
        city.town.hour = 19
        city.eventTrips()
        #expect(city.people.plannedVisits().contains { $0.actor == actor && $0.destination == city.people[person].home })
        _ = city.town.venueTickets()
        #expect(city.town.market.attendance == 0 && city.town.market.performance == nil)
    }

    @Test func polygonExtractionIncludesGrowthAndRejectsUnrelatedGoods() throws {
        var city = try City.start(sample: false)
        let outline = Boundary(ring: [[-510,-90],[-110,-90],[-110,90],[-510,90]])
        var area = PlanningArea(id: 1, outline: outline, district: 0, base: .works, specialization: .quarry, extraction: .ranching)
        #expect(!area.valid)
        area.extraction = .stoneWorks
        city.town.lots = [site(.works, 1, -300)]
        city.town.nextID = 2
        _ = try city.town.regulate(area, land: city.land)
        #expect(city.town.lots[0].product == .stone)
        try city.plan.make(.straight, [[-500,0],[-154,0]], .preset(.street), city.land)
        let net = try Network(city.plan, land: city.land)
        let graph = StreetGraph(city.plan, net)
        city.town.hour = 24
        #expect(city.town.developSites(net, graph, land: city.land) > 0)
        #expect(city.town.lots.allSatisfy { $0.product == .stone && $0.precinct == .stoneWorks })
        city.town.lots[0].enterprise = Enterprise(manufactured: 24)
        city.town.market.prestige = [.stoneWorks: 2290]
        _ = city.town.venueTickets()
        #expect(city.town.market.stars(.stoneWorks) == 2)
    }

    @Test func warningPersistsAndShelterPreventsInjuries() throws {
        var city = try City.start(sample: false)
        city.town.lots = [site(.apartment, 1), site(.weatherRadar, 2, 500)]
        city.town.nextID = 3
        city.town.lots[0].residents = 52
        let before = city.land.depth(.zero)
        city.triggerHazard(.deluge, at: .zero, radius: 76)
        let alert = try #require(city.town.market.alert)
        let due = try #require(alert.impactHour)
        #expect(alert.sensor == 2 && due > city.town.hour && !city.town.lots[0].damaged)
        let early = city.advanceHazards()
        #expect(!early && city.land.depth(.zero) == before)
        let wire = try PropertyListEncoder().encode(city.town.market)
        city.town.market = try PropertyListDecoder().decode(Market.self, from: wire)
        #expect(city.town.market.alert?.impactHour == due && city.town.market.valid)
        city.town.hour = due
        var exposed = city
        city.town.lots[0].serviceRecord = Doorstep(sheltered: 52)
        let impact = city.advanceHazards(), second = exposed.advanceHazards()
        #expect(impact && second)
        #expect(city.land.depth(.zero) > before && city.town.lots[0].damaged)
        #expect(city.town.market.alert?.injured == 0 && exposed.town.lots[0].desk.patients > 0)
        let duplicate = city.advanceHazards()
        #expect(!duplicate)
        #expect(city.town.market.alert?.impactHour == nil && city.town.market.alert?.sensor == 2)
    }

    @Test func lightningTornadoAndRegionalSurge() throws {
        var city = try City.start(sample: false)
        city.town.lots = [site(.tower, 1), site(.park, 2, 20)]
        city.triggerHazard(.storm, at: .zero, radius: 90)
        #expect(city.town.environment.fires?.sites.first?.lot == 1)
        let path = Emergency(event: .tornado, point: .zero, reach: 100, until: 24)
        #expect(path.exposure([65,0], direction: [1,0]) > path.exposure([0,65], direction: [1,0]))
        let point = V2(1620, 1620)
        let baseline = city.land.depth(point)
        city.triggerHazard(.tsunami, at: point, radius: 90)
        #expect(city.land.depth(point) > baseline && !city.land.outerWater.blocks.isEmpty)
    }
}
