import Foundation

// These values are used directly by the HUD, the next settlement and the
// native routing tables. Check the operands before adding, scaling or
// narrowing them. Older cities can have counters above today's UI limits.
extension Town {
    var validArchiveEconomy: Bool {
        // The spending average multiplies by 167, credit by up to 38,
        // and hourly receipts are converted into a daily rate.
        let daily = Int64.max / 256
        let balanceLimit = Int64.max / 8
        guard exchange.validArchive, enforcement?.validArchive != false,
              (0...Population.limit).contains(employed),
              (0...1_000_000).contains(parkingPrice),
              [revenue, expenses, ema, networkUpkeep].allSatisfy({ (0...daily).contains($0) }),
              (0...balanceLimit).contains(granted), (-daily...daily).contains(roadIncome),
              (-balanceLimit...balanceLimit).contains(household) else { return false }
        // The next closing and the industry view sum subsets in different
        // orders. Opposite balances must not hide an overflowing subtotal.
        var capital: Int128 = 0, profits: Int128 = 0
        for lot in lots {
            guard (0...1_000_000_000_000).contains(lot.visitorSales ?? 0),
                  (-1_000_000_000_000...1_000_000_000_000).contains(lot.pendingStockValue ?? 0),
                  lot.settlement?.validArchive != false else { return false }
            capital += abs(Int128(lot.cash))
            profits += abs(Int128(lot.profit))
        }
        guard capital <= balanceLimit, profits <= balanceLimit else { return false }
        if let a = closing {
            guard a.operating?.valid != false, a.assisted?.valid != false,
                  [a.opening, a.closing, a.transfer].allSatisfy({ (-balanceLimit...balanceLimit).contains($0) }),
                  [a.revenue, a.expenses, a.grant].allSatisfy({ (0...balanceLimit).contains($0) }),
                  (0...daily).contains(a.maintenanceSavings ?? 0), a.residual == 0 else { return false }
        }
        if let a = accounts {
            guard [a.households, a.enterprises, a.roads, a.fines, a.services].allSatisfy({
                (-balanceLimit...balanceLimit).contains($0)
            }) else { return false }
        }
        return true
    }

    var validArchiveServices: Bool {
        guard schoolReport?.validArchive != false, cycleReport?.validArchive != false,
              turbinePower?.allSatisfy({
                  (1..<1_000_000_000).contains($0.key) && (0...1e12).contains($0.value)
              }) != false else { return false }
        if let a = publicWorks?.statistics, !a.validArchive { return false }
        if let crashes = accidents {
            guard crashes.count <= 256, Set(crashes.map(\.id)).count == crashes.count,
                  Set(crashes.map(\.corridor)).count == crashes.count else { return false }
        }
        let air = environment
        guard abs(happiness) <= 10, abs(air.wind.x) <= 2, abs(air.wind.y) <= 2,
              [power, load, water, demand, air.heating, air.bandwidth, air.hv, air.lv].allSatisfy({ abs($0) < 1e12 }),
              abs(air.recycled) < 1e15, abs(air.waste) < 1e15,
              air.air.count == 1024, air.air.allSatisfy({ (0...1e9).contains($0) }),
              wear.values.allSatisfy({ (0...1).contains($0) }),
              fieldTraffic?.values.allSatisfy({ (0...Int(Int32.max)).contains($0) }) != false,
              irrigation?.allSatisfy({
                  abs($0.point.x) <= WorldScale.half && abs($0.point.y) <= WorldScale.half &&
                  abs($0.contaminant) <= 1e6 && (-1_000_000_000_000_000...1_000_000_000_000_000).contains($0.amount)
              }) != false else { return false }
        guard let r = reports else { return true }
        let limit = Int64.max / 32
        guard r.bands.count == 5, r.connectivity?.valid != false,
              [r.pumped, r.well, r.infiltration, r.evaporated, r.recycled, r.discharged, r.overflow, r.processed,
               r.starting, r.closing, r.initialSewage, r.endingSewage, r.storageDelta, r.leaks, r.flushed, r.paid,
               r.fees, r.returns, r.runoff ?? 0, r.reclaimed ?? 0].allSatisfy({ (-limit...limit).contains($0) })
        else { return false }
        return r.bands.allSatisfy { b in
            [b.capacity, b.requested, b.used, b.lost, b.imported, b.exported, b.generated].allSatisfy {
                (-limit...limit).contains($0)
            }
        }
    }
}

