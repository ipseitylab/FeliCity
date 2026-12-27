import AppKit
import SwiftUI
import simd

enum DeskTab: String, CaseIterable {
    case today = "deskToday", directory = "deskDirectory", development = "deskDevelopment", trends = "deskLedger"

    var icon: String {
        switch self {
        case .today: "checklist"
        case .directory: "square.grid.2x2.fill"
        case .development: "lightbulb.fill"
        case .trends: "chart.xyaxis.line"
        }
    }
}

@MainActor
final class CityDesk: ObservableObject {
    @Published private(set) var tab: DeskTab
    @Published private(set) var query = ""
    @Published private(set) var group = DirectoryGroup.all
    @Published private(set) var results = [DirectoryItem]()
    @Published private(set) var cursor = 0
    @Published private(set) var pending: CityDestination?
    @Published var technology: Research
    @Published var requested: BuildingAsset?

    let directory: CityDirectory
    let steps: Set<DistrictStep>
    let problems: [DeskProblem]
    let underConstruction: Int
    let nextOpening: Int?

    init(_ s: Studio, tab: DeskTab, research: Research? = nil) {
        self.tab = tab
        let town = s.city.town
        technology = research ?? Research.allCases.first(where: town.canStudy)
            ?? Research.allCases.first { !town.allows($0) } ?? .gridTech
        directory = CityDirectory(s)
        steps = DistrictStep.completed(in: s.city, streets: s.built.streets)
        let report = DeskProblem.summary(s.city)
        problems = report.problems
        underConstruction = report.sites
        nextOpening = report.hours
        if tab == .directory { results = directory.items }
    }

    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var listing: Bool { searching || tab == .directory }

    func select(_ page: DeskTab, in s: Studio) {
        pending = nil
        tab = page
        group = .all
        search("", in: s)
    }

    func filter(_ category: DirectoryGroup, in s: Studio) {
        group = category
        search(query, in: s)
    }

    func search(_ value: String, in s: Studio) {
        guard pending == nil else { return }
        query = String(value.prefix(128))
        cursor = 0
        results = listing ? directory.search(query, group: group, in: s) : []
    }

    func move(_ amount: Int) {
        guard pending == nil, !results.isEmpty else { return }
        cursor = min(results.count - 1, max(0, cursor + amount))
    }

    func activate(in s: Studio) {
        guard pending == nil, listing, results.indices.contains(cursor) else { return }
        open(results[cursor].target, in: s)
    }

    func keepDraft() { pending = nil }

    func open(_ target: CityDestination, in s: Studio, confirmed: Bool = false) {
        guard s.desk === self, !s.busy else { return }
        if confirmed && pending != target { return }
        if !confirmed && pending != nil { return }
        switch target {
        case .reports: select(.trends, in: s); return
        case .study(let option):
            technology = option
            requested = nil
            select(.development, in: s)
            return
        case .asset(let asset):
            if let option = asset.specialization?.unlock, !s.city.town.allows(option) {
                technology = option
                requested = asset
                select(.development, in: s)
                return
            }
        default: break
        }
        if !confirmed && s.hasUnfinishedDrawing {
            pending = target
            return
        }
        s.closeDesk()
        s.follow(target)
    }
}

extension Studio {
    var hasUnfinishedDrawing: Bool {
        if rangeStart != nil || !alignment.stakes.isEmpty || !anchors.isEmpty || dragHandle != nil || stroke != nil ||
            !planning.outline.isEmpty || !districtTrail.isEmpty || !transit.anchors.isEmpty || !stops.isEmpty ||
            hub != nil || director.stack != nil || director.turnSlot != nil || movingSite != nil { return true }
        if atPort && marine.active { return true }
        if onCampus && (!campus.outline.isEmpty || campus.pin != nil) { return true }
        return engineer.tap || transit.relocating != nil
    }

    func openDesk(_ tab: DeskTab = .today, research: Research? = nil) {
        guard hasSession, menuPage == nil, !busy, !showMaps, !showAtlas, optionBook == nil,
              exhibit == nil, desk == nil else { return }
        stopMoving()
        motion = nil
        if let window = NSApp?.keyWindow as? GameWindow, window.game === self { window.surface?.endGesture() }
        playback.rebase()
        soundscape?.stop()
        radioReceiver.stop()
        desk = CityDesk(self, tab: tab, research: research)
        menuChange?()
    }

    func closeDesk() {
        guard desk != nil else { return }
        desk = nil
        playback.rebase()
        wall = CACurrentMediaTime()
        frozen = nil
        menuChange?()
        if let window = NSApp?.keyWindow as? GameWindow, window.game === self, let surface = window.surface {
            window.makeFirstResponder(surface)
        }
    }

