import FelicityContracts
import Foundation
import Testing
@testable import Felicity

/// Opt in with Scripts/check-ten-million.sh. Keep large allocations and the
/// stress city's leases, jobs and utility upgrades out of ordinary new games.
struct TenMillionSaveTests {
    private let target = 10_000_000

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_TEN_MILLION_OUTPUT"] != nil))
    func tenMillionResidentRoundTrip() throws {
        let path = try #require(ProcessInfo.processInfo.environment["FEL_TEN_MILLION_OUTPUT"])
        let url = URL(fileURLWithPath: path).appending(path: "TenMillion.fel")
        try #require(!FileManager.default.fileExists(atPath: url.path))
        // Keep the decoder and its second City off the stack while the
        // generator is building the map on Swift Testing's worker thread.
        try roundTrip(makeCity(), to: url)
        try verifyPlayable(url)
    }

    private func verifyPlayable(_ url: URL) throws {
        let (city, recovered, world) = try WorldFile.recoverForPlay(url)
        #expect(!recovered && city.people.count == target)
        #expect(!world.geometry.clipped && world.geometry.verts.count < Geometry.limit)
    }

    private func roundTrip(_ city: City, to url: URL) throws {
        try WorldFile.write(city, to: url, mode: .dense)
        let copy = try WorldFile.read(url)
        guard copy.people.count == target, copy.people == city.people, copy.census == city.census,
              copy.town.funds == city.town.funds, copy.town.accounts == city.town.accounts,
              copy.town.lots == city.town.lots, copy.plan == city.plan, copy.calendar == city.calendar,
              copy.traffic.running.map(\.position) == city.traffic.running.map(\.position),
              copy.traffic.parked == city.traffic.parked, copy.people.validReservations,
              Endurance.employmentMatches(copy.town) else { throw Violation("tenMillionRoundTrip") }
        print("Ten million residents • \(copy.town.employed) jobs • \(copy.town.lots.count) sites • \(copy.people.accountPages) account pages")
    }

    /// The full 720-hour run and the restarted branch use different file
    /// encodings. Compare the game state, including every worker's employer.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_EMPLOYMENT_DIR"] != nil))
    func employmentReplay() throws {
        let work=try #require(ProcessInfo.processInfo.environment["FEL_EMPLOYMENT_DIR"])
        func load(_ name:String,_ day:Int)throws->City {
            let city=try WorldFile.read(URL(fileURLWithPath:work).appending(path:name+".fel"))
            guard city.town.hour==32+day*24,city.people.count>=target,city.census.net==city.people.count,
                  Endurance.employmentMatches(city.town),city.people.validReservations,
                  city.town.exchange.balance==city.town.exchange.stock(city.town.lots),
                  city.town.exchange.posted?.validArchive==true else{throw Violation("employment accounting \(name)")}
            print("\(name) day \(day) people \(city.people.count) employed \(city.town.employed)")
            return city
        }
        func checkGracePeriod()throws {
            let start=try load("start",0)
            let initial=Dictionary(uniqueKeysWithValues:start.town.lots.filter{$0.trading}.map{($0.id,$0.enterprise?.hiring ?? 1)})
            let day14=try load("fixed.h368",14)
            for lot in day14.town.lots where lot.trading {
                guard let e=lot.enterprise,e.solvent,e.hiring >= (initial[lot.id] ?? 0),
                      let w=e.staffing,w.lossDays<=14,w.overdueHours<=336 else{
                    throw Violation("premature staff reduction at lot \(lot.id)")
                }
            }
        }
        try checkGracePeriod()
        for day in [8,14,15,16,21,28,29,30] {
            let suffix=day==30 ? "":".h\(32+day*24)"
            let a=try load("fixed"+suffix,day),b=try load("resumed"+suffix,day)
            guard a.town.employed==b.town.employed else{throw Violation("employment replay day \(day)")}
            try WorldFile.verifySnapshot(b,against:a)
        }
    }

    private func makeCity() throws -> City {
        var prepared = try CityGenerator.layout(blocks: 42)
        try populate(&prepared)
        return prepared.city
    }

