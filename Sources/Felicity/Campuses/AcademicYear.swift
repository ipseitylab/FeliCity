import Foundation
import simd

enum Subject:String,Codable,Sendable,CaseIterable {
    case engineeringCourse,lifeSciences,computing,designStudio,humanities,urbanStudies,businessSchool,performingArts
    func affinity(_ type:CampusKind)->Int {
        switch type {
        case .polytechnic:[Subject.engineeringCourse,.computing,.urbanStudies].contains(self) ? 145:82
        case .artsInstitute:[Subject.designStudio,.performingArts,.humanities].contains(self) ? 155:82
        case .universityPark:112
        default:100
        }
    }
    var sign:String {
        switch self {
        case .engineeringCourse:"ENGINEERING"
        case .lifeSciences:"LIFE SCIENCE"
        case .computing:"COMPUTING"
        case .designStudio:"DESIGN"
        case .humanities:"HUMANITIES"
        case .urbanStudies:"PLANNING"
        case .businessSchool:"BUSINESS"
        case .performingArts:"THEATRE"
        }
    }
}
struct Publication:Codable,Sendable,Equatable {
    var subject:Subject
    var hour:Int
    var influence:Int
}
struct TeachingProgram:Codable,Equatable,Sendable {
    var seats=0
    var enrolled=0
    var staff=0
    var progress=0
    var publications=0
    var valid:Bool {
        [seats,enrolled,staff].allSatisfy{(0...1_000_000).contains($0)} &&
        (0...10_000_000).contains(progress) && (0...100_000_000).contains(publications)
    }
}
enum VarsitySport:String,CaseIterable,Codable,Sendable {
    case soccerClub,trackTeam,basketballClub
    var ground: CampusUnit { self == .basketballClub ? .schoolGym : .varsityGround }
    var capacity: Int { self == .basketballClub ? 550 : 1550 }
}
struct MatchReport: Equatable, Codable, Sendable {
    let sport: VarsitySport
    let attended, reserved: Int
    let gate: Int64
    var valid: Bool {
        (0...sport.capacity).contains(reserved) && (0...reserved).contains(attended)
            && (0...Int64(attended * 50_000)).contains(gate)
    }
}

struct AthleticSeason:Equatable,Codable,Sendable {
    var sport:VarsitySport = .soccerClub
    var coaching=100
    var matchHour=18
    var weekday=5
    var ticket=1600
    var lastMatch:Int?
    var tournaments=0,trophies=0,streak=0
    var home=0,visitors=0
    var gate:Int64=0
    var attended=0,reserved=0,allTime=0
    var venue:Int?
    var fixture: Int?
    var lastReport: MatchReport?
    var valid:Bool {
        (0...200).contains(coaching) && (13...21).contains(matchHour) && (0...6).contains(weekday) &&
        (0...50000).contains(ticket) && (0...50_000_000).contains(lastMatch ?? 0) &&
        (0...1_000_000_000).contains(venue ?? 0) && (0...10_000_000_000_000_000).contains(gate) &&
        (0...50_000_168).contains(fixture ?? 0) && lastReport?.valid != false &&
        [tournaments,trophies,streak,home,visitors,attended,reserved,allTime].allSatisfy{(0...100_000_000_000).contains($0)}
    }
    var dailyCost: Int64 { venue == nil ? 0 : Int64(coaching) * (sport == .basketballClub ? 108 : 131) }
    func next(_ hour:Int)->Int {
        let monday=hour/168*168
        let clock=monday+weekday*24+matchHour
        return clock<hour || lastMatch==clock ? clock+168:clock
    }
    var admitsSpectator:Bool {attended<reserved && reserved<=sport.capacity}
    func accepts(_ visit: CampusVisit, hour: Int) -> Bool {
        guard let fixture, venue == visit.site, coaching > 0 else { return false }
        return (fixture - 3..<fixture).contains(visit.start) && hour <= fixture
    }
    mutating func tick(_ hour:Int,id:Int,quality:Int) {
        // A temporary service outage suspends admissions. Keep the same
        // match's ticket ledger until kickoff, including visitors in transit.
        guard venue != nil,coaching>0 else{
            if let fixture,hour>=fixture {self.fixture=nil}
            return
        }
        let kickoff=next(hour)
        if kickoff-hour<=3 && fixture != kickoff {
            fixture=kickoff;attended=0;reserved=0;gate=0
        }
        if kickoff==hour && lastMatch != hour {
            let bonus=Float(coaching)*0.00155+Float(quality)*0.00121+Float(min(attended,800))*0.00017
            let swing=hashF(id*3001+hour*57+5)
            let base=sport == .basketballClub ? 48:0,span=sport == .basketballClub ? 51:sport == .trackTeam ? 90:5
            home=base+Int((swing+bonus)*Float(span)*0.86)
            visitors=base+Int(hashF(id*191+hour*61)*Float(span))
            tournaments+=1;lastMatch=hour
            streak=home>visitors ? streak+1:0
            if home>visitors && (streak%3==0 || tournaments%4==0){trophies+=1}
            lastReport=MatchReport(sport:sport,attended:attended,reserved:reserved,gate:gate)
            fixture=nil
        }
    }
}

