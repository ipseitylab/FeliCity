import SwiftUI

extension Studio {
    func openEventDesk(_ site: Lot) {
        if site.canHostMajorEvent, let kind = EventKind.allCases.first(where: { $0.seats(site) > 0 }) {
            city.town.market.eventKind = kind
            city.town.market.eventVenue = site.id
            dirty = true
        }
        changeManagement(9)
    }
}

private extension EventKind.Host {
    var suggestedVenues: [BuildingAsset] {
        switch self {
        case .stadium: [BuildingAsset(.stadium, .regional)]
        case .artMuseum: [BuildingAsset(.artMuseum, .regional)]
        case .arenaConcert: [BuildingAsset(.harbourArena), BuildingAsset(.pearlDome)]
        }
    }
}

struct EventDesk: View {
    @ObservedObject var s: Studio
    @State private var confirming: Int?
    @State private var selectedStart: Int?
    @State private var adding = false
    @State private var moving: Int?
    @State private var community = false
    @State private var proposedStart: Int?
    private var h: HUD { HUD(s: s) }
    private var town: Town { s.city.town }
    private var market: Market { town.market }
    private func t(_ key: String) -> String { s.text(key) }

    private func day(_ value: Int) -> String { t("dayShort") + " " + String(value + 1) }
    private func clock(_ hour: Int) -> String { String(format: "%02d:00", hour % 24) }

    private func span(_ start: Int, _ kind: EventKind) -> String {
        let end = start + kind.duration
        let next = end / 24 == start / 24 ? "" : day(end / 24) + " "
        return day(start / 24) + "  " + clock(start) + " – " + next + clock(end)
    }

    private func name(_ site: Lot) -> String {
        t(site.appearance?.label ?? site.industry?.label ?? site.kind.rawValue) + "  #\(site.id)"
    }

    private func change(_ body: (inout Market) -> Void) {
        body(&s.city.town.market)
        s.version += 1
        s.dirty = true
    }

    private func propose(_ hour: Int) {
        let delay = clamp(hour - town.hour, 4, 168)
        proposedStart = town.hour + delay
        change { $0.leadTime = delay }
    }

    private func note(_ key: String, _ color: Color = dim) -> some View {
        Text(t(key)).font(.system(size: 12)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private func programmes(_ kind: EventKind) -> some View {
        VStack(spacing: 9) {
            HStack(spacing: 5) {
                ForEach(EventKind.Host.allCases, id: \.self) { host in
                    h.chip(host.rawValue, kind.host == host) {
                        if kind.host != host {
                            change { market in
                                market.eventKind = EventKind.allCases.first { $0.host == host }
                                market.eventVenue = nil
                            }
                        }
                    }
                }
            }
            if kind != .arenaConcert {
                Picker(t("eventProgramme"), selection: Binding(get: { kind }, set: { choice in
                    change { $0.eventKind = choice }
                })) {
                    ForEach(EventKind.allCases.filter { $0.host == kind.host }, id: \.self) { choice in
                        Text(t(choice.rawValue)).tag(choice)
                    }
                }.labelsHidden().frame(maxWidth: .infinity)
            }
        }
    }

    private func buildOption(_ asset: BuildingAsset, for kind: EventKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ModelArt(asset.id).frame(width: 94, height: 78)
                VStack(alignment: .leading, spacing: 5) {
                    h.caption("eventVenue")
                    Text(t(asset.label)).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if let english=s.englishSubtitle(asset) {Text(english).font(.caption).foregroundStyle(.secondary)}
                    Label(kind.seats(asset.makeLot()).formatted(), systemImage: "person.2.fill")
                        .instrument(12).foregroundStyle(StudioPalette.sky)
                    Text(h.money(asset.totalPrice)).instrument(12).foregroundStyle(StudioPalette.amber)
                }
            }
            h.chip("eventBuild", true) {
                s.chooseCivic(.site)
                s.chooseAsset(asset)
                s.library.list = .family
            }
        }.padding(12).recess()
    }

    private func venue(_ site: Lot, _ capacity: Int, _ kind: EventKind) -> some View {
        let model = site.appearance ?? BuildingAsset(site.kind, .regional)
        return HStack(spacing: 8) {
            ModelArt(model.id, small: true).frame(width: 72, height: 60)
            VStack(alignment: .leading, spacing: 5) {
                Text(name(site)).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Label("\(capacity)  ·  \(kind.duration) h", systemImage: "person.2.fill")
                    .instrument(12).foregroundStyle(StudioPalette.sky)
            }
            Spacer(minLength: 0)
            BadgeButton(symbol: "scope", title: t("feedLocate")) {
                s.focusVenue(site)
            }
        }.padding(9).recess()
    }

