import Foundation
import Testing
import CivicCore
@testable import Felicity

/// One street, one workplace and one staffed teaching building. Every call
/// passes through the same resident ledger and attendance pass as a city.
private struct Registrar {
    var people: Population
    var seats: Int32 = 18, waiver: Int32 = 0
    var rent: Int32 = 0, grant: Int32 = 0, recipients: Int32 = 0
    var remote = false, connected = true
    var courses = [UniversityDegree: FelProgram]()
    var last = FelFaculty()
    var enrolled: Int32 = 0

    init(_ students: Population) {
        people = students
        for degree in UniversityDegree.allCases {
            var p = FelProgram()
            p.creditPerClass = degree == .mba ? 10 : 4
            p.seats = seats
            p.intake = seats
            p.supervised = 100
            courses[degree] = p
        }
    }

    static let teacher = Resident(101, 1, 2, 43 * 365, 55_000, 3, 100, 0)
    static func candidate(_ entry: FelStudy, onsite: Bool = true, working: Bool = false) throws -> Registrar {
        let band: Int32 = entry.degree == .bachelor ? 3 : 4
        var result = Registrar([Resident(1, 1, working ? 3 : 0, 24 * 365, 50_000, band, 99, 0), teacher])
        var card = FelCard()
        card.location = onsite ? 2 : 1
        card.campus = 2
        var copy = entry
        let valid = result.people.withTransaction(or: false) {
            fel_roll_cards($0, 0, 1, &card, 1) == 1 && fel_roll_studies($0, 0, 1, &copy, 1) == 1
        }
        try #require(valid)
        result.enrolled = 1
        return result
    }

    @discardableResult
    mutating func step(_ hour: Int, opening: Bool = false) throws -> FelCycle {
        var tally = FelCycle()
        tally.hour = Int32(hour)
        tally.serial = 101
        tally.advance = 1
        tally.populationCap = 128
        tally.maxTrips = 128
        var home = FelPlace(), school = FelPlace(), job = FelPlace()
        home.id = 1
        home.rent = rent
        home.signal = connected ? 1 : 0
        home.capacity = Int32(people.count)
        home.target = home.capacity
        home.component = 1
        home.university = 2
        school.id = 2
        school.component = 1
        school.places = seats
        school.opening = opening ? 1 : 0
        school.faculty = 1
        school.enrolled = enrolled
        school.jobs = 1
        school.staff = 1
        job.id = 3
        job.component = 1
        // Only an employed MBA candidate introduces a place of work.
        // Otherwise an applicant unable to pay would take the open job.
        job.jobs = people.contains(where: { $0.employer == 3 }) ? 1 : 0
        job.staff = job.jobs
        var faculty = FelFaculty()
        faculty.campus = 1
        faculty.rentGrant = grant
        faculty.grantPlaces = recipients
        faculty.waiver = waiver
        faculty.remote = remote ? 1 : 0
        faculty.seatsPerTeacher = 18
        for (degree, course) in courses { faculty[degree] = course }
        var sites = [home, school, job]
        var facultyRows = [faculty]
        let ok = people.step(&tally, &sites, &facultyRows)
        try #require(ok)
        #expect(Accounts(tally).residual == 0)
        enrolled = sites[1].enrolled
        last = facultyRows[0]
        return tally
    }
}

struct RegistrarTests {
    private func doctoral(_ prior: UniversityDegree?, history: UInt8 = 0) -> FelStudy {
        var v = FelStudy()
        v.program = UInt8(UniversityDegree.doctorate.rawValue)
        v.award = UInt8(prior?.rawValue ?? 0)
        v.history = history
        return v
    }

