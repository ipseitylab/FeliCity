import Foundation
import simd
import Testing
import struct FelicityContracts.Violation
@testable import Felicity

/// Exercise the same site survey, parcel index and edit replay used by the
/// construction tray. Keep the city off the test worker's stack.
private final class LeisureStreet {
    var city: City
    let net: Network
    let streets: StreetGraph

    init(coast: Bool = false) throws {
        let land = try coast ? HarborInspection.coast() :
            Land(bed: Array(repeating: 3, count: Land.count), water: Array(repeating: .zero, count: Land.count))
        var plan = Plan()
        try plan.make(.straight, [[-104,-472],[-104,472]], .preset(.avenue), land)
        net = try Network(plan, land: land)
        streets = StreetGraph(plan, net)
        city = City(land: land, plan: plan, town: Town(sandbox: true))
    }

    func place(_ site: LeisureSite, _ point: V2) throws {
        try city.town.zone(point, as: site.plan.use, in: 0, net: net, streets: streets,
                           land: city.land, edition: .regional, leisureSite: site)
    }

    func proposal(_ site: LeisureSite, _ point: V2) -> BuildingProposal {
        city.town.proposal(point, asset: BuildingAsset(site), district: 0, net: net, streets: streets,
                           land: city.land, parcels: ParcelIndex(city.town.lots))
    }

    func transfer(_ id: Int, _ point: V2) throws -> BuildingProposal {
        try #require(city.town.relocation(id, at: point, land: city.land, net: net,
                                         graph: streets, index: ParcelIndex(city.town.lots)))
    }
}

@Suite(.serialized)
struct LeisureSiteTests {
    private func checkGeometry(_ asset: BuildingAsset) throws {
        let shell = Exterior(BuildingForm(asset))
        #expect(shell.half == asset.footprint*0.5)
        #expect(shell.height.isFinite && shell.height > 0 && !shell.envelope.isEmpty)
        if asset.leisureSite == .skyBeacon {
            // The nominal roof tip excludes the projecting porcelain edge.
            #expect(abs(shell.height - 104) < 0.35)
        }
        var invalid = 0, degenerate = 0, outside = 0
        for tier in [shell.envelope, shell.features, shell.trim] {
            try #require(tier.count.isMultiple(of: 3))
            for v in tier {
                if !v.x.isFinite || !v.y.isFinite || !v.z.isFinite || !v.w.isFinite { invalid += 1 }
                if simd_reduce_max(abs(v.xyz3.plane) - shell.half) > 0.18 { outside += 1 }
            }
            for i in stride(from: 0, to: tier.count, by: 3) {
                let a = tier[i].xyz3, b = tier[i+1].xyz3, c = tier[i+2].xyz3
                let area = length_squared(cross(b-a, c-a))
                if !area.isFinite || area == 0 { degenerate += 1 }
            }
        }
        #expect(invalid == 0, "\(asset.id) nonfinite coordinates or material codes")
        #expect(degenerate == 0, "\(asset.id) invalid triangle area")
        #expect(outside == 0, "\(asset.id) outside the parcel")
    }

    @Test func catalogueIdentitiesAndExteriorMeshes() throws {
        let models = LeisureCollection.allCases.flatMap(\.models)
        let ids = Set(models.map(\.id))
        #expect(ids.count == LeisureSite.allCases.count)
        #expect(ids.isDisjoint(with: (BuildingAsset.all + BuildingAsset.branches).map(\.id)))
        for site in LeisureSite.allCases {
            let asset = BuildingAsset(site)
            #expect(ids.contains(asset.id))
            #expect(BuildingAsset.index[asset.id] == asset)
            let lot = asset.makeLot()
            #expect(lot.asset == asset && lot.appearance == asset)
            #expect(lot.leisureSite == site && lot.footprint == site.plan.size)
            #expect(lot.fixedJobs == site.plan.jobs && lot.operatingCost == site.plan.upkeep)
            try checkGeometry(asset)
        }
        for kind: Use in [.stadium, .park, .artMuseum] {
            for edition in BuildingEdition.allCases {
                try checkGeometry(BuildingAsset(kind, edition))
            }
        }
    }

    @Test func civicLandmarksServeResidentsWithoutSellingVisits() throws {
        for site in LeisureSite.allCases {
            var lot = BuildingAsset(site).makeLot(born: -48)
            lot.quality = 1
            lot.reliability = 1
            let isArena = site == .harbourArena || site == .pearlDome
            #expect(lot.canHostMajorEvent == isArena && lot.isConcertArena == isArena)
            let programmes = EventKind.allCases.filter { $0.seats(lot) > 0 }
            #expect(programmes == (isArena ? [.arenaConcert] : []))
            if site.unique {
                #expect(lot.serviceArea == .park)
                #expect(lot.touristDraw == .zero)
            } else {
                #expect(lot.touristDraw != .zero)
            }
            var town = Town(sandbox: true)
            town.lots = [lot, BuildingAsset(site).makeLot(id: 2)]
            if site.unique {
                #expect(throws: Violation("badFile")) { try town.validateLeisureSites() }
            } else {
                try town.validateLeisureSites()
            }
        }
    }

