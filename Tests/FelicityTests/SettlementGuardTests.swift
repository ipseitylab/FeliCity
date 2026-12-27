import CivicCore
import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct SettlementGuardTests {
    @Test func rollingBikeCanReturnWhenEveryRegularPlaceIsHeld() throws {
        let pose = ParkPose(point: .zero, forward: [1, 0], slope: 0)
        let strip = PaintedBay(node: 1, stalls: Array(repeating: pose, count: 6),
                               edges: Array(repeating: .zero, count: 7), half: 0.6)
        var pool = CycleService()
        for id in 1...2 {
            try pool.install(HireBay(id: id, road: id, side: 1, zone: 0, anchor: .zero, size: .corner, strip: strip))
        }
        func book(_ key: Int, _ drop: Int) throws {
            let ride = BikeRide(bicycle: key, actor: key, from: key / 32, to: 3 - key / 32,
                                pickup: key % 32, drop: drop)
            let reserved = pool.reserve(ride)
            try #require(reserved)
        }
        try book(32, 4)
        let rolling = pool.depart(32)
        try #require(rolling)
        try book(64, 0)
        try book(65, 3)
        try book(33, 3)
        try #require(pool.valid && pool.bays.allSatisfy { $0.active == $0.capacity })
        var removed = pool
        removed.remove(2)
        #expect(removed.valid && removed.busy == 0)
        pool.cancel(32)
        pool.cancel(32)
        #expect(pool.valid && pool.returns == 1 && pool.bays[1].places[4] == .parked(32))
    }

    @Test func parkingAgainMovesTheOwnerAndDuplicateReceiptsDoNotBillTwice() throws {
        var flow = Traffic()
        var town = Town()
        let path = Journey(points: [[0, 3, 0], [35, 3, 0]], roads: [1], seconds: 5)
        let added = flow.add(path, origin: 1, to: 2, kind: 0, passenger: 11)
        try #require(added)
        var car = try #require(flow.running.first)
        for key in [100, 101, 101] {
            car.driver?.parking = SpaceBooking(key: key, lot: 1, road: 1, position: .zero,
                                               facing: [1, 0], price: 80, garage: 1)
            flow.finishParking(car, town: &town)
            try flow.restoreParkingIndexes()
        }
        #expect(flow.parked.count == 1 && flow.parked[101]?.owner == 11)
        #expect(flow.garages.owners == [11: 101] && flow.garages.charging == [11: 160])
        #expect(flow.denied == 1 && town.roadIncome == 160)
    }

    @Test func sparseTrafficAndTaxiJobsUseTheSameVehicleRange() throws {
        let plan = Plan()
        let graph = StreetGraph(plan, try Network(plan, land: flatLab()))
        var flow = Traffic()
        var town = Town()
        let id = Int(Int32.max) + 19
        flow.nextVehicle = id
        let path = Journey(points: [[0, 3, 0], [35, 3, 0]], roads: [1], seconds: 5)
        let added = flow.add(path, origin: 1, to: 2, kind: 0)
        try #require(added)
        flow.nextVehicle = nil
        flow.simulateStep(0.1, town: &town, net: graph)
        #expect(flow.nextVehicle == id + 1)
        try flow.restoreVehicleIDs()
        func booking(_ job: Int) -> CabBooking {
            CabBooking(job: job, stand: 17, from: 1, to: 2, rider: 47, model: .cirrus,
                       metres: 402, quote: 398, hour: 40, loop: 820)
        }
        #expect(booking(id).valid && booking(Traffic.maxArchiveVehicleID - 1).valid)
        #expect(!booking(Traffic.maxArchiveVehicleID).valid && !booking(0).valid)
    }

    @Test func commuteSamplesMustBePositiveAndCannotComeFromTheFuture() throws {
        var town = Town()
        town.lots = [Lot(id: 1, kind: .apartment, center: [100, 20], tangent: [1, 0],
                         road: 0, index: -1, district: 0, born: 0)]
        town.nextID = 2
        town.hour = 9
        town.lots[0].workTravel = WorkTravel(hour: 9, seconds: 1)
        try town.validate()
        town.lots[0].workTravel = WorkTravel(hour: 10, seconds: 1)
        #expect(throws: Violation("badFile")) { try town.validate() }
        for bad in [UInt32(0), UInt32(Int32.max) + 1, UInt32.max] {
            town.lots[0].workTravel = WorkTravel(hour: 9, seconds: bad)
            #expect(throws: Violation("badFile")) { try town.validate() }
        }
    }

    @Test func importsOnAnIsolatedNetworkDoNotBlockLocalExports() {
        var sites = [FelSupply(), FelSupply()]
        sites[0].external = 100
        sites[0].ordinary = 80
        sites[1].local = 40
        sites[1].exportCap = 30
        var audit = FelServiceAudit()
        let result = fel_utility(nil, 0, &sites, 2, 2, nil, &audit)
        #expect(result == 1 && sites[0].served == 80 && sites[1].exported == 30)
        #expect(audit.injected + audit.imported == audit.consumed + audit.exported + audit.networkLoss)
        sites[0].external = 0
        sites[1].local = 0
        let empty = fel_utility(nil, 0, &sites, 2, 2, nil, &audit)
        #expect(empty == 1 && audit.blocked == 1)
        #expect(sites.allSatisfy { $0.imported == 0 && $0.served == 0 && $0.exported == 0 && $0.sourced == 0 })
    }

    @Test func unpaidTollsCannotErasePaidParkingOrSurviveASecondClose() throws {
        var city = City(land: flatLab(), plan: Plan())
        var ledger = GarageLedger(earned: 50)
        let posted = ledger.bill(99, cents: 80, toll: true)
        #expect(posted)
        let data = try PropertyListEncoder().encode(ledger)
        city.traffic.parkingLedger = try PropertyListDecoder().decode(GarageLedger.self, from: data)
        city.town.roadIncome = 130
        city.postTravelExpenses()
        city.postTravelExpenses()
        #expect(city.town.roadIncome == 50 && city.traffic.garages.earned == 50)
        #expect(city.traffic.garages.charging.isEmpty && city.traffic.garages.tolls == nil)
        let rejected = ledger.bill(99, cents: Int64(Int32.max), toll: false)
        #expect(!rejected && ledger.charging[99] == 80)
    }
}
