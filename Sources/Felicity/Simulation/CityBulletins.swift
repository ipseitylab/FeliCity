import Foundation
import simd

/// News stores observations, identities and locations. Text is resolved at
/// display time so changing the language also updates yesterday's feed.
enum CityTopic: String, CaseIterable, Codable, Sendable {
    case incidentWatch, fireWatch, collisionWatch, supplyPower, supplyWater, binsFull, medicalQueue, fiscalShortfall
    case publicOpening, publicShow, foundingGrant, streetGreen, streetNoise, jobSearch, newJob, schoolAccess
    case campusDegree, campusPaper, campusReview

    var alert: Bool {
        switch self {
        case .incidentWatch, .fireWatch, .collisionWatch, .supplyPower, .supplyWater, .binsFull, .medicalQueue, .fiscalShortfall: true
        default: false
        }
    }

    var symbol: String {
        switch self {
        case .incidentWatch: "exclamationmark.triangle.fill"
        case .fireWatch: "flame.fill"
        case .collisionWatch: "car.2.fill"
        case .supplyPower: "bolt.slash.fill"
        case .supplyWater: "drop.fill"
        case .binsFull: "trash.fill"
        case .medicalQueue: "cross.case.fill"
        case .fiscalShortfall, .foundingGrant: "banknote.fill"
        case .publicOpening: "building.2.fill"
        case .publicShow: "ticket.fill"
        case .streetGreen: "leaf.fill"
        case .streetNoise: "speaker.wave.3.fill"
        case .jobSearch, .newJob: "briefcase.fill"
        case .schoolAccess, .campusDegree: "graduationcap.fill"
        case .campusPaper: "doc.text.fill"
        case .campusReview: "star.fill"
        }
    }

    var label: String { "feed" + rawValue }
}

struct CityPost: Codable, Equatable, Identifiable, Sendable {
    let hour: Int
    let topic: CityTopic
    var value: Int64 = 1
    var point: V2?
    var resident: Int?
    var building: Int?
    var university: Int?
    var disaster: Hazard?
    var resolved = false
    var id: Int { hour * 64 + CityTopic.allCases.firstIndex(of: topic)! }
    var valid: Bool {
        (0...50_000_000).contains(hour) && value >= 0 &&
        (point.map { simd_reduce_max(abs($0)) <= WorldScale.half && $0.x.isFinite && $0.y.isFinite } ?? true) &&
        (1...Int(Int32.max)).contains(resident ?? 1) && (1...1_000_000_000).contains(building ?? 1) &&
        (1...999999).contains(university ?? 1) &&
        (!resolved || topic.alert)
    }
}

struct CityBulletins: Codable, Equatable, Sendable {
    static let limit = 64
    var active = [CityPost]()
    var posts = [CityPost]()

    var valid: Bool {
        active.count <= CityTopic.allCases.count && posts.count <= Self.limit &&
        active.allSatisfy { $0.valid && $0.topic.alert && !$0.resolved } && posts.allSatisfy(\.valid) &&
        Set(active.map(\.topic)).count == active.count && Set(posts.map(\.id)).count == posts.count
    }

    /// Maintain one current card per problem. Publish onset, resolution
    /// and a daily reminder instead of enqueuing one post per affected lot.
    mutating func record(_ observations: [CityPost], hour: Int) {
        let previous = active
        active = observations.filter { $0.topic.alert }
        var updates = observations.filter { observation in
            guard observation.topic.alert, let prior = previous.first(where: { $0.topic == observation.topic }) else { return true }
            return prior.disaster != observation.disaster || hour % 24 == 8
        }
        for old in previous where !active.contains(where: { $0.topic == old.topic }) {
            updates.append(CityPost(hour: hour, topic: old.topic, value: 0, point: old.point,
                                    building: old.building, disaster: old.disaster, resolved: true))
        }
        if updates.isEmpty { return }
        let ids = Set(updates.map(\.id))
        posts.removeAll { ids.contains($0.id) }
        posts.insert(contentsOf: updates, at: 0)
        if posts.count > Self.limit { posts.removeLast(posts.count - Self.limit) }
    }
}

