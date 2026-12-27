import Foundation
import CivicCore
import simd

/// One admissions decision is attributed to one programme, even if an
/// applicant tried two institutions or several buildings before accepting.
struct DegreeRoll: Codable, Equatable, Sendable {
    var enrolled = 0, joined = 0, graduates = 0, expired = 0
    var waitlisted = 0, unaffordable = 0
    var student: Int?, alumnus: Int?
    var priorResearch = 0
    var valid: Bool {
        [enrolled, waitlisted, unaffordable].allSatisfy { (0...Population.limit).contains($0) }
            && (0...enrolled).contains(priorResearch)
            && [joined, graduates, expired].allSatisfy { (0...100_000_000_000).contains($0) }
            && [student, alumnus].allSatisfy { (1...Int(Int32.max)).contains($0 ?? 1) }
    }
}

struct UniversityRound {
    var seats = 0
    var registrations = [UniversityDegree: DegreeRoll]()
    var tuition: Int64 = 0, waived: Int64 = 0
    var localGrants: Int64 = 0
    var supported = 0
    var present = 0, sessions = 0
    var admissions = false

    mutating func count(_ faculty: FelFaculty, places: Int) {
        seats += places
        localGrants += faculty.grants
        supported += Int(faculty.supported)
        for degree in UniversityDegree.allCases {
            let course = faculty[degree]
            var roll = registrations[degree] ?? DegreeRoll()
            roll.enrolled += Int(course.enrolled)
            roll.priorResearch += Int(course.priorResearch)
            roll.joined += Int(course.entrants)
            roll.graduates += Int(course.graduates)
            roll.expired += Int(course.expired)
            roll.unaffordable += Int(course.unaffordable)
            roll.waitlisted += Int(course.waitlisted)
            if course.student > 0 && roll.student == nil { roll.student = Int(course.student) }
            if course.alumnus > 0 && roll.alumnus == nil { roll.alumnus = Int(course.alumnus) }
            registrations[degree] = roll
            tuition += course.collected
            waived += course.waived
            present += Int(course.attending)
            sessions += Int(course.sessions)
        }
    }
}

struct UniversityHousing: Codable, Equatable, Sendable {
    var demand = 0, dorm = 0, rented = 0, supported = 0
    var dailyCost: Int64 = 0
    var accepted: Int { dorm + rented }
    var remaining: Int { max(0, demand - accepted) }
    var valid: Bool {
        [demand, dorm, rented, supported].allSatisfy { (0...400).contains($0) }
            && accepted <= demand && supported <= rented && (0...Int64(supported * 4000)).contains(dailyCost)
    }
}

/// Residents renew their leases first. Exchange students can use the
/// remaining dorm beds, then share a citywide pool of connected vacancies.
/// Colleges cannot both claim the last vacancy. Pay only the rent gap.
struct StudentRentals {
    static let studentShare = Int64(FEL_RENT_SHARE)
    private struct Vacancy {
        let point: V2
        let component: Int32
        let rent: Int64
        var count: Int
    }
    private var supply = [Vacancy]()

    mutating func include(_ lot: Lot, place: FelPlace, hour: Int) {
        // Do not take a subsidised or protected home out of the resident
        // housing programme to supply short-term university accommodation.
        guard lot.wing == nil, lot.kind.category == 0, lot.kind != .cottage, lot.kind != .affordable,
              lot.customization?.protectedLease != true,
              lot.standardHomes > lot.residents, lot.campusOpen(at: hour), lot.reliability >= 0.7,
              place.component > 0 else { return }
        supply.append(Vacancy(point: lot.center, component: place.component,
                              rent: Int64(max(0, place.rent)), count: lot.standardHomes - lot.residents))
    }
    mutating func house(_ demand: Int, beds: Int, policy: UniversityPolicy, localGrants: Int = 0,
                        center: V2, components: Set<Int32>) -> UniversityHousing {
        var result = UniversityHousing(demand: demand, dorm: min(demand, max(0, beds)))
        guard result.remaining > 0 else { return result }
        let ceiling = Int64(policy.rentGrant * 100)
        let choices = supply.indices.filter {
            let unit = supply[$0]
            return unit.count > 0 && components.contains(unit.component)
                && distance_squared(unit.point, center) <= 2_500 * 2_500
                && unit.rent <= Self.studentShare + ceiling
        }.sorted { supply[$0].rent < supply[$1].rent }
        for index in choices {
            let gap = max(0, supply[index].rent - Self.studentShare)
            let allowed = gap > 0 ? policy.grantPlaces - localGrants - result.supported : result.remaining
            let count = min(result.remaining, supply[index].count, allowed)
            guard count > 0 else { break }
            supply[index].count -= count
            result.rented += count
            if gap > 0 {
                result.supported += count
                result.dailyCost += Int64(count) * gap
            }
            if result.remaining == 0 { break }
        }
        return result
    }
}