    func toggleDesk() {
        if desk == nil { openDesk() } else { closeDesk() }
    }

    func follow(_ target: CityDestination) {
        dismissInformation()
        inspectMap()
        switch target {
        case .activity(let mode): openActivity(mode)
        case .page(let i): changeManagement(i)
        case .roadMode(let mode): changeTool(.road); changeMode(mode)
        case .street(let id):
            guard let road = city.plan.roads.first(where: { $0.id == id }), !road.path.isEmpty else { return }
            let point = road.path[road.path.count / 2].plane
            changeTool(.traffic)
            director.page = .trafficStats
            director.center = nil
            director.cursor = point
            roadID = id
            focusLane(0)
            jumpTo(point, range: 240)
        case .civic(let action): chooseCivic(action)
        case .signals(let page):
            changeTool(.traffic)
            if page.sectionTool {showSection(page)}else{director.page=page}
        case .delivery: changeTool(.traffic); fleetPage = .homeDelivery
        case .landscape(let selected):
            changeTool(.terrain)
            hydraulics.placing = false
            ground.active = false
            brush = selected
        case .craft(let selected): changeTool(.workshop); craft = selected
        case .asset(let asset):
            if asset.use.uniqueInstitution, let existing = city.town.lots.first(where: { $0.kind == asset.use }) {
                selectFacility(existing.id)
                return
            }
            if let site = asset.leisureSite, site.unique,
               let existing = city.town.lots.first(where: { $0.leisureSite == site }) {
                selectFacility(existing.id)
                return
            }
            chooseCivic(.site)
            wholeRow = false
            detailing.permit = nil
            library.term = ""
            library.list = .family
            chooseAsset(asset)
        case .layer(let layer): pickInformation(layer)
        case .lineType(let kind):
            changeManagement(1)
            lineType = kind
            resetLineDraft()
            transit.fleetTab = 0
            if kind == .subway { chooseRail(.railMetro) }
            if kind == .train { chooseRail(.railConventional) }
        case .express: changeManagement(1); chooseRail(.railHigh)
        case .line(let id):
            guard let line = city.town.lines.first(where: { $0.id == id }) else { return }
            changeManagement(1)
            lineType = line.mode
            resetLineDraft()
            if line.mode.passengerRail {
                let family: PassengerRail = line.mode == .subway ? .railMetro :
                    (line.body.railFamily == .railHigh ? .railHigh : .railConventional)
                chooseRail(family, select: line)
            }
            transit.selected = line.id
            transit.fleetTab = 1
            selectTransitSite(line.firstProblem ?? 0, line)
        case .site(let id): selectFacility(id)
        case .resident(let id):
            changeManagement(5)
            observe(id)
            if let i = siteIndex { jumpTo(city.town.lots[i].center, range: 240) }
        case .campus(let id):
            if let entry = city.town.estates.first(where: { $0.id == id }) { pickCampus(entry, center: true) }
        case .district(let i):
            chooseCivic(.paintDistrict)
            cityWide = false
            district = i
            if let site = city.town.lots.first(where: { $0.district == i }) { jumpTo(site.center, range: 840) }
        case .viewpoint(let i): restore(i)
        case .first(let step): equipDistrictStep(step)
        case .setback: visitSetback()
        case .incident(let topic):
            if let post = city.cityObservations().first(where: { $0.topic == topic }) { inspectBulletin(post) }
            else { changeManagement(8) }
        case .reports, .study: break
        }
    }

    func inspectBulletin(_ post: CityPost) {
        dismissInformation()
        if let id = post.university, let school = city.town.estates.first(where: { $0.id == id && $0.kind.academic }) {
            let page: UniversityPage = switch post.topic {
            case .campusDegree: .uniDegrees
            case .campusPaper: .uniResearch
            default: .uniOverview
            }
            let award = post.resident.flatMap { city.people.study($0)?.awarded }
            manageUniversity(school, page: page, degree: award)
            jumpTo(school.center, range: 640)
            return
        }
        if let id = post.building, city.town.lots.contains(where: { $0.id == id }) {
            selectFacility(id)
            return
        }
        if let point = post.point { jumpTo(point, range: 229) }
        switch post.topic {
        case .fiscalShortfall, .foundingGrant: changeManagement(0)
        case .collisionWatch: changeManagement(7)
        case .incidentWatch, .fireWatch: changeManagement(3)
        case .supplyPower, .supplyWater: changeManagement(4)
        case .medicalQueue, .binsFull: changeManagement(7)
        case .publicOpening, .publicShow: changeManagement(9)
        default:
            if let id = post.resident, city.people.find(id) != nil {
                changeManagement(5)
                observe(id)
            }
        }
    }
}
