import SwiftUI

struct NewsPanel: View {
    @ObservedObject var s: Studio
    @State private var neighborsOnly = false
    @State private var initial = CityBulletins()

    private var board: CityBulletins { s.city.town.bulletins ?? initial }
    private func text(_ key: String) -> String { s.text(key) }

    private func amount(_ post: CityPost) -> String {
        if post.resolved { return text("feedResolved") }
        switch post.topic {
        case .incidentWatch: return post.value > 0 ? "\(post.value) h" : text("response")
        case .supplyPower, .supplyWater: return text("residents") + "  " + post.value.formatted()
        case .fiscalShortfall, .foundingGrant: return HUD(s: s).compactMoney(post.value)
        case .streetNoise, .streetGreen, .newJob, .jobSearch, .schoolAccess: return ""
        default: return post.value.formatted()
        }
    }

    private func entry(_ post: CityPost, priority: Bool) -> some View {
        let color = priority ? StudioPalette.coral : post.resolved ? StudioPalette.meadow : StudioPalette.sky
        let clock = text("dayShort") + " \(post.hour / 24 + 1)  " + String(format: "%02d:00", post.hour % 24)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: post.resolved ? "checkmark.circle.fill" : post.topic.symbol).foregroundStyle(color)
                Text(clock).instrument(11).foregroundStyle(dim)
                Spacer()
                Text(amount(post)).instrument(11.5).foregroundStyle(color)
            }
            Button { s.inspectBulletin(post) } label: {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(text(post.topic.label)).instrument(12.6, weight: .medium)
                        if let event = post.disaster { Text(text(event.rawValue)).foregroundStyle(color) }
                    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: post.point == nil ? "chevron.right" : "scope").foregroundStyle(dim)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(text(post.point == nil ? "municipal" : "feedLocate"))
            if let id = post.resident {
                Button {
                    s.changeManagement(5)
                    s.observe(id)
                } label: {
                    Label(text("resident") + " #\(id)", systemImage: "person.crop.circle")
                        .instrument(11.7).foregroundStyle(StudioPalette.aqua)
                }.buttonStyle(.plain).help(text("openJournal")).disabled(s.city.people.find(id) == nil)
            }
        }.padding(11).recess(11, selected: priority, color: color)
    }

    var body: some View {
        let h = HUD(s: s)
        let stories = board.posts.filter { !neighborsOnly || $0.resident != nil }
        VStack(alignment: .leading, spacing: 9) {
            h.title("feedAlerts", "bell.badge.fill")
            if board.active.isEmpty {
                Label(text("feedQuiet"), systemImage: "checkmark.circle")
                    .instrument(12).foregroundStyle(StudioPalette.meadow)
            }
            ForEach(board.active) { entry($0, priority: true) }
            Divider()
            h.title("feedTimeline", "bubble.left.and.bubble.right.fill")
            h.feature("feedNeighbors", $neighborsOnly)
            if stories.isEmpty {
                Text(text("feedWaiting")).instrument(12).foregroundStyle(dim)
            }
            ForEach(stories.prefix(16)) { entry($0, priority: false) }
            if stories.count > 16 {
                DisclosureGroup(text("feedEarlier")) {
                    ForEach(stories.dropFirst(16)) { entry($0, priority: false) }
                }
            }
        }
        .onAppear {
            if s.city.town.bulletins == nil {
                initial = CityBulletins()
                initial.record(s.city.cityObservations(), hour: s.city.town.hour)
            }
        }
    }
}
