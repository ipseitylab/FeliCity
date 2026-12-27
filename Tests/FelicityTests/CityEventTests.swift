import Testing
import Foundation
@testable import Felicity

@Suite(.serialized)
struct CityEventTests {
    private func venue(_ type: Use, _ id: Int = 1) -> Lot {
        var lot = BuildingAsset(type, .regional).makeLot(id: id)
        lot.reliability = 1
        lot.quality = 1
        return lot
    }

    private func arena(_ site: LeisureSite, _ id: Int) -> Lot {
        var lot = BuildingAsset(site).makeLot(id: id)
        lot.reliability = 1
        lot.quality = 1
        return lot
    }

    private func fundedTown(_ sites: [Lot]) -> Town {
        var town = Town()
        town.lots = sites
        for _ in 0..<50 {
            var lot = venue(.tower, town.lots.count + 1)
            lot.residents = 212
            town.lots.append(lot)
        }
        town.nextID = town.lots.count + 1
        town.reconcile()
        return town
    }

    @Test func programmesMatchSitesAndRequireOpenDoors() throws {
        let major = EventKind.allCases.filter { $0.host != nil }
        #expect(major.count == 7 && !major.contains(.orbitalLaunch))
        for type in Use.allCases {
            let site = venue(type)
            let choices = major.filter { $0.capacity(site) > 0 }
            switch type {
            case .stadium: #expect(choices == [.stadiumGame, .cityGames, .outdoorFestival])
            case .artMuseum: #expect(choices == [.specialExhibition, .galleryEvening, .galleryOpenDay])
            default: #expect(choices.isEmpty)
            }
        }
        var wing = venue(.stadium)
        wing.wing = CampusWing(campus: 1, unit: .schoolGym)
        #expect(major.allSatisfy { $0.seats(wing) == 0 })
        var town = Town()
        town.lots = [venue(.stadium), venue(.artMuseum, 2), venue(.stadium, 3)]
        town.lots[0].damaged = true
        town.lots[2].born = town.hour
        #expect(town.concertSite(.stadiumGame) == nil)
        town.hour += 3
        #expect(town.concertSite(.stadiumGame)?.id == 3)
        let wrongVenue = town.scheduleEvent(.specialExhibition, after: 4, at: 3)
        let tooSoon = town.scheduleEvent(.specialExhibition, after: 3, at: 2)
        let tooLate = town.scheduleEvent(.specialExhibition, after: 169, at: 2)
        #expect(!wrongVenue && !tooSoon && !tooLate)
        let available = town.scheduleEvent(.specialExhibition, after: 168, at: 2)
        #expect(available && town.market.performance?.venue == 2)
        // A booking four hours from now would be a separate slot. This
        // match actually overlaps the gallery opening at hour +168.
        let overlap = town.scheduleEvent(.stadiumGame, after: 167)
        #expect(!overlap)
        town.lots[1].road = 0
        _ = town.venueTickets()
        #expect(town.market.festival == nil && town.market.performance == nil)
        #expect(town.market.eventHistory?.first?.outcome == .eventInterrupted)
    }

    @Test func onlyDedicatedArenasCanHostConcerts() {
        for place in LeisureSite.allCases {
            var town = Town()
            town.lots = [arena(place, 1)]
            town.lots[0].precinct = .arena
            for kind in EventKind.allCases {
                if kind == .arenaConcert && (place == .harbourArena || place == .pearlDome) {
                    #expect(town.concertSite(kind)?.id == 1)
                    continue
                }
                #expect(kind.seats(town.lots[0]) == 0)
                #expect(town.concertSite(kind) == nil)
                let scheduled = town.scheduleEvent(kind, after: 4, at: 1)
                #expect(!scheduled && town.market.performance == nil)
            }
        }
        var wing = arena(.pearlDome, 1)
        wing.wing = CampusWing(campus: 1, unit: .schoolGym)
        #expect(EventKind.arenaConcert.seats(wing) == 0)
    }

