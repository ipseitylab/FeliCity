import SwiftUI

extension HUD {
    @ViewBuilder func lodgingPanel(_ lot: Lot) -> some View {
        let ledger = lot.lodging ?? HotelLedger()
        title("hotel", "bed.double")
        check("ownRoomRate", ledger.baseRate != nil) { enabled in
            s.modifyLot { site in
                var record = site.lodging ?? HotelLedger()
                record.baseRate = enabled ? town.market.roomPrice : nil
                site.lodging = record
            }
        }
        if let rate = ledger.baseRate {
            numeric("hotelRate", rate, 20...350, step: 5, unit: " ₣") { value in
                s.modifyLot { $0.lodging?.baseRate = value }
            }
        }
        check("yieldPricing", ledger.yieldPricing) { enabled in
            s.modifyLot { site in
                var record = site.lodging ?? HotelLedger()
                record.yieldPricing = enabled
                site.lodging = record
            }
        }
        row("roomQuote", money(Int64(ledger.quote * 100)))
        row("tourists", "\(ledger.occupied) / \(lot.hotelCapacity)", accent)
        row("hotelTurnover", "+\(ledger.arrivals)  /  −\(ledger.checkouts)")
        row("roomInventory", String(lot.stock[.rooms, default: 0]))
        row("bookingReceipts", money(ledger.gross))
        row("sightseeingDraw", percent(ledger.appeal.x))
        row("natureDraw", percent(ledger.appeal.y))
        row("shoppingDraw", percent(ledger.appeal.z))
        row("businessDraw", percent(ledger.appeal.w))
    }

    @ViewBuilder func parkPanel(_ precinct: Precinct) -> some View {
        let market = town.market
        let gates = market.parks?[precinct] ?? ParkAdmission()
        let price = Binding<Int>(get: { s.city.town.market.gatePrice(precinct) }, set: { fee in
            if s.city.town.market.admission == nil { s.city.town.market.admission = [:] }
            s.city.town.market.admission?[precinct] = fee
            s.version += 1
            s.dirty = true
        })
        intSlider("tickets", price, 0...80, 1, " ₣")
        let hours = precinct.parkHours
        row("parkHours", String(format: "%02d:00 – %02d:00", hours.lowerBound, hours.upperBound + 1),
            hours.contains(town.hour % 24) ? accent : StudioPalette.amber)
        row("gateAttractions", "\(gates.gates) / \(gates.attractions)")
        row("parkTours", String(gates.tours))
        row("parkEntries", "\(gates.visitors) / \(gates.capacity)", accent)
        row("bookingReceipts", money(gates.receipts))
        let rides = market.rides?.filter {
            town.lots.indices.contains($0.index) && town.lots[$0.index].id == $0.site &&
            town.lots[$0.index].precinct == precinct
        } ?? []
        if !rides.isEmpty {
            let net = gates.receipts + rides.reduce(Int64.zero) { $0 + $1.sales - $1.cost }
            row("parkNet", money(net), net >= 0 ? accent : StudioPalette.amber)
        }
        if gates.gates == 0 {
            Text(t("parkNeedGate")).font(.caption).foregroundStyle(StudioPalette.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text(t("parkTip")).font(.caption).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
        attractions(precinct)
    }

    @ViewBuilder var programmePanel: some View {
        let market = town.market
        if let show = market.performance, let start = market.festival {
            row(show.kind.rawValue, "#\(show.venue)")
            if start > town.hour { row("eventLead", "\(start - town.hour) h") }
            else { row("audience", "\(show.attendance) / \(show.capacity)", accent) }
        }
        chip("cityEvents", market.performance != nil) { s.changeManagement(9) }
    }
}

extension Studio {
    func installAttraction(_ kind: ParkRideKind, point: V2) {
        var t = city.town
        guard let i = t.lot(at: point, range: 22) else { toast("ridePickPark"); return }
        let before = t.lots[i]
        do {
            try t.installRide(kind, at: point, site: i, in: precinct)
            try commitTown(t, before: [before], after: [t.lots[i]])
            rideTool = nil
            siteID = before.id
        } catch { toast(local(error)) }
    }

    func visitRide(_ id: Int) {
        guard let site = city.town.lots.first(where: { $0.id == id }) else { return }
        let placement = site.parkRide?.anchors(site)
        jumpTo(placement?.pad ?? site.center, range: 49)
        if let report = city.town.market.rides?.first(where: { $0.site == id }),
           let origin = city.balloonPosition(report) {
            viewRig.camera = Camera(focus:origin+[0,9.2,0],yaw:0.55,pitch:0.23,range:43,fov:fov)
        }
        chooseCivic(.inspect)
        siteID = id
    }
}

extension HUD {
    @ViewBuilder func rideEditor(_ site: Lot) -> some View {
        if let ride = site.parkRide {
            title(ride.kind.rawValue, "ticket.fill")
            check("rideOperating",ride.enabled) { enabled in s.modifyLot { $0.parkRide?.enabled = enabled } }
            numeric("rideFare",ride.price,0...100,unit:" ₣") { amount in s.modifyLot { $0.parkRide?.price = amount } }
            if let record = town.market.rides?.first(where: { $0.site == site.id && $0.kind == ride.kind }) {
                row("rideLast",t(record.state.rawValue))
                row("rideTickets","\(record.riders) / \(ride.kind.seats)")
                row("bookingReceipts",money(record.sales))
                row("rideExpense",money(record.cost))
                row("rideResult",money(record.sales-record.cost),record.sales >= record.cost ? accent : .orange)
                if ride.kind == .balloonTrip, s.city.balloonPosition(record) != nil {
                    chip("rideWatch",true) { s.visitRide(site.id) }
                }
            }
            chip("rideRemove",false) { s.modifyLot { $0.parkRide = nil } }
        }
    }

    @ViewBuilder func attractions(_ p: Precinct) -> some View {
        title("parkRides","ticket.fill")
        ForEach(ParkRideKind.allCases,id:\.self) { kind in
            Button { s.rideTool = s.rideTool == kind ? nil : kind } label: {
                HStack {
                    Image(systemName:kind == .balloonTrip ? "balloon.2.fill" : kind == .parkLookout ? "binoculars.fill":"cup.and.saucer.fill")
                    Text(t(kind.rawValue))
                    Spacer()
                    Text(money(kind.construction)).monospacedDigit()
                }.font(.system(size:12,weight:.medium)).padding(8)
            }.buttonStyle(TouchPoint(on:s.rideTool == kind,hue:accent))
        }
        Text(t(s.rideTool == nil ? "rideGuide":"ridePickPark")).font(.caption).foregroundStyle(dim)
            .fixedSize(horizontal:false,vertical:true)
        let rides = town.lots.filter { $0.parkRide != nil && $0.precinct == p }
        ForEach(rides,id:\.id) { lot in
            if let ride = lot.parkRide {
                Button { s.visitRide(lot.id) } label: {
                    HStack {
                        Image(systemName:"scope")
                        Text(t(ride.kind.rawValue)+" #\(lot.id)")
                        Spacer()
                        if let report = town.market.rides?.first(where: { $0.site == lot.id && $0.kind == ride.kind }) {
                            Text(t(report.state.rawValue)).foregroundStyle(report.state == .rideRunning ? accent : dim)
                        }
                    }.font(.system(size:12)).padding(.vertical,6).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
