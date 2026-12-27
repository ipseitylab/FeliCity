import Foundation
import simd

/// Routing stays typed. A search result may equip a tool or show an object,
/// but it cannot issue a construction, demolition or purchase command.
enum CityDestination: Hashable {
    case activity(PlayMode), page(Int), roadMode(DrawMode), street(Int)
    case civic(CivicAction), signals(TrafficPage), delivery, landscape(Brush), craft(Craft)
    case asset(BuildingAsset), layer(ServiceLayer), lineType(TransitKind), express, line(Int)
    case site(Int), resident(Int), campus(Int), district(Int), viewpoint(Int)
    case study(Research), first(DistrictStep), setback, incident(CityTopic), reports
}

enum DirectoryGroup: String, CaseIterable {
    case all = "deskOverview", tools = "tools", construction = "deskBuild", places = "deskPins", overlays = "deskLayers"
}

struct DirectoryItem {
    let title: String
    let subtitle: String
    let icon: String
    let group: DirectoryGroup
    let target: CityDestination
    private let names: [String]
    private let keywords: String

    init(_ title: String, _ subtitle: String, _ icon: String, _ group: DirectoryGroup, _ target: CityDestination,
         names: [String] = [], hints: [String] = []) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.group = group
        self.target = target
        self.names = Array(Set(([title] + names).map(Self.folded))).filter { !$0.isEmpty }
        keywords = Self.folded(([subtitle] + hints).joined(separator: " "))
    }

    static func folded(_ input: String) -> String {
        input.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                      locale: Locale(identifier: "en_US_POSIX")).lowercased()
    }

    /// Prefer whole names in either language. Each additional word narrows
    /// the candidates across name, action and category.
    func score(_ query: String, words: [String]) -> Int? {
        if names.contains(query) { return 0 }
        var total = 0
        for word in words {
            if names.contains(where: { $0.hasPrefix(word) }) { total += 1 }
            else if names.contains(where: { $0.contains(word) }) { total += 3 }
            else if keywords.contains(word) { total += 7 }
            else { return nil }
        }
        return total
    }
}

@MainActor
struct CityDirectory {
    private(set) var items = [DirectoryItem]()
    let places: [Int: Int]