    @Test func concertSelectionBillingAndRecordsSurviveSaving() throws {
        var town = fundedTown([venue(.stadium), arena(.harbourArena, 2), arena(.pearlDome, 3)])
        town.hour = 14
        let kind = EventKind.arenaConcert
        #expect(kind.seats(town.lots[1]) == 1200 && kind.seats(town.lots[2]) == 2000)
        #expect(town.concertSite(kind)?.id == 3)
        #expect(town.concertSite(.outdoorFestival)?.id == 1)
        town.lots[2].damaged = true
        #expect(town.concertSite(kind)?.id == 2)
        town.lots[2].damaged = false
        town.lots[2].level = 2
        #expect(kind.seats(town.lots[2]) == 2650)
        let funds = town.balance
        let wrong = town.scheduleEvent(kind, after: 5, at: 1)
        #expect(!wrong && town.balance == funds)
        town.market.eventTicket = 65
        town.market.eventKind = kind
        town.market.eventVenue = 2
        let booked = town.scheduleEvent(kind, after: 5, at: 2)
        let overlap = town.scheduleEvent(.outdoorFestival, after: 5, at: 1)
        let cost = kind.preparation(1200)
        #expect(booked && !overlap && cost > 0 && town.balance == funds - cost)
        let archive = try PropertyListEncoder().encode(town.market)
        town.market = try PropertyListDecoder().decode(Market.self, from: archive)
        #expect(town.market.valid && town.market.eventKind == kind && town.market.eventVenue == 2)
        #expect(town.market.performance?.kind == kind && town.market.performance?.venue == 2)
        town.market.eventTicket = 10
        #expect(town.liveConcertVenue == nil)
        town.hour = 19
        #expect(town.liveConcertVenue == 2)
        let receipts = town.venueTickets()
        let show = try #require(town.market.performance)
        #expect(show.price == 65 && show.capacity == 1200 && show.visitors > 0)
        #expect(receipts == show.receipts && receipts == Int64(show.visitors * 65 * 100))
        let repeated = town.venueTickets()
        #expect(repeated == 0)
        town.hour += 3
        #expect(town.liveConcertVenue == nil)
        _ = town.venueTickets()
        let result = try #require(town.market.eventHistory?.first)
        #expect(result.kind == kind && result.venue == 2 && result.outcome == .eventComplete)
        #expect(result.receipts == receipts && result.preparation == cost && town.market.valid)
        #expect(town.market.performance == nil && town.market.festival == nil)
    }

    @Test func preparationsArePaidOnceAndAdmissionsCloseOnce() throws {
        var town = fundedTown([venue(.stadium), venue(.stadium, 2)])
        town.hour = 10
        let funds = town.balance
        let fee = EventKind.stadiumGame.preparation(1200)
        let booked = town.scheduleEvent(.stadiumGame, after: 4, at: 2)
        #expect(booked && town.market.performance?.venue == 2)
        #expect(town.balance == funds - fee)
        let canceled = town.cancelEvent()
        #expect(canceled && town.balance == funds - fee)
        #expect(town.market.eventHistory?.first?.outcome == .eventWithdrawn)
        let again = town.scheduleEvent(.stadiumGame, after: 4, at: 1)
        #expect(again && town.balance == funds - 2 * fee)
        town.market.eventTicket = 165
        town.hour += 1
        let late = town.cancelEvent()
        #expect(!late)
        town.hour = 14
        let receipts = town.venueTickets()
        let show = try #require(town.market.performance)
        #expect(show.visitors > 0 && show.price == 40)
        #expect(receipts == show.receipts && receipts == Int64(show.visitors * 40 * 100))
        let wire = try PropertyListEncoder().encode(town.market)
        town.market = try PropertyListDecoder().decode(Market.self, from: wire)
        let repeated = town.venueTickets()
        #expect(repeated == 0 && town.market.valid)
        town.hour = 17
        _ = town.venueTickets()
        let closed = try #require(town.market.eventHistory?.first)
        #expect(closed.attendance == show.visitors && closed.receipts == receipts)
        #expect(closed.preparation == fee && closed.outcome == .eventComplete)
        try town.pay(town.balance)
        let denied = town.scheduleEvent(.stadiumGame, after: 4)
        #expect(!denied && town.market.performance == nil && town.balance == 0)
    }

    @Test(arguments: [EventKind.galleryOpenDay, .arenaConcert])
    func residentsPayOnceOnEntryAndReturnHome(_ kind: EventKind) throws {
        var city = try City.alder()
        city.town.hour = 12
        let i = try #require(city.town.lots.firstIndex { $0.kind == .works })
        let id = city.town.lots[i].id
        let concert = kind == .arenaConcert
        city.town.lots[i] = concert ? arena(.pearlDome, id) : venue(.artMuseum, id)
        #expect(city.town.concertSite(.outdoorFestival)?.id != id)
        let setting = concert ? 35 : 165
        city.town.market.eventTicket = setting
        let booked = city.town.scheduleEvent(kind, after: 4, at: id)
        #expect(booked && city.town.market.eventTicket == setting)
        city.town.hour += 1
        city.eventTrips()
        let show = try #require(city.town.market.performance)
        #expect(show.price == (concert ? setting : 0) && show.valid)
        let actor = try #require(show.reserved.first)
        let person = try #require(city.people.find(actor))
        let before = city.people[person].savings
        city.people.arrive(actor, at: id, day: 0)
        var book = CivicJournal()
        city.town.hour = 16
        city.admitAudience(&book)
        city.admitAudience(&book)
        let charge = Int64(show.price * 100)
        #expect(city.town.market.performance?.admitted == [actor])
        #expect(city.town.market.performance?.receipts == charge && book.collections == charge * 24)
        #expect(city.people[person].savings == before - charge)
        _ = city.town.venueTickets()
        city.town.hour += show.kind.duration
        city.eventTrips()
        _ = city.town.venueTickets()
        #expect(city.people.plannedVisits().contains { $0.actor == actor && $0.destination == city.people[person].home })
        #expect(city.town.market.eventHistory?.first?.price == show.price && city.town.market.valid)
    }

