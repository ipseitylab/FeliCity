import Foundation
import Testing
import simd
import CivicCore
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct UniversityTests {
    private func wing(_ unit: CampusUnit, _ field: Subject? = nil, workers: Int = 12, enrolled: Int = 0) -> Lot {
        var lot = unit.asset.makeLot(id: 10, at: [0, 0], road: 1, born: -3)
        lot.wing = CampusWing(campus: 1, unit: unit, faculty: field)
        lot.reliability = 1
        lot.workers = min(workers, lot.jobs)
        var ledger = FelPlace()
        ledger.enrolled = Int32(enrolled)
        lot.settlement = PlaceLedger(ledger)
        return lot
    }

    private func university(_ year: AcademicYear, _ units: [Lot]) -> UniversityOffer {
        UniversityOffer(year, active: units.filter { $0.campusOpen(at: 0) })
    }

    @Test func emptySeatsDoNotLowerQualityOrInventGraduates() {
        func sample(_ students: Int) -> AcademicYear {
            var year = AcademicYear()
            let sites = [wing(.facultyBlock, .humanities, enrolled: students), wing(.readingRoom)]
            var book = CivicJournal()
            for hour in 1...AcademicYear.hours {
                let offer = university(year, sites)
                _ = year.update(offer, .universityPark, id: 1, founded: 0, hour: hour,
                                round: UniversityRound(seats: offer.staffedSeats),
                                housing: UniversityHousing(), book: &book)
            }
            return year
        }
        let few = sample(1), many = sample(190)
        #expect(few.openness == many.openness && many.openness > 0)
        #expect(few.lastClass == 0 && many.lastClass == 0)
        #expect(few.graduates == 0 && many.graduates == 0)
        #expect(many.register.history.count == 1 && many.register.history.first?.hours == 672)
        #expect(few.valid && many.valid)
    }

    @Test func degreesHaveDifferentFacilitiesAndStaffTradeoffs() {
        let computing = wing(.facultyBlock, .computing)
        let business = wing(.facultyBlock, .businessSchool)
        let studio = wing(.artsStudio, .performingArts)
        let lab = wing(.labSchool, .lifeSciences)
        let year = AcademicYear()
        let plain = university(year, [computing])
        #expect(plain.capacity(for: .bachelor) > 0 && plain.capacity(for: .taughtMaster) > 0)
        #expect(plain.capacity(for: .doctorate) == 0 && plain.capacity(for: .researchMaster) == 0)
        #expect(plain.capacity(for: .mfa) == 0 && plain.capacity(for: .mba) == 0)
        var inactive = lab
        inactive.damaged = true
        #expect(university(year, [inactive, computing]).capacity(for: .researchMaster) == 0)
        let full = [computing, business, studio, lab]
        let available = university(year, full)
        for degree in UniversityDegree.allCases { #expect(available.capacity(for: degree) > 0) }
        let vacant = university(year, [wing(.facultyBlock, .computing, workers: 0)])
        #expect(vacant.staffedSeats == 0 && vacant.capacity > 0)
        var teaching = year, research = year
        teaching.policy.priority = .teachingFirst
        research.policy.priority = .researchFirst
        let lectures = university(teaching, full), projects = university(research, full)
        #expect(lectures.staffedSeats > projects.staffedSeats)
        #expect(lectures.capacity(for: .doctorate) < projects.capacity(for: .doctorate))
        #expect(lectures.supervision(.computing) < projects.supervision(.computing))
        research.researchGrant = 0
        let stopped = university(research, full)
        #expect(stopped.capacity(for: .doctorate) == 0)
        #expect(stopped.capacity(for: .researchMaster) == 0)
        #expect(stopped.faculty(computing)[.doctorate].seats > 0)
        #expect(stopped.faculty(computing)[.doctorate].supervised == 0)
        #expect(stopped.capacity(for: .taughtMaster) > 0)
    }

    @Test func researchFocusRedistributesOneBudget() throws {
        var year = AcademicYear()
        let sites = [wing(.facultyBlock, .computing), wing(.labSchool, .lifeSciences)]
        let team = TeachingProgram(staff: 12)
        let departments: [Subject: TeachingProgram] = [.computing: team, .lifeSciences: team]
        func plan(_ y: AcademicYear) -> ResearchPlan {
            ResearchPlan(university(y, sites), kind: .universityPark, programs: departments, exchange: 0, rolls: [:])
        }
        let balanced = plan(year)
        year.policy.focus = .computing
        let focused = plan(year)
        #expect(focused.dailyCost == balanced.dailyCost && balanced.dailyCost > 0)
        let initial = try #require(balanced.hourly[.computing])
        let plus = try #require(focused.hourly[.computing])
        let less = try #require(focused.hourly[.lifeSciences])
        #expect(plus > initial && less < initial)
        year.researchGrant = 0
        #expect(plan(year).hourly.isEmpty && plan(year).dailyCost == 0)
        for daily in [Int64(0), 1, 23, 124_009, balanced.dailyCost] {
            let total = (0..<24).reduce(Int64.zero) { $0 + UniversityBudget.posting(daily, at: $1) }
            #expect(total == daily)
        }
    }

    @Test func offCampusMarketRespectsCostsVacanciesAndRoads() {
        var market = StudentRentals()
        func add(_ count: Int, rent: Int32, x: Float = 100, group: Int32 = 1, utility: Float = 1, kind: Use = .apartment) {
            var flat = BuildingAsset(kind, .district).makeLot(at: [x, 0], road: 1, born: -10)
            flat.residents = flat.standardHomes - count
            flat.reliability = utility
            var address = FelPlace()
            address.component = group
            address.rent = rent
            market.include(flat, place: address, hour: 1)
        }
        add(2, rent: 1_700)
        add(4, rent: 3_100)
        add(1, rent: 1_100)
        add(6, rent: 1_000, group: 2)
        add(8, rent: 900, x: 2_501)
        add(4, rent: 1_000, utility: 0.2)
        add(5, rent: 760, kind: .affordable)
        add(0, rent: 1_000)
        var settings = UniversityPolicy()
        var free = market
        let noSupport = free.house(7, beds: 2, policy: settings, center: .zero, components: [1])
        #expect(noSupport.dorm == 2 && noSupport.rented == 1 && noSupport.remaining == 4)
        #expect(noSupport.dailyCost == 0)
        settings.rentGrant = 10
        settings.grantPlaces = 3
        var school = market
        let first = school.house(7, beds: 2, policy: settings, center: .zero, components: [1])
        #expect(first.supported == 2 && first.rented == 3 && first.accepted == 5)
        #expect(first.dailyCost == 1_000 && first.valid)
        let second = school.house(7, beds: 0, policy: settings, center: .zero, components: [1])
        #expect(second.accepted == 0 && second.dailyCost == 0)
        settings.rentGrant = 20
        let third = school.house(5, beds: 0, policy: settings, localGrants: 2, center: .zero, components: [1])
        #expect(third.accepted == 1 && third.dailyCost == 1_900)
        let last = market.house(5, beds: 8, policy: settings, center: .zero, components: [1])
        #expect(last.accepted == 5 && last.supported == 0 && last.dailyCost == 0)
    }

    @Test func occupiedHallDoesNotRemovePlacesOrReceiveTwoLeases() {
        var hall = wing(.residenceHall)
        hall.residents = hall.standardHomes
        let room = wing(.facultyBlock, .computing)
        let year = AcademicYear()
        let full = university(year, [room, hall])
        let none = university(year, [room])
        #expect(full.freeBeds == 0 && full.occupiedBeds == hall.residents)
        #expect(full.staffedSeats == none.staffedSeats)
        let demand = full.exchangeDemand(level: 3, locals: 40, places: 100)
        #expect(demand == none.exchangeDemand(level: 3, locals: 40, places: 100))
        #expect(demand > 0 && demand <= 60)
        #expect(full.exchangeDemand(level: 3, locals: 99, places: 100) == 1)
        #expect(full.exchangeDemand(level: 3, locals: 100, places: 100) == 0)
    }

    @Test func fixtureHasARealGateAndDoesNotSellAfterKickoff() throws {
        var team = AthleticSeason()
        team.venue = 1
        team.tick(135, id: 2, quality: 75)
        let kickoff = try #require(team.fixture)
        #expect(kickoff == 138)
        let visit = CampusVisit(actor: 1, site: 1, purpose: .match, route: nil, start: 135, ticket: team.ticket)
        #expect(team.accepts(visit, hour: 137))
        #expect(!team.accepts(visit, hour: 139))
        team.reserved = 8
        team.attended = 3
        team.gate = Int64(team.ticket * 3)
        team.tick(138, id: 2, quality: 75)
        let result = try #require(team.lastReport)
        #expect(result.attended == 3 && result.reserved == 8 && result.gate == 4_800)
        #expect(team.next(138) == 306 && team.fixture == nil && !team.accepts(visit, hour: 138))
        team.tick(303, id: 2, quality: 75)
        #expect(team.gate == 0 && team.attended == 0 && team.reserved == 0)
        #expect(team.lastReport == result && team.valid)
    }
}

extension UniversityTests {
    @Test func oldAcademyRegistersRealStudentsAndPersistsTheirDegrees() throws {
        var city = try PlayableCity.academy.read()
        let index = try #require(city.town.estates.firstIndex { $0.college != nil })
        let school = city.town.estates[index]
        city.town.campuses?[index].college?.policy.rentGrant = 18
        city.town.campuses?[index].college?.policy[.bachelor].fee = 2
        city.town.campuses?[index].college?.policy.focus = .computing
        let hall = try #require(city.town.lots.firstIndex { $0.wing?.campus == school.id && $0.wing?.unit == .residenceHall })
        city.town.lots[hall].campus = CivicBuilding(enabled: false)
        let hours = (6 - city.town.hour % 24 + 23) % 24 + 1
        try CampusInspection.advance(&city, hours: hours)
        let year = try #require(city.town.estates[index].college)
        let admissions = year.register
        #expect(year.valid && admissions.admissionsHour == city.town.hour)
        #expect(year.enrolled > 0 && year.enrolled == admissions.rolls.values.reduce(0) { $0 + $1.enrolled })
        #expect(year.beds == 0 && year.exchange > 0 && admissions.housing.rented == year.exchange)
        #expect(admissions.housing.dailyCost > 0 && admissions.housing.supported <= year.exchange)
        #expect(city.town.closing?.residual == 0 && city.census.settlement?.residual == 0)
        #expect(admissions.current.budget.tuition > 0)
        #expect(admissions.current.budget.tuition == city.census.settlement?.tuition)
        let actor = try #require(admissions.rolls[.bachelor]?.student)
        let reg = try #require(city.people.study(actor))
        #expect(reg.degree == .bachelor && reg.days == 1)
        let original = city.people
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: file) }
        try WorldFile.write(city, to: file)
        var copy = try WorldFile.read(file)
        #expect(copy.people.studyPages > 0 && copy.people.studyPage(0) == city.people.studyPage(0))
        #expect(copy.town.estates[index].college == year)
        #expect(copy.people.study(actor)?.degree == .bachelor)
        try CampusInspection.advance(&copy, hours: 7)
        let updated = try #require(copy.town.estates[index].college)
        #expect(copy.town.closing?.residual == 0 && copy.census.settlement?.residual == 0)
        #expect(updated.register.current.sessions > 0 || copy.town.hour / 24 % 7 >= 5)
        #expect(updated.register.current.budget.tuition == admissions.current.budget.tuition)
        #expect(original.studyPage(0) == city.people.studyPage(0))
    }

    @Test func rejectImpossibleStudyRecordsWithoutModifyingTheReader() throws {
        var people: Population = [Resident(1, 1, 0, 22 * 365, 20_000, 4, 100, 1)]
        var data = FelStudy()
        func part(_ entry: FelStudy) -> Archive.Part {
            withUnsafeBytes(of: entry) { Archive.Part("STUD", payload: Data($0)) }
        }
        data.program = UInt8(UniversityDegree.doctorate.rawValue)
        data.award = UInt8(UniversityDegree.researchMaster.rawValue)
        data.days = 120
        try people.loadStudies(part(data))
        let clean = people
        data.days = 141
        #expect(throws: Violation.self) { try people.loadStudies(part(data)) }
        data.days = 84
        data.credits = 181
        #expect(throws: Violation.self) { try people.loadStudies(part(data)) }
        data.credits = 90
        data.program = 7
        #expect(throws: Violation.self) { try people.loadStudies(part(data)) }
        data.program = UInt8(UniversityDegree.taughtMaster.rawValue)
        data.days = 0
        data.credits = 0
        data.grant = 4_001
        #expect(throws: Violation.self) { try people.loadStudies(part(data)) }
        #expect(people == clean)
        #expect(MemoryLayout<FelStudy>.stride == 8)
    }

    @Test func facultyMessagesAreLocalised() throws {
        let words = try Words()
        let keys = UniversityPage.allCases.map(\.rawValue) + UniversityDegree.allCases.flatMap {
            [$0.label, $0.practical, $0.label + "Help"]
        } + FacultyPriority.allCases.map(\.rawValue)
        for key in keys {
            for chinese in [false, true] { #expect(!words.text(key, chinese).isEmpty) }
        }
        #expect(words.missing.isEmpty)
    }
}

