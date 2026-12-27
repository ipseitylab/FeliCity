import Testing
import Foundation
@testable import Felicity

@Suite(.serialized)
struct EventCalendarTests {
    private func cityHall() -> Town {
        var town = Town()
        town.hour = 8
        town.lots = [BuildingAsset(.stadium, .local).makeLot(id: 1),
                     BuildingAsset(.artMuseum, .district).makeLot(id: 2),
                     BuildingAsset(.harbourArena).makeLot(id: 3)]
        for i in town.lots.indices { town.lots[i].reliability = 1 }
        town.population = 30_000
        return town
    }

    @Test func chronologicalInsertionConflictAndChangeOfDate() throws {
        var town = cityHall()
        town.market.eventTicket = 80
        let concert = town.scheduleEvent(.arenaConcert, after: 25, at: 3)
        let freeDay = town.scheduleEvent(.galleryOpenDay, after: 4, at: 2)
        #expect(concert && freeDay)
        let paid = town.balance
        let collision = town.scheduleEvent(.stadiumGame, after: 11)
        #expect(!collision && town.balance == paid)
        #expect(town.market.nextOpening(.stadiumGame, from: 19, through: 30) == 20)
        let game = town.scheduleEvent(.stadiumGame, after: 12)
        #expect(game && town.market.programme.map(\.start) == [12, 20, 33])
        let balance = town.balance
        town.market.eventTicket = 10
        let invalid = town.moveEvent(start: 12, to: 15)
        let moved = town.moveEvent(start: 12, to: 41)
        #expect(!invalid && moved && town.balance == balance)
        #expect(town.market.programme.map(\.start) == [20, 33, 41])
        #expect(town.market.programme.map(\.show.price) == [80, 80, 0])
        let data = try PropertyListEncoder().encode(town.market)
        town.market = try PropertyListDecoder().decode(Market.self, from: data)
        #expect(town.market.valid && town.market.festival == 20)
        town.hour = 17
        let locked = town.moveEvent(start: 20, to: 55)
        let canceled = town.cancelEvent(start: 41)
        #expect(!locked && canceled && town.balance == balance)
        #expect(town.market.eventHistory?.first?.kind == .galleryOpenDay)
        town.hour = 20
        let receipts = town.venueTickets()
        #expect(receipts > 0 && town.market.attendance > 0)
        town.hour = 23
        _ = town.venueTickets()
        let report = try #require(town.market.eventHistory?.first)
        #expect(report.receipts == receipts && report.visitors == report.attendance)
        #expect(town.market.festival == 33 && town.market.performance?.kind == .arenaConcert)
        #expect(town.market.attendance == 0 && town.market.laterShows == nil && town.market.valid)
        town.hour = 33
        #expect(town.liveConcertVenue == 3)
        town.lots[2].damaged = true
        _ = town.venueTickets()
        #expect(town.market.eventHistory?.first?.outcome == .eventInterrupted)
        #expect(town.market.programme.isEmpty && town.liveConcertVenue == nil)
    }

    @Test func boundedQueueRejectsCorruptionAndRetainsNextShowOnClosure() throws {
        var town = cityHall()
        for n in 0..<EventSlot.limit {
            let success = town.scheduleEvent(n == 0 ? .stadiumGame : .galleryEvening, after: 4 + n * 12)
            #expect(success)
        }
        let funds = town.balance
        let extra = town.scheduleEvent(.arenaConcert, after: 140)
        #expect(!extra && town.balance == funds && town.market.valid)
        var copy = town.market
        let first = try #require(copy.programme.first)
        copy.laterShows?[0] = first
        #expect(!copy.valid)
        copy = town.market
        var invalid = first.show
        invalid.reserved = [34]
        copy.laterShows?[0] = EventSlot(start: 24, show: invalid)
        #expect(!copy.valid)
        town.lots[0].damaged = true
        _ = town.venueTickets()
        #expect(town.market.festival == 24 && town.market.valid)
        #expect(town.market.eventHistory?.first?.outcome == .eventInterrupted)
    }
}

@Suite(.serialized)
struct CommunitySessionTests {
    @Test func weekdayWeekendWeatherAndPriority() throws {
        var town = Town()
        town.hour = 12
        town.lots = [BuildingAsset(.stadium, .district).makeLot(id: 1),
                     BuildingAsset(.artMuseum, .regional).makeLot(id: 2)]
        for i in town.lots.indices { town.lots[i].reliability = 1 }
        let club = CommunityClub(time: 16, weekends: true, price: 10)
        #expect(club.nextStart(after: 12) == 136)
        #expect(club.nextStart(after: 135) == 160)
        #expect(club.nextStart(after: 159) == 304)
        town.environment.wet = 1
        #expect(club.request(town.lots[0], start: 16, town: town).state == .clubWeather)
        #expect(club.request(town.lots[1], start: 16, town: town).state == .clubReserved)
        let booked = town.scheduleEvent(.galleryEvening, after: 6)
        #expect(booked && club.request(town.lots[1], start: 16, town: town).state == .clubPreempted)
        #expect(club.request(town.lots[1], start: 13, town: town).state == .clubReserved)
        #expect(BuildingAsset(.basketballCourt).makeLot().communitySeats == 12)
        #expect(BuildingAsset(.silkRoadCourt).makeLot().communitySeats == 0)
        #expect(BuildingAsset(.thermalBaths).makeLot().communitySeats == 0)
        let invalid = town.setClub(CommunityClub(price: 41), at: 1)
        #expect(!invalid)
    }

