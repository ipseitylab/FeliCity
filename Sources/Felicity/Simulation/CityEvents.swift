import Foundation
import simd

enum EventKind: String, Codable, CaseIterable, Sendable {
    case stadiumGame, cityGames, outdoorFestival
    case specialExhibition, galleryEvening, galleryOpenDay
    case arenaConcert
    case orbitalLaunch

    /// Indoor arenas share a land use with stadiums, but have their own
    /// programme. Use this distinction in both the desk and the simulation.
    enum Host: String, CaseIterable, Sendable {
        case stadium, artMuseum, arenaConcert

        func accepts(_ site: Lot) -> Bool {
            guard site.canHostMajorEvent else { return false }
            switch self {
            case .stadium: return site.kind == .stadium && !site.isConcertArena
            case .artMuseum: return site.kind == .artMuseum
            case .arenaConcert: return site.isConcertArena
            }
        }
    }

    /// Spaceport missions keep their own controls and share the trip ledger.
    var host: Host? {
        switch self {
        case .stadiumGame, .cityGames, .outdoorFestival: .stadium
        case .specialExhibition, .galleryEvening, .galleryOpenDay: .artMuseum
        case .arenaConcert: .arenaConcert
        case .orbitalLaunch: nil
        }
    }

    var duration: Int {
        switch self {
        case .outdoorFestival, .specialExhibition: 5
        case .cityGames: 6
        case .galleryEvening, .galleryOpenDay: 4
        default: 3
        }
    }

    var admissionFree: Bool { self == .galleryOpenDay }

    /// Structural capacity is available to the inspector even while the
    /// venue is still being built. The catalogue flag distinguishes stadiums
    /// and art museums from specialized sites with the same underlying use.
    func seats(_ site: Lot) -> Int {
        if self == .orbitalLaunch {
            guard site.wing == nil, site.industry == .spaceport else { return 0 }
            let area = site.footprint.x * site.footprint.y
            return min(2650, 420 + Int(area * 0.125) + 100 * (site.level - 1))
        }
        guard host?.accepts(site) == true else { return 0 }
        let scale = site.edition
        let base: Int
        switch self {
        case .stadiumGame: base = scale?.choose(420, 720, 1200) ?? 420
        case .cityGames: base = scale?.choose(500, 1040, 2400) ?? 500
        case .outdoorFestival: base = scale?.choose(530, 920, 1800) ?? 530
        case .specialExhibition: base = scale?.choose(120, 260, 510) ?? 260
        case .galleryEvening: base = scale?.choose(100, 220, 420) ?? 220
        case .galleryOpenDay: base = scale?.choose(140, 360, 640) ?? 360
        case .arenaConcert: base = site.leisureSite == .pearlDome ? 2000 : 1200
        case .orbitalLaunch: return 0
        }
        return min(2650, base * site.level)
    }

    func capacity(_ site: Lot) -> Int {
        guard site.acceptsVisitors else { return 0 }
        if self == .orbitalLaunch && site.workers <= 0 { return 0 }
        return seats(site)
    }

    func preparation(_ seats: Int) -> Int64 {
        // A launch already consumes an assembled mission.
        if self == .orbitalLaunch { return 0 }
        return Int64(240 + seats * (admissionFree ? 1 : duration)) * 100
    }

    func issue(at site: Lot, hour: Int, launched: Bool = false) -> String? {
        if site.born + 3 > hour { return "eventBuilding" }
        if !site.acceptsVisitors { return "eventOffline" }
        if self == .orbitalLaunch && (site.workers <= 0 || (!launched && site.stock[.launchService, default: 0] < 1)) {
            return "needLaunch"
        }
        return seats(site) > 0 ? nil : "eventOffline"
    }
}

/// Service at the last inbound hour and at dismissal, excluding skipped
/// stops and closed stations. A line is counted at most once in each window.
struct EventAccess {
    var inbound = 0, outbound = 0