    private func startPicker(_ start: Int, _ kind: EventKind) -> some View {
        let first = town.hour + 4, last = town.hour + 168
        let d = start / 24
        return VStack(spacing: 8) {
            HStack {
                Picker(t("eventDay"), selection: Binding(get: { d }, set: { value in
                    propose(value * 24 + start % 24)
                })) {
                    ForEach((first / 24)...(last / 24), id: \.self) { i in Text(day(i)).tag(i) }
                }.labelsHidden()
                Picker(t("eventTime"), selection: Binding(get: { start }, set: { propose($0) })) {
                    ForEach(max(first, d * 24)...min(last, d * 24 + 23), id: \.self) { i in Text(clock(i)).tag(i) }
                }.labelsHidden()
            }
            h.row("eventLead", "\(start - town.hour) h")
            h.row("eventEnd", day((start + kind.duration) / 24) + "  " + clock(start + kind.duration))
        }
    }

    private func transit(_ access: EventAccess) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            h.row("eventTransit", "\(access.inbound)  /  \(access.outbound)",
                  min(access.inbound, access.outbound) == 0 ? StudioPalette.amber : accent)
            if access.inbound == 0 || access.outbound == 0 {
                note("eventTransitTip")
                h.chip("lines", false) { s.changeManagement(1) }
            }
        }
    }

    private func finances(cost: Int64, receipts: Int64, free: Bool) -> some View {
        VStack(spacing: 6) {
            h.row("eventOutlay", h.money(cost))
            if !free {
                h.row("eventReceipts", h.money(receipts))
                h.row("eventNet", h.money(receipts - cost), receipts >= cost ? accent : StudioPalette.amber)
            }
        }
    }

    @ViewBuilder private func booking(_ site: Lot, _ kind: EventKind) -> some View {
        let delay = proposedStart.map { clamp($0 - town.hour, 4, 168) } ?? market.leadTime ?? 5
        let start = town.hour + delay
        let fits = market.accepts(kind, start: start)
        let seats = kind.seats(site)
        let cost = kind.preparation(seats)
        let price = kind.admissionFree ? 0 : market.eventTicket
        let access = EventAccess(town, at: site, start: start, kind: kind)
        let invitations = access.invitations(population: town.population, seats: seats, price: price, start: start)
        let affordable = town.unlimited || town.balance >= cost
        h.title("eventDate", "calendar.badge.clock")
        startPicker(start, kind)
        slotAdvice(start, kind)
        if kind.admissionFree { h.row("tickets", t("eventFree"), accent) }
        else { h.intSlider("tickets", h.municipal(\.market.eventTicket), 10...165, 5, " ₣") }
        VStack(alignment: .leading, spacing: 8) {
            transit(access)
            h.row("eventInvite", invitations.formatted())
            h.row("eventOutlay", h.money(cost))
            if price > 0 && cost > 0 {
                let ticket = Int64(price * 100)
                h.row("eventBreakEven", ((cost + ticket - 1) / ticket).formatted())
            }
            if !affordable { note("funds", StudioPalette.coral) }
        }.padding(11).recess()
        note("eventPolicy")
        h.chip("eventBook", true) {
            if s.city.town.scheduleEvent(kind, after: start - s.city.town.hour, at: site.id) {
                select(start)
                s.version += 1
                s.dirty = true
            } else { s.toast("eventBookingFailed") }
        }.disabled(!affordable || !fits || s.busy)
    }

    @ViewBuilder private func planning(_ kind: EventKind) -> some View {
        let lots = town.lots
        let candidates = lots.indices.filter { kind.seats(lots[$0]) > 0 }
        let chosen = candidates.first { lots[$0].id == market.eventVenue }
        let selected = chosen.map { lots[$0] } ?? town.concertSite(kind) ?? candidates.first.map { lots[$0] }
        programmes(kind)
        if kind == .arenaConcert || selected == nil { note("eventNeed" + kind.rawValue) }
        if let selected {
            if candidates.count > 1 {
                Picker(t("eventVenue"), selection: Binding(get: { selected.id }, set: { id in
                    change { $0.eventVenue = id }
                })) {
                    ForEach(candidates, id: \.self) { i in
                        let site = lots[i]
                        Text(name(site) + "  ·  \(kind.seats(site))").tag(site.id)
                    }
                }.labelsHidden()
            }
            venue(selected, kind.seats(selected), kind)
            if let issue = kind.issue(at: selected, hour: town.hour) {
                note(issue, StudioPalette.amber)
            } else { booking(selected, kind) }
        } else if let host = kind.host {
            ForEach(host.suggestedVenues, id: \.id) { asset in buildOption(asset, for: kind) }
        }
    }

    @ViewBuilder private func upcoming(_ show: TicketOffice, _ start: Int) -> some View {
        let wait = start - town.hour
        let site = town.eventVenue(show)
        let status = site == nil ? "eventInterrupted" : wait > 3 ? "scheduled" : wait > 0 ? "eventArriving" : "eventLive"
        VStack(alignment: .leading, spacing: 9) {
            Label(t(status), systemImage: wait > 0 ? "calendar" : "circle.fill")
                .instrument(11).foregroundStyle(site == nil ? StudioPalette.coral : accent)
            Text(t(show.kind.rawValue)).font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Text(span(start, show.kind)).instrument(13)
            if wait > 0 { h.row("eventLead", "\(wait) h") }
            else { h.row("eventRemaining", "\(max(0, wait + show.kind.duration)) h") }
        }.padding(12).recess(selected: true)
        if let site {
            venue(site, show.capacity, show.kind)
            transit(EventAccess(town, at: site, start: start, kind: show.kind))
        } else { note("eventOffline", StudioPalette.coral) }
        VStack(alignment: .leading, spacing: 7) {
            h.row("tickets", show.price == 0 ? t("eventFree") : h.money(Int64(show.price * 100)))
            h.row("bookedTickets", String(show.reserved.count))
            h.row("audience", "\(show.attendance) / \(show.capacity)", accent)
            ProgressView(value: Double(show.attendance), total: Double(show.capacity)).tint(accent)
            h.row("eventLocalGuest", "\(show.admitted.count)  /  \(show.visitors)")
            Divider()
            finances(cost: show.preparation ?? 0, receipts: show.receipts, free: show.kind.admissionFree)
        }.padding(11).recess()
        if wait > 3 {
            if confirming == start {
                note("eventCancellation", StudioPalette.amber)
                HStack {
                    h.chip("confirmAction", true) {
                        if s.city.town.cancelEvent(start: start) {
                            select(nil)
                            s.version += 1
                            s.dirty = true
                        } else { s.toast("eventBookingFailed") }
                        confirming = nil
                    }.disabled(s.busy)
                    h.chip("cancel", false) { confirming = nil }
                }
            } else {
                HStack {
                    h.chip("eventMove", false) {
                        moving = start
                        proposedStart = start
                    }.disabled(site == nil)
                    h.chip("eventWithdraw", false) { confirming = start }
                }
            }
        } else { note("eventLocked") }
    }

    private func history(_ results: [EventResult]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            h.title("eventArchive", "clock.arrow.circlepath")
            ForEach(results.indices, id: \.self) { i in
                let item = results[i]
                VStack(alignment: .leading, spacing: 6) {
                    h.row(item.kind.rawValue, t(item.outcome.rawValue),
                          item.outcome == .eventComplete ? accent : StudioPalette.amber)
                    Text(span(item.start, item.kind) + "  ·  #\(item.venue)").instrument(11).foregroundStyle(dim)
                    if item.outcome != .eventWithdrawn {
                        h.row("audience", "\(item.attendance) / \(item.capacity)")
                        if let visitors = item.visitors {
                            h.row("eventLocalGuest", "\(item.attendance - visitors)  /  \(visitors)")
                        }
                    }
                    finances(cost: item.preparation, receipts: item.receipts, free: item.kind.admissionFree)
                    if market.programme.count < EventSlot.limit, item.kind.host != nil,
                       town.lots.contains(where: { $0.id == item.venue && item.kind.seats($0) > 0 }) {
                        h.chip("eventRepeat", false) {
                            change {
                                $0.eventKind = item.kind
                                $0.eventVenue = item.venue
                                if item.price > 0 { $0.eventTicket = item.price }
                            }
                            beginBooking(at: item.start % 24)
                        }
                    }
                }.padding(10).recess()
            }
        }
    }

    private func select(_ start: Int?) {
        adding = false
        selectedStart = start
        moving = nil
        confirming = nil
        proposedStart = nil
    }

    private func beginBooking(at preferredHour: Int? = nil) {
        select(nil)
        adding = true
        let first = town.hour + 4
        let kind = market.eventKind ?? .stadiumGame
        let preferred = preferredHour.map { first + ($0 - first % 24 + 24) % 24 }
            ?? max(first, market.programme.last?.freeFrom ?? first)
        proposedStart = market.nextOpening(kind, from: preferred, through: town.hour + 168)
            ?? market.nextOpening(kind, from: first, through: town.hour + 168)
    }

    @ViewBuilder private func slotAdvice(_ start: Int, _ kind: EventKind, replacing old: Int? = nil) -> some View {
        if !market.accepts(kind, start: start, replacing: old) {
            note("eventOverlap", StudioPalette.amber)
            if let alternative = market.nextOpening(kind, from: start, through: town.hour + 168, replacing: old)
                ?? market.nextOpening(kind, from: town.hour + 4, through: town.hour + 168, replacing: old) {
                h.chip("eventNextSlot", false) { propose(alternative) }
            }
        }
        if !(8...21).contains(start % 24) { note("eventLate", StudioPalette.amber) }
        if start / 24 % 7 >= 5 { note("eventWeekend", accent) }
    }

    @ViewBuilder private func reschedule(_ slot: EventSlot) -> some View {
        let show = slot.show
        let start = clamp(proposedStart ?? slot.start, town.hour + 4, town.hour + 168)
        let enabled = start != slot.start && market.accepts(show.kind, start: start, replacing: slot.start)
        h.title("eventMove", "calendar.badge.clock")
        h.row(show.kind.rawValue, "#" + String(show.venue))
        Text(span(slot.start, show.kind)).instrument(12).foregroundStyle(dim)
        note("eventMovePolicy")
        startPicker(start, show.kind)
        slotAdvice(start, show.kind, replacing: slot.start)
        if let site = town.eventVenue(show) {
            let access = EventAccess(town, at: site, start: start, kind: show.kind)
            transit(access)
            h.row("eventInvite", access.invitations(population: town.population, seats: show.capacity,
                                                    price: show.price, start: start).formatted())
        }
        HStack {
            h.chip("confirmAction", true) {
                if s.city.town.moveEvent(start: slot.start, to: start) {
                    select(start)
                    s.version += 1
                    s.dirty = true
                } else { s.toast("eventBookingFailed") }
            }.disabled(!enabled || s.busy || town.eventVenue(show) == nil)
            h.chip("cancel", false) { select(slot.start) }
        }
    }

    @ViewBuilder private var agenda: some View {
        let slots = market.programme
        let current = slots.first { $0.start == selectedStart } ?? slots.first
        if !slots.isEmpty {
            HStack {
                h.row("eventCalendar", "\(slots.count) / \(EventSlot.limit)")
                if adding { h.chip("eventBack", false) { select(nil) } }
                else if moving == nil {
                    h.chip("eventAdd", true) { beginBooking() }.disabled(slots.count >= EventSlot.limit)
                }
            }
        }
        if let current, !adding {
            if slots.count > 1 {
                Picker(t("eventCalendar"), selection: Binding(get: { current.start }, set: { select($0) })) {
                    ForEach(slots, id: \.start) { slot in
                        Text(day(slot.start / 24) + "  " + clock(slot.start) + "  ·  " + t(slot.show.kind.rawValue))
                            .tag(slot.start)
                    }
                }.labelsHidden()
            }
            if current.show.kind == .orbitalLaunch {
                h.row("orbitalLaunch", span(current.start, current.show.kind))
                note("eventLaunchSlot")
            } else if moving == current.start && current.movable(at: town.hour) {
                reschedule(current)
            } else { upcoming(current.show, current.start) }
        } else if let start = market.festival, market.performance == nil {
            h.row("scheduled", day(start / 24) + "  " + clock(start))
        } else {
            let kind = market.eventKind ?? .stadiumGame
            planning(kind.host == nil ? .stadiumGame : kind)
        }
        if let past = market.eventHistory, !past.isEmpty {
            Divider()
            history(past)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Picker(t("eventProgramme"), selection: $community) {
                Text(t("cityEvents")).tag(false)
                Text(t("clubTitle")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if community { CommunityDesk(s: s) } else { agenda }
        }
        .onChange(of: town.hour) {
            if let moving, !market.programme.contains(where: { $0.start == moving && $0.movable(at: town.hour) }) {
                select(nil)
            }
        }
    }
}