    @Test func doctoralWindowsDependOnResearchTraining() throws {
        let routes: [(UniversityDegree?, UInt8, Int, Int)] = [
            (.researchMaster, 0, 3, 5), (.mba, UInt8(FEL_HAS_RESEARCH_MASTERS), 3, 5),
            (nil, 0, 4, 6), (.bachelor, 0, 4, 6), (.taughtMaster, 0, 4, 6),
            (.mba, 0, 4, 6), (.mfa, 0, 4, 6)
        ]
        for (award, history, start, end) in routes {
            var entry = doctoral(award, history: history)
            let goal = entry.goal
            #expect(Int(goal.minDays) == start * 28)
            #expect(Int(goal.maxDays) == end * 28)
            entry.practice = goal.practice
            entry.credits = goal.credits
            entry.days = UInt8(goal.minDays - 1)
            var early = try Registrar.candidate(entry)
            try early.step(6)
            #expect(early.last[.doctorate].graduates == 0)
            #expect(early.people.study(1)?.degree == .doctorate)
            try early.step(30)
            #expect(early.last[.doctorate].graduates == 1)
            #expect(early.people.study(1)?.awarded == .doctorate)
            #expect(early.people.study(1)?.degree == nil)
            #expect(early.people.events(1).contains { $0.type == 30 && $0.value == UniversityDegree.doctorate.rawValue })

            entry.days = UInt8(goal.maxDays - 1)
            entry.practice -= 1
            var lastDay = try Registrar.candidate(entry)
            try lastDay.step(6)
            try lastDay.step(13)
            try lastDay.step(30)
            #expect(lastDay.last[.doctorate].graduates == 1)
            #expect(lastDay.last[.doctorate].expired == 0)

            var expired = try Registrar.candidate(entry, onsite: false)
            try expired.step(6)
            try expired.step(13)
            try expired.step(30)
            #expect(expired.last[.doctorate].expired == 1)
            #expect(expired.last[.doctorate].graduates == 0)
            #expect(expired.people.study(1)?.awarded == award)
            #expect(expired.people.study(1)?.expired == true)
            #expect(expired.people.events(1).contains { $0.type == 31 })
            try expired.step(54)
            #expect(expired.people.study(1)?.degree == nil)
        }
    }

    @Test func applicationsTuitionAndTeachOut() throws {
        // Fixed interests from the residents' own identifiers. Only the MBA
        // candidate is employed. All six programmes share the same room.
        var r = Registrar([Resident(1, 1, 0, 23 * 365, 20_000, 4, 99, 0),
                           Resident(2, 1, 0, 22 * 365, 30_100, 4, 99, 0),
                           Resident(7, 1, 0, 24 * 365, 40_000, 4, 99, 0),
                           Resident(10, 1, 3, 36 * 365, 40_000, 4, 99, 0),
                           Resident(51, 1, 0, 25 * 365, 40_000, 4, 99, 0),
                           Resident(99, 1, 0, 18 * 365, 40_000, 3, 99, 0), Registrar.teacher])
        r.waiver = 50
        r.courses[.taughtMaster]?.fee = 800
        r.courses[.mfa]?.fee = 600
        r.courses[.mba]?.fee = 2_400
        let cycle = try r.step(6)
        #expect(cycle.students == 6 && cycle.tuition == 3_400)
        #expect(r.last[.taughtMaster].waived == 400)
        #expect(r.people[0].savings == 19_600)
        #expect(r.people[3].employer == 3)
        for degree in UniversityDegree.allCases {
            let course = r.last[degree]
            #expect(course.entrants == 1 && course.enrolled == 1)
            #expect(r.people.study(Int(course.student))?.degree == degree)
            r.courses[degree]?.intake = 0
        }
        let original = r.people
        let repair = try r.step(10, opening: true)
        #expect(repair.students == 6 && repair.tuition == 0)
        #expect(r.people.study(1)?.days == 1)
        try r.step(13)
        #expect(r.last[.mba].sessions == 0 && r.last[.bachelor].sessions == 1)
        try r.step(30)
        #expect(r.last[.taughtMaster].entrants == 0 && r.last[.taughtMaster].enrolled == 1)
        #expect(original.study(1)?.days == 1 && r.people.study(1)?.days == 2)
        try r.step(5 * 24 + 9)
        #expect(r.people.plannedVisits().contains { $0.actor == 10 && $0.destination == 2 && $0.purpose == 2 })
        #expect(r.people[3].employer == 3)
    }

