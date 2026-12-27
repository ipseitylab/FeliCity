import Foundation
import CivicCore

/// Stable identifiers shared with the resident register. The coarse city
/// qualification bands and their income-tax brackets remain unchanged.
enum UniversityDegree: Int, CaseIterable, Codable, Sendable {
    case bachelor = 1, researchMaster, taughtMaster, doctorate, mba, mfa

    var label: String {
        switch self {
        case .bachelor: "degreeBachelor"
        case .researchMaster: "degreeResearch"
        case .taughtMaster: "degreeTaught"
        case .doctorate: "degreeDoctorate"
        case .mba: "degreeMBA"
        case .mfa: "degreeMFA"
        }
    }
    var awardLabel: String {
        switch self {
        case .bachelor: "uniBachelorAward"
        case .doctorate: "uniPhDAward"
        default: label
        }
    }
    var symbol: String {
        switch self {
        case .bachelor: "graduationcap.fill"
        case .researchMaster: "magnifyingglass"
        case .taughtMaster: "books.vertical.fill"
        case .doctorate: "scroll.fill"
        case .mba: "briefcase.fill"
        case .mfa: "paintpalette.fill"
        }
    }
    func goal(researchMasters: Bool = false) -> FelStudyGoal {
        fel_study_requirements(Int32(rawValue), researchMasters ? 1 : 0)
    }
    var years: Int { Int(goal().minDays) / AcademicYear.days }
    var research: Bool { self == .researchMaster || self == .doctorate }
    var practical: String {
        switch self {
        case .bachelor: "degreeCapstone"
        case .researchMaster, .doctorate: "degreeThesis"
        case .taughtMaster: "degreePlacement"
        case .mba: "degreeCases"
        case .mfa: "degreePortfolio"
        }
    }
    var defaultPlan: DegreePlan {
        let fee: Int = switch self {
        case .bachelor: 0
        case .researchMaster, .doctorate: 0
        case .taughtMaster: 8
        case .mba: 24
        case .mfa: 6
        }
        return DegreePlan(fee: fee)
    }
}

extension FelStudy {
    var degree: UniversityDegree? { UniversityDegree(rawValue: Int(program)) }
    var awarded: UniversityDegree? { UniversityDegree(rawValue: Int(award)) }
    var hasResearchMaster: Bool {
        awarded == .researchMaster || history & UInt8(FEL_HAS_RESEARCH_MASTERS) != 0
    }
    var goal: FelStudyGoal { fel_study_requirements(Int32(program), hasResearchMaster ? 1 : 0) }
    var expired: Bool { history & UInt8(FEL_PHD_EXPIRED) != 0 }
}

struct DegreePlan: Codable, Equatable, Sendable {
    var fee: Int                 // whole francs per enrolled day
    var intake = 100             // percentage of supported places open to applications
    var valid: Bool { (0...120).contains(fee) && (0...100).contains(intake) }
}

enum FacultyPriority: String, CaseIterable, Codable, Sendable {
    case teachingFirst, balancedFaculty, researchFirst
    var seatsPerTeacher: Int {
        switch self {
        case .teachingFirst: 23
        case .balancedFaculty: 18
        case .researchFirst: 13
        }
    }
    var credit: Int {
        switch self {
        case .teachingFirst: 5
        case .balancedFaculty: 4
        case .researchFirst: 3
        }
    }
    var researchPercent: Int {
        switch self {
        case .teachingFirst: 65
        case .balancedFaculty: 100
        case .researchFirst: 145
        }
    }
}

struct UniversityPolicy: Codable, Equatable, Sendable {
    var priority: FacultyPriority = .balancedFaculty
    var plans = [UniversityDegree: DegreePlan]()
    var waiver = 50
    var rentGrant = 0
    var grantPlaces = 60
    var exchangeLimit = 100
    var focus: Subject?
    var valid: Bool {
        plans.values.allSatisfy(\.valid) && (0...100).contains(waiver) && (0...40).contains(rentGrant)
            && (0...400).contains(grantPlaces) && (0...400).contains(exchangeLimit)
    }
    subscript(_ degree: UniversityDegree) -> DegreePlan {
        get { plans[degree] ?? degree.defaultPlan }
        set { plans[degree] = newValue }
    }
}

extension FelFaculty {
    subscript(_ degree: UniversityDegree) -> FelProgram {
        get {
            switch degree {
            case .bachelor: programs.0
            case .researchMaster: programs.1
            case .taughtMaster: programs.2
            case .doctorate: programs.3
            case .mba: programs.4
            case .mfa: programs.5
            }
        }
        set {
            switch degree {
            case .bachelor: programs.0 = newValue
            case .researchMaster: programs.1 = newValue
            case .taughtMaster: programs.2 = newValue
            case .doctorate: programs.3 = newValue
            case .mba: programs.4 = newValue
            case .mfa: programs.5 = newValue
            }
        }
    }
}

extension Lot {
    func campusOpen(at hour: Int) -> Bool {
        inService && born + 3 <= hour && road > 0 && reliability >= 0.10
    }
}

