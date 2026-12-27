import Foundation
import FelicityContracts
import simd

extension City {
    // One pair per campus, including empty boards. A complete AIRP page
    // can still be missing records from just one of its two tables.
    var airfieldCounts: [Int] {
        town.estates.flatMap { [$0.flights?.board.count ?? 0, $0.flights?.aircraft.count ?? 0] }
    }

    // Compare logical row counts after reassembly, independent of how a
    // table was paged or compressed. Optional views (CAMR, CELL) and
    // derived indexes are deliberately excluded. Missing keys mean zero.
    var archiveRecordCounts: [String: Int] {
        var rows = [String: Int]()
        rows["JUNC"] = plan.junctionSettings?.count ?? 0
        rows["STUD"] = people.studyPages > 0 ? people.count : 0
        rows["PROP"] = decor.sites.count
        rows["MESH"] = art.count
        rows["VOLS"] = roadFlow.count
        town.countArchiveRecords(into: &rows)
        traffic.countArchiveRecords(into: &rows)
        land.countArchiveRecords(into: &rows)
        return rows.filter { $0.value > 0 }
    }
}

// Take each table's owner by reference. Projecting every optional field
// through City in a single literal makes debug builds reserve a separate
// large temporary for each projection during nested snapshot readback.
private extension Town {
    func countArchiveRecords(into rows: inout [String: Int]) {
        rows["LOTS"] = lots.count
        rows["CCTV"] = watch?.posts.count ?? 0
        rows["TOWN.history"] = history.count
        rows["TOWN.receipts"] = orders?.history.count ?? 0
        rows["CYCL"] = cycling?.bays.count ?? 0
        rows["HIRE"] = cycling?.claims.count ?? 0
        rows["LINE"] = lines.count
        rows["TUBE"] = metro?.tracks.count ?? 0
        rows["METR"] = metro == nil ? 0 : 1
        rows["PORT"] = harbor == nil ? 0 : 1
        rows["CALS"] = calls?.count ?? 0
        rows["ZONE"] = regions.count
        rows["CMPX"] = estates.count
        rows["SHIP"] = harbor?.services.count ?? 0
        rows["WARD"] = coverage?.cells.count ?? 0
        rows["HAUL"] = exchange.incoming.count
        rows["ORDR"] = orders?.active.count ?? 0
        rows["SVCS"] = publicWorks?.operations.count ?? 0
    }
}

private extension Traffic {
    func countArchiveRecords(into rows: inout [String: Int]) {
        rows["BAYS"] = parked.count
        rows["TRIP"] = reservedCount
        rows["FINE"] = penalties?.count ?? 0
        rows["ACTS"] = clocks?.count ?? 0
        rows["FLOW.transfers"] = transfers?.count ?? 0
        rows["FLOW.reports"] = reports?.count ?? 0
        rows["FLOW.handoffs"] = handoffs?.count ?? 0
        rows["FLOW.cargoReceipts"] = cargoReceipts?.count ?? 0
        rows["FLOW.charging"] = parkingLedger?.charging.count ?? 0
        rows["FLOW.tolls"] = parkingLedger?.tolls?.count ?? 0
    }
}

private extension Land {
    func countArchiveRecords(into rows: inout [String: Int]) {
        rows["DAMS"] = devices.count
        rows["SURF"] = region.surface.pages.count
        rows["ELEV"] = region.detail.count
        rows["RLOW"] = outerWater.blocks.count
        rows["MAPD"] = region.datum == nil ? 0 : 1
        rows["DEMR"] = region.datum?.raw.count ?? 0
    }
}

// Validate values before they enter arithmetic, indexing or native simulation.
// Keep these bounds independent of the player's current map and camera.
extension CameraRig {
    var validArchive: Bool {
        visual?.valid != false && camera.valid && marks.count <= 16 &&
        marks.allSatisfy(\.valid) && station >= 0 && station < 1e7 &&
        (2...30).contains(secondsPerView ?? 6) &&
        (viewNames?.count ?? marks.count) == marks.count &&
        (viewNames?.allSatisfy { $0.utf8.count <= 192 && !$0.contains(where: \.isNewline) } ?? true)
    }
}

extension Census {
    var validCounters: Bool {
        guard [serial, arrivals, births, deaths, departures, dates, skilled, sick].allSatisfy({
            (0...Int(Int32.max)).contains($0)
        }) else { return false }
        guard let a = settlement else { return true }
        // Restrict each term before evaluating the signed accounting sum.
        let bound = Int64.max / 16
        return [a.updated, a.unhoused, a.trips, a.deferred, a.placements].allSatisfy {
            (0...Int(Int32.max)).contains($0)
        } && [a.opening, a.closing, a.capital, a.income, a.benefits, a.pensions, a.tax,
              a.leases, a.energy, a.shopping, a.premiums ?? 0].allSatisfy {
            (-bound...bound).contains($0)
        } && (0...bound).contains(a.dividends ?? 0)
          && (0...bound).contains(a.tuition ?? 0) && (0...bound).contains(a.campusAid ?? 0) && a.residual == 0
    }
}