    init(_ s: Studio) {
        var locations = [Int: Int]()
        var nearest = [String: (lot: Int, distance: Float, count: Int)]()
        let focus = s.viewRig.camera.focus.plane
        for i in s.city.town.lots.indices {
            let lot = s.city.town.lots[i]
            locations[lot.id] = i
            let key = lot.appearance?.label ?? lot.kind.rawValue
            let d = distance_squared(lot.center, focus)
            if var existing = nearest[key] {
                if d < existing.distance { existing.lot = i; existing.distance = d }
                existing.count += 1
                nearest[key] = existing
            } else { nearest[key] = (i, d, 1) }
        }
        places = locations

        var translations = [String: [String]]()
        func names(_ key: String) -> [String] {
            if let cached = translations[key] { return cached }
            let id = "world." + key.lowercased()
            let choices = [s.words.zh.messages[id]?.pattern, s.words.en.messages[id]?.pattern].compactMap { $0 }
            translations[key] = choices
            return choices
        }
        func add(_ key: String, _ category: String, _ icon: String, _ target: CityDestination,
                 group: DirectoryGroup = .tools, detail: String? = nil, title: String? = nil,
                 hints: [String] = [], extra: String = "") {
            let words = ([category] + hints).flatMap(names) + [extra]
            items.append(DirectoryItem(title ?? s.text(key), detail ?? s.text(category), icon, group, target,
                                       names: names(key), hints: words))
        }

        for mode in PlayMode.allCases { add(mode.label, "tools", mode.symbol, .activity(mode)) }
        for i in ManagementTabs.pages.indices {
            add(ManagementTabs.pages[i], "playMunicipal", ManagementTabs.symbols[i], .page(i))
        }
        for mode in DrawMode.allCases { add(mode.rawValue, "playRoads", "road.lanes", .roadMode(mode)) }
        for action in [CivicAction.inspect, .demolish, .bikePlanner] {
            let symbol = action == .inspect ? "scope" : action == .demolish ? "hammer.fill" : "bicycle"
            add(action.rawValue, "tools", symbol, .civic(action))
        }
        for page in TrafficPage.allCases { add(page.rawValue, "playSignals", PlayMode.signals.symbol, .signals(page)) }
        add("homeDelivery", "playMotors", "shippingbox.fill", .delivery)
        for brush in Brush.allCases { add(brush.rawValue, "playEarth", PlayMode.earth.symbol, .landscape(brush)) }
        for craft in Craft.allCases { add(craft.rawValue, "playAtelier", PlayMode.atelier.symbol, .craft(craft)) }
        for kind in TransitKind.allCases {
            add("lineType" + kind.rawValue, "deskTransit", "tram.fill", .lineType(kind), hints: ["lines"])
        }
        add("railHigh", "deskTransit", "train.side.front.car", .express, hints: ["lines"], extra: "高铁 high-speed")
        for option in Research.allCases {
            add(option.rawValue, "deskResearch", "lightbulb.fill", .study(option), hints: ["deskDevelopment"])
        }
        for layer in ServiceLayer.allCases where layer != .normal {
            let school = layer.stage.map { ["kindergarten", "school", "middleSchool", "seniorHigh"][$0.rawValue] }
            let name = school.map { s.text(layer.title) + " · " + s.text($0) }
            add(layer.title, "deskLayers", layer.icon, .layer(layer), group: .overlays, title: name,
                hints: school.map { [$0] } ?? [])
        }
        // A zoning policy has a single tool regardless of the edition of the
        // catalogue thumbnail. Do not show three identical actions for it.
        for asset in BuildingAsset.catalogue {
            if let special = asset.specialization, asset.edition != special.preferredSize { continue }
            let action = asset.specialization?.areaOnly == true ? "playZone" : "deskBuild"
            let detail = s.text(action) + " · " + s.text(asset.group.label)
            add(asset.label, asset.group.label, asset.group.symbol, .asset(asset), group: .construction, detail: detail,
                hints: [asset.use.rawValue, action], extra: asset.id)
        }
        for key in nearest.keys.sorted() {
            guard let group = nearest[key] else { continue }
            let lot = s.city.town.lots[group.lot]
            let label = group.count > 1 ? s.text("deskClosest") + " · ×\(group.count)" : s.text("deskNow")
            let detail = label + " · " + s.districtName(lot.district) + " · #\(lot.id)"
            add(key, "deskNow", "mappin.and.ellipse", .site(lot.id), group: .places, detail: detail,
                hints: [lot.kind.rawValue])
        }
        for line in s.city.town.lines {
            let key = "lineType" + line.mode.rawValue
            let label = line.name?.isEmpty == false ? line.name! : s.text(key)
            add(key, "deskRoute", "tram.fill", .line(line.id), group: .places,
                detail: s.text("deskRoute") + " · " + s.text(key), title: label + " #\(line.id)",
                hints: ["lines"], extra: label)
        }
        for campus in s.city.town.estates {
            let key = campus.kind.rawValue
            let name = campus.name?.isEmpty == false ? campus.name! : s.text(key)
            add(key, "playCampuses", "building.2.crop.circle.fill", .campus(campus.id), group: .places,
                detail: s.text("playCampuses") + " · " + s.text(key), title: name + " #\(campus.id)")
        }
        for i in s.city.town.districts.indices {
            add("district", "deskDistrict", "map.fill", .district(i), group: .places, title: s.districtName(i))
        }
        for i in s.marks.indices {
            add("view", "deskNamedView", "camera.fill", .viewpoint(i), group: .places, title: s.viewLabel(i))
        }
    }

    func search(_ input: String, group: DirectoryGroup, in s: Studio) -> [DirectoryItem] {
        let query = DirectoryItem.folded(String(input.prefix(128))).trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let included = items.indices.filter { group == .all || items[$0].group == group }
        if terms.isEmpty { return included.map { items[$0] } }
        var result = [DirectoryItem]()
        let number = query.hasPrefix("#") ? query.dropFirst() : query[...]
        if (group == .all || group == .places), let id = Int(number), id > 0, id < 1_000_000_000 {
            if let i = places[id], s.city.town.lots.indices.contains(i) {
                let lot = s.city.town.lots[i]
                let title = s.text(lot.appearance?.label ?? lot.kind.rawValue)
                result.append(DirectoryItem(title + " #\(id)", s.districtName(lot.district), "mappin.and.ellipse", .places, .site(id)))
            }
            if s.city.people.find(id) != nil {
                result.append(DirectoryItem(s.text("resident") + " #\(id)", s.text("deskCitizen"), "person.fill", .places, .resident(id)))
            }
            if s.city.plan.roads.contains(where: { $0.id == id }) {
                result.append(DirectoryItem(s.text("road") + " #\(id)", s.text("trafficStats"), "road.lanes", .places, .street(id)))
            }
        }
        let known = Set(result.map(\.target))
        let ranked = included.compactMap { i -> (Int, Int)? in
            guard !known.contains(items[i].target), let score = items[i].score(query, words: terms) else { return nil }
            return (i, score)
        }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }
        result += ranked.map { items[$0.0] }
        return result
    }
}
