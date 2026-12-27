import SwiftUI

struct CommunityDesk: View {
    @ObservedObject var s: Studio
    @State private var selection: Int?
    private var h: HUD { HUD(s: s) }

    var body: some View {
        let sites = s.city.town.lots.filter { $0.communitySeats > 0 }
        let clubs = s.city.town.market.clubs ?? [:]
        let selected = sites.first { $0.id == selection } ?? sites.first { clubs[$0.id] != nil } ?? sites.first
        h.row("clubRunning", "\(clubs.count) / \(CommunityClub.limit)")
        if let selected {
            Picker(s.text("eventVenue"), selection: Binding(get: { selected.id }, set: { selection = $0 })) {
                ForEach(sites, id: \.id) { site in
                    Text((clubs[site.id] == nil ? "" : "●  ") + s.text(site.appearance?.label ?? site.kind.rawValue) + "  #\(site.id)")
                        .tag(site.id)
                }
            }.labelsHidden()
            HStack {
                ModelArt((selected.appearance ?? BuildingAsset(selected.kind, .regional)).id).frame(width: 90, height: 65)
                Text(s.text(selected.appearance?.label ?? selected.kind.rawValue)).font(.headline)
                Spacer()
                BadgeButton(symbol: "scope", title: s.text("feedLocate")) { s.focusVenue(selected) }
            }.padding(8).recess()
            CommunityEditor(s: s, site: selected)
        } else {
            Text(s.text("clubBuild")).font(.callout).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
            ForEach([BuildingAsset(.basketballCourt), BuildingAsset(.artMuseum, .local)], id: \.id) { model in
                HStack {
                    ModelArt(model.id).frame(width: 86, height: 70)
                    VStack(alignment: .leading) {
                        Text(s.text(model.label)).font(.headline)
                        Text(h.money(model.totalPrice)).instrument(12).foregroundStyle(StudioPalette.amber)
                        h.chip("eventBuild", true) {
                            s.chooseCivic(.site)
                            s.chooseAsset(model)
                            s.library.list = .family
                        }
                    }
                }.padding(8).recess()
            }
        }
    }
}

struct CommunityEditor: View {
    @ObservedObject var s: Studio
    let site: Lot
    private var h: HUD { HUD(s: s) }
    private var town: Town { s.city.town }
    private func save(_ club: CommunityClub?) {
        if s.city.town.setClub(club, at: site.id) {
            s.version += 1
            s.dirty = true
        } else { s.toast("clubUnavailable") }
    }
    private func field<T>(_ key: WritableKeyPath<CommunityClub, T>, _ club: CommunityClub) -> Binding<T> {
        Binding(get: { club[keyPath: key] }, set: { value in
            guard var current = town.market.clubs?[site.id] else { return }
            current[keyPath: key] = value
            save(current)
        })
    }
    private func time(_ hour: Int) -> String {
        s.text("dayShort") + " \(hour / 24 + 1)  " + String(format: "%02d:00", hour % 24)
    }
    private func hint(_ key: String) -> some View {
        Text(s.text(key)).font(.caption).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        let club = town.market.clubs?[site.id]
        let locked = club?.session?.state.active == true
        VStack(alignment: .leading, spacing: 9) {
            h.title(site.communityActivity, site.outdoorSession ? "figure.run" : "ticket")
            h.row("clubSeats", "\(site.communitySeats)  ·  2 h")
            h.check("clubEnable", club != nil) { enabled in save(enabled ? CommunityClub() : nil) }
                .disabled(locked || s.busy)
            if let club {
                let next = club.nextStart(after: town.hour)
                let request = club.request(site, start: next, town: town)
                VStack(alignment: .leading, spacing: 8) {
                    h.feature("clubWeekends", field(\.weekends, club))
                    h.intSlider("eventTime", field(\.time, club), 10...20, 1, ":00")
                    h.intSlider("tickets", field(\.price, club), 0...40, 1, " ₣")
                }.disabled(locked || s.busy)
                if let run = club.session {
                    Divider()
                    h.row(run.state.rawValue, time(run.start), run.state.active ? accent : StudioPalette.sky)
                    if run.invited > 0 || run.state.active || run.state == .clubFinished {
                        h.row("clubEntries", "\(run.attendance) / \(run.invited)")
                        ProgressView(value: Double(run.attendance), total: Double(run.seats)).tint(accent)
                        h.row("eventReceipts", h.money(run.gross))
                    }
                }
                if locked { hint("clubLocked") }
                h.row("clubNext", time(next))
                if request.state == .clubPreempted { hint("clubConflict") }
                else if request.state == .clubClosed { hint("eventOffline") }
                if site.outdoorSession { hint("clubOutdoors") }
            }
            hint("clubGuide")
        }.padding(11).recess()
    }
}