extension Traffic {
    static let maxArchiveVehicleID = 1_000_000_000_000

    var validArchiveClock: Bool {
        validArchiveCounters && validPendingReceipts && abs(time) < 1e10 && abs(simulationTime) < 1e10 &&
        (0...0.1).contains(residual ?? 0) && abs(phase) < 1e10 && abs(average) <= 1e6 &&
        [arrivals, denied, crashes, nextHour].allSatisfy { (0...Int.max / 4).contains($0) } &&
        (1...Self.maxArchiveVehicleID).contains(nextVehicle ?? 1) &&
        clearAfter?.values.allSatisfy { abs($0) < 1e10 } != false
    }

    // Receipts are applied at the next settlement, even when no matching
    // vehicle is still on the road. Check before narrowing to native IDs or
    // indexing by order. A delivery van can carry several distinct orders.
    private var validPendingReceipts: Bool {
        let vehicles = 1..<Self.maxArchiveVehicleID
        guard (handoffs?.count ?? 0) <= DeliveryDesk.limit * 2,
              (reports?.count ?? 0) <= Self.cap, (cargoReceipts?.count ?? 0) <= Self.cap,
              (penalties?.count ?? 0) <= Self.maxBays,
              penalties?.allSatisfy(\.validArchive) != false,
              (transfers?.count ?? 0) <= Population.limit,
              transfers?.allSatisfy({
                  (1...Int(Int32.max)).contains($0.actor) && (0...Int(Int32.max)).contains($0.destination)
                      && ($0.hire ?? 32) >= 32
              }) != false else { return false }
        var jobs = Set<Int>()
        for item in reports ?? [] {
            guard (1...1_000_000_000_000).contains(item.job), jobs.insert(item.job).inserted else { return false }
        }
        var orders = Set<Int>()
        for item in handoffs ?? [] {
            if let stamp=item.deliveredAt {
                guard item.atDoor,stamp>=0,stamp<=simulationTime else{return false}
            }
            guard (1..<2_000_000_000).contains(item.id), vehicles.contains(item.vehicle),
                  orders.insert(item.id).inserted else { return false }
        }
        var shipments = Set<Int>()
        for item in cargoReceipts ?? [] {
            guard (1...Int.max / 16).contains(item.order), vehicles.contains(item.vehicle),
                  shipments.insert(item.order).inserted else { return false }
        }
        return true
    }

    // Both legacy inline parking and today's BAYS pages use this index.
    // A missing derived index can be rebuilt. A conflicting nonempty one
    // would give a resident a different vehicle after a save and reopen.
    mutating func restoreParkingIndexes() throws {
        var owners = [Int: Int]()
        var obstructions = [Int: KerbObstruction]()
        for (key, car) in parked {
            try car.validateArchive(key: key)
            if let owner = car.owner {
                guard owners.updateValue(key, forKey: owner) == nil else { throw Violation("badFile") }
            }
            if car.unmarked == true { obstructions[key] = KerbObstruction(car) }
        }
        if let saved = parkingLedger?.owners, !saved.isEmpty, saved != owners { throw Violation("badFile") }
        if let saved = obstructed, !saved.isEmpty, saved != obstructions { throw Violation("badFile") }
        if !owners.isEmpty {
            if parkingLedger == nil { parkingLedger = GarageLedger() }
            parkingLedger?.owners = owners
        }
        obstructed = obstructions.isEmpty ? nil : obstructions
    }

    // Older saves may have assigned IDs but no next-vehicle counter. Do
    // not reuse a live ID when the first newly spawned trip is admitted.
    mutating func restoreVehicleIDs() throws {
        var seen = Set<Int>()
        seen.reserveCapacity(running.count)
        var largest = 0
        for move in running {
            guard let driver = move.driver else { continue }
            guard seen.insert(driver.id).inserted else { throw Violation("badFile") }
            largest = max(largest, driver.id)
        }
        if let nextVehicle {
            guard nextVehicle > largest else { throw Violation("badFile") }
        } else if largest > 0 { nextVehicle = largest + 1 }
    }
}

extension PenaltyNotice {
    var validArchive: Bool {
        (1...Int(Int32.max)).contains(actor) && (-1..<Town.districtLimit).contains(ward)
    }
}

