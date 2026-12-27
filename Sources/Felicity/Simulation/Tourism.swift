import Foundation
import simd

/// Guest nights are prepaid at the rate advertised at booking. Index 0
/// checks out at the next 11:00, index 2 after the third night.
struct HotelLedger: Codable, Equatable, Sendable {
    var baseRate: Int?
    var yieldPricing = false
    var quote = 120
    var appeal = V4.zero
    var departures = SIMD3<Int>(repeating: 0)
    var arrivals = 0
    var checkouts = 0
    var gross: Int64 = 0
    var occupied: Int { departures.x + departures.y + departures.z }
    var valid: Bool {
        (20...350).contains(baseRate ?? 120) && (20...350).contains(quote) &&
        (0..<4).allSatisfy { (0...1).contains(appeal[$0]) } &&
        (0..<3).allSatisfy { (0...640).contains(departures[$0]) } && occupied <= 640 &&
        (0...640).contains(arrivals) && (0...640).contains(checkouts) && (0...67_200_000).contains(gross)
    }

    mutating func open(hour: Int, capacity: Int, cityPrice: Int, demand: Float) {
        checkouts = 0
        arrivals = 0
        gross = 0
        if hour % 24 == 11 {
            checkouts = departures.x
            departures = [departures.y, departures.z, 0]
        }
        let peak = Float(occupied) / Float(max(1, capacity))
        let markup = yieldPricing ? clamp(0.64 + 0.58 * peak + 0.25 * demand, 0.7, 1.55) : 1
        quote = clamp(Int((Float(baseRate ?? cityPrice) * markup).rounded()), 20, 350)
    }

    mutating func book(_ requests: Int, at site: inout Lot, hour: Int) -> Int {
        let beds = min(requests, max(0, site.hotelCapacity - occupied))
        var nights = 0
        let supply = site.stock[.rooms, default: 0]
        for n in 0..<beds {
            let preference = hashF(site.id &* 1777 &+ hour &* 97 &+ n)
            let length = preference < appeal.x * 0.36 ? 3 : preference < 0.32 + appeal.y * 0.28 ? 2 : 1
            let stay = min(length, supply - nights)
            if stay == 0 { break }
            departures[stay - 1] += 1
            arrivals += 1
            nights += stay
        }
        if nights > 0 {
            site.stock[.rooms, default: 0] -= nights
            gross = Int64(nights * quote * 100)
            site.visitorSales = gross - gross / 10
        }
        return nights
    }
}

extension Lot {
    var hotelCapacity: Int { (edition?.choose(36, 80, 128) ?? 80) * level }
    var acceptsVisitors: Bool { inService && road > 0 && reliability > 0.2 && enterprise?.solvent != false }
    var touristDraw: V4 {
        let strength = Float(level) * clamp(quality, 0, 1) * reliability
        if let site=leisureSite {
            if site.unique {return .zero}
            switch site {
            case .thermalBaths, .islandResort: return V4(0.4,1.35,0.3,0) * strength
            case .yachtClub, .waterfrontPavilion: return V4(1.25,0.85,0.25,0) * strength
            case .basketballCourt, .tennisClub: return V4(0.4,0.18,0,0) * strength
            default: return V4(1.2,0,0,0) * strength
            }
        }
        switch kind {
        case .artMuseum, .scienceCentre, .operaHouse, .stadium: return [strength, 0, 0, 0]
        case .leisure: return [0.55 * strength, 0, 0.45 * strength, 0]
        case .park: return [0, strength, 0, 0]
        case .retail, .department, .organic, .mixed: return [0, 0, strength, 0]
        case .office, .corporate, .finance, .airport, .tech, .bank: return [0, 0, 0, strength]
        default: return .zero
        }
    }
}

/// A fixed neighbourhood lookup avoids comparing every hotel to every lot.
/// Each cell contains the summed contributions of open attractions.
private struct AttractionMap {
    private var bins = [SIMD2<Int>: V4]()
    private static func cell(_ p: V2) -> SIMD2<Int> { .init(floor(p / 160)) }

    mutating func include(_ l: Lot) {
        let draw = l.touristDraw
        if draw != .zero { bins[Self.cell(l.center), default: .zero] += draw }
    }

    func around(_ p: V2, climate: Environment) -> V4 {
        var total = V4.zero
        let key = Self.cell(p)
        for y in -3...3 {
            for x in -3...3 {
                let cell = key &+ SIMD2(x, y)
                guard let strength = bins[cell] else { continue }
                let center = V2(cell) * 160 + 80
                total += strength * max(0, 1 - distance(p, center) / 480)
            }
        }
        var score = total / (total + V4(1.5, 1.5, 3, 3))
        score.y *= 1 - clamp(climate.at(p), 0, 1)
        return score
    }
}

