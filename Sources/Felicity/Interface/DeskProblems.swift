import Foundation

/// A snapshot taken when the overview opens. An old newspaper story can
/// remain in the archive after its underlying problem has been resolved.
struct DeskProblem: Identifiable {
    let id: String
    let hint: String
    let icon: String
    let number: Int64
    var urgent = false
    let destination: CityDestination
    var alternative: CityDestination?
    var secondaryLabel: String?

    static func summary(_ city: borrowing City) -> (problems: [Self], sites: Int, hours: Int?) {
        let town = city.town
        var problems = [Self]()
        let news = city.cityObservations().filter { $0.topic.alert }
        for post in news {
            let hint: String
            switch post.topic {
            case .fireWatch: hint = "deskRiskFire"
            case .incidentWatch: hint = "deskRiskAlert"
            case .collisionWatch: hint = "deskRiskCrash"
            default: continue
            }
            problems.append(Self(id: post.topic.label, hint: hint, icon: post.topic.symbol,
                                 number: post.value, urgent: true, destination: .incident(post.topic),
                                 alternative: .page(7), secondaryLabel: "dispatchOperations"))
        }

        struct Count {
            var first = 0, total: Int64 = 0
            var priority: Float = -1
            mutating func note(_ id: Int, score: Float = 0) {
                if score > priority { first = id; priority = score }
                total += 1
            }
        }
        var electric = Count(), water = Count(), damaged = Count()
        var sites = 0, hours: Int?
        let setbacks = town.setbacks
        for lot in town.lots {
            if setbacks.contains(lot.id) { continue }
            if lot.damaged { damaged.note(lot.id); continue }
            guard lot.inService else { continue }
            let left = lot.born + 3 - town.hour
            if left > 0 {
                sites += 1
                hours = min(hours ?? left, left)
                continue
            }
            guard let supply = lot.delivery else { continue }
            let occupants = sqrt(Float(1 + lot.residents + lot.workers))
            if supply.electric < 0.85 { electric.note(lot.id, score: occupants * (1 - supply.electric)) }
            if supply.water < 0.85 { water.note(lot.id, score: occupants * (1 - supply.water)) }
        }
        if !setbacks.isEmpty {
            problems.append(Self(id: "deskLostHomes", hint: "deskLostHint", icon: "building.2.crop.circle.fill",
                                 number: Int64(setbacks.count), urgent: true, destination: .setback))
        }
        if damaged.total > 0 {
            problems.append(Self(id: "deskDamaged", hint: "deskFixHint", icon: "wrench.and.screwdriver.fill",
                                 number: damaged.total, urgent: true, destination: .site(damaged.first),
                                 alternative: .page(3), secondaryLabel: "response"))
        }
        if electric.total > 0 {
            problems.append(Self(id: "deskPower", hint: "deskPowerHelp", icon: "bolt.fill", number: electric.total,
                                 destination: .site(electric.first), alternative: .layer(.powerGrid), secondaryLabel: "powerGridMap"))
        }
        if water.total > 0 {
            problems.append(Self(id: "deskWater", hint: "deskWaterHelp", icon: "drop.fill", number: water.total,
                                 destination: .site(water.first), alternative: .layer(.waterGrid), secondaryLabel: "waterGridMap"))
        }
        let stopped = town.lines.filter { $0.enabled && !$0.intact }
        if let first = stopped.first {
            problems.append(Self(id: "deskLineDown", hint: "deskLineHelp", icon: "tram.fill", number: Int64(stopped.count),
                                 destination: .line(first.id), alternative: .page(1), secondaryLabel: "lines"))
        }
        for post in news {
            switch post.topic {
            case .medicalQueue, .binsFull:
                let medical = post.topic == .medicalQueue
                problems.append(Self(id: medical ? post.topic.label : "deskGarbage",
                                     hint: medical ? "deskClinicHelp" : "deskGarbageHelp",
                                     icon: post.topic.symbol, number: post.value,
                                     destination: .incident(post.topic), alternative: .page(7), secondaryLabel: "dispatchOperations"))
            case .fiscalShortfall:
                problems.append(Self(id: post.topic.label, hint: "deskDeficitHelp", icon: post.topic.symbol,
                                     number: post.value, destination: .reports, alternative: .page(0), secondaryLabel: "deskBudget"))
            default: break
            }
        }
        return (problems, sites, hours)
    }
}
