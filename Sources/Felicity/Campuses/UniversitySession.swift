import CivicCore
import Foundation

/// Keep a short-lived row for each teaching building. The people engine
/// settles real accounts and travel before these rows are reduced by campus.
struct UniversitySession {
    private var offers = [Int: UniversityOffer]()
    private var indices = [Int: [Int]]()
    var faculties = [FelFaculty]()

    init(_ town: Town) {
        let schools = town.estates.filter { $0.college != nil }
        guard !schools.isEmpty else { return }
        for (i, lot) in town.lots.enumerated() {
            if let group = lot.wing?.campus, lot.campusOpen(at: town.hour) {
                indices[group, default: []].append(i)
            }
        }
        for campus in schools {
            guard let year = campus.college else { continue }
            offers[campus.id] = UniversityOffer(year, active: (indices[campus.id] ?? []).map { town.lots[$0] })
        }
    }

    mutating func prepare(_ lot: Lot, hour: Int, place: inout FelPlace) {
        guard let wing = lot.wing, wing.unit.seats > 0, let offer = offers[wing.campus] else { return }
        let old = lot.settlement?.enrolled ?? 0
        if !lot.campusOpen(at: hour) {
            place.places = 0
            place.enrolled = 0
            if old > 0 { place.opening = 1 }
            return
        }
        faculties.append(offer.faculty(lot))
        place.faculty = Int32(faculties.count)
        place.places = Int32(offer.places(lot))
        if old > place.places { place.opening = 1 }
        place.enrolled = min(place.places, Int32(clamping: old))
    }

    func settle(_ town: inout Town, places: [FelPlace], cycle: FelCycle, book: inout CivicJournal) -> Bool {
        guard !offers.isEmpty, var campuses = town.campuses else { return cycle.tuition == 0 && cycle.campusAid == 0 }
        var rentals = StudentRentals()
        if campuses.contains(where: { $0.college?.exchangeEnabled == true }) {
            for i in town.lots.indices where town.lots[i].kind.category == 0 {
                rentals.include(town.lots[i], place: places[i], hour: town.hour)
            }
        }
        var collected: Int64 = 0, paid: Int64 = 0
        for index in campuses.indices {
            let campus = campuses[index]
            guard var year = campus.college else { continue }
            let members = indices[campus.id] ?? []
            let offer = UniversityOffer(year, active: members.map { town.lots[$0] })
            var round = UniversityRound(admissions: cycle.admissions > 0)
            var components = Set<Int32>()
            var locals = 0
            for i in members {
                let site = places[i]
                guard site.faculty > 0 else { continue }
                round.count(faculties[Int(site.faculty) - 1], places: Int(site.places))
                if site.places > 0 && site.component > 0 { components.insert(site.component) }
                locals += Int(site.enrolled)
            }
            let demand = year.exchangeEnabled ? offer.exchangeDemand(level: year.level, locals: locals, places: round.seats) : 0
            let local = town.hour % 24 == 6 ? round.supported : year.register.supported
            let housing = rentals.house(demand, beds: offer.freeBeds, policy: year.policy, localGrants: local,
                                        center: campus.center, components: components)
            let previous = year.works
            town.xp += year.update(offer, campus.kind, id: campus.id, founded: campus.founded, hour: town.hour,
                                   round: round, housing: housing, book: &book)
            town.market.research += year.works - previous
            collected += round.tuition
            paid += round.localGrants
            campuses[index].college = year
        }
        town.campuses = campuses
        return collected == cycle.tuition && paid == cycle.campusAid
    }
}
