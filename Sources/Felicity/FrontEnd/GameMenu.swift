import SwiftUI
import AppKit

struct GameMenu: View {
    @ObservedObject var s: Studio
    let page: MenuPage
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var bitmapPreview=false
    private var solid:Bool {reduceTransparency || bitmapPreview}
    @SwiftUI.Environment(\.appearsActive) private var active
    @State private var appeared = false
    @State private var showExplorationSaves = false
    private var still: Bool { reduceMotion || s.reduceMotion || bitmapPreview }
    private var home: Bool { page == .home }
    private func t(_ key: String) -> String { s.text(key) }

    private static let harbour = Bundle.module.url(forResource: "Harbour", withExtension: "png",
        subdirectory: "Resources").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let compact = size.height < 790
            let inset = min(150, max(62, size.width * 0.084))
            ZStack {
                if home {
                    landing(compact)
                        .padding(.leading, inset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .transition(still ? .opacity : .opacity.combined(with: .offset(x: -16)))
                } else {
                    detail(size)
                        .transition(still ? .opacity : .opacity.combined(with: .scale(scale: 0.975)))
                }
            }
            .disabled(s.busy || s.showMaps)
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    ink
                    if let picture = Self.harbour {
                        Image(nsImage: picture).resizable().scaledToFill()
                            .frame(width: size.width, height: size.height + 80)
                            .scaleEffect(home || still ? 1 : 1.035)
                            .blur(radius: home || bitmapPreview ? 0 : 9)
                    }
                    LinearGradient(colors: [swatch(0x03152F).opacity(0.56), .clear],
                                   startPoint: .leading, endPoint: UnitPoint(x: 0.63, y: 0.5))
                    Color.black.opacity(home ? 0.04 : 0.32)
                }.clipped().ignoresSafeArea().accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                if !s.showMaps && !s.loadingContent {
                    if s.busy || s.saving || !s.message.isEmpty {
                        HStack(spacing: 10) {
                            if s.busy || s.saving { ProgressView().controlSize(.small) }
                            Text(t(s.busy ? s.busyMessage : s.saving ? "menuSaving" : s.message))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 19).frame(minHeight: 39)
                        .glassEffect(.regular, in: .capsule).padding(.bottom, 14)
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if home {
                    Text(BuildOrigin.current.release).font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.82)).shadow(radius: 4).padding(26)
                }
            }
            .animation(still ? nil : .smooth(duration: 0.34), value: home)
        }
        .foregroundStyle(.white)
        .font(.system(size: 14))
        .tint(accent)
        .task(id: page) {
            if page == .home || page == .saves || page == .explore { await s.refreshSaves() }
        }
        .onChange(of: active) { _, focused in
            if focused { Task { await s.refreshSaves() } }
        }
        .task(id: s.toastTime) {
            guard !s.message.isEmpty else { return }
            let delay = max(0, s.toastTime - CACurrentMediaTime())
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            if !Task.isCancelled { s.message = "" }
        }
        .onAppear {
            withAnimation(still ? nil : .smooth(duration: 0.42)) { appeared = true }
        }
    }

    private var primaryTitle: String {
        if !s.hasSession, s.discoveringSaves { return t("loadingSaves") }
        return t(s.hasSession ? "menuResume" : s.recentSaves.isEmpty ? "menuStart" : "menuContinue")
    }
    private var primaryDetail: String {
        if s.hasSession { return s.mapName + "  ·  " + s.city.town.population.formatted(.number.locale(s.activeLocale)) + " " + t("residents") }
        if let item = s.recentSaves.first { return saveTitle(item) }
        if s.discoveringSaves { return t("menuSaves") }
        return t("menuFreshCity")
    }
    private func landing(_ compact: Bool) -> some View {
        let width: CGFloat = compact ? 296 : 328
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: compact ? 13 : 15) {
                CivicMark().frame(width: compact ? 54 : 62, height: compact ? 54 : 62)
                Text(BuildOrigin.current.name).font(.system(size: compact ? 64 : 72, weight: .semibold))
                    .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.42)
            }.frame(width: width, alignment: .leading)
                .shadow(color: .black.opacity(0.22), radius: 9, y: 4)
                .padding(.bottom, compact ? 26 : 38)
            Button(action: s.startOrResume) {
                HStack(spacing: 15) {
                    Image(systemName: "play.fill").font(.system(size: 20, weight: .bold))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(primaryTitle).font(.system(size: 19, weight: .semibold))
                        Text(primaryDetail).font(.system(size: 12, weight: .medium)).opacity(0.78)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "arrow.right").font(.system(size: 17, weight: .semibold))
                }.foregroundStyle(active ? swatch(0x042D39) : .white).padding(.horizontal, 25)
                    .frame(width: width, height: compact ? 66 : 74).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background {if solid {Capsule().fill(active ? swatch(0x86EFDF):swatch(0x087978))}}
            .glassEffect(solid ? .identity:.regular.tint(swatch(0x86EFDF)).interactive(), in: .capsule)
            .disabled(s.saving || (!s.hasSession && s.discoveringSaves))
            .keyboardShortcut(.defaultAction)
            VStack(spacing: 3) {
                menuAction("menuNew", "plus") { s.browseMaps() }
                menuAction("menuSaves", "folder") { s.presentMenu(.saves) }
                menuAction("menuExplore", "map") { s.presentMenu(.explore) }
                menuAction("menuAssets", "shippingbox") { s.presentMenu(.assets) }
            }.frame(width: width).padding(.top, 16)
            GlassEffectContainer(spacing: 5) {
                HStack(spacing: 9) {
                    Button { s.presentMenu(.settings) } label: {
                        Label(t("menuSettings"), systemImage: "gearshape").labelStyle(.titleAndIcon)
                            .font(.system(size: 14, weight: .medium)).padding(.horizontal, 6).frame(height: 31)
                    }.buttonStyle(.plain).padding(.horizontal, 13).padding(.vertical, 6)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    utility("menuHelp", "questionmark") { s.presentMenu(.help) }
                    if s.hasSession {
                        utility("save", "square.and.arrow.down") { s.savePanel() }.disabled(s.saving)
                    }
                    utility("quit", "power") { NSApp.terminate(nil) }
                }
            }.controlSize(.large).padding(.top, compact ? 23 : 36)
        }
        .opacity(appeared || still ? 1 : 0).offset(y: appeared || still ? 0 : 12)
    }

    private func menuAction(_ key: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 15) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 23)
                Text(t(key)).font(.system(size: 17, weight: .medium))
                Spacer()
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).opacity(0.52)
            }.padding(.horizontal, 22).frame(height: 49)
        }.buttonStyle(TouchPoint(radius: 24, quiet: true))
    }

    private func utility(_ key: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 43, height: 43).contentShape(Circle())
        }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).help(t(key)).accessibilityLabel(t(key))
    }

    private func detail(_ size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
        return HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    CivicMark().frame(width: 34, height: 34)
                    Text(BuildOrigin.current.name).font(.system(size: 31, weight: .semibold))
                        .tracking(-0.4).lineLimit(1).minimumScaleFactor(0.62)
                }.padding(.bottom, 23).padding(.leading, 12)
                ForEach(MenuPage.allCases, id: \.self) { item in
                    Button { s.presentMenu(item) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol).frame(width: 22)
                            Text(t(item.title)).lineLimit(2)
                            Spacer(minLength: 0)
                        }.font(.system(size: 15, weight: .medium)).padding(.horizontal, 15).frame(height: 44)
                    }
                    .buttonStyle(TouchPoint(radius: 22, quiet: true))
                    .background {if solid && page == item {Capsule().fill(ink)}}
                    .glassEffect(!solid && page == item ? .regular:.identity, in: .capsule)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }.frame(width: 193)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(t(page.title)).font(.system(size: 28, weight: .semibold))
                    Spacer()
                    Button { s.menuBack() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).frame(width: 32, height: 32)
                    }.buttonStyle(TouchPoint(radius: 16)).accessibilityLabel(t("close")).help(t("close"))
                }
                Group {
                    switch page {
                    case .saves: saveList
                    case .explore: cityList
                    case .assets: AssetLibraryView(s: s)
                    case .settings: GameSettings(s: s)
                    case .help: CityGuide(s:s)
                    case .home: EmptyView()
                    }
                }.id(page).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .transition(.opacity)
            }
            .padding(30)
            .frame(width: min(704, size.width - 312), height: min(668, size.height - 95))
            .background { if solid { shape.fill(ink) } }
            .glassEffect(solid ? .identity : .regular.tint(ink.opacity(0.49)), in: shape)
            .animation(still ? nil : .easeInOut(duration: 0.18), value: page)
        }
    }

    private func saveTitle(_ item: SavedCity) -> String {
        if let trial = SavedCity.trial(at: item.url) { return t(trial.title) }
        if let scene = SavedCity.generated(at: item.url) { return t(scene.title) }
        if item.url == SavedCity.folder.appendingPathComponent("Auto.fel") { return t("autoSlot") }
        return item.name
    }

    private func saveRow(_ item: SavedCity) -> some View {
        HStack(spacing: 6) {
            Button { s.openCity(item.url) } label: {
                HStack(spacing: 14) {
                    Image(systemName: item.primaryMissing ? "clock.arrow.circlepath" : "building.2")
                        .foregroundStyle(accent).font(.title2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(saveTitle(item)).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        Text(item.primaryMissing ? t("backupOnly") : item.url.deletingLastPathComponent().path)
                            .font(.caption).lineLimit(1).truncationMode(.middle).opacity(0.78)
                    }
                    Spacer()
                    Text(item.modified, format: .dateTime.year().month().day().hour().minute())
                        .font(.callout).lineLimit(1).opacity(0.85)
                    Image(systemName: "chevron.forward").font(.caption)
                }.padding(15)
            }.buttonStyle(TouchPoint(radius: 14)).help(item.url.path)
            if !item.backups.isEmpty {
                Menu {
                    ForEach(item.backups) { backup in
                        Button { s.openCity(item.url, backup: backup.id, expected: backup.stamp) } label: {
                            Text(t(backup.id == 1 ? "backupLast" : "backupOlder") + "  ·  " +
                                 backup.modified.formatted(.dateTime.year().month().day().hour().minute().second().locale(s.activeLocale)))
                        }
                    }
                } label: {
                    Label(t("browseBackups"), systemImage: "clock.arrow.circlepath")
                }
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel(t("browseBackups") + " " + saveTitle(item)).help(t("browseBackups"))
            }
        }
    }

    private var saveList: some View {
        VStack(spacing: 16) {
            HStack {
                Button { s.open() } label: { Label(t("open"), systemImage: "folder") }
                if s.hasSession { Button(t("save")) { s.savePanel() } }
                Spacer()
                Button { Task { await s.refreshSaves() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(s.discoveringSaves)
                    .accessibilityLabel(t("refreshSaves")).help(t("refreshSaves"))
            }.controlSize(.large)
            if s.discoveringSaves && s.recentSaves.isEmpty {
                ProgressView(t("loadingSaves"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if s.recentSaves.isEmpty {
                ContentUnavailableView(t("menuNoSaves"), systemImage: "tray", description: Text(t("menuSaveHint")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(s.recentSaves) { item in
                            saveRow(item)
                        }
                    }
                }
            }
        }.disabled(s.saving)
    }

    private var cityList: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Picker(t("menuExplore"),selection:$s.showCityTours) {
                    Text(t("practiceSites")).tag(false)
                    Text(t("practiceTours")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:211)
                Spacer(minLength:0)
                Menu(t("generatedScenes")) {
                    ForEach(GeneratedExample.allCases, id: \.self) { scene in
                        Button(t(scene.title)) { s.pickGenerated(scene) }
                    }
                }.fixedSize()
                if !s.explorationSaves.isEmpty {
                    Button {
                        showExplorationSaves = true
                    } label: {
                        Label(t("explorationSaves"), systemImage: "clock.arrow.circlepath")
                    }
                    .popover(isPresented: $showExplorationSaves) {
                        ScrollView {
                            LazyVStack(spacing: 5) {
                                ForEach(s.explorationSaves) { item in saveRow(item) }
                            }
                        }.frame(width: 490, height: 300).padding(12)
                    }
                }
            }
            Text(t(s.showCityTours ? "exampleAutosave":"practiceHint"))
                .font(.callout).foregroundStyle(.secondary)
            if s.showCityTours { tourGrid } else { WorkshopGrid(s:s) }
        }.disabled(s.saving)
    }

    private var tourGrid: some View {
        ScrollView {
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                ForEach(PlayableCity.tours, id: \.self) { city in
                    Button { s.pickExample(city) } label: {
                        HStack(spacing: 10) {
                            ModelArt(city.art).frame(width: 94, height: 72)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(t(city.title)).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                                Text(t(city.views[0])).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 9).frame(height: 82)
                    }.buttonStyle(TouchPoint(radius: 16))
                }
            }
        }
    }

}

private extension PlayableCity {
    var art: String {
        switch self {
        case .southbank: "school-regional"
        case .skyport: "fleet-aurora556-8"
        case .expressway: "fleet-vector-0"
        case .interchange: "fleet-tractorTrailer-6"
        case .turnout: "fleet-ladderTruck-4"
        case .academy: "university-regional"
        case .station: "fleet-rapid350-8"
        case .signals: "fleet-city12-8"
        case .parking: "garage-regional"
        case .harbor: "marine-oceanCarrier"
        default: "fleet-vector-0"
        }
    }
}
