import SwiftUI

struct CityOverview: View {
    @ObservedObject var s: Studio
    @ObservedObject var desk: CityDesk
    let size: CGSize
    @FocusState private var searching: Bool
    private var tint: Color { StudioPalette.aqua }
    private func t(_ key: String) -> String { s.text(key) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.54).ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { s.back() }
            VStack(spacing: 0) {
                heading.padding(.horizontal, 21).padding(.vertical, 18)
                navigation.padding(.horizontal, 20).padding(.bottom, 13)
                Divider()
                Group {
                    if desk.listing {
                        DirectoryList(s: s, desk: desk)
                    } else {
                        switch desk.tab {
                        case .today: DeskToday(s: s, desk: desk)
                        case .development: DevelopmentView(s: s, desk: desk)
                        case .trends: LedgerView(s: s, desk: desk)
                        case .directory: EmptyView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                Divider()
                footer.padding(.horizontal, 22).frame(height: 39)
            }
            .frame(width: min(980, size.width - 72), height: min(708, size.height - 66))
            .background(StudioPalette.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 24))
            .cockpit(24, color: tint)
            .shadow(color: .black.opacity(0.32), radius: 30, y: 14)
            .disabled(desk.pending != nil)
            .accessibilityHidden(desk.pending != nil)
            if let target = desk.pending { confirmSwitch(target) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { searching = true }
    }

    private var heading: some View {
        HStack(spacing: 15) {
            Image(systemName: "building.2.fill").font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint).frame(width: 41, height: 41)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 3) {
                Text(t("cityDesk")).instrument(19, weight: .bold)
                Text(s.mapName).instrument(12, weight: .medium).foregroundStyle(dim)
            }.frame(width: 158, alignment: .leading)
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(searching ? tint : dim)
                TextField(t("deskSearch"), text: Binding(get: { desk.query }, set: { desk.search($0, in: s) }))
                    .textFieldStyle(.plain).font(.system(size: 14, weight: .medium))
                    .focused($searching)
                if !desk.query.isEmpty {
                    Button { desk.search("", in: s); searching = true } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(dim)
                    }.buttonStyle(.plain).help(t("deskReset")).accessibilityLabel(t("deskReset"))
                } else {
                    Text("⌘ K").instrument(11).foregroundStyle(dim).padding(.horizontal, 7).frame(height: 21).recess(6)
                }
            }
            .padding(.horizontal, 13).frame(height: 43)
            .recess(13, selected: searching, color: tint)
            .contentShape(Rectangle()).onTapGesture { searching = true }
            BadgeButton(symbol: "xmark", title: t("deskResume"), extent: 34) { s.closeDesk() }
        }
    }

    private var navigation: some View {
        HStack(spacing: 6) {
            ForEach(DeskTab.allCases, id: \.self) { page in
                let active = desk.searching ? page == .directory : page == desk.tab
                Button {
                    if page == .directory && desk.searching { searching = true }
                    else { desk.select(page, in: s) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: page.icon)
                        Text(t(page.rawValue)).instrument(13, weight: .bold)
                        if page == .today && !desk.problems.isEmpty {
                            Text(String(desk.problems.count)).instrument(11, weight: .heavy)
                                .padding(.horizontal, 6).frame(height: 18)
                                .background(.black.opacity(0.14), in: Capsule())
                        }
                    }.padding(.horizontal, 13).frame(height: 33)
                }.buttonStyle(TouchPoint(on: active, hue: tint, radius: 10, quiet: true))
            }
            Spacer(minLength: 5)
            HStack(spacing: 6) {
                Image(systemName: "pause.fill").font(.system(size: 10))
                Text(t("deskFrozen")).instrument(11.5, weight: .medium)
            }.foregroundStyle(dim)
        }
    }

    private var footer: some View {
        HStack(spacing: 15) {
            if desk.listing {
                Text("↑ ↓  " + t("deskNavigate"))
                Text("↩  " + t("deskOpen"))
            } else {
                Text(t("deskMoreNames"))
            }
            Spacer()
            Text("Esc  " + t("deskResume"))
        }.instrument(11.5, weight: .medium).foregroundStyle(dim)
    }

    private func confirmSwitch(_ target: CityDestination) -> some View {
        ZStack {
            Color.black.opacity(0.49).ignoresSafeArea().onTapGesture { desk.keepDraft() }
            VStack(alignment: .leading, spacing: 20) {
                Label(t("deskDiscard"), systemImage: "pencil.and.outline")
                    .font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Spacer()
                    Button { desk.keepDraft() } label: {
                        Text(t("deskStay")).instrument().padding(.horizontal, 14).frame(height: 34)
                    }.buttonStyle(TouchPoint(on: true, hue: tint))
                    Button { desk.open(target, in: s, confirmed: true) } label: {
                        Text(t("deskProceed")).instrument().padding(.horizontal, 14).frame(height: 34)
                    }.buttonStyle(TouchPoint())
                }
            }.padding(24).frame(width: 444).cockpit(18, color: StudioPalette.amber)
        }
    }
}