extension Parking {
    func validateArchive(key: Int) throws {
        guard key != Int.min, Int32(exactly: road) != nil, Int32(exactly: address ?? 0) != nil,
              (1...Int(Int32.max)).contains(owner ?? 1), (0...Int.max / 4).contains(release),
              abs(pose.x) <= WorldScale.half, abs(pose.z) <= WorldScale.half,
              abs(pose.y) < 1000, abs(pose.w) <= 1.01, abs(attitude.x) <= 1.01,
              abs(attitude.z) <= 0.5, abs(attitude.w) <= 0.75,
              (0...16777215).contains(attitude.y) else { throw Violation("badFile") }
        if unmarked == true {
            guard key < 0, (-key >> 24) & 255 == 122, (-key >> 32) == road,
                  owner != nil, abs(length_squared(V2(pose.w, attitude.x)) - 1) < 0.02
            else { throw Violation("badFile") }
        }
    }
}

extension SpaceBooking {
    var validArchive: Bool {
        guard key != Int.min, (0...1_000_000).contains(price), Int32(exactly: road) != nil,
              Int32(exactly: point ?? 0) != nil, Int32(exactly: lot) != nil, Int32(exactly: garage) != nil,
              abs(position.x) <= WorldScale.half, abs(position.z) <= WorldScale.half, abs(position.y) < 1000,
              abs(length_squared(facing) - 1) < 0.02, abs(grade ?? 0) <= 0.5, abs(crossFall ?? 0) <= 0.75
        else { return false }
        return unmarked != true || (key < 0 && (-key >> 24) & 255 == 122 && (-key >> 32) == road)
    }
}

extension Move {
    static func validWaypoint(_ p: V3) -> Bool {
        abs(p.x) < 17000 && abs(p.z) < 17000 && abs(p.y) < 1000
    }

    func validateArchive() throws {
        guard (0..<11).contains(kind), (2...TripPage.limit).contains(route.count),
              alignment.count <= TripPage.limit, alignment.allSatisfy({ Int32(exactly: $0) != nil }),
              Int32(exactly: road) != nil, Int32(exactly: origin) != nil, Int32(exactly: destination) != nil,
              Int32(exactly: line) != nil, stops.count <= route.count, stops.allSatisfy(route.indices.contains),
              (1..<route.count).contains(cursor), (0...1).contains(progress),
              (0...500).contains(rate), (0...500).contains(cruise),
              (0...0xffffff).contains(livery), (0...500_000_000).contains(length),
              (0...500_000_000).contains(distance), abs(wait) < 1e10,
              abs(distanceCarry ?? 0) <= distance.ulp,
              route.allSatisfy(Self.validWaypoint),
              stopMetres?.allSatisfy({ abs($0) <= 500_000_000 }) != false,
              validLoad, highway?.valid(self) != false, operation?.valid(points: route.count) != false
        else { throw Violation("badFile") }
        try guide?.validate(points: route.count)
        guard let driver else { return }
        let valid = driver.read { pointer -> Bool in
            let d = pointer.pointee
            guard (1..<Traffic.maxArchiveVehicleID).contains(d.id),
                  (0...16384).contains(d.leg), (0...16384).contains(d.gate), (0...8192).contains(d.stopIndex),
                  (0...16384).contains(d.through ?? 0), abs(d.stageStop ?? 0) <= 500_000_000,
                  (0...1_000_000_000).contains(d.changes), (0...10_000_000_000).contains(d.feePaid),
                  (0...1_000_000_000).contains(d.detours ?? 0), abs(d.footOffset ?? 0) < 10,
                  d.nextChoice.isFinite, d.nextDetour?.isFinite != false,
                  abs(d.acceleration) < 1e7, abs(d.stopped) < 1e10, abs(d.dwell) < 1e10,
                  abs(d.spawnAt) < 1e10, d.wheelAngle.isFinite,
                  d.previousPosition.map({ abs($0.x) < 1e6 && abs($0.y) < 1e6 && abs($0.z) < 1e6 }) ?? true,
                  d.previousDir.map({ $0.x.isFinite && $0.y.isFinite }) ?? true,
                  (1...Int(Int32.max)).contains(d.passengerID ?? 1),
                  (1...1_000_000_000_000).contains(d.taskID ?? 1),
                  (1...Int.max / 16).contains(d.cargoID ?? 1),
                  (0...1).contains(d.roadHabits?.education ?? 0),
                  d.parking?.validArchive != false, d.weave?.valid != false, d.joint?.valid != false,
                  d.street?.valid != false, d.hire?.valid != false, d.borrowed?.valid(length: length) != false,
                  (0...1).contains(d.gearPause ?? 0),
                  d.steeringAxis.map({ abs(length_squared($0) - 1) < 0.002 }) ?? true
            else { return false }
            if let due = d.dueAt { return (0...5_000_000_000_000).contains(due) && d.passengerID != nil }
            return true
        }
        guard valid else { throw Violation("badFile") }
    }
}