    private func populate(_ prepared: inout CityGenerator.Prepared) throws {
        let graph = prepared.graph
        let homes = prepared.city.town.lots.lazy.filter { $0.standardHomes > 0 }.count
        guard homes > 0 else { throw Violation("noHomes") }
        var index = 0
        for i in prepared.city.town.lots.indices {
            var lot = prepared.city.town.lots[i]
            var rules = lot.customization ?? PropertyRules()
            if lot.standardHomes > 0 {
                // Distribute every remainder. Four ordinary vacancies at each
                // address allow both arrivals and deaths during the first day.
                let occupancy = target / homes + (index < target % homes ? 1 : 0)
                rules.housing = occupancy + 4
                rules.protectedLease = true
                lot.residents = occupancy
                index += 1
            }
            if lot.fixedJobs > 0 && lot.kind.category != 3 {
                rules.jobs = max(1_000, lot.fixedJobs)
            }
            guard rules.valid else { throw Violation("customization") }
            lot.customization = rules
            lot.workers = lot.jobs
            lot.cash = max(lot.cash, Int64(lot.jobs) * 26_000)
            prepared.city.town.lots[i] = lot
        }
        guard prepared.city.town.reconcile() else { throw Violation("treasury") }
        prepared.city.town.seedGrowth()
        prepared.city.census.settlement = nil
        prepared.city.town.schoolReport = nil
        guard prepared.city.reconcilePeople(graph) else { throw Violation("populationDrift") }
        guard prepared.city.people.count == target, prepared.city.census.net == target,
              prepared.city.town.population == target, prepared.city.people.audit(serial: prepared.city.census.serial)
              else { throw Violation("populationDrift") }
        prepared.city.scheduleTraffic(graph, seed: true)
        prepared.city.holdPassengers(since: 0)
        prepared.city.dispatch(graph)
        try connectUtilities(&prepared.city)
    }

    // A normal Northbank network is sized for about 1.2 million. Use
    // metered outside connections and ordinary engineering limits to keep
    // working residents and their peak-hour journeys in this test.
    private func connectUtilities(_ city: inout City) throws {
        var fiscal = city.town.fiscalPolicy ?? FiscalPolicy()
        for kind: Use in [.power, .waterworks, .treatment, .heating] { fiscal.service[kind] = 150 }
        city.town.fiscalPolicy = fiscal
        for i in city.town.lots.indices {
            var site = city.town.lots[i]
            switch site.kind {
            case .power, .waterworks, .treatment, .heating:
                var e = site.engineer
                if site.kind == .power { e.generator = .nuclearPlant; e.transformer = 100_000 }
                e.capacity = 150
                site.level = 5
                site.plant = e
                city.town.lots[i] = site
            default: break
            }
        }
        var gates = city.town.gateways ?? []
        let start = gates.count
        for i in city.plan.roads.indices {
            var road = city.plan.roads[i]
            guard road.section.kind == .street || road.section.kind == .avenue else { continue }
            road.section.ducts = Conduits(high: 250_000, low: 100_000, diameter: 2_400, drain: 2_400, thermal: 80_000, fibre: 2_000)
            city.plan.roads[i] = road
            guard road.section.kind == .avenue, let first = road.path.first, let last = road.path.last else { continue }
            for far in [false, true] where gates.count < start + 36 {
                if gates.contains(where: { $0.mode == .pipeTie && $0.road == road.id && $0.far == far }) { continue }
                let a = far ? last.plane : first.plane, b = far ? first.plane : last.plane
                var gate = OutsideLink(id: (gates.map(\.id).max() ?? 0) + 1, mode: .pipeTie, road: road.id, far: far)
                gate.corridor = [a, RegionalApproach.limit(a, a - b)]
                gate.capacity = 300
                guard gate.valid else { throw Violation("pipeTie") }
                gates.append(gate)
            }
        }
        guard OutsideLink.withinCapacity(gates) else { throw Violation("connections") }
        city.town.gateways = gates
    }
}