extension PlaceLedger {
    var validArchive: Bool {
        // Same cap as direct sales. Even at 65,536 sites, a citywide
        // subtotal multiplied by a percentage still fits in Int64.
        let cap: Int64 = 1_000_000_000_000
        return [payroll, consumption, rent, insurance ?? 0].allSatisfy { (0...cap).contains($0) }
            && (-cap...cap).contains(tax)
            && [deaths, skills, earners ?? 0, requests ?? 0, enrolled ?? 0].allSatisfy {
                (0...Population.limit).contains($0)
            } && (0...Int(Int32.max)).contains(patient ?? 0)
    }
}

extension SchoolCensus {
    var validArchive: Bool {
        guard (0...Population.limit).contains(graduates), (0...Population.limit).contains(university),
              (0...Int(Int32.max)).contains(universitySeats) else { return false }
        for i in 0..<4 {
            guard seats[i] >= 0, [bands[i], eligible[i], admitted[i], enrolled[i]].allSatisfy({
                (0...Population.limit).contains(Int($0))
            }) else { return false }
        }
        return adults <= Population.limit
    }
}

extension CycleReport {
    var validArchive: Bool {
        func valid(_ item: CycleCosts) -> Bool {
            let entries = [item.people, item.houses, item.electric, item.bays, item.slots, item.parked,
                           item.outside, item.closed, item.available]
            return entries.allSatisfy { (0...Int(Int32.max)).contains($0) } &&
                [item.fieldCost, item.storageCost, item.operations].allSatisfy {
                    (0...Int64.max / 1024).contains($0)
                }
        }
        return wards.count <= Town.districtLimit && valid(total) && wards.allSatisfy(valid)
    }
}

extension WorksAudit {
    var validArchive: Bool {
        // residual is displayed before the first settlement, even while paused.
        // Validate all six operands before doing any signed arithmetic.
        let bound = Int64.max / 8
        let quantities = [opening, generated, recycled, fuel, disposed, closing, picked, stock, expense, income]
        guard quantities.allSatisfy({ (0...bound).contains($0) }), residual == 0,
              (-bound...bound).contains(capacity), (0...1e16).contains(responseSeconds) else { return false }
        let count = 0...(Int.max / 256)
        let totals = [waiting, active, dispatched, returned, declined, abandoned, sky,
                      protected, letters, arrests, transfers, saved, burials]
        return totals.allSatisfy(count.contains) && answered.values.allSatisfy(count.contains)
            && missing.values.allSatisfy(count.contains) && (0...256).contains(regionalResponses ?? 0)
    }
}

extension Control {
    var validArchive: Bool {
        ((1...500).contains(speed) || speed==PostedLimit.unlimited) && (0...1_000_000).contains(toll) &&
        (1...3600).contains(cycle) && (-86400...86400).contains(phaseOffset) &&
        (directed?.count ?? 0) <= Section.maxParts && directed?.allSatisfy {
            (0..<Section.maxParts).contains($0.key) && (-1...1).contains($0.value)
        } != false
    }
}

extension Traffic {
    var validArchiveCounters: Bool {
        guard parkingLedger?.validArchive != false,
              (0...86_400).contains(preferences.maxWait), (0...65_536).contains(preferences.parkSearch),
              (0...100).contains(preferences.speedBiasShare),
              counts.values.allSatisfy({ (0...Self.cap).contains($0) }),
              roadVolumes?.values.allSatisfy({ (0...Int(Int32.max)).contains($0) }) != false else { return false }
        let limit = Int64.max / 32
        if let c = counters {
            guard (0...1e16).contains(c.seconds), (0...1e19).contains(c.queueMeterSeconds),
                  (-limit...limit).contains(c.paid),
                  [c.redWait, c.priorityWait, c.laneChanges, c.deniedTurns, c.removed, c.recovery, c.boardings,
                   c.alightings, c.passed, c.abandonedTrips].allSatisfy({ (0...Int.max / 4).contains($0) })
            else { return false }
        }
        guard let m = strategic else { return true }
        // The flow solver publishes signed 32-bit counts. The cumulative
        // totals are carried forward between hours in wider registers.
        return [m.requested, m.driving, m.walking, m.cycling, m.transit, m.transfers, m.arrived, m.active,
                m.blocked, m.microscopic, m.cancelled, m.spilled, m.late, m.parked, m.drivers, m.evictions,
                m.searches, m.queued, m.rerouted, m.red, m.policyConflicts ?? 0].allSatisfy {
            (0...Int(Int32.max)).contains($0)
        } && [m.fare, m.tolls, m.parking, m.charged, m.distance, m.duration, m.delay, m.lifetime,
              m.lifetimeCompleted, m.lifetimeBlocked].allSatisfy { (0...limit).contains($0) }
    }
}