/// A single offer model feeds the editor, the admission pass and the
/// after-hours report. Programme ceilings share one physical seat pool.
struct UniversityOffer {
    let policy: UniversityPolicy
    let researchGrant: Int
    let quality: Int
    let library, museum, laboratory: Bool
    let active: [Lot]
    let classrooms: [Lot]
    let staff, jobs, capacity: Int
    let beds, occupiedBeds: Int
    let subjects: [Subject]

    init(_ year: AcademicYear, active: [Lot]) {
        self.active = active
        policy = year.policy
        researchGrant = year.researchGrant
        quality = year.openness
        classrooms = active.filter { $0.teachingSeats > 0 }
        let staffed = Set(active.compactMap { $0.workers > 0 ? $0.wing?.unit : nil })
        library = staffed.contains(.readingRoom)
        museum = staffed.contains(.studyMuseum)
        laboratory = staffed.contains(.labSchool)
        staff = classrooms.reduce(0) { $0 + $1.workers }
        jobs = classrooms.reduce(0) { $0 + $1.jobs }
        capacity = classrooms.reduce(0) { $0 + $1.teachingSeats }
        let halls = active.filter { $0.wing?.unit == .residenceHall }
        beds = halls.reduce(0) { $0 + $1.standardHomes }
        occupiedBeds = halls.reduce(0) { $0 + min($1.residents, $1.standardHomes) }
        let fields = Set(classrooms.compactMap { $0.wing?.faculty })
        subjects = Subject.allCases.filter { fields.contains($0) }
    }
    var staffPercent: Int { min(100, staff * 100 / max(1, jobs)) }
    var staffedSeats: Int { classrooms.reduce(0) { $0 + places($1) } }
    var freeBeds: Int { max(0, beds - occupiedBeds) }
    func places(_ lot: Lot) -> Int {
        min(lot.teachingSeats, lot.workers * policy.priority.seatsPerTeacher)
    }
    /// Percentage of attended days with a supervisor available for thesis work.
    /// Underfunded projects can take a further year or two to defend.
    func supervision(_ subject: Subject?) -> Int {
        guard researchGrant > 0 else { return 0 }
        let bonus = policy.focus != nil && policy.focus == subject ? 8 : 0
        let base = 35 + researchGrant * 2 / 5
        return min(100, base * policy.priority.researchPercent / 100 + bonus)
    }
    func supported(_ degree: UniversityDegree, at lot: Lot) -> Int {
        let places = places(lot)
        guard places > 0 else { return 0 }
        if degree == .bachelor { return places }
        guard let subject = lot.wing?.faculty else { return 0 }
        switch degree {
        case .bachelor: return places
        case .taughtMaster: return places / 3
        case .mba: return subject == .businessSchool ? places / 3 : 0
        case .mfa:
            let arts = subject == .performingArts || subject == .designStudio
            return arts && lot.wing?.unit == .artsStudio ? min(places, lot.workers * 2) : 0
        case .researchMaster, .doctorate:
            let mentors = lot.workers * policy.priority.researchPercent / 100
            // Science requires laboratory access. Art, planning and the
            // humanities can use the collections or a working studio.
            let equipped: Bool = switch subject {
            case .lifeSciences, .computing, .engineeringCourse: laboratory || lot.wing?.unit == .workshopHall
            case .designStudio, .performingArts: museum || lot.wing?.unit == .artsStudio
            default: library
            }
            guard equipped else { return 0 }
            return min(places, degree == .doctorate ? mentors / 5 : mentors / 2)
        }
    }
    func faculty(_ site: Lot) -> FelFaculty {
        var result = FelFaculty()
        result.campus = Int32(site.wing?.campus ?? 0)
        result.seatsPerTeacher = Int32(policy.priority.seatsPerTeacher)
        result.grantPlaces = Int32(policy.grantPlaces)
        result.rentGrant = Int32(policy.rentGrant * 100)
        result.waiver = Int32(policy.waiver)
        result.remote = site.civic.upgrades.contains(.remoteClasses) ? 1 : 0
        result.restricted = site.civic.serves.isEmpty ? 0 : 1
        for degree in UniversityDegree.allCases {
            var course = FelProgram()
            let plan = policy[degree]
            course.seats = Int32(supported(degree, at: site))
            course.intake = course.seats * Int32(plan.intake) / 100
            course.fee = Int32(plan.fee * 100)
            let credit = policy.priority.credit + (quality >= 80 ? 1 : 0)
            course.creditPerClass = Int32(degree == .mba ? 6 + credit : credit)
            course.supervised = degree.research ? Int32(supervision(site.wing?.faculty)) : 100
            if course.supervised == 0 { course.intake = 0 }
            result[degree] = course
        }
        return result
    }
    func capacity(for degree: UniversityDegree) -> Int {
        classrooms.reduce(0) { $0 + Int(faculty($1)[degree].intake) }
    }
    func exchangeDemand(level: Int, locals: Int, places: Int) -> Int {
        guard staff > 0 else { return 0 }
        let interest = level * (10 + staffPercent / 4 + quality / 4) + locals / 4
        return min(max(0, places - locals), policy.exchangeLimit, interest)
    }
}