extension Publication {
    var experience: Int { max(1, influence / 5) }
}

struct AcademicYear:Codable,Equatable,Sendable {
    // Four seven-day terms. All weekly schedules run on the city calendar.
    static let hours=4*168
    static let days=hours/24
    static let publicationGoal=14_500
    static let exchangeFee:Int64=1210
    var cycle=1
    var level=1
    var researchGrant=100
    var exchangeEnabled=true
    var enrolled=0,capacity=0,exchange=0,beds=0
    var lastClass=0,graduates=0,openness=0
    var works=0,planned=0
    var programs=[Subject:TeachingProgram]()
    var library=false,museum=false,laboratory=false
    var catalogue=[Publication]()
    var athletics=AthleticSeason()
    // Optional additions keep pre-registrar saves readable.
    private var charter: UniversityPolicy?
    var records: UniversityRecords?
    var policy: UniversityPolicy {
        get { charter ?? UniversityPolicy() }
        set { charter = newValue }
    }
    var register: UniversityRecords {
        get { records ?? UniversityRecords(current: UniversityReview(year: cycle, from: level, to: level, works: planned)) }
        set { records = newValue }
    }
    var valid:Bool {
        (1...5).contains(level) && (0...200).contains(researchGrant) && (1...100_000).contains(cycle) &&
        [enrolled,capacity,exchange,beds,lastClass].allSatisfy{(0...1_000_000).contains($0)} &&
        (0...100_000_000_000).contains(graduates) && (0...100).contains(openness) &&
        (0...1_000_000_000).contains(works) && (0...1_000_000_000).contains(planned) &&
        catalogue.count<=16 && catalogue.allSatisfy{(0...50_000_000).contains($0.hour) && (1...500).contains($0.influence)} &&
        programs.values.allSatisfy(\.valid) && athletics.valid && policy.valid && records?.valid != false
    }