    @Test func courseworkRequiresAttendanceAndPractice() throws {
        var entry = doctoral(.taughtMaster)
        entry.days = 112
        var scholar = try Registrar.candidate(entry, onsite: false)
        try scholar.step(6)
        #expect(scholar.last[.doctorate].graduates == 0)
        try scholar.step(13)
        #expect(scholar.people.study(1)?.credits == 1)
        #expect(scholar.people.study(1)?.practice == 0)
        scholar.remote = true
        scholar.connected = false
        try scholar.step(37)
        #expect(scholar.people.study(1)?.credits == 2)
        scholar.connected = true
        try scholar.step(61)
        #expect(scholar.people.study(1)?.practice == 1)
        scholar.courses[.doctorate]?.supervised = 0
        try scholar.step(85)
        #expect(scholar.people.study(1)?.credits == 10)
        #expect(scholar.people.study(1)?.practice == 1)

        entry.program = UInt8(UniversityDegree.mfa.rawValue)
        entry.days = 0
        var artist = try Registrar.candidate(entry, onsite: false)
        artist.remote = true
        try artist.step(13)
        #expect(artist.people.study(1)?.credits == 4)
        #expect(artist.people.study(1)?.practice == 0)
        entry.program = UInt8(UniversityDegree.mba.rawValue)
        var executive = try Registrar.candidate(entry, working: true)
        try executive.step(13)
        #expect(executive.people.study(1)?.credits == 0)
        try executive.step(5 * 24 + 13)
        #expect(executive.people.study(1)?.practice == 1)
        #expect(executive.people.study(1)?.credits == 10)
    }

    @Test func noChargeWhenWaitlistedOrUnableToPay() throws {
        var r = Registrar([Resident(4, 1, 0, 20 * 365, 100, 3, 99, 0), Registrar.teacher])
        r.courses[.bachelor]?.fee = 1000
        try r.step(6)
        #expect(r.people[0].savings == 100 && r.last[.bachelor].unaffordable == 1)
        #expect(r.people.study(4) == nil)
        r.waiver = 100
        try r.step(30)
        #expect(r.last[.bachelor].waived == 1000 && r.last[.bachelor].enrolled == 1)
        var queue = Registrar([Resident(4, 1, 0, 20 * 365, 5_000, 3, 99, 0),
                               Resident(8, 1, 0, 20 * 365, 5_000, 3, 99, 0), Registrar.teacher])
        queue.seats = 1
        queue.courses[.bachelor]?.fee = 500
        let count = try queue.step(6)
        #expect(count.students == 1 && count.tuition == 500)
        #expect(queue.last[.bachelor].waitlisted == 1)
    }

    @Test func openingAClassroomHonoursPaidTuitionUntilTomorrow() throws {
        var r = Registrar([Resident(4, 1, 0, 20 * 365, 1_000, 3, 99, 0), Registrar.teacher])
        r.courses[.bachelor]?.fee = 1_000
        try r.step(6)
        #expect(r.people[0].savings == 0)
        let reassigned = try r.step(10, opening: true)
        #expect(reassigned.students == 1 && reassigned.tuition == 0)
        #expect(r.people.study(4)?.days == 1)
        #expect(r.last[.bachelor].unaffordable == 0)
        try r.step(30)
        #expect(r.people.card(4)?.campus == 0)
        #expect(r.last[.bachelor].unaffordable == 1)
        r.waiver = 100
        try r.step(34, opening: true)
        #expect(r.people.card(4)?.campus == 0)
        try r.step(54)
        #expect(r.people.study(4)?.days == 2)
        #expect(r.people.card(4)?.campus == 2)
    }