    @Test func invitationsReflectHoursAndTransitInBothDirections() {
        let site = venue(.stadium)
        var town = Town()
        let sparse = EventAccess(town, at: site, start: 15, kind: .cityGames)
        var a = Line(id: 1, mode: .bus, stops: [[742, 0], [30, 0]])
        a.fleet = LineFleet(first: 7, last: 20)
        let b = Line(id: 2, mode: .bus, stops: [[742, 0], [18, 0]])
        var c = Line(id: 3, mode: .bus, stops: [[910, 0], [40, 0], [950, 0]])
        c.express = true
        town.lines = [a, b, c]
        let access = EventAccess(town, at: site, start: 15, kind: .cityGames)
        #expect(access.inbound == 2 && access.outbound == 1)
        let daytime = access.invitations(population: 3000, seats: 2400, price: 40, start: 15)
        #expect(daytime > sparse.invitations(population: 3000, seats: 2400, price: 40, start: 15))
        #expect(daytime > access.invitations(population: 3000, seats: 2400, price: 40, start: 1))
        #expect(daytime > access.invitations(population: 3000, seats: 2400, price: 150, start: 15))
    }

    @Test func unexpectedClosureReleasesEarlyAndAdmittedGuests() throws {
        var city = try City.alder()
        let graph = StreetGraph(city.plan, try Network(city.plan, land: city.land))
        city.town.hour = 12
        let i = try #require(city.town.lots.firstIndex { $0.kind == .works })
        let id = city.town.lots[i].id
        city.town.lots[i].kind = .artMuseum
        city.town.lots[i].reliability = 1
        let booked = city.town.scheduleEvent(.galleryOpenDay, after: 4, at: id)
        #expect(booked)
        city.town.hour += 1
        city.eventTrips()
        let show = try #require(city.town.market.performance)
        let actor = try #require(show.reserved.first)
        let row = try #require(city.people.find(actor))
        let home = city.people[row].home
        city.people.arrive(actor, at: id, day: city.town.day)
        for arrival in [13, 16] {
            var sample = city, book = CivicJournal()
            sample.town.hour = arrival
            sample.admitAudience(&book)
            #expect(sample.people.stayUntil(actor) == (arrival < 16 ? 16 : 16 + show.kind.duration))
            sample.town.hour += 1
            sample.town.lots[i].damaged = true
            #expect(sample.town.eventVenue(show) == nil)
            sample.admitAudience(&book)
            let refreshed = sample.reconcilePeople(graph, advance: true, insideTick: true)
            #expect(refreshed)
            sample.eventTrips()
            #expect(sample.people.stayUntil(actor) == nil)
            #expect(sample.people.plannedVisits().contains { $0.actor == actor && $0.destination == home })
            #expect(sample.town.market.performance == nil && sample.town.market.eventHistory?.first?.outcome == .eventInterrupted)
        }
    }

    @Test func oldParkFestivalCanLoadAndReleasesItsSlot() throws {
        var town = Town()
        town.lots = [venue(.park), venue(.stadium, 2)]
        town.lots[0].precinct = .arena
        town.market.festival = town.hour + 4
        town.market.performance = TicketOffice(kind: .outdoorFestival, venue: 1, capacity: 250, price: 40)
        let archive = try PropertyListEncoder().encode(town.market)
        town.market = try PropertyListDecoder().decode(Market.self, from: archive)
        #expect(town.market.valid)
        let legacy = try #require(town.market.performance)
        #expect(town.eventVenue(legacy) == nil)
        town.hour += 1
        _ = town.venueTickets()
        #expect(town.market.performance == nil && town.market.eventHistory?.first?.outcome == .eventInterrupted)
        let retry = town.scheduleEvent(.outdoorFestival, after: 4)
        #expect(retry && town.market.performance?.venue == 2 && town.market.valid)
    }

    @Test func reportHistoryIsBoundedAndSaved() throws {
        var town = Town()
        town.lots = [venue(.artMuseum)]
        for _ in 0...EventResult.limit {
            let scheduled = town.scheduleEvent(.galleryEvening, after: 5)
            let canceled = town.cancelEvent()
            #expect(scheduled && canceled)
            town.hour += 1
        }
        let saved = try JSONEncoder().encode(town.market)
        let loaded = try JSONDecoder().decode(Market.self, from: saved)
        let reports = try #require(loaded.eventHistory)
        #expect(loaded.valid && reports.count == EventResult.limit)
        #expect(reports[0].kind == .galleryEvening && reports[0].start == town.hour + 4)
        town.market.eventHistory?.append(reports[0])
        #expect(!town.market.valid)
        let invalid = TicketOffice(kind: .galleryOpenDay, venue: 1, capacity: 650, price: 165)
        #expect(!invalid.valid)
    }
}