extension Precinct {
    var recreation: Bool { self == .gardens || self == .amusement || self == .zoo || self == .reserve }
    var parkHours: ClosedRange<Int> { self == .amusement ? 9...22 : 7...18 }
    var defaultTicket: Int {
        switch self {
        case .gardens: 4
        case .amusement: 28
        case .zoo: 16
        case .reserve: 8
        default: 0
        }
    }
}

struct ParkAdmission: Codable, Equatable, Sendable {
    var gates = 0, attractions = 0, tours = 0, capacity = 0, visitors = 0
    var receipts: Int64 = 0
    var valid: Bool {
        [gates, attractions, tours, capacity, visitors].allSatisfy { (0...100_000_000).contains($0) } &&
        visitors <= capacity && (0...1_000_000_000_000).contains(receipts)
    }
}

extension Market {
    func stars(_ p: Precinct) -> Int { min(5, 1 + prestige[p, default: 0] / 2300) }
    func gatePrice(_ p: Precinct) -> Int { admission?[p] ?? p.defaultTicket }

    private mutating func parksOpen(_ gates: [Precinct: ParkAdmission], hour: Int,
                                    tourists: Int, climate: Environment) -> Int64 {
        var outcomes = gates
        var receipts: Int64 = 0
        var requests = [(Precinct, Int)]()
        var demand = 0
        for key in Precinct.allCases where key.recreation {
            guard let park = gates[key], park.gates > 0 else { continue }
            let price = gatePrice(key)
            let heat = max(0.1, 1 - abs(climate.temperature - 21) * 0.026)
            let weather = heat * (1 - 0.67 * climate.wet)
            let value = Float(stars(key)) * 0.17 + Float(min(7, park.attractions)) * 0.11
            let ceiling = Float(park.capacity + 8 * park.tours)
            let appeal = 0.45 + value - Float(price) / Float(key.defaultTicket + 25)
            let visits = key.parkHours.contains(hour % 24) ? Int(ceiling * weather * max(0, appeal)) : 0
            let requested = min(park.capacity, visits)
            requests.append((key, requested))
            demand += requested
        }
        // Share a limited pool by demand. Rotate the integer remainder so
        // a single visitor isn't always assigned to the same precinct.
        var remaining = min(tourists, demand)
        for index in requests.indices {
            let (key, requested) = requests[(index + hour) % requests.count]
            guard var park = gates[key] else { continue }
            let n = requested * remaining / max(1, demand)
            demand -= requested
            remaining -= n
            park.visitors = n
            park.receipts = Int64(n * gatePrice(key) * 100)
            receipts += park.receipts
            outcomes[key] = park
            visitors[key] = n
            prestige[key, default: 0] += n
        }
        parks = outcomes
        return receipts
    }