    @Test(arguments: [0, 15])
    func arrivalChargesJustOnceAndReturnsResidents(price: Int) throws {
        var city = try City.alder()
        let i = try #require(city.town.lots.firstIndex { $0.kind == .park })
        city.town.lots[i].kind = .artMuseum
        city.town.lots[i].reliability = 1
        let site = city.town.lots[i].id
        city.town.hour = 18
        let activated = city.town.setClub(CommunityClub(price: price), at: site)
        #expect(activated)
        city.clubTrips()
        let run = try #require(city.town.market.clubs?[site]?.session)
        let actor = try #require(run.waiting.first)
        let row = try #require(city.people.find(actor))
        let balance = city.people[row].savings
        let locked = city.town.setClub(nil, at: site)
        #expect(!locked && run.invited <= run.seats && run.attendance == 0)
        city.people.arrive(actor, at: site, day: city.town.day)
        city.town.hour = 19
        var book = CivicJournal()
        city.admitClubs(&book)
        let data = try JSONEncoder().encode(city.town.market)
        city.town.market = try JSONDecoder().decode(Market.self, from: data)
        city.admitClubs(&book)
        #expect(city.people[row].savings == balance - Int64(price * 100))
        #expect(book.collections == Int64(price * 100 * 24) && city.people.stayUntil(actor) == 21)
        #expect(city.town.market.valid && city.town.market.clubs?[site]?.session?.attendance == 1)
        for closed in [true, false] {
            var copy = city
            copy.town.lots[i].damaged = closed
            copy.town.hour = closed ? 20 : 21
            copy.clubTrips()
            let report = try #require(copy.town.market.clubs?[site]?.session)
            #expect(report.state == (closed ? .clubClosed : .clubFinished))
            #expect(report.waiting.isEmpty && report.inside.isEmpty && report.gross == Int64(price * 100))
            #expect(copy.people.stayUntil(actor) == nil && copy.town.market.valid)
            #expect(copy.people.plannedVisits().contains { $0.actor == actor && $0.destination == copy.people[row].home })
            let removed = copy.town.setClub(nil, at: site)
            #expect(removed && copy.town.market.clubs == nil)
        }
    }
}

@Suite(.serialized)
struct RecreationMarketTests {
    @Test func parkGatesShareSmallCrowdsAndObserveOperatingHours() {
        var town = Town()
        town.population = 550
        town.environment.wet = 0
        town.environment.temperature = 21
        town.lots = [Precinct.gardens, .amusement].enumerated().map { offset, precinct in
            var lot = BuildingAsset(.park, .district).makeLot(id: offset + 1)
            lot.precinct = precinct
            lot.reliability = 1
            return lot
        }
        town.market.admission = [.gardens: 0, .amusement: 0]
        town.hour = 14
        _ = town.venueTickets()
        #expect(town.market.visitors[.gardens] == 5 && town.market.visitors[.amusement] == 5)
        town.hour = 20
        _ = town.venueTickets()
        #expect(town.market.visitors[.gardens] == 0 && town.market.visitors[.amusement] == 10)
        town.hour = 23
        _ = town.venueTickets()
        #expect(town.market.visitors.values.reduce(0,+) == 0 && town.market.valid)
    }

    @MainActor @Test func calendarAndSessionsSurviveWorldArchive() throws {
        var city = try City.alder()
        let i = try #require(city.town.lots.firstIndex { $0.kind == .park })
        city.town.lots[i].kind = .artMuseum
        city.town.lots[i].reliability = 1
        let site = city.town.lots[i].id
        city.town.hour = 18
        let activated = city.town.setClub(CommunityClub(), at: site)
        let first = city.town.scheduleEvent(.specialExhibition, after: 24, at: site)
        let second = city.town.scheduleEvent(.galleryOpenDay, after: 48, at: site)
        #expect(activated && first && second)
        city.clubTrips()
        let session = try #require(city.town.market.clubs?[site]?.session)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: url) }
        try WorldFile.write(city, to: url)
        let loaded = try WorldFile.read(url)
        #expect(loaded.town.market.clubs?[site]?.session?.waiting == session.waiting)
        #expect(loaded.town.market.programme.map(\.start) == [42, 66])
        #expect(loaded.town.market.valid)
    }
}