private struct DirectoryList: View {
    @ObservedObject var s: Studio
    @ObservedObject var desk: CityDesk
    private func t(_ key: String) -> String { s.text(key) }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                ForEach(DirectoryGroup.allCases, id: \.self) { group in
                    Button { desk.filter(group, in: s) } label: {
                        Text(t(group.rawValue)).instrument(12).padding(.horizontal, 12).frame(height: 28)
                    }.buttonStyle(TouchPoint(on: desk.group == group, hue: StudioPalette.sky, radius: 9))
                }
                Spacer()
                Text(t("deskResults") + "  \(desk.results.count)").instrument(12).foregroundStyle(dim)
            }.padding(.horizontal, 5)
            if desk.results.isEmpty {
                Spacer()
                Image(systemName: "magnifyingglass").font(.system(size: 29)).foregroundStyle(StudioPalette.sky)
                Text(t("deskEmpty")).instrument(17)
                Text(t("deskTry")).instrument(13, weight: .medium).foregroundStyle(dim)
                if desk.group != .all {
                    Button { desk.filter(.all, in: s) } label: {
                        Text(t("deskOverview")).instrument().padding(.horizontal, 15).frame(height: 32)
                    }.buttonStyle(TouchPoint())
                }
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(desk.results.enumerated()), id: \.offset) { i, entry in
                                Button { desk.open(entry.target, in: s) } label: {
                                    DirectoryRow(s: s, entry: entry, selected: i == desk.cursor)
                                }.buttonStyle(TouchPoint(radius: 11, quiet: true)).id(i)
                            }
                        }.padding(.trailing, 7)
                    }
                    .onChange(of: desk.cursor) { _, index in proxy.scrollTo(index) }
                    .onChange(of: desk.query) { _, _ in proxy.scrollTo(0, anchor: .top) }
                    .onChange(of: desk.group) { _, _ in proxy.scrollTo(0, anchor: .top) }
                }
            }
        }.padding(.horizontal, 17).padding(.top, 13).padding(.bottom, 8)
    }
}

private struct DirectoryRow: View {
    let s: Studio
    let entry: DirectoryItem
    let selected: Bool
    private var color: Color {
        switch entry.group {
        case .all, .tools: StudioPalette.sky
        case .places: StudioPalette.amber
        case .construction: StudioPalette.aqua
        case .overlays: StudioPalette.lavender
        }
    }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.icon).font(.system(size: 15, weight: .semibold))
                .frame(width: 33, height: 33).foregroundStyle(color)
                .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            Text(entry.title).instrument(14, weight: .semibold).layoutPriority(1)
            if case .asset(let asset) = entry.target, let unlock = asset.specialization?.unlock,
               !s.city.town.allows(unlock) {
                Label(s.text("deskLocked"), systemImage: "lock.fill").instrument(11).foregroundStyle(StudioPalette.amber)
            }
            Spacer(minLength: 8)
            Text(entry.subtitle).instrument(12, weight: .medium).foregroundStyle(dim)
            Image(systemName: selected ? "return" : "chevron.right")
                .font(.system(size: 11, weight: .bold)).frame(width: 20).foregroundStyle(selected ? color : dim)
        }
        .padding(.horizontal, 12).frame(height: 49)
        .background(selected ? color.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 11))
        .contentShape(Rectangle())
    }
}