    mutating func update(_ lots: inout [Lot], _ hour: Int, _ population: Int, _ approval: Float,
                         climate: Environment, links: [OutsideLink]?, lines: [Line],
                         roomNights: inout Int) -> Int64 {
        var sales = [Float](repeating: 0, count: 5)
        var map = AttractionMap()
        var hotels = [Int](), students = 0, rides = [Int](), dayTrips = 0
        var gates = [Precinct: ParkAdmission]()
        var excursionStops = Set<SIMD2<Int>>()
        for line in lines where line.operating(hour) && (line.mode == .walking || line.mode == .coach) {
            for stop in line.servedStops { excursionStops.insert(.init(floor(stop / 96))) }
        }
        visitors.removeAll(keepingCapacity: true)
        for i in lots.indices {
            let l = lots[i], p = l.precinct
            if l.kind == .hotel || l.lodging != nil { hotels.append(i) }
            if l.parkRide != nil { rides.append(i) }
            guard l.acceptsVisitors, l.born + 3 <= hour else { continue }
            let effect = Float(l.level) * clamp(l.quality, 0, 1)
            if l.leisureSite?.unique == true {continue}
            map.include(l)
            if let site=l.leisureSite {
                let draw = site.collection == .holidayCoast ? 18 : 8
                dayTrips += Int(Float(draw) * effect * l.reliability)
            }
            if p.recreation {
                if l.kind == .park {
                    gates[p, default: .init()].gates += 1
                    if let ride = l.parkRide, ride.status(l, hour: hour, weather: climate) == .rideRunning {
                        gates[p]?.attractions += 1
                    }
                    gates[p]?.capacity += Int(Float(l.level * 45) * l.reliability)
                    if excursionStops.contains(.init(floor(l.center / 96))) { gates[p]?.tours += 1 }
                } else if l.kind == .leisure || l.kind == .artMuseum || l.kind == .scienceCentre {
                    gates[p, default: .init()].attractions += 1
                }
            } else if p.resource != nil {
                if l.kind == .works && l.product == p.resource {
                    prestige[p, default: 0] += clamp(l.enterprise?.manufactured ?? 0, 0, 10_000)
                }
            } else if p != .unassigned {
                let v = Int(effect * 10)
                prestige[p, default: 0] += v
                visitors[p, default: 0] += v
                if l.wing == nil && (p == .tradeSchool || p == .artsCollege || p == .campus) { students += v * 2 }
            }
            // Managed campuses credit completed publications in UniversitySession.
            if l.kind == .university && l.wing == nil { students += l.workers * 8 }
            let k = l.kind == .finance || l.kind == .bank ? 3 : l.kind == .hotel || l.kind == .leisure ? 4 : min(2, l.kind.category)
            sales[k] += Float(l.residents + l.workers) * effect
        }
        research += students / 24
        let summer = climate.climatology.summer(Float((hour / 24) % 365))
        let weekend = (hour / 24) % 7 > 4
        let season = (0.66 + 0.54 * summer) * (weekend ? 1.16 : 1) * (1 - 0.22 * climate.wet)
        let connections = links?.reduce(0) { sum, link in
            switch link.mode {
            case .highwayGate, .passengerRail, .airCorridor, .seaLane: sum + (link.inbound ? link.limit : 0)
            default: sum
            }
        } ?? population / 55
        let attraction = dayTrips + visitors.values.reduce(0, +) + population / 130 + gates.values.reduce(0) { $0 + $1.capacity / 2 }
        let outsiders = min(connections, Int(Float(attraction) * season))
        var revenue: Int64 = 0
        guests = 0
        var requests = [Int](), total = 0
        for i in hotels {
            let l = lots[i]
            let open = l.kind == .hotel && l.product == .rooms && l.acceptsVisitors &&
                       l.born + 3 <= hour && l.trading && l.workers > 0
            var ledger = l.lodging ?? HotelLedger()
            ledger.appeal = map.around(l.center, climate: climate)
            ledger.open(hour: hour, capacity: l.hotelCapacity, cityPrice: roomPrice, demand: season)
            let weights = weekend ? V4(0.37, 0.32, 0.24, 0.07) : V4(0.22, 0.16, 0.20, 0.42)
            let pull = 0.12 + dot(ledger.appeal, weights) + (l.precinct == .resort ? 0.13 : 0)
            let price = max(0, 1.85 - Float(ledger.quote) / (110 + 26 * Float(l.level) + 66 * pull))
            let rooms = max(0, l.hotelCapacity - ledger.occupied)
            let demand = Int(Float(rooms) * pull * price * season * l.reliability * 0.38)
            let count = open ? min(demand, rooms, l.stock[.rooms, default: 0]) : 0
            requests.append(count)
            total += count
            lots[i].lodging = ledger
        }
        var remaining = (13...22).contains(hour % 24) ? min(outsiders / 10, total) : 0
        for (k, i) in hotels.enumerated() {
            var ledger = lots[i].lodging!
            let allocation = requests[k] * remaining / max(1, total)
            total -= requests[k]
            roomNights += ledger.book(allocation, at: &lots[i], hour: hour)
            guests += ledger.occupied
            remaining -= ledger.arrivals
            lots[i].lodging = ledger
            revenue += ledger.gross / 10
        }
        revenue += parksOpen(gates, hour: hour, tourists: outsiders + guests, climate: climate)
        revenue += openRides(rides, lots: lots, hour: hour, weather: climate)
        if let start = festival, hour >= start {
            if hour == start, var show = performance, show.visitorGateClosed != true, show.visitors == 0 {
                let ratio = max(0, 180 - show.price)
                let foreign = min(show.capacity - show.reserved.count - show.attendance, (outsiders + guests) * ratio / 360)
                show.visitors = foreign
                show.visitorGateClosed = true
                let receipts = Int64(foreign * show.price * 100)
                show.receipts += receipts
                revenue += receipts
                performance = show
            }
            attendance = performance?.attendance ?? 0
            if hour >= start + (performance?.kind.duration ?? 5) {
                finishEvent(.eventComplete)
            }
        } else { attendance = 0 }
        sales[4] += Float(guests + attendance)
        for i in prices.indices {
            let growth = log(1 + sales[i]) * 0.063 + approval * 0.34
            let price = Double(5350 + growth * 9200 + hashF(i * 173 + hour) * 400)
            prices[i] = max(100, Int64(Double(prices[i]) * 0.94 + price * 0.06))
        }
        income = revenue
        return revenue
    }
}
