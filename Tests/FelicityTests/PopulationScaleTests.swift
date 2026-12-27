import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct PopulationScaleTests {
    @Test func simulationAndSavePagesAgreeOnPopulationCapacity() throws {
        let count = 10_000_000
        #expect(Population.limit == Int(FEL_POPULATION_LIMIT))
        #expect(Population.limit >= count)
        #expect(LedgerPoint(people: count, revenue: 0, expenses: 0).valid)
        #expect(!LedgerPoint(people: Population.limit + 1, revenue: 0, expenses: 0).valid)
        var people = Population()
        var sites = [FelPlace]()
        for n in [count, Population.limit, Population.limit + 1] {
            var cycle = FelCycle()
            cycle.populationCap = Int32(n)
            cycle.maxTrips = Int32(n)
            let accepted = people.step(&cycle, &sites)
            #expect(accepted == (n <= Population.limit))
        }
        #expect(people.isEmpty)
        #expect(WorldFile.parts(count * MemoryLayout<Resident>.stride) == 306)
        #expect(WorldFile.parts(count * Int(fel_roll_card_size())) == 1221)
        #expect(WorldFile.parts(count * MemoryLayout<FelStudy>.stride) == 77)
        for index in [-1, Int.max, Population.limit / Population.accountsPerPage] {
            for tag in ["CITZ", "PHIS"] {
                #expect(throws: Violation.self) {
                    try people.load(Archive.Part(tag, index: index, payload: Data(count: 128)))
                }
            }
        }
        #expect(people.isEmpty)
    }

    @Test func badResidentAndCensusPagesFailBeforePublication() throws {
        let n = Population.wirePerPage
        var count = Census()
        count.serial = n
        count.arrivals = n
        let reader = WorldFile.Reader()
        try reader.accept(.init("POPS", payload: try PropertyListEncoder().encode(count)))
        // A valid resident in a too-short page must be rejected by the
        // manifest. A zero-filled row would already fail the native ID guard.
        var singleton = Census()
        let partial = withUnsafeBytes(of: singleton.newPerson(7)) { Archive.Part("CITZ", payload: Data($0)) }
        #expect(throws: Violation.self) { try reader.accept(partial) }
        for invalid in [-1, Population.limit + 1] {
            var bad = count
            bad.arrivals = max(0, invalid)
            bad.departures = max(0, -invalid)
            let payload = try PropertyListEncoder().encode(bad)
            #expect(throws: Violation.self) { try WorldFile.Reader().accept(.init("POPS", payload: payload)) }
        }
        var people = Population()
        var generator = Census()
        var roster = (0..<300).map { _ in generator.newPerson(7) }
        roster[299][0] = roster[0][0]
        let duplicate = roster.withUnsafeBytes { Archive.Part("CITZ", payload: Data($0)) }
        #expect(throws: Violation.self) { try people.load(duplicate) }
        #expect(people.isEmpty && people.find(1) == nil)
        roster[299][0] = Int32.max - 1
        let sparse = roster.withUnsafeBytes { Data([0]) + Data($0) }
        try people.load(.init("CITZ", payload: sparse.dropFirst()))
        #expect(people.count == 300)
        #expect(people.find(1) == 0 && people.find(Int(Int32.max) - 1) == 299)
        #expect(people.encode(0) == sparse.dropFirst())
        #expect(people.audit(serial: Int(Int32.max) - 1))
        #expect(!people.audit(serial: 300))
        #expect(throws: Violation.self) { try people.load(.init("OTHER", payload: Data(count: 32))) }
        #expect(throws: Violation.self) { try people.loadStudies(.init("STUD", index: Int.max, payload: Data(count: 8))) }
    }

    @Test func fastPlaybackBuildsLeadOnlyWhenNeeded() {
        let state = City(land: flatLab(), plan: Plan())
        var queue = FrameSchedule()
        let n = 10_000_000
        for speed: Float in [5, 10] {
            let span = 24 * PlaybackClock.batchSize(speed)
            let rate = queue.presentationSpeed(speed, residents: n, ticksToHour: span)
            #expect(rate > 0 && rate < speed)
            #expect(queue.presentationSpeed(speed, residents: n, ticksToHour: span + 1) == speed)
            #expect(queue.presentationSpeed(speed, residents: 100, ticksToHour: 2) == speed)
        }
        #expect(queue.presentationSpeed(1, residents: n, ticksToHour: 1) == 1)
        for _ in 0..<12 { queue.note(Advance(state: state, waterSteps: 2)) }
        #expect(queue.presentationSpeed(10, residents: n, ticksToHour: 25) == 10)
        queue.beginSettlement(residents: n)
        #expect(queue.presentationSpeed(10, residents: n, ticksToHour: 25) < 1)
        queue.invalidate(1, 1)
        queue.note(Advance(state: state, report: HourResult(), cpu: 2500, waterSteps: 1))
        #expect(queue.presentationSpeed(10, residents: n, ticksToHour: 1) == 10)
    }

    @Test func shortLeadAtABusyHourKeepsOrderedTicksAndResetsOnChanges() {
        var state = City(land: flatLab(), plan: Plan())
        var queue = FrameSchedule()
        let target = 10_000_000
        for steps in [1, 2, 1, 1, 3] { queue.note(Advance(state: state, waterSteps: steps)) }
        queue.beginSettlement(residents: target)
        #expect(queue.presentationSpeed(1, residents: target, ticksToHour: 3000) > 0 && queue.presentationSpeed(1, residents: target, ticksToHour: 3000) < 1)
        #expect(queue.presentationSpeed(0.05, residents: target, ticksToHour: 3000) == 0.05)
        #expect(queue.ready.map(\.waterSteps) == [1, 2, 1, 1, 3])
        queue.note(Advance(state: state, report: HourResult(), cpu: 2450, waterSteps: 1))
        #expect(queue.presentationSpeed(1, residents: target, ticksToHour: 3000) == 1)
        #expect(queue.horizon(state, speed: 1) <= 22)
        state.calendar.within = CityCalendar.units - 28 * state.calendar.rate.rawValue
        let underPressure = queue.horizon(state, speed: 1, underPressure: true)
        let normal = queue.horizon(state, speed: 1)
        #expect(underPressure <= 22 && normal >= underPressure && normal <= 96)
        queue.beginSettlement(residents: target)
        queue.retime(from: 10, to: 1)
        #expect(queue.presentationSpeed(1, residents: target, ticksToHour: 3000) == 1)
        queue.beginSettlement(residents: target)
        queue.invalidate(7, 9)
        #expect(queue.ready.isEmpty && queue.presentationSpeed(5, residents: target, ticksToHour: 3000) == 5)
        queue.beginSettlement(residents: target)
        #expect(queue.presentationSpeed(10, residents: target, ticksToHour: 3000) == 10)
    }
}