    @Test func reopeningAfterTheLastDayReviewsTheRecordBeforeAnyFurtherTeaching() throws {
        for award in [UniversityDegree.researchMaster, .taughtMaster] {
            for complete in [true, false] {
                var entry = doctoral(award)
                entry.days = UInt8(entry.goal.maxDays)
                entry.credits = entry.goal.credits
                entry.practice = entry.goal.practice - (complete ? 0 : 1)
                var student = try Registrar.candidate(entry)
                student.courses[.doctorate]?.fee = 2_000
                student.seats = 0
                try student.step(6)
                #expect(student.people.card(1)?.campus == 0)
                student.seats = 18
                try student.step(10, opening: true)
                try student.step(13)
                #expect(student.people.study(1)?.practice == entry.practice)
                #expect(student.last[.doctorate].sessions == 0)
                let review = try student.step(30)
                #expect(review.tuition == 0 && review.students == 0)
                #expect(student.last[.doctorate].graduates == (complete ? 1 : 0))
                #expect(student.last[.doctorate].expired == (complete ? 0 : 1))
                #expect(student.people.study(1)?.awarded == (complete ? .doctorate : award))
            }
        }
    }

    @Test func residentHousingGrantsUseActualLeaseAndPayOnce() throws {
        var r = Registrar([Resident(4, 1, 0, 20 * 365, 5_000, 3, 99, 0),
                           Resident(8, 1, 0, 20 * 365, 2_000, 3, 99, 0),
                           Resident(9, 1, 0, 20 * 365, 40_000, 3, 99, 0), Registrar.teacher])
        r.rent = 2_101
        r.grant = 1_500
        r.recipients = 1
        let first = try r.step(6)
        #expect(first.campusAid == 901)
        #expect(r.last.grants == 901 && r.last.supported == 1)
        #expect(r.people[1].savings == 2_901)
        #expect(r.people.study(8)?.grant == 901 && r.people.study(4)?.grant == 0)
        let reopening = try r.step(10, opening: true)
        #expect(reopening.campusAid == 0 && r.people[1].savings == 2_901)
        r.recipients = 3
        r.grant = 700
        let capped = try r.step(30)
        #expect(capped.campusAid == 1_400 && r.last.supported == 2)
        #expect(r.people.study(9)?.grant == 0)
        r.rent = 1_199
        let cheap = try r.step(54)
        #expect(cheap.campusAid == 0 && r.people.study(8)?.grant == 0)
    }

    @Test func allSixProgrammesCanGraduateFromActualAttendance() throws {
        for degree in UniversityDegree.allCases {
            var entry = FelStudy()
            entry.program = UInt8(degree.rawValue)
            if degree == .doctorate { entry.award = UInt8(UniversityDegree.researchMaster.rawValue) }
            let duration = Int(entry.goal.minDays)
            var r = try Registrar.candidate(entry, working: degree == .mba)
            for day in 0..<duration {
                let decision = try r.step(24 * day + 6)
                try #require(decision.students == 1)
                try r.step(24 * day + 13)
            }
            let completed = try #require(r.people.study(1))
            #expect(completed.credits == entry.goal.credits && completed.practice == entry.goal.practice)
            #expect(Int(completed.days) == duration)
            try r.step(24 * duration + 6)
            #expect(r.last[degree].graduates == 1)
            #expect(r.people[0].degree == 4)
            #expect(r.people.study(1)?.awarded == degree)
            #expect(r.people.card(1)?.campus == 0)
        }
    }
}

extension RegistrarTests {
    @Test func campusRosterSkipsOtherDegreesAndWrapsAround() throws {
        var r = Registrar([Resident(4, 1, 0, 19 * 365, 10_000, 3, 99, 0),
                           Resident(7, 1, 0, 24 * 365, 40_000, 4, 99, 0),
                           Resident(8, 1, 0, 21 * 365, 10_000, 3, 99, 0), Registrar.teacher])
        try r.step(6)
        #expect(r.people.classmate(in: .bachelor, sites: [2], after: 4, direction: 1) == 8)
        #expect(r.people.classmate(in: .bachelor, sites: [2], after: 8, direction: 1) == 4)
        #expect(r.people.classmate(in: .bachelor, sites: [2], after: 4, direction: -1) == 8)
        #expect(r.people.classmate(in: .researchMaster, sites: [2], after: 4, direction: 1) == 7)
        #expect(r.people.classmate(in: .bachelor, sites: [3], after: 4, direction: 1) == nil)
    }