extension City {
    func cityObservations(grant: Int64 = 0) -> [CityPost] {
        let h = town.hour
        var items = [CityPost]()
        if let incident = town.market.alert {
            items.append(CityPost(hour: h, topic: .incidentWatch, value: Int64(max(0, (incident.impactHour ?? h) - h)),
                                  point: incident.point, disaster: incident.event))
        }
        if let field = town.environment.fires, let fire = field.sites.first(where: \.burning) {
            items.append(CityPost(hour: h, topic: .fireWatch, value: Int64(field.active), point: fire.point))
        }
        if let accidents = town.accidents, let crash = accidents.first(where: { !$0.cleared }) {
            let count = accidents.reduce(0) { $0 + ($1.cleared ? 0 : 1) }
            items.append(CityPost(hour: h, topic: .collisionWatch, value: Int64(count), point: crash.point.plane))
        }
        if !town.unlimited, town.revenue < town.expenses {
            items.append(CityPost(hour: h, topic: .fiscalShortfall, value: town.expenses - town.revenue))
        }
        if grant > 0 { items.append(CityPost(hour: h, topic: .foundingGrant, value: grant)) }

        var byTopic = [CityTopic: CityPost]()
        var speaker: Lot?, selectedAfterStart = false
        let sample = h % 24 == 12 || h % 24 == 18
        let start = (h * 7177) % max(1, town.lots.count)
        let venue = town.market.performance?.venue
        func note(_ topic: CityTopic, at l: Lot, count: Int = 1) {
            if byTopic[topic] == nil {
                byTopic[topic] = CityPost(hour: h, topic: topic, value: 0, point: l.center, building: l.id)
            }
            byTopic[topic]?.value += Int64(count)
        }
        // One sequential scan over facilities. No population-sized secondary array.
        for i in town.lots.indices {
            let l = town.lots[i]
            guard l.inService, l.born + 3 <= h else { continue }
            if l.born + 3 == h { note(.publicOpening, at: l) }
            if l.id == venue, town.market.attendance > 0 { note(.publicShow, at: l, count: town.market.attendance) }
            if let desk = l.serviceRecord {
                if desk.refuse >= 24_000 && h - desk.lastCollection > 24 { note(.binsFull, at: l) }
                if desk.patients > 0 { note(.medicalQueue, at: l, count: desk.patients) }
            }
            guard l.residents > 0 else { continue }
            if let grid = l.delivery {
                if grid.electric < 0.6 { note(.supplyPower, at: l, count: l.residents) }
                if grid.water < 0.6 { note(.supplyWater, at: l, count: l.residents) }
            }
            if sample && (speaker == nil || i >= start && !selectedAfterStart) {
                speaker = l
                selectedAfterStart = i >= start
            }
        }
        // At most one story per topic and hour, even on a citywide graduation day.
        for site in town.estates {
            guard let year = site.college, let ledger = year.records else { continue }
            func campusPost(_ topic: CityTopic, count: Int, actor: Int? = nil) {
                if byTopic[topic] == nil {
                    byTopic[topic] = CityPost(hour: h, topic: topic, value: 0, point: site.center,
                                              resident: actor, university: site.id)
                }
                byTopic[topic]?.value += Int64(count)
            }
            if ledger.admissionsHour == h && ledger.recentGraduates > 0 {
                campusPost(.campusDegree, count: ledger.recentGraduates, actor: ledger.recentAlumnus)
            }
            if year.catalogue.first?.hour == h {
                campusPost(.campusPaper, count: year.catalogue.prefix(while: { $0.hour == h }).count)
            }
            if ledger.current.hours == 0 && !ledger.history.isEmpty && (h - site.founded) % AcademicYear.hours == 0 {
                campusPost(.campusReview, count: 1)
            }
        }
        for topic in CityTopic.allCases {
            guard var note = byTopic[topic] else { continue }
            if let lot = note.building, topic == .supplyPower || topic == .supplyWater || topic == .binsFull {
                note.resident = people.member(lot)?.number
            }
            items.append(note)
        }
        if let l = speaker, let p = people.member(l.id) {
            let local = town.environment.local(l.center)
            let topic: CityTopic?
            if local.climate.x > 0.55 { topic = .streetNoise }
            else if let card = people.card(p.number), card.campus > 0 { topic = .schoolAccess }
            else if people.events(p.number).contains(where: { $0.type == 12 && $0.day == h / 24 }) { topic = .newJob }
            else if (20..<65).contains(p.years), p.employer == 0, let card = people.card(p.number), card.flags & 32 == 0 { topic = .jobSearch }
            else { topic = local.amenity.y >= 0.5 ? .streetGreen : nil }
            if let topic {
                items.append(CityPost(hour: h, topic: topic, point: l.center, resident: p.number, building: l.id))
            }
        }
        return items
    }

    mutating func publishNews(grant: Int64 = 0) {
        let items = cityObservations(grant: grant)
        if town.bulletins == nil { town.bulletins = CityBulletins() }
        town.bulletins?.record(items, hour: town.hour)
    }
}
