// Independent reader for the unedited Release fixtures produced by check-week.sh.
// Do not import the game's settlement types or recalculate with game functions.
import Foundation
import FelicityContracts

struct Rates: Decodable { let rate: Int }
struct Meta: Decodable {
    let calendar: Rates
    let requiredPages: [String: Int]?
}
struct Book: Decodable {
    struct Premium: Decodable {
        let insured, independent, officials: Int
        let resident, employer, government, civil: Int
    }
    let premium: Premium
    let cases, billed, patients, insurance, treasury, charity: Int
}
struct Ledger: Decodable {
    struct Hour: Decodable { let hour: Int, all: Book, districts: [Int: Book] }
    let recent: [Hour]
    let receipts, outlays: Int
}
struct Justice: Decodable { let filed, decided, mediated, withdrawn: Int }
struct Tickets: Decodable {
    struct Total: Decodable { let parking, shoulder, issued, receipts: Int }
    struct Hour: Decodable { let city: Total }
    let history: [Hour]
}
struct Accounts: Decodable { let fines: Int }
struct Bay: Decodable {
    enum Space: Decodable { case free, parked(Int), departure(Int), arrival(Int) }
    let id: Int
    let places: [Space]
}
struct Ride: Decodable { let rolling: Bool, bicycle: Int }
struct Inventory: Decodable {
    struct Total: Decodable { let available, parked, outside: Int }
    let total: Total
}
struct Pool: Decodable { let rides, misplaced, tidied: Int }
struct Site: Decodable {
    struct Roll: Decodable { let enrolled: Int? }
    let kind: String
    let road, workers: Int
    let settlement: Roll?
}
struct Town: Decodable {
    let hour, population: Int
    let healthFund: Ledger
    let governance: Justice
    let enforcement: Tickets?
    let accounts: Accounts?
    let cycling: Pool?
    let cycleReport: Inventory?
}

func require(_ ok: Bool, _ detail: String) throws {
    guard ok else { throw Violation(detail) }
}

func checkMoney(_ fund: Ledger) throws {
    let all = fund.recent.map(\.all)
    try require(!all.isEmpty && all.count <= 24, "Missing hourly medical journal")
    for item in fund.recent {
        let a = item.all
        let byWard = item.districts.values
        for field in [\Book.cases, \.billed, \.patients, \.insurance, \.treasury, \.charity,
                      \.premium.insured, \.premium.independent, \.premium.officials, \.premium.resident,
                      \.premium.employer, \.premium.government, \.premium.civil] {
            try require(a[keyPath: field] == byWard.reduce(0){ $0 + $1[keyPath: field] },
                        "Districts do not add up in hour \(item.hour)")
        }
        for b in byWard {
            let p = b.premium, employees = p.insured - p.independent - p.officials
            try require(employees >= 0 && min(p.independent, p.officials) >= 0 &&
                        p.resident == 19*p.independent + 28*(employees + p.officials) &&
                        p.employer == 32*employees && p.government == 40*p.insured && p.civil == 32*p.officials,
                        "Default premium split failed in hour \(item.hour)")
            try require(b.billed == b.patients + b.insurance + b.treasury + b.charity,
                        "Claim imbalance in hour \(item.hour)")
        }
    }
    func total(_ field: KeyPath<Book, Int>) -> Int {
        all.reduce(0){ $0 + $1[keyPath: field] }
    }
    let official = total(\.premium.officials), individual = total(\.premium.independent)
    let staff = total(\.premium.insured) - individual - official
    print("Covered settlements • \(individual) individual, \(staff) employee, \(official) civil service")
    print("Health • \(all.count) hours, claims \(total(\.cases)), patient \(total(\.patients)), fund \(total(\.insurance)), treasury \(total(\.treasury)), relief \(total(\.charity)), billed \(total(\.billed)), drift 0 cents")
    print("Collected • residents \(total(\.premium.resident)) employers \(total(\.premium.employer)) base \(total(\.premium.government)) civil \(total(\.premium.civil)) • all-time fund in \(fund.receipts) out \(fund.outlays) cents")
}

