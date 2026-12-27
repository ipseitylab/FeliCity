import CivicCore
import SwiftUI

extension Town {
    /// Model the same queue used at settlement, with the edited policy. A
    /// paused preview does not bring students into town or pay any grants.
    func studentHousing(at id: Int, streets: StreetGraph) -> UniversityHousing {
        var rentals = StudentRentals()
        for i in lots.indices where lots[i].kind.category == 0 && lots[i].vacancies > 0 {
            let lot = lots[i]
            var site = FelPlace()
            site.component = Int32(streets.component[lot.road] ?? 0)
            site.rent = lot.leasePrice(landValue: price(at: i).index)
            rentals.include(lot, place: site, hour: hour)
        }
        for campus in estates {
            guard let year = campus.college, year.exchangeEnabled else { continue }
            let offer = UniversityOffer(year, active: members(campus.id).filter { $0.campusOpen(at: hour) })
            let components = Set(offer.classrooms.compactMap { lot -> Int32? in
                guard offer.places(lot) > 0, let group = streets.component[lot.road], group > 0 else { return nil }
                return Int32(group)
            })
            let demand = offer.exchangeDemand(level: year.level, locals: year.enrolled, places: offer.staffedSeats)
            let projection = rentals.house(demand, beds: offer.freeBeds, policy: year.policy, localGrants: year.register.supported,
                                           center: campus.center, components: components)
            if campus.id == id { return projection }
        }
        return UniversityHousing()
    }
}

extension UniversityPanel {
    @ViewBuilder var housing: some View {
        let last = register.housing
        let visitor = s.city.town.studentHousing(at: campus.id, streets: s.built.streets)
        let policy = year.policy
        h.feature("exchangeOption", setting(\.exchangeEnabled))
        if year.exchangeEnabled {
            h.intSlider("uniExchangeLimit", setting(\.policy.exchangeLimit), 0...400, 5, "")
            VStack(alignment: .leading, spacing: 8) {
                h.row("uniExpected", "\(visitor.accepted) / \(visitor.demand)", tone)
                HStack {
                    metric("uniInHall", visitor.dorm.formatted())
                    metric("uniRenting", visitor.rented.formatted())
                    metric("uniSupported", visitor.supported.formatted(), accent)
                }
                if visitor.remaining > 0 {
                    h.row("uniNeedHousing", visitor.remaining.formatted(), StudioPalette.amber)
                }
            }.padding(10).recess(12)
        }
        panel.separator("uniRentSupport", "house.fill")
        h.intSlider("uniGrantCap", setting(\.policy.rentGrant), 0...40, 1, " ₣")
        h.intSlider("uniGrantPlaces", setting(\.policy.grantPlaces), 0...400, 5, "")
        h.row("uniDailyGrant", h.preciseMoney(visitor.dailyCost), accent)
        h.row("uniLocalTransfers", "\(register.supported)   ·   " + h.preciseMoney(register.localGrants))
        h.row("uniGrantBudget", h.compactMoney(Int64(policy.rentGrant * policy.grantPlaces * 100)))
        panel.note("uniRentHelp")
        panel.note("uniLocalGrantHint")
        if visitor.remaining > 0 {
            panel.note("uniRentShort")
            place(.residenceHall)
        }
        panel.separator("uniCurrentHousing", "bed.double.fill")
        h.row("uniHallBeds", offer.beds.formatted())
        if offer.occupiedBeds > 0 { h.row("uniEarlierResidents", offer.occupiedBeds.formatted()) }
        h.row("uniVisitors", "\(year.exchange)")
        h.row("uniInHall", "\(last.dorm)")
        h.row("uniRenting", "\(last.rented)")
        h.row("uniVisitRate", h.preciseMoney(Int64(year.exchange) * AcademicYear.exchangeFee))
        panel.note("uniHallHint")
        if visitor.remaining == 0 { place(.residenceHall) }
    }
}
