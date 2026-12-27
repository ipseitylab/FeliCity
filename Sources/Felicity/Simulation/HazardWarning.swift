import Foundation
import simd

extension Hazard {
    var detector: Use? {
        switch self {
        case .earthquake, .sinkhole: .quakeStation
        case .tsunami: .offshoreBuoy
        case .tornado, .storm, .deluge: .weatherRadar
        case .meteor: .observatory
        case .wildfire: .forestWatch
        case .structureBlaze: nil
        }
    }
    var sensorRadius: Float {
        switch self {
        case .meteor: 16_000
        case .storm, .deluge, .tornado: 5400
        case .tsunami: 3800
        default: 1250
        }
    }
    var lead: Int {
        switch self {
        case .meteor: 10
        case .tsunami: 6
        case .tornado, .storm, .deluge: 4
        case .earthquake, .sinkhole: 2
        case .wildfire, .structureBlaze: 0
        }
    }
}

extension Emergency {
    var valid: Bool {
        abs(point.x) <= WorldScale.half && abs(point.y) <= WorldScale.half &&
        (1...512).contains(reach) && (0...51_000_000).contains(until) &&
        (0...until).contains(impactHour ?? 0) && (0...1_000_000_000).contains(sensor ?? 0) &&
        [evacuated, rescued, injured ?? 0].allSatisfy { (0...1_000_000_000).contains($0) }
    }

    /// A tornado sweeps a narrow corridor. Wave exposure tapers across a
    /// broad front, while sinkholes concentrate mechanical damage at the rim.
    func exposure(_ q: V2, direction: V2) -> Float {
        let d = (q - point) / reach
        let r = length(d)
        guard r < 1 else { return 0 }
        let side = abs(cross2(d, direction))
        switch event {
        case .tornado: return smooth(1 - side * 3.2) * (1 - r * 0.45)
        case .tsunami: return smooth(1 - side) * (1 - 0.55 * abs(dot(d, direction)))
        case .sinkhole: return smooth(1 - r * 1.35)
        case .meteor: return sqrt(1 - r)
        case .deluge: return smooth(1 - r)
        default: return 1 - r
        }
    }
}

extension Town {
    func detect(_ hazard: Hazard, at point: V2) -> (id: Int, hours: Int)? {
        guard let kind = hazard.detector, hazard.lead > 0 else { return nil }
        var best: (Int, Int)?
        for site in lots where site.kind == kind && site.inService && site.born + 3 <= hour && site.reliability > 0.2 {
            let range = hazard.sensorRadius * (0.8 + Float(site.level) * 0.2)
            let distanceFactor = 1 - distance(site.center, point) / range
            guard distanceFactor > 0 else { continue }
            let strength = min(1, (0.6 + distanceFactor * 0.4) * site.reliability)
            let hours = max(1, Int((strength * Float(hazard.lead)).rounded()))
            if hours > (best?.1 ?? 0) { best = (site.id, hours) }
        }
        return best
    }

    mutating func impact(_ warning: Emergency) {
        var report = warning
        report.impactHour = nil
        let storm = report.event == .storm
        let axis = length_squared(environment.wind) > 0.0001 ? unit(environment.wind) : V2(1, 0)
        var lightning: (index: Int, exposure: Float)?
        var injured = 0
        for i in lots.indices where !lots[i].damaged {
            let l = lots[i]
            let force = report.exposure(l.center, direction: axis)
            guard force > 0 else { continue }
            if storm {
                let attraction = force * Float(l.kind.floors + 1)
                if attraction > (lightning?.exposure ?? 0) { lightning = (i, attraction) }
                continue
            }
            let intensity = force * report.event.impact
            let risk = intensity / (1 + 0.1 * Float(l.level - 1))
            guard force > 0.78 || hashF(hour * 103 + l.id) < risk else { continue }
            lots[i].damaged = true
            if l.road > 0 {
                let hours = 3 + Int(9 * intensity)
                protectFrontage(l,until:hour+hours)
            }
            var service = l.desk
            let exposed = max(0, l.residents - service.sheltered)
            let cases = Int((Float(exposed) * intensity * 0.18).rounded())
            service.patients = min(1_000_000_000, service.patients + cases)
            service.casualties = min(1_000_000_000, service.casualties + cases)
            lots[i].serviceRecord = service
            injured += cases
        }
        if let strike = lightning { structureFire(at: strike.index, heat: 0.56) }
        report.injured = injured
        market.alert = report
    }
}

extension City {
    mutating func triggerHazard(_ kind: Hazard, at point: V2, radius: Float) {
        town.emergency(kind, at: point, radius: radius)
        if let alert = town.market.alert, alert.impactHour == nil, alert.event == kind { affectGround(alert) }
    }

    /// Land.paint updates both the valley and regional pages, including
    /// their shared edges. No page is changed while a warning is pending.
    mutating func affectGround(_ alert: Emergency) {
        let p = alert.point, r = alert.reach
        switch alert.event {
        case .tsunami, .deluge, .storm:
            let metres: Float = alert.event == .tsunami ? 12 : alert.event == .deluge ? 3 : 0.16
            land.paint(.flood, from: p, to: p, radius: r, strength: metres)
        case .meteor:
            land.paint(.lower, from: p, to: p, radius: r, strength: 16)
        case .sinkhole:
            land.paint(.lower, from: p, to: p, radius: r * 0.72, strength: 24)
        case .earthquake:
            let axis = unit(town.environment.wind) * (r * 0.64)
            land.paint(.lower, from: p - axis, to: p + axis, radius: r * 0.21, strength: 1.4)
        default: break
        }
    }

    @discardableResult
    mutating func advanceHazards() -> Bool {
        if let report = town.market.alert {
            guard let due = report.impactHour, due <= town.hour else { return false }
            town.impact(report)
            affectGround(report)
            return true
        }
        guard town.market.naturalHazards == true, !town.lots.isEmpty else { return false }
        let seed = Int(town.environment.climateSeed ?? 0) &+ town.hour &* 49391
        let draw = hashF(seed)
        let kind: Hazard
        if town.environment.state == .thunderstorm, draw < 0.034 {
            kind = town.environment.velocity > 16 ? .tornado : town.environment.damp > 0.83 ? .deluge : .storm
        } else if draw < 0.00019 {
            kind = [Hazard.earthquake, .sinkhole, .meteor, .tsunami][Int(hashF(seed &+ 7) * 4)]
        } else { return false }
        let index = min(town.lots.count - 1, Int(hashF(seed &+ 93) * Float(town.lots.count)))
        let site = town.lots[index]
        if kind == .tsunami && !land.receivingWater(at: site.center) && site.kind != .port { return false }
        triggerHazard(kind, at: site.center, radius: 55 + hashF(seed &+ 113) * 105)
        return town.market.alert?.impactHour == nil
    }
}
