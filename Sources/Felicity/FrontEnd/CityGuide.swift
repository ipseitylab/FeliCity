import SwiftUI

enum GuidePage: String, CaseIterable {
    case district, controls, saves
    var title: String { "guide" + rawValue }
}

/// These are observations about the current city, not tutorial flags. Undo,
/// demolition and loading a different city should change the checklist too.
enum DistrictStep: Int, CaseIterable {
    case street, power, water, homes, jobs, moveIn

    var building: BuildingAsset? {
        switch self {
        case .street, .moveIn: nil
        case .power: BuildingAsset(.power, .local)
        case .water: BuildingAsset(.waterworks, .local)
        case .homes: BuildingAsset(.apartment, .local)
        case .jobs: BuildingAsset(.retail, .local)
        }
    }
    var title: String { building?.label ?? (self == .street ? "street" : "guideMoveIn") }
    var hint: String { "guideStep" + String(rawValue) }

    static func completed(in city: City, streets: StreetGraph? = nil) -> Set<Self> {
        var result = Set<Self>()
        if city.plan.roads.contains(where: {
            !$0.regionMaintained && $0.group != Road.civicStreetGroup && $0.gateEnd == nil
                && ($0.section.kind == .street || $0.section.kind == .avenue)
                && $0.section.profile != .bridge && $0.section.profile != .tunnel
        }) { result.insert(.street) }
        if city.town.population > 0 { result.insert(.moveIn) }
        let graph = streets ?? (try? StreetGraph(city.plan, Network(city.plan, land: city.land)))
        var homes = Set<Int>(), workplaces = Set<Int>()
        for lot in city.town.lots where lot.active {
            switch lot.kind {
            case .power, .solar, .wind: result.insert(.power)
            case .waterworks where lot.engineer.intake != .storageTower: result.insert(.water)
            default:
                if lot.kind.category == 0 && lot.housing > 0 { result.insert(.homes) }
                guard let component = graph?.component[lot.road], component > 0 else { continue }
                if lot.kind.category == 0 && lot.housing > 0 { homes.insert(component) }
                if (lot.kind.category == 1 || lot.kind.category == 2) && lot.jobs > 0 { workplaces.insert(component) }
                if homes.contains(component) && workplaces.contains(component) { result.insert(.jobs) }
            }
            if result.count == Self.allCases.count { break }
        }
        return result
    }
}

extension Studio {
    func selectGuideTool(_ step: DistrictStep) {
        guard menuPage == .help, hasSession, !busy, !saving, !showMaps else { return }
        leaveMenu()
        equipDistrictStep(step)
    }

    func equipDistrictStep(_ step: DistrictStep) {
        dismissInformation()
        showDistrict = false
        if let asset = step.building {
            chooseCivic(.site)
            wholeRow = false
            detailing.permit = nil
            chooseAsset(asset)
        } else if step == .street {
            changeTool(.road)
            section = Section.preset(.street)
            changeMode(.straight)
        } else {
            chooseCivic(.inspect)
        }
    }
}

struct CityGuide: View {
    @ObservedObject var s: Studio
    private func t(_ key: String) -> String { s.text(key) }
    private var locked: Bool { s.busy || s.saving || s.showMaps }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(t("menuHelp"), selection: $s.guidePage) {
                ForEach(GuidePage.allCases, id: \.self) { page in Text(t(page.title)).tag(page) }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
            switch s.guidePage {
            case .district: district
            case .controls: ShortcutHelp(s: s)
            case .saves: saves
            }
        }
    }

    private var district: some View {
        let completed = s.hasSession ? DistrictStep.completed(in: s.city, streets: s.built.streets) : []
        return ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 14) {
                    Text(t(s.hasSession ? "guideChoose" : "guideStart"))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if s.hasSession {
                        Text("\(completed.count) / \(DistrictStep.allCases.count)")
                            .monospacedDigit().font(.headline).foregroundStyle(accent)
                    } else {
                        Button(t("menuNew")) { s.browseMaps() }.disabled(locked)
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }.padding(.bottom, 5)
                ForEach(DistrictStep.allCases, id: \.self) { step in
                    if s.hasSession {
                        Button { s.selectGuideTool(step) } label: {
                            row(step, done: completed.contains(step))
                        }
                        .buttonStyle(TouchPoint(radius: 12, quiet: true)).disabled(locked)
                        .accessibilityHint(t("guideSelectTool"))
                    } else { row(step, done: false) }
                }
            }.padding(.trailing, 8)
        }
    }

    private func row(_ step: DistrictStep, done: Bool) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(done ? accent : .white.opacity(0.74))
                .accessibilityLabel(done ? t("guideDone") : String(step.rawValue + 1))
            VStack(alignment: .leading, spacing: 4) {
                Text(t(step.title)).font(.system(size: 15, weight: .semibold))
                Text(t(step.hint)).font(.system(size: 13)).opacity(0.83)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if s.hasSession {
                Image(systemName: "chevron.right").opacity(0.68).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private var saves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                ForEach(["guideManual", "guideAuto", "guideRestore"], id: \.self) { key in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t(key)).font(.headline).foregroundStyle(accent)
                        Text(t(key + "Body")).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    if s.hasSession { Button(t("save")) { s.savePanel() } }
                    Button(t("menusaves")) { s.presentMenu(.saves) }
                    Button(t("open")) { s.open() }
                }.controlSize(.large).disabled(locked)
            }.padding(.trailing, 10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
