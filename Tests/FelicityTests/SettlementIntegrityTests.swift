import Foundation
import FelicityContracts
import Testing
@testable import Felicity

struct SettlementIntegrityTests {
    private func fund(_ town: inout Town, cash: Int64) throws {
        var bank = Treasury()
        town.population = Treasury.threshold
        _ = try bank.close(population: town.population, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        town.funds = bank.encode()
        try town.pay(bank.cash - cash)
    }

    @Test func automaticRepairsShareCashAcrossCrewsAndSettleTollsOnce() throws {
        let lab = try MotorLab([.fire, .disasterResponse, .office, .office])
        let leg = HaulPath(corridors: [0], metres: 120, toll: 317, seconds: 10)
        let repair = Use.office.build / 5 + 125 // 240 metres at 1 cent per 8 m plus 95 cents
        let cases: [(Int64?, Int)] = [(repair - 1, 0), (repair, 1), (2 * repair - 1, 1), (2 * repair, 2), (nil, 2)]
        for (cash, count) in cases {
            var city = lab.city
            city.town.hour = 12
            if let cash { try fund(&city.town, cash: cash) } // nil keeps the sandbox
            var works = PublicWorks()
            works.enabled = false // settle the two returns without dispatching replacements
            works.next = 3
            for i in 0..<2 {
                city.town.lots[i + 2].damaged = true
                let base = city.town.lots[i], target = city.town.lots[i + 2]
                works.operations.append(ServiceRun(id: i + 1, kind: .searchUnit, provider: base.id,
                    destination: target.id, road: base.road, origin: base.center, goal: target.center,
                    start: 11, seconds: 20, amount: 1, route: leg, reverse: leg, truck: i + 1))
            }
            city.town.publicWorks = works
            city.traffic.reports = [FleetResponse(job: 1, interrupted: false), FleetResponse(job: 2, interrupted: false)]
            var book = CivicJournal()
            try city.departments(lab.graph, book: &book)
            let report = try #require(city.town.publicWorks?.statistics)
            #expect(report.protected == count && report.abandoned == 2 - count)
            #expect(city.town.lots[2].damaged == (count == 0))
            #expect(city.town.lots[3].damaged == (count < 2))
            #expect(report.income == Int64(count * 2 * leg.toll))
            #expect(report.expense - report.income == Int64(count) * repair)
            #expect(city.town.balance == cash ?? 0)
            try city.town.close(book, land: city.land)
            #expect(city.town.balance == (cash.map { $0 - Int64(count) * repair } ?? 0))
            #expect(city.town.closing?.residual == 0)
        }
    }

    @Test func talentGrantsUseOnlyCashLeftAfterEarlierDepartments() throws {
        let lab = try MotorLab([.apartment, .office])
        let grant = TalentPlan.talentWelcome.grant
        for remaining in [grant - 1, grant, 2 * grant] {
            var town = lab.city.town
            try fund(&town, cash: 2 * grant)
            town.lots[0].residents = 0
            town.lots[0].quality = 1
            town.council = CouncilPolicy(talent: .talentWelcome)
            let cost = 2 * grant - remaining + 500
            var book = CivicJournal(extra: cost * 24, collections: 500 * 24)
            try town.occupancy(&book)
            let intake = try #require(town.attraction)
            #expect(intake.recruited == Int(remaining / grant))
            #expect(book.extra == (cost + intake.grants) * 24)
            #expect(town.balance == 2 * grant)
        }
    }

    @Test func dailyRatesAccumulateAcrossACompactRestart() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: url) }
        var city = City(land: flatLab(), plan: Plan())
        city.town.networkUpkeep = 25
        var book = CivicJournal()
        book.householdTax = 23
        var revenue: Int64 = 0, expenses: Int64 = 0
        for step in 1...24 {
            city.town.hour += 1
            try city.town.close(book, land: city.land)
            let audit = try #require(city.town.closing)
            #expect(audit.residual == 0 && audit.closing == 0)
            revenue += audit.revenue
            expenses += audit.expenses
            if step == 11 {
                try WorldFile.write(city, to: url, mode: .compact)
                city = try WorldFile.read(url)
            }
        }
        #expect(revenue == 23 && expenses == 25)
    }

    @Test func changingInterestRatesAndCostsMatchOneExactSum() throws {
        var town = Town()
        let land = flatLab()
        town.population = Treasury.threshold
        var bank = Treasury()
        _ = try bank.close(population: town.population, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        town.funds = bank.encode()
        try town.loan(8_765_431)
        let opening = town.balance
        var accumulated: Int64 = 0
        let basis: Int64 = 365 * 10_000
        for hour in 1...400 {
            town.hour += 1
            town.networkUpkeep = Int64(hour % 107)
            let interest = town.debt * Int64(town.creditTerms)
            accumulated += town.networkUpkeep * basis + interest
            try town.close(CivicJournal(), land: land)
        }
        #expect(town.balance == opening - accumulated / (24 * basis))
        #expect(town.closing?.residual == 0)
    }

    @Test func failedSettlementDoesNotConsumeReceiptsOrChangeBalances() throws {
        var town = Town()
        let land = flatLab()
        town.roadIncome = 170
        town.enforcement = EnforcementJournal(4)
        town.enforcement?.post(EnforcementCount(issued: 1, receipts: 400), 0)
        let prior = town.enforcement
        town.funds = Data()
        #expect(throws: Violation.self) { try town.close(CivicJournal(), land: land) }
        #expect(town.roadIncome == 170 && town.enforcement == prior)
        #expect(town.revenue == 0 && town.accounts == nil && town.closing == nil)
    }

    @Test func fractionalFoundingSupportIsKeptOutOfOperatingCash() throws {
        var town = Town()
        var book = CivicJournal()
        let land = flatLab()
        town.networkUpkeep = 1
        for hour in 1...23 {
            if hour == 23 { town.population = Treasury.threshold }
            try town.close(book, land: land)
        }
        let grant = town.balance
        try #require(grant == Treasury.minimumGrant)
        #expect(town.closing?.assisted?.expenses == 23 * PostingRemainder.basis)
        try town.close(book, land: land)
        #expect(town.balance == grant && town.closing?.expenses == 0)
        // Falling below the threshold is itself posted under the opening regime.
        town.population = 0
        try town.close(book, land: land)
        #expect(town.balance == grant && town.closing?.expenses == 0)
        town.population = Treasury.threshold
        try town.close(book, land: land)
        #expect(town.balance == grant && town.closing?.expenses == 1)
        #expect(town.closing?.grant == 0 && town.closing?.transfer == 1)
        book.householdTax = 1
        for _ in 0..<22 { try town.close(book, land: land) }
        #expect(town.balance == grant - 1)
    }

    @Test func oversizedPostingsAndLoansAreRejectedBeforeMutation() throws {
        var town = Town()
        let land = flatLab()
        town.population = Treasury.threshold
        try town.close(CivicJournal(), land: land)
        try town.loan(500_000)
        let funds = town.funds, audit = town.closing
        for amount in [Int64.min, Int64.max, -500_001, 1_000_000_000_001] {
            #expect(throws: Violation.self) { try town.loan(amount) }
            #expect(town.funds == funds && town.debt == 500_000)
        }
        town.roadIncome = 7
        town.enforcement = EnforcementJournal(4)
        town.enforcement?.post(EnforcementCount(issued: 1, receipts: 100), 0)
        let journal = town.enforcement
        #expect(throws: Violation.self) { try town.close(CivicJournal(tickets: .max), land: land) }
        #expect(town.funds == funds && town.closing == audit && town.roadIncome == 7)
        #expect(town.enforcement == journal)
    }

    @Test func invalidBalancesCannotReachSettlementOrNativeConversions() throws {
        let checks: [(String, (inout Town) -> Void)] = [
            ("remainder", { $0.closing = TreasuryAudit(operating: PostingRemainder(revenue: 24)) }),
            ("interest", { $0.closing = TreasuryAudit(assisted: PostingRemainder(expenses: 24 * PostingRemainder.basis)) }),
            ("serial", { $0.exchange.serial = Int.max }),
            ("inventory", { $0.exchange.imported = Int.max; $0.exchange.mined = 1 }),
            ("invoice", { $0.exchange.posted = BusinessAudit(opening: .min, closing: .max) }),
            ("price", { $0.exchange.quotes = [.food: Quotation(price: Int64.max)] }),
            ("pressure", { $0.exchange.quotes = [.food: Quotation(price: 1, pressure: .nan)] }),
            ("demand", { $0.exchange.demand = DemandCurve(current: .infinity) }),
            ("receipt", {
                $0.enforcement = EnforcementJournal(4)
                $0.enforcement?.current.city.receipts = .max
            }),
            ("two deliveries with one order ID", {
                let page = Shipment(source: 1, destination: 2, amount: 5, item: .food, due: 13, serial: 1)
                $0.exchange.incoming = [page, page]
                $0.exchange.serial = 2
            }),
            ("address", {
                $0.nextID = 2
                $0.lots = [Lot(id: 1, kind: .garage, center: .zero, tangent: [1,0], road: Int.max, index: -1, district: 0, born: 1)]
            })
        ]
        for (name, mutate) in checks {
            var town = Town()
            mutate(&town)
            #expect(throws: Violation.self, "\(name)") { try town.validate() }
        }
    }

    @Test func aFailedEditLeavesHistoryAndTheWholeCityAtTheSamePoint() throws {
        var city = City(land: flatLab(), plan: Plan())
        city.town.rules[4] = Control(speed: 60)
        var edit = Edit(street: 4, old: nil, new: city.town.rules[4])
        edit.cashDelta = -20
        var history = History()
        try history.push(edit)
        let funds = city.town.funds
        city.town.funds = Data()
        #expect(!history.move(&city, undo: true))
        #expect(history.canUndo && !history.canRedo)
        #expect(city.town.rules[4]?.speed == 60 && city.town.funds.isEmpty)
        city.town.funds = funds
        #expect(history.move(&city, undo: true))
        #expect(city.town.rules[4] == nil && history.canRedo)

        // A late model-slot conflict must roll back earlier parts of a command.
        var composite = Edit(street: 5, old: nil, new: Control(speed: 35))
        composite.models = ModelInsertion(start: 1, entries: [EmbeddedModel(name: "Tower", data: Data([1]))])
        #expect(!composite.apply(&city, reverse: false))
        #expect(city.town.rules[5] == nil && city.art.isEmpty)
    }

    @Test func invalidDeltasAndTerrainIndicesDoNotPublishPartialEdits() throws {
        var city = City(land: flatLab(), plan: Plan())
        let funds = city.town.funds, initial = city.land.bed[0]
        let reconciled = city.town.reconcile(delta: .min)
        #expect(!reconciled)
        var invalid = Edit(street: 8, old: nil, new: Control(speed: 40))
        invalid.cashDelta = .min
        #expect(!invalid.apply(&city, reverse: true))
        #expect(!invalid.apply(&city, reverse: false))
        let sites = Edit(sites: [], after: [], balanceChange: .min)
        #expect(!sites.apply(&city, reverse: true))
        invalid.cashDelta = 0
        invalid.grades = [.init(index: 0, before: initial, after: 17)]
        invalid.water = [.init(index: Int.max, before: .zero, after: .zero)]
        #expect(!invalid.apply(&city, reverse: false))
        #expect(city.town.rules.isEmpty && city.land.bed[0] == initial && city.town.funds == funds)
    }

    @Test func aPaymentCannotMakeTheNextSnapshotUnsaveable() throws {
        var town = Town()
        town.population = Treasury.threshold
        var bank = Treasury()
        _ = try bank.close(population: town.population, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
        town.funds = bank.encode()
        #expect(throws: Violation.self) { try town.pay(Int64.max, allowDebt: true) }
        #expect(town.funds == bank.encode())
    }

    @Test func invalidParkingCountersAndOwnersCannotBeLoaded() throws {
        let invalid = [GarageLedger(charging: [4: .max]), GarageLedger(charging: [Int.min: 30]),
                       GarageLedger(tickets: Int.max), GarageLedger(earned: .max), GarageLedger(searchMeters: .nan)]
        for ledger in invalid {
            var traffic = Traffic()
            traffic.parkingLedger = ledger
            #expect(!traffic.validArchiveClock)
        }
        let car = Parking(pose: .zero, attitude: .zero, road: 1, release: 2, owner: Int.max)
        #expect(throws: Violation.self) { try car.validateArchive(key: 3) }
    }
}
