import Foundation

extension Lot {
    /// Small recurring resident sessions use public venues only. Private
    /// recreation businesses keep their own sales and inventory accounts.
    var communitySeats: Int {
        guard wing == nil, leisureSite?.unique != true else { return 0 }
        let base: Int
        switch leisureSite {
        case .basketballCourt: base = 12
        case .tennisClub: base = 16
        case .footballGround: base = 24
        case .sportsComplex: base = 48
        case .harbourArena, .pearlDome: base = 56
        case .waterfrontPavilion: base = 36
        case nil:
            switch kind {
            case .stadium: base = edition?.choose(20, 36, 56) ?? 24
            case .artMuseum, .operaHouse, .scienceCentre: base = edition?.choose(12, 24, 40) ?? 24
            default: return 0
            }
        default: return 0
        }
        return min(64, base * level)
    }

    var communityActivity: String {
        switch kind {
        case .artMuseum: "clubArt"
        case .scienceCentre: "clubScience"
        case .operaHouse: "clubMusic"
        default: isConcertArena ? "clubMusic" : "clubSport"
        }
    }

    var outdoorSession: Bool { kind == .stadium && !isConcertArena }
}

enum SessionState: String, Codable, Sendable {
    case clubReserved, clubOpen, clubFinished, clubWeather, clubPreempted, clubClosed
    var active: Bool { self == .clubReserved || self == .clubOpen }
}

struct CommunitySession: Codable, Equatable, Sendable {
    let start, seats, price: Int
    var state: SessionState
    var waiting = [Int]()
    var inside = [Int]()
    var invited = 0, attendance = 0
    var end: Int { start + 2 }
    var gross: Int64 { Int64(attendance * price * 100) }
    var valid: Bool {
        guard (0...51_000_000).contains(start), (1...64).contains(seats), (0...40).contains(price),
              (0...seats).contains(invited), (0...invited).contains(attendance),
              waiting.count + attendance <= invited, inside.count == (state.active ? attendance : 0),
              state.active || waiting.isEmpty else { return false }
        let ids = waiting + inside
        return ids.allSatisfy { (1...Int(Int32.max)).contains($0) } && Set(ids).count == ids.count
    }
}

struct CommunityClub: Codable, Equatable, Sendable {
    static let limit = 32
    var time = 19
    var weekends = false
    var price = 5
    var session: CommunitySession?

    var valid: Bool {
        (10...20).contains(time) && (0...40).contains(price) && session?.valid != false
    }

    func nextStart(after hour: Int) -> Int {
        let previous = session.map { $0.start / 24 }
        var next = hour / 24 * 24 + time
        while next - 1 <= hour || (weekends && next / 24 % 7 < 5) ||
              next / 24 == previous {
            next += 24
        }
        return next
    }

    func request(_ site: Lot, start: Int, town: Town) -> CommunitySession {
        var run = CommunitySession(start: start, seats: site.communitySeats, price: price, state: .clubReserved)
        if !site.acceptsVisitors || site.born + 3 > town.hour {
            run.state = .clubClosed
        } else if town.market.programme.contains(where: {
            $0.show.venue == site.id && $0.start - 3 < run.end && $0.end > start - 1
        }) {
            run.state = .clubPreempted
        } else if site.outdoorSession && (town.environment.wet >= 0.65 || town.environment.velocity >= 14) {
            run.state = .clubWeather
        }
        return run
    }
}

extension Market {
    var validClubs: Bool {
        guard let clubs else { return true }
        guard clubs.count <= CommunityClub.limit else { return false }
        var people = Set<Int>()
        for (id, club) in clubs {
            guard (1...1_000_000_000).contains(id), club.valid else { return false }
            if let run = club.session {
                for actor in run.waiting + run.inside where !people.insert(actor).inserted { return false }
            }
        }
        return true
    }
}

extension Town {
    @discardableResult
    mutating func setClub(_ club: CommunityClub?, at id: Int) -> Bool {
        var clubs = market.clubs ?? [:]
        guard clubs[id]?.session?.state.active != true else { return false }
        if var club {
            guard club.valid, clubs[id] != nil || clubs.count < CommunityClub.limit,
                  lots.contains(where: { $0.id == id && $0.communitySeats > 0 }) else { return false }
            club.session = clubs[id]?.session
            clubs[id] = club
        } else { clubs[id] = nil }
        market.clubs = clubs.isEmpty ? nil : clubs
        return true
    }
}

extension City {
    /// Charge before household reconciliation, just like major events.
    mutating func admitClubs(_ book: inout CivicJournal) {
        guard var clubs = town.market.clubs else { return }
        let hour = town.hour
        let opening = clubs.keys.filter { id in
            guard let run = clubs[id]?.session else { return false }
            return run.state.active && hour >= run.start && hour < run.end
        }
        guard !opening.isEmpty else { return }
        let requested = Set(opening)
        for site in town.lots where requested.contains(site.id) && site.communitySeats > 0 && site.acceptsVisitors {
            let id = site.id
            guard var run = clubs[id]?.session else { continue }
            run.state = .clubOpen
            let receipts = people.admitResidents(&run.waiting, inside: &run.inside, venue: id,
                                                 hour: hour, start: run.start, end: run.end, price: run.price)
            book.collections += receipts * 24
            run.attendance = run.inside.count
            clubs[id]?.session = run
        }
        town.market.clubs = clubs
    }

    /// Regular journeys, campus reservations and major shows have priority.
    /// Dispatch returns after the native planner has reset the trip queue.
    mutating func clubTrips() {
        guard var clubs = town.market.clubs else { return }
        let hour = town.hour
        let sites = town.lots.filter { clubs[$0.id] != nil && $0.communitySeats > 0 }
        let byID = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0) })
        var newTrips = [Int: Int]()
        for id in clubs.keys.sorted() {
            guard let club = clubs[id] else { continue }
            let site = byID[id]
            if var run = club.session, run.state.active {
                guard hour >= run.end || site?.acceptsVisitors != true else { continue }
                for actor in run.inside + run.waiting {
                    if hour < run.end, people.stayUntil(actor) == run.end, people.card(actor)?.location == Int32(id) {
                        people.arrive(actor, at: id, day: town.day)
                    }
                    people.returnTrip(actor, from: id, at: hour)
                }
                run.state = hour >= run.end ? .clubFinished : .clubClosed
                run.waiting = []
                run.inside = []
                clubs[id]?.session = run
            }
            guard let site else { clubs[id] = nil; continue }
            let start = hour + 1
            guard club.nextStart(after: hour - 1) == start else { continue }
            var run = club.request(site, start: start, town: town)
            if run.state.active {
                let peak = town.day % 7 >= 5 ? 150 : club.time >= 18 ? 110 : 70
                let interest = town.population * peak * (55 - club.price) / 180_000
                let seats = min(run.seats, max(0, interest))
                run.waiting = people.invite(seats, to: id, hour: hour, purpose: .match, minimum: run.price * 100).map(Int.init)
                run.invited = run.waiting.count
                for actor in run.waiting { newTrips[actor] = id }
            }
            clubs[id]?.session = run
        }
        // Failed journeys may make a resident available for a different
        // session the following hour. Retire the stale reservation.
        if !newTrips.isEmpty {
            for id in clubs.keys.sorted() where clubs[id]?.session?.state.active == true {
                clubs[id]?.session?.waiting.removeAll { actor in
                    if let destination = newTrips[actor] { return destination != id }
                    return false
                }
            }
        }
        town.market.clubs = clubs.isEmpty ? nil : clubs
    }
}