    @Test func actualResearchGraduateQualifiesForThreeToFiveYearRoute() throws {
        var masters = FelStudy()
        masters.program = UInt8(UniversityDegree.researchMaster.rawValue)
        masters.days = UInt8(masters.goal.minDays)
        masters.credits = masters.goal.credits
        masters.practice = masters.goal.practice
        var r = try Registrar.candidate(masters)
        try r.step(6)
        #expect(r.people.study(1)?.awarded == .researchMaster)
        try r.step(30)
        let enrolment = try #require(r.people.study(1))
        #expect(enrolment.degree == .doctorate && enrolment.hasResearchMaster)
        #expect(enrolment.goal.minDays == 84 && enrolment.goal.maxDays == 140)
        #expect(r.last[.doctorate].priorResearch == 1)
        #expect(enrolment.credits == 0 && enrolment.practice == 0 && enrolment.days == 1)
    }

    @Test func thesisFundingCanDelayDefenceByAYear() throws {
        let entry = doctoral(.researchMaster)
        var scholar = try Registrar.candidate(entry)
        scholar.courses[.doctorate]?.supervised = 0
        for day in 0..<84 {
            try scholar.step(day * 24 + 6)
            try scholar.step(day * 24 + 13)
        }
        try scholar.step(84 * 24 + 6)
        #expect(scholar.people.study(1)?.credits == entry.goal.credits)
        #expect(scholar.people.study(1)?.practice == 0)
        #expect(scholar.last[.doctorate].graduates == 0)
        scholar.courses[.doctorate]?.supervised = 100
        for day in 84..<140 {
            if day > 84 { try scholar.step(day * 24 + 6) }
            if scholar.last[.doctorate].graduates > 0 { break }
            try scholar.step(day * 24 + 13)
        }
        #expect(scholar.people.study(1)?.awarded == .doctorate)
        #expect(scholar.people.events(1).contains { $0.type == 30 && $0.day > 112 && $0.day < 140 })
    }

    @Test func specialistProgrammeMayBeAtAThirdUniversity() throws {
        func apply(restricted: Bool, connected: Bool) throws -> Int32 {
            var pupils: Population = [Resident(1, 1, 0, 23 * 365, 40_000, 4, 99, 0), Registrar.teacher,
                                      Resident(102, 1, 3, 42 * 365, 40_000, 4, 99, 0),
                                      Resident(103, 1, 4, 42 * 365, 40_000, 4, 99, 0)]
            var home = FelPlace()
            home.id = 1
            home.component = 1
            home.capacity = 4
            home.target = 4
            home.university = 2
            home.university2 = 3
            var sites = [home], departments = [FelFaculty]()
            for id: Int32 in 2...4 {
                var site = FelPlace()
                site.id = id
                site.faculty = id - 1
                site.jobs = 1
                site.staff = 1
                site.places = 10
                site.component = id == 4 && !connected ? 2 : 1
                var faculty = FelFaculty()
                faculty.campus = id
                faculty.seatsPerTeacher = 10
                faculty.restricted = id == 4 && restricted ? 1 : 0
                var course = FelProgram()
                course.seats = 10
                course.intake = 10
                faculty[id == 4 ? .taughtMaster : .bachelor] = course
                sites.append(site)
                departments.append(faculty)
            }
            var cycle = FelCycle()
            cycle.hour = 6
            cycle.advance = 1
            cycle.serial = 103
            cycle.populationCap = 4
            let success = pupils.step(&cycle, &sites, &departments)
            try #require(success)
            return pupils.card(1)?.campus ?? 0
        }
        #expect(try apply(restricted: false, connected: true) == 4)
        #expect(try apply(restricted: true, connected: true) == 0)
        #expect(try apply(restricted: false, connected: false) == 0)
    }
}