    @Test func uniqueSitesFollowTheSaveAndTheLotThroughEdits() throws {
        let street = try LeisureStreet()
        let start = V2(-132, -225), next = V2(-132, 20)
        try street.place(.skyBeacon, start)
        let original = try #require(street.city.town.lots.first)
        #expect(street.proposal(.skyBeacon, next).issue == "landmarkLimit")
        #expect(throws: Violation("landmarkLimit")) { try street.place(.skyBeacon, next) }
        #expect(street.city.town.lots.count == 1)
        street.city.town.lots[0].damaged = true
        #expect(street.proposal(.skyBeacon, next).issue == "landmarkLimit")
        street.city.town.lots[0].damaged = false

        let target = try street.transfer(original.id, next)
        try #require(target.valid)
        let movement = try street.city.town.moveSite(target)
        let moved = try #require(street.city.town.lots.first)
        #expect(moved.id == original.id && moved.center != original.center && moved.leisureSite == .skyBeacon)
        let reversed = movement.apply(&street.city, reverse: true)
        #expect(reversed && street.city.town.lots.first?.center == original.center)
        let replayed = movement.apply(&street.city, reverse: false)
        #expect(replayed && street.city.town.lots.first?.center == moved.center)

        let removal = Edit(sites: [moved], after: [], balanceChange: 0)
        let removed = removal.apply(&street.city, reverse: false)
        #expect(removed && street.proposal(.skyBeacon, start).valid)
        let restored = removal.apply(&street.city, reverse: true)
        #expect(restored && street.proposal(.skyBeacon, start).issue == "landmarkLimit")
        let cleared = removal.apply(&street.city, reverse: false)
        try #require(cleared)
        try street.place(.skyBeacon, start)
        let rejected = removal.apply(&street.city, reverse: true)
        #expect(!rejected && street.city.town.lots.count == 1)
        #expect(street.city.town.lots.first?.id != original.id)
        try street.place(.commonwealthSquare, next)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fel")
        defer { try? FileManager.default.removeItem(at: file) }
        try WorldFile.write(street.city, to: file)
        street.city = try WorldFile.read(file)
        #expect(street.city.town.lots.map(\.leisureSite) == [.skyBeacon, .commonwealthSquare])
        #expect(street.proposal(.skyBeacon, [-132,250]).issue == "landmarkLimit")
        street.city.town.lots.append(moved)
        #expect(throws: Violation("badFile")) { try WorldFile.write(street.city, to: file) }
        let separate = try LeisureStreet()
        try separate.place(.skyBeacon, start)
        #expect(separate.city.town.lots.count == 1)
    }

    @Test func coastalSitesNeedDryLandWithWaterBehindTheLot() throws {
        let street = try LeisureStreet(coast: true)
        for (site, z) in [(LeisureSite.waterfrontPavilion, Float(45)), (.yachtClub, -250)] {
            let inland = V2(-132, z), coast = V2(-81, z)
            #expect(street.proposal(site, inland).issue == "venueNeedsCoast")
            #expect(throws: Violation("venueNeedsCoast")) { try street.place(site, inland) }
            try street.place(site, coast)
            let lot = try #require(street.city.town.lots.last)
            let plot = Plot(lot)
            #expect(plot.facesWater(street.city.land))
            #expect(plot.corners.allSatisfy { street.city.land.depth($0) < 0.13 })
            let move = try street.transfer(lot.id, inland)
            #expect(move.issue == "venueNeedsCoast")
        }
        #expect(street.proposal(.thermalBaths, [-132, 230]).valid)
    }

    @Test func floorEditsKeepWindowsAtTheirAuthoredHeight() {
        for type: Use in [.tower, .office, .apartment, .hotel] {
            let model = BuildingAsset(type,.district)
            var lot = model.makeLot()
            lot.edition = nil
            var rules = PropertyRules()
            rules.floors = 26
            lot.customization = rules
            let (form,_,vertical) = lot.adaptedModel(model, 12)
            #expect(form.floors == 26 && vertical == 1)
            #expect(form.modelHeight > 76 && form.modelHeight < 108)
        }
    }

    @Test func landmarksClearTheirActualSculptures() throws {
        let street = try LeisureStreet()
        for site: LeisureSite in [.commonwealthSquare,.ozoneHall,.skyBeacon,.meetingBridge] {
            let lot = BuildingAsset(site).makeLot(born: -12)
            let model = Exterior(BuildingForm(lot, 12))
            let clearance = lot.roof(on: street.city.land) - street.city.land.h(lot.center)
            #expect(clearance >= model.height && clearance <= model.height + 2.01)
        }
    }

    @Test func oldStadiumFootprintsSurviveDecoding() throws {
        for edition in BuildingEdition.allCases {
            let current: V2 = edition.choose([66,46], [122,82], [176,136])
            let compact: V2 = edition.choose([24,22], [34,29], [46,40])
            let fresh = BuildingAsset(.stadium, edition).makeLot()
            let encoder = PropertyListEncoder(), decoder = PropertyListDecoder()
            let placed = try decoder.decode(Lot.self, from: encoder.encode(fresh))
            #expect(placed.fullSizeStadium == true && placed.footprint == current)
            var legacy = fresh
            legacy.fullSizeStadium = nil
            let restored = try decoder.decode(Lot.self, from: encoder.encode(legacy))
            #expect(restored.footprint == compact)
            let appearance = try #require(restored.appearance)
            #expect(appearance.compactStadium && appearance.footprint == compact)
            try checkGeometry(appearance)
        }
    }
}