    mutating func update(_ offer: UniversityOffer, _ kind: CampusKind, id: Int, founded: Int, hour: Int,
                         round: UniversityRound, housing: UniversityHousing, book: inout CivicJournal) -> Int {
        var ledger = register
        let before = ledger.current.graduates
        ledger.register(round, hour: hour)
        graduates += ledger.current.graduates - before
        capacity = offer.capacity
        enrolled = min(round.seats, offer.classrooms.reduce(0) { $0 + ($1.settlement?.enrolled ?? 0) })
        beds = offer.beds
        ledger.housing = housing
        exchange = housing.accepted
        library = offer.library
        laboratory = offer.laboratory
        museum = offer.museum
        for code in Array(programs.keys) {
            programs[code]?.seats=0; programs[code]?.staff=0; programs[code]?.enrolled=0
        }
        for site in offer.classrooms {
            guard let key=site.wing?.faculty else{continue}
            var program=programs[key] ?? TeachingProgram()
            program.seats += site.teachingSeats
            program.staff += site.workers
            program.enrolled += site.settlement?.enrolled ?? 0
            programs[key]=program
        }

        // Vacant desks are spare capacity. Quality reflects staffing,
        // access to learning facilities, field diversity and participation.
        let coverage = min(28, offer.subjects.count * 7) + (library ? 11:0) + (museum ? 7:0) + (laboratory ? 11:0)
        let support = offer.staffPercent * 2 / 5 + (ledger.current.attendance ?? 0) / 8
        openness = offer.staff == 0 ? 0 : min(100, coverage + support)
        ledger.current.hours += 1
        ledger.current.qualitySum += openness

        let project = ResearchPlan(offer, kind: kind, programs: programs, exchange: exchange, rolls: ledger.rolls)
        let xp = publish(project, kind: kind, hour: hour)
        ledger.current.works = planned
        ledger.current.xp += xp
        let cups = athletics.trophies
        let ground = offer.active.first { $0.wing?.unit == athletics.sport.ground && $0.workers > 0 }
        if let ground,let prior=athletics.venue,prior != ground.id { athletics.fixture = nil }
        athletics.venue = ground?.id
        athletics.tick(hour, id: id, quality: openness)
        ledger.current.cups += athletics.trophies - cups

        let income = UniversityBudget.posting(Int64(exchange) * Self.exchangeFee, at: hour)
        let grants = round.localGrants + UniversityBudget.posting(housing.dailyCost, at: hour)
        let fund = UniversityBudget.posting(project.dailyCost, at: hour)
        let coach = UniversityBudget.posting(athletics.dailyCost, at: hour)
        ledger.current.budget.exchange += income
        ledger.current.budget.grants += grants
        ledger.current.budget.research += fund
        ledger.current.budget.coaching += coach
        book.collections += (round.tuition + income) * 24
        book.extra += (fund + coach + grants) * 24

        let season = max(0, hour - founded)
        if season >= cycle * Self.hours {
            lastClass = ledger.current.graduates
            level = min(ledger.current.rank, level + 1)
            ledger.current.to = level
            ledger.history.insert(ledger.current, at: 0)
            if ledger.history.count > 4 { ledger.history.removeLast() }
            cycle = 1 + season / Self.hours
            ledger.current = UniversityReview(year: cycle, from: level, to: level)
            planned = 0
        }
        register = ledger
        return xp
    }

    private mutating func publish(_ research: ResearchPlan, kind: CampusKind, hour: Int) -> Int {
        var xp = 0
        for key in Subject.allCases {
            guard let progress = research.hourly[key], progress > 0, var program = programs[key] else { continue }
            program.progress += progress
            if program.progress >= Self.publicationGoal {
                program.progress -= Self.publicationGoal
                program.publications += 1
                works += 1
                planned += 1
                let influence = clamp((openness + level * 10) * key.affinity(kind) / 100, 1, 500)
                let work = Publication(subject: key, hour: hour, influence: influence)
                catalogue.insert(work, at: 0)
                if catalogue.count > 16 { catalogue.removeLast() }
                xp += work.experience
            }
            programs[key] = program
        }
        return xp
    }
}

/// A priority department receives two shares of a fixed campus budget.
/// Lecturers devoted to teaching cannot simultaneously supervise a full lab.
struct ResearchPlan {
    let dailyCost: Int64
    var hourly = [Subject: Int]()
    init(_ offer: UniversityOffer, kind: CampusKind, programs: [Subject: TeachingProgram],
         exchange: Int, rolls: [UniversityDegree: DegreeRoll]) {
        let active = offer.subjects.filter { (programs[$0]?.staff ?? 0) > 0 }
        dailyCost = Int64(offer.researchGrant * active.count) * 195
        guard dailyCost > 0 else { return }
        let focus = offer.policy.focus.flatMap { active.contains($0) ? $0 : nil }
        let shares = active.count + (focus == nil ? 0 : 1)
        let facilities = 100 + (offer.library ? 17 : 0) + (offer.museum ? 13 : 0) + (offer.laboratory ? 23 : 0)
        let scholars = (rolls[.researchMaster]?.enrolled ?? 0) + 2 * (rolls[.doctorate]?.enrolled ?? 0)
        for subject in active {
            guard let program = programs[subject] else { continue }
            let invited = min(26, (exchange + scholars) / active.count)
            let team = min(146, program.staff + invited + min(28, program.enrolled / 6))
            let weight = subject.affinity(kind) * offer.policy.priority.researchPercent
            let grant = offer.researchGrant * active.count * (focus == subject ? 2 : 1)
            hourly[subject] = team * weight * grant * facilities / (100_000_000 * shares)
        }
    }
}