extension Commerce {
    var validArchive: Bool {
        // Inventory is a signed sum of the cumulative flows. Leave space
        // for the next clearing pass and for the optional edit adjustment.
        let bound = Int.max / 16
        guard [mined, imported, exported, consumed, loss, shipped, produced, recovered ?? 0]
                .allSatisfy({ (0...bound).contains($0) }),
              (-bound...bound).contains(changes ?? 0),
              (0...DeliveryDesk.limit).contains(inDelivery ?? 0),
              (1...bound).contains(serial ?? 1), incoming.count <= capacity,
              (0...100_000_000_000_000_000).contains(dividendFund ?? 0),
              posted?.validArchive != false else { return false }
        var scheduled = Set<Int>()
        for shipment in incoming {
            guard (0...51_000_000).contains(shipment.created ?? 0) else { return false }
            if let id = shipment.serial {
                guard id > 0, id < (serial ?? 1), scheduled.insert(id).inserted else { return false }
            }
        }
        if let quotes {
            for quote in quotes.values {
                // A shipment holds at most 10,000 units and its invoice
                // is capped at 10^12 cents by the world schema.
                guard (1...100_000_000).contains(quote.price), abs(quote.pressure) <= 1,
                      [quote.offered, quote.wanted, quote.produced, quote.sold, quote.inbound,
                       quote.outbound, quote.shortage].allSatisfy({ (-bound...bound).contains($0) })
                else { return false }
            }
        }
        if let demand {
            guard [demand.current, demand.housing, demand.retail, demand.employment]
                    .allSatisfy({ (0...1).contains($0) }),
                  demand.byUse.values.allSatisfy({ (0...1).contains($0) }) else { return false }
        }
        return true
    }
}

extension BusinessAudit {
    var validArchive: Bool {
        let bound = Int64.max / 8
        let totals = [opening, closing, revenue, cost, tax, equity, industryPayroll, publicPayroll,
                      localSales, domesticPurchases, shoppers, retail, outsideShopping, tolls, duty,
                      exports, imports, freight, deliverySales ?? 0, publicContracts ?? 0, antitrustFine ?? 0,
                      dividends ?? 0]
        let counts = [deliveries, returned, rebooked, interrupted, lines, staff, insolvent, startups]
        return (0...bound).contains(dividends ?? 0) &&
            (0...bound).contains(repairBudget ?? 0) && (0...(repairBudget ?? 0)).contains(repairs ?? 0) &&
            totals.allSatisfy { (-bound...bound).contains($0) } &&
            counts.allSatisfy { (0...Int.max / 8).contains($0) } && residual == 0 &&
            customerResidual == 0 && domesticResidual == 0
    }
}

extension EnforcementJournal {
    var validArchive: Bool {
        // The HUD can add 24 consecutive hourly counters. Histories from
        // earlier district layouts need not have today's district count.
        func valid(_ count: EnforcementCount) -> Bool {
            [count.parking, count.shoulder, count.issued].allSatisfy { (0...Int.max / 32).contains($0) } &&
                (0...Int64.max / 32).contains(count.receipts)
        }
        func validHour(_ hour: EnforcementHour) -> Bool {
            hour.districts.count <= Town.districtLimit && valid(hour.city) && hour.districts.allSatisfy(valid)
        }
        return history.count <= 24 && validHour(current) && history.allSatisfy(validHour)
    }
}

extension GarageLedger {
    var validArchive: Bool {
        let residentIDs = 1...Int(Int32.max)
        return [tickets, missed, returned].allSatisfy { (0...Int.max / 8).contains($0) } &&
            (0...Int64.max / 8).contains(earned) && (0...1e18).contains(searchMeters) &&
            owners.count <= Traffic.maxBays && owners.allSatisfy { residentIDs.contains($0.key) && $0.value != Int.min } &&
            charging.count <= Traffic.maxBays &&
            tolls?.allSatisfy { $0.value > 0 && $0.value <= (charging[$0.key] ?? 0) } != false &&
            charging.allSatisfy { residentIDs.contains($0.key) && (0...Int64(Int32.max)).contains($0.value) }
    }
}