    init(_ town: Town, at site: Lot, start: Int, kind: EventKind) {
        for line in town.lines where line.mode != .freightRail && line.mode != .taxi && !line.mode.aerial {
            let near: Bool
            if let rail = town.metro, line.route != nil {
                near = line.calls(rail).contains { distance_squared(site.center, line.stops[$0]) <= 160_000 }
            } else {
                near = line.servedStops.contains { distance_squared(site.center, $0) <= 160_000 }
            }
            guard near else { continue }
            if line.operating(start - 1) { inbound += 1 }
            if line.operating(start + kind.duration) { outbound += 1 }
        }
    }

    /// This is the invitation ceiling, never an attendance guarantee.
    func invitations(population: Int, seats: Int, price: Int, start: Int) -> Int {
        let service = 80 + min(inbound, 3) * 8 + min(outbound, 3) * 4
        let time = (8...21).contains(start % 24) ? 100 : 45
        let week = start / 24 % 7 >= 5 ? 115 : 100
        let demand = population * (180 - price) * service * time * week / 1_050_000_000
        return min(2048, seats * 4 / 5, demand)
    }
}

struct TicketOffice: Codable, Equatable, Sendable {
    let kind: EventKind
    let venue, capacity, price: Int
    var reserved = [Int]()
    var admitted = [Int]()
    var visitors = 0
    var receipts: Int64 = 0
    var launched: Bool?
    var preparation: Int64?
    var visitorGateClosed: Bool?
    var attendance: Int { admitted.count + visitors }
    var valid: Bool {
        (1...1_000_000_000).contains(venue) && (1...2650).contains(capacity) &&
        (kind.admissionFree ? price == 0 : (10...165).contains(price)) &&
        (preparation == nil || preparation == kind.preparation(capacity)) &&
        (kind == .orbitalLaunch || launched == nil) &&
        reserved.count + admitted.count <= 2048 && (0...capacity).contains(visitors) &&
        reserved.count + attendance <= capacity && Set(reserved + admitted).count == reserved.count + admitted.count &&
        (reserved + admitted).allSatisfy { (1...Int(Int32.max)).contains($0) } &&
        receipts == Int64(attendance * price * 100)
    }
}

enum EventOutcome: String, Codable, Sendable {
    case eventComplete, eventWithdrawn, eventInterrupted
}

/// Previous shows retain aggregate accounts, never resident IDs.
struct EventResult: Codable, Equatable, Sendable {
    static let limit = 6
    let kind: EventKind
    let outcome: EventOutcome
    let venue, start, capacity, attendance, price: Int
    let preparation: Int64
    var visitors: Int?
    var receipts: Int64 { Int64(attendance * price * 100) }
    var valid: Bool {
        (1...1_000_000_000).contains(venue) && (0...51_000_000).contains(start) &&
        (1...2650).contains(capacity) && (0...capacity).contains(attendance) &&
        (outcome != .eventWithdrawn || attendance == 0) && (0...attendance).contains(visitors ?? 0) &&
        (kind.admissionFree ? price == 0 : (10...165).contains(price)) &&
        (preparation == 0 || preparation == kind.preparation(capacity))
    }
}

extension Market {
    mutating func finishEvent(_ outcome: EventOutcome) {
        if let slot = programme.first { archive(slot, outcome) }
        replaceProgramme(laterShows ?? [])
    }
}

extension Town {
    func concertSite(_ kind: EventKind) -> Lot? {
        lots.lazy.filter { kind.issue(at: $0, hour: hour) == nil }
            .max { a, b in
                let x = kind.seats(a), y = kind.seats(b)
                return x == y ? a.id > b.id : x < y
            }
    }

    @discardableResult
    mutating func scheduleEvent(_ kind: EventKind, after hours: Int, at venue: Int? = nil) -> Bool {
        guard (4...168).contains(hours), market.accepts(kind, start: hour + hours) else { return false }
        let candidate: Lot?
        if let venue { candidate = lots.first { $0.id == venue } }
        else { candidate = concertSite(kind) }
        guard let site = candidate, kind.issue(at: site, hour: hour) == nil else { return false }
        let seats = kind.seats(site)
        let cost = kind.preparation(seats)
        let price = kind.admissionFree ? 0 : market.eventTicket
        let show = TicketOffice(kind: kind, venue: site.id, capacity: seats, price: price, preparation: cost)
        guard show.valid else { return false }
        if cost > 0 {
            do { try pay(cost) } catch { return false }
        }
        market.replaceProgramme(market.programme + [EventSlot(start: hour + hours, show: show)])
        return true
    }