/// Campus-specific cash. Construction, base maintenance and public payroll
/// remain on their normal city accounts. Waivers are forgone fees.
struct UniversityBudget: Codable, Equatable, Sendable {
    var tuition: Int64 = 0, waived: Int64 = 0, exchange: Int64 = 0, gate: Int64 = 0
    var grants: Int64 = 0, research: Int64 = 0, coaching: Int64 = 0
    var net: Int64 { tuition + exchange + gate - grants - research - coaching }
    var valid: Bool {
        [tuition, waived, exchange, gate, grants, research, coaching].allSatisfy {
            (0...100_000_000_000_000).contains($0)
        }
    }
    /// Split a daily rate into 24 postings without losing fractional cents.
    static func posting(_ rate: Int64, at hour: Int) -> Int64 {
        let h = Int64(hour % 24)
        return rate * (h + 1) / 24 - rate * h / 24
    }
}

struct UniversityReview: Codable, Equatable, Sendable {
    var year = 1, from = 1, to = 1
    var hours = 0, qualitySum = 0, present = 0, sessions = 0
    var graduates = 0, works = 0, cups = 0, xp = 0
    var budget = UniversityBudget()
    var quality: Int { hours > 0 ? qualitySum / hours : 0 }
    var attendance: Int? { sessions > 0 ? present * 100 / sessions : nil }
    var score: Int {
        quality + min(24, works * 3) + min(12, cups * 4) + min(16, graduates / 8) + (attendance ?? 0) / 8
    }
    static let thresholds = [0, 33, 65, 95, 125]
    var rank: Int { Self.thresholds.filter { score >= $0 }.count }
    var valid: Bool {
        (1...100_000).contains(year) && (1...5).contains(from) && (1...5).contains(to)
            && (0...AcademicYear.hours).contains(hours) && (0...hours * 100).contains(qualitySum)
            && (0...100_000_000).contains(sessions) && (0...sessions).contains(present)
            && [graduates, works, cups, xp].allSatisfy { (0...100_000_000).contains($0) }
            && budget.valid
    }
}

struct UniversityRecords: Codable, Equatable, Sendable {
    var rolls = [UniversityDegree: DegreeRoll]()
    var admissionsHour: Int?
    var recentGraduates = 0
    var recentAlumnus: Int?
    var seats = 0
    var supported = 0
    var localGrants: Int64 = 0
    var housing = UniversityHousing()
    var current = UniversityReview()
    var history = [UniversityReview]()
    var valid: Bool {
        rolls.values.allSatisfy(\.valid) && (0...50_000_000).contains(admissionsHour ?? 0)
            && (0...Population.limit).contains(recentGraduates)
            && (1...Int(Int32.max)).contains(recentAlumnus ?? 1)
            && (0...400).contains(supported) && (0...Int64(supported * 4_000)).contains(localGrants)
            && (0...1_000_000).contains(seats) && housing.valid && current.valid
            && history.count <= 4 && history.allSatisfy(\.valid)
    }
    mutating func register(_ round: UniversityRound, hour: Int) {
        seats = round.seats
        current.sessions += round.sessions
        current.present += round.present
        current.budget.tuition += round.tuition
        current.budget.waived += round.waived
        if hour % 24 == 6 {
            supported = round.supported
            localGrants = round.localGrants
        }
        guard round.admissions else { return }
        admissionsHour = hour
        recentGraduates = 0
        recentAlumnus = nil
        for degree in UniversityDegree.allCases {
            let prior = rolls[degree] ?? DegreeRoll()
            var roll = round.registrations[degree] ?? DegreeRoll()
            current.graduates += roll.graduates
            recentGraduates += roll.graduates
            recentAlumnus = roll.alumnus ?? recentAlumnus
            roll.graduates += prior.graduates
            roll.expired += prior.expired
            roll.joined += prior.joined
            roll.alumnus = roll.alumnus ?? prior.alumnus
            rolls[degree] = roll
        }
    }
}