func checkBikes(_ bays: [Bay], _ trips: [Ride], _ town: Town) throws {
    guard let stock = town.cycleReport?.total, let pool = town.cycling else {
        try require(bays.isEmpty && trips.isEmpty, "Missing street inventory")
        return
    }
    var parked = Set<Int>(), held = Set<Int>(), incoming = Set<Int>(), issued = Set<Int>()
    var stray = 0
    for bay in bays {
        let painted = bay.places.count - 2
        let quota = (painted * 3 + 4) / 5
        for id in 0..<quota { issued.insert(bay.id * 32 + id) }
        for (i, space) in bay.places.enumerated() {
            switch space {
            case .free: continue
            case .arrival(let id):
                try require(incoming.insert(id).inserted, "Duplicate drop-off")
                continue
            case .departure(let id):
                held.insert(id)
                try require(parked.insert(id).inserted, "Duplicate pickup")
            case .parked(let id):
                try require(parked.insert(id).inserted, "Duplicate bicycle")
            }
            if i >= painted { stray += 1 }
        }
    }
    let rolling = Set(trips.filter(\.rolling).map(\.bicycle))
    try require(parked.isDisjoint(with: rolling) && parked.union(rolling) == issued &&
                incoming == Set(trips.map(\.bicycle)) && held.union(rolling) == incoming &&
                incoming.count == trips.count && stock.parked == parked.count &&
                stock.outside == stray && stock.available == parked.count - held.count, "Bicycle conservation")
    print("Bays \(bays.count) • fleet \(issued.count) • rides \(pool.rides) • misplaced \(pool.misplaced) • tidied \(pool.tidied) • parked \(stock.parked) • available \(stock.available) • outside \(stray) • rolling \(rolling.count) of \(trips.count)")
}

func audit(_ url: URL) throws {
    var town: Town?, meta: Meta?, sites = [Site](), bays = [Bay](), trips = [Ride]()
    let decoder = PropertyListDecoder()
    var townPages = PagedProperty.Reader()
    let header = try Archive.scan(url){ block in
        switch block.tag {
        case "TOWN":
            if let bytes = try townPages.accept(block, declared: meta?.requiredPages?["TOWN"]) {
                town = try decoder.decode(Town.self, from: bytes)
            }
        case "META": meta = try decoder.decode(Meta.self, from: block.payload)
        case "LOTS": sites += try decoder.decode([Site].self, from: block.payload)
        case "CYCL": bays += try decoder.decode([Bay].self, from: block.payload)
        case "HIRE": trips += try decoder.decode([Ride].self, from: block.payload)
        default: break
        }
    }
    guard let t = town, meta?.calendar.rate == 30, !sites.isEmpty else { throw Violation("Not a default clock fixture") }
    print("\(url.lastPathComponent) • tick \(header.tick) • hour \(t.hour) • people \(t.population) • lots \(sites.count)")
    if !bays.isEmpty || !trips.isEmpty { try checkBikes(bays, trips, t) }
    if !bays.isEmpty {
        for kind in ["kindergarten","school","middleSchool","seniorHigh","courthouse","legalAid","civicHall"] {
            guard let site = sites.first(where: { $0.kind == kind }), site.road > 0, site.workers > 0 else {
                throw Violation("Southbank is missing active \(kind)")
            }
            let enrolled = site.settlement?.enrolled ?? 0
            if !["courthouse","legalAid","civicHall"].contains(kind) {
                try require(enrolled > 0, "No pupils at \(kind)")
            }
            print("\(kind) road \(site.road) staff \(site.workers) students \(enrolled)")
        }
    }
    try checkMoney(t.healthFund)
    let j = t.governance, pending = j.filed - j.mediated - j.decided - j.withdrawn
    try require(pending >= 0, "Invalid pending civil case count")
    print("Civil filings \(j.filed) mediation \(j.mediated) rulings \(j.decided) pending \(pending) thousandths")
    let history = t.enforcement?.history.map(\.city) ?? []
    try require((history.last?.receipts ?? 0) * 24 == t.accounts?.fines, "Fine receipts differ from last settlement")
    print("Traffic • \(history.count) hours, parking \(history.reduce(0){$0+$1.parking}), shoulder \(history.reduce(0){$0+$1.shoulder}), notices \(history.reduce(0){$0+$1.issued}), receipts \(history.reduce(0){$0+$1.receipts}) cents")
}

do {
    try require(CommandLine.arguments.count > 1, "Supply generated Release fixture paths")
    for path in CommandLine.arguments.dropFirst() { try audit(URL(fileURLWithPath: path)) }
} catch {
    FileHandle.standardError.write(Data("Failed week audit: \(error)\n".utf8))
    exit(1)
}