    func eventVenue(_ show: TicketOffice) -> Lot? {
        guard let site = lots.first(where: { $0.id == show.venue }),
              show.kind.issue(at: site, hour: hour, launched: show.launched == true) == nil else { return nil }
        return site
    }
}

extension City {
    /// Invite through the resident trip planner after regular shifts have
    /// been assigned. The invitation itself never creates a paid visitor.
    mutating func eventTrips() {
        guard let start = town.market.festival, var show = town.market.performance else { return }
        let hour = town.hour
        let end = start + show.kind.duration
        if hour >= end {
            for id in show.admitted + show.reserved { people.returnTrip(id, from: show.venue, at: hour) }
            return
        }
        guard let site = town.eventVenue(show) else {
            // Reconciliation clears the trip queue. Dispatch these returns
            // here, after it, just like an ordinary end of programme.
            for (group, release) in [(show.admitted, end), (show.reserved, start)] {
                for id in group {
                    if people.stayUntil(id) == release, people.card(id)?.location == Int32(show.venue) {
                        // Clear only this event's stationary hold, in place.
                        people.arrive(id, at: show.venue, day: town.day)
                    }
                    people.returnTrip(id, from: show.venue, at: hour)
                }
            }
            town.market.finishEvent(.eventInterrupted)
            return
        }
        guard (1...3).contains(start - hour) else { return }
        let access = EventAccess(town, at: site, start: start, kind: show.kind)
        let localSeats = access.invitations(population: town.population, seats: show.capacity, price: show.price, start: start)
        let slots = max(0, localSeats - show.reserved.count)
        let count = min(slots, (slots + start - hour - 1) / (start - hour))
        let group = people.invite(count, to: show.venue, hour: hour, purpose: .match, minimum: show.price * 100)
        let existing = Set(show.reserved)
        show.reserved.append(contentsOf: group.map(Int.init).filter { !existing.contains($0) })
        town.market.performance = show
    }

    mutating func admitAudience(_ book: inout CivicJournal) {
        guard let start = town.market.festival, var show = town.market.performance else { return }
        let hour = town.hour, end = start + show.kind.duration
        guard hour < end, town.eventVenue(show) != nil else { return }
        let receipts = people.admitResidents(&show.reserved, inside: &show.admitted, venue: show.venue,
                                             hour: hour, start: start, end: end, price: show.price)
        show.receipts += receipts
        book.collections += receipts * 24
        town.market.performance = show
    }
}

extension Town {
    var liveConcertVenue: Int? {
        guard let show = market.performance, show.kind == .arenaConcert,
              let start = market.festival, hour >= start, hour < start + show.kind.duration else { return nil }
        return show.venue
    }
}

extension Population {
    /// Both kinds of programme collect once, when the resident is physically
    /// present. Early arrivals wait without paying until the doors open.
    mutating func admitResidents(_ reservations: inout [Int], inside: inout [Int], venue: Int,
                                 hour: Int, start: Int, end: Int, price: Int) -> Int64 {
        var waiting = [Int]()
        let previous = inside.count
        let amount = Int64(price * 100)
        for id in reservations {
            guard let card = card(id) else { continue }
            guard card.location == Int32(venue), card.flags & 2 == 0 else { waiting.append(id); continue }
            if hour < start {
                stay(id, until: start)
                waiting.append(id)
            } else if price == 0 || debitVisit(id, amount: amount, day: hour / 24, event: 21) == amount {
                inside.append(id)
                stay(id, until: end)
            } else {
                returnTrip(id, from: venue, at: hour)
            }
        }
        reservations = waiting
        return Int64(inside.count - previous) * amount
    }
}
