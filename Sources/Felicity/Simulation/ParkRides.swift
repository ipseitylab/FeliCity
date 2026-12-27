import Foundation
import simd
import FelicityContracts

enum ParkRideKind: String, Codable, CaseIterable, Sendable {
    case balloonTrip, parkLookout, teaGarden

    var price: Int { switch self { case .balloonTrip: 25; case .parkLookout: 5; case .teaGarden: 8 } }
    var construction: Int64 {
        switch self { case .balloonTrip: 1_810_000; case .parkLookout: 580_000; case .teaGarden: 420_000 }
    }
    var hourly: Int64 { switch self { case .balloonTrip: 3500; case .parkLookout: 950; case .teaGarden: 1650 } }
    var seats: Int { switch self { case .balloonTrip: 8; case .parkLookout: 24; case .teaGarden: 16 } }
    var radius: Float { switch self { case .balloonTrip: 3.1; case .parkLookout: 2.25; case .teaGarden: 2.6 } }
}

enum ParkStatus: String, Codable, Sendable {
    case ridePaused, rideDark, rideGale, rideIdle, rideRunning
}

/// Normalised arm distance and side are local to the park. Moving or rotating
/// a park preserves the entrance and its connection to the cross-shaped path.
struct ParkRide: Codable, Equatable, Sendable {
    static let limit = 256
    let kind: ParkRideKind
    let northSouth: Bool
    let positive: Bool
    let along: Float
    var price: Int
    var enabled = true
    var valid: Bool { (-1...1).contains(along) && (0...100).contains(price) }

    static func snap(_ kind: ParkRideKind, in site: Lot, at p: V2) -> ParkRide? {
        let plot = Plot(site)
        guard site.kind == .park, site.wing == nil, !site.damaged, plot.contains(p),
              min(plot.half.x, plot.half.y) >= 2 * kind.radius + 2 else { return nil }
        let local = p - site.center
        let x = dot(local, plot.x), z = dot(local, plot.z)
        let ns = abs(x) < abs(z)
        let station = ns ? z : x
        let reach = (ns ? plot.half.y : plot.half.x) - kind.radius - 0.55
        let offset = clamp(abs(station), kind.radius + 1.03, reach)
        return ParkRide(kind: kind, northSouth: ns, positive: (ns ? x : z) >= 0,
                        along: (station < 0 ? -offset : offset) / reach, price: kind.price)
    }

    func anchors(_ site: Lot) -> (entry: V2, pad: V2) {
        let plot = Plot(site)
        let reach = (northSouth ? plot.half.y : plot.half.x) - kind.radius - 0.55
        let entry = plot.center + (northSouth ? plot.z : plot.x) * (along * reach)
        let pad = entry + (northSouth ? plot.x : plot.z) * ((kind.radius + 1.22) * (positive ? 1 : -1))
        return (entry, pad)
    }

    func status(_ site: Lot, hour: Int, weather: Environment) -> ParkStatus {
        guard enabled, site.precinct.recreation, site.acceptsVisitors, site.born + 3 <= hour else { return .ridePaused }
        guard site.precinct.parkHours.contains(hour % 24) else { return .rideDark }
        if kind == .balloonTrip {
            if weather.sun(hour).w < 0.24 { return .rideDark }
            guard weather.velocity < 9, weather.wet < 0.3,
                  weather.state == .sunshine || weather.state == .cloudy else { return .rideGale }
        }
        return .rideRunning
    }
}

struct ParkReceipt: Codable, Equatable, Sendable {
    var site: Int
    var index: Int
    var kind: ParkRideKind
    var state: ParkStatus
    var riders = 0
    var sales: Int64 = 0
    var cost: Int64 = 0
    var valid: Bool {
        (1...1_000_000_000).contains(site) && (0..<Town.lotLimit).contains(index) &&
        (0...kind.seats).contains(riders) && (0...240_000).contains(sales) &&
        (0...10_000).contains(cost) && (state == .rideRunning ? riders > 0 : riders == 0 && sales == 0)
    }
}

extension Market {
    var rideCost: Int64 { rides?.reduce(0) { $0 + $1.cost } ?? 0 }

    /// Distribute the gate count across all gates including unequipped ones.
    /// A ticket to an attraction is an extra purchase by an existing visitor.
    mutating func openRides(_ sites: [Int], lots: [Lot], hour: Int, weather: Environment) -> Int64 {
        guard !sites.isEmpty else { rides = nil; return 0 }
        var reports = [ParkReceipt]()
        var visitorsLeft = visitors
        var spaceLeft = parks?.mapValues(\.capacity) ?? [:]
        var sales: Int64 = 0
        for i in sites.prefix(ParkRide.limit) {
            let l = lots[i], p = l.precinct
            guard let ride = l.parkRide, l.kind == .park else { continue }
            var record = ParkReceipt(site: l.id, index: i, kind: ride.kind, state: ride.status(l, hour: hour, weather: weather))
            record.cost = ride.kind.hourly / 10
            if record.state == .rideRunning {
                let volume = Int(Float(l.level * 45) * l.reliability)
                let available = visitorsLeft[p, default: 0]
                let capacity = max(1, spaceLeft[p, default: 0])
                let guests = min(available, available * volume / capacity)
                visitorsLeft[p] = available - guests
                spaceLeft[p] = max(0, capacity - volume)
                let fraction = clamp(1.12 - 0.50 * Float(ride.price) / Float(ride.kind.price), 0, 1)
                let requested = Int((Float(guests) * fraction).rounded())
                record.riders = min(ride.kind.seats, requested)
                if record.riders == 0 { record.state = .rideIdle }
                record.sales = Int64(record.riders * ride.price * 100)
                record.cost = ride.kind.hourly + Int64(record.riders * (ride.kind == .teaGarden ? 180 : 35))
                sales += record.sales
                prestige[p, default: 0] += record.riders
            }
            reports.append(record)
        }
        rides = reports
        return sales
    }
}

extension Town {
    mutating func installRide(_ kind: ParkRideKind, at point: V2, site i: Int, in p: Precinct) throws {
        guard lots.indices.contains(i), lots[i].precinct == p, p.recreation,
              let ride = ParkRide.snap(kind, in: lots[i], at: point) else { throw Violation("ridePickPark") }
        guard lots[i].parkRide == nil else { throw Violation("rideOccupied") }
        guard lots.lazy.filter({ $0.parkRide != nil }).count < ParkRide.limit else { throw Violation("capacity") }
        try pay(kind.construction)
        lots[i].parkRide = ride
    }
}
