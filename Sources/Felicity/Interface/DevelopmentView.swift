import SwiftUI

extension Research {
    var benefit: String? {
        switch self {
        case .gridTech: "deskBenefitGrid"
        case .greenTech: "deskBenefitGreen"
        case .roadTech: "deskBenefitRoad"
        case .airAndSea: "deskBenefitSea"
        default: nil
        }
    }

    var branches: [SpecialUse] { SpecialUse.allCases.filter { $0.unlock == self } }
    var following: [Research] { Self.allCases.filter { $0.parents.contains(self) } }

    /// Ordered requirements, counted once for shared branches of the tree.
    func outstanding(in town: Town) -> [Research] {
        var seen = Set<Research>(), order = [Research]()
        func visit(_ node: Research) {
            guard seen.insert(node).inserted, !town.allows(node) else { return }
            node.parents.forEach(visit)
            order.append(node)
        }
        visit(self)
        return order
    }
}

struct DevelopmentView: View {
    @ObservedObject var s: Studio
    @ObservedObject var desk: CityDesk
    private var town: Town { s.city.town }
    private var option: Research { desk.technology }
    private var tint: Color { StudioPalette.lavender }
    private func t(_ key: String) -> String { s.text(key) }
    private func choose(_ node: Research) { desk.technology = node }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                progress
                ScrollViewReader { list in
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(Research.allCases, id: \.self) { node in
                                project(node).id(node)
                            }
                        }.padding(.trailing, 6)
                    }.onAppear { list.scrollTo(option) }
                    .onChange(of: option) { _, node in list.scrollTo(node) }
                }
            }.frame(width: 311)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    selected
                    if let requested = desk.requested, let goal = requested.specialization?.unlock, goal != option {
                        Button { choose(goal) } label: {
                            Label(t("deskReturnProject") + " · " + t(requested.label), systemImage: "arrow.uturn.backward")
                                .instrument(12).padding(.horizontal, 12).frame(height: 32)
                        }.buttonStyle(TouchPoint())
                    }
                    if !option.parents.isEmpty { links("deskStudyPrereq", option.parents) }
                    if !option.branches.isEmpty { benefits }
                    if !option.following.isEmpty { links("deskStudyFollowing", option.following) }
                    if !town.allows(option) { path }
                }.padding(.trailing, 8)
            }.id(option)
        }
        .padding(.horizontal, 21).padding(.vertical, 16)
    }

    private var progress: some View {
        let next = town.nextPointXP
        let prior = Town.pointThreshold(town.earnedPoints)
        let span = max(1, next - prior)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(t("deskStudyCount")).instrument(14)
                Spacer()
                Text(town.points.formatted()).instrument(20, weight: .bold).foregroundStyle(tint)
            }
            if (try? town.treasury.sandbox) == true {
                Text(t("deskSandboxStudy")).font(.system(size: 12)).foregroundStyle(dim)
            } else {
                ProgressView(value: min(1, max(0, Double(town.xp - prior) / Double(span)))).tint(tint)
                HStack {
                    Text(t("deskStudyNext"))
                    Spacer()
                    Text("\(town.xp) / \(next) XP")
                }.instrument(11.5, weight: .medium).foregroundStyle(dim)
                Text(t("deskStudyGain")).font(.system(size: 11.5)).foregroundStyle(dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(13).recess(13).padding(.trailing, 6)
    }

    private func project(_ node: Research) -> some View {
        let done = town.allows(node), ready = town.canStudy(node)
        let state = done ? "deskStudyDone" : ready ? "deskStudyReady" : "deskLocked"
        return Button { choose(node) } label: {
            HStack(spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : ready ? "sparkles" : "lock.fill")
                    .foregroundStyle(done ? StudioPalette.meadow : ready ? tint : dim).frame(width: 18)
                Text(t(node.rawValue)).instrument(12.8)
                Spacer()
                if ready { Text(t(state)).instrument(10.8).foregroundStyle(tint) }
                Text("\(node.points)").instrument(12).foregroundStyle(dim)
            }.padding(.horizontal, 12).frame(height: 35).recess(10, selected: option == node, color: tint)
        }.buttonStyle(TouchPoint(quiet: true)).accessibilityValue(t(state))
    }

    private var selected: some View {
        let done = town.allows(option), ready = town.canStudy(option)
        let needed = option.parents.filter { !town.allows($0) }
        let color = done ? StudioPalette.meadow : ready ? tint : StudioPalette.amber
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: done ? "checkmark.seal.fill" : "lightbulb.fill")
                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(color)
                Text(t(option.rawValue)).instrument(21, weight: .bold)
                Spacer()
                if done {
                    Text(t("deskStudyDone")).instrument(12.5).foregroundStyle(color)
                } else {
                    Button { s.study(option) } label: {
                        Text(t("zoneUnlock") + " · \(option.points) " + t("deskStudyPoints"))
                            .instrument(13, weight: .bold).padding(.horizontal, 13).frame(height: 34)
                    }.buttonStyle(TouchPoint(on: ready, hue: tint)).disabled(!ready)
                        .help(t("deskCostNotice"))
                }
            }
            if let key = option.benefit {
                Text(t(key)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            }
            if !done {
                if !needed.isEmpty {
                    Text(t("deskStudyGuide")).font(.system(size: 12.5)).foregroundStyle(color)
                } else if !ready {
                    Text(t("deskStudyMissing") + "  \(option.points - town.points)").instrument(12.5).foregroundStyle(color)
                } else {
                    Text(t("deskCostNotice")).font(.system(size: 12.5)).foregroundStyle(dim)
                }
            }
        }.padding(16).recess(15)
    }

    private func links(_ key: String, _ nodes: [Research]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(key)).instrument(13, weight: .bold).foregroundStyle(dim)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 7)], spacing: 7) {
                ForEach(nodes, id: \.self) { node in
                    Button { choose(node) } label: {
                        HStack(spacing: 7) {
                            Image(systemName: town.allows(node) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(town.allows(node) ? StudioPalette.meadow : tint)
                            Text(t(node.rawValue)).instrument(12.5)
                            Spacer(minLength: 3)
                            Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(dim)
                        }.padding(.horizontal, 10).frame(height: 36)
                    }.buttonStyle(TouchPoint())
                }
            }
        }
    }

    private var benefits: some View {
        let unlocked = town.allows(option)
        return VStack(alignment: .leading, spacing: 8) {
            Text(t("deskStudyUnlock")).instrument(13, weight: .bold).foregroundStyle(dim)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(option.branches, id: \.self) { branch in
                    let asset = BuildingAsset(branch.primary.principal, branch.preferredSize, branch: branch)
                    let highlight = desk.requested?.specialization == branch
                    Button { desk.open(.asset(asset), in: s) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: asset.group.symbol).foregroundStyle(tint)
                            Text(t(branch.label)).instrument(12.5)
                            Spacer(minLength: 4)
                            Image(systemName: unlocked ? "arrow.up.right" : "lock.fill")
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(unlocked ? StudioPalette.aqua : dim)
                        }.padding(.horizontal, 11).frame(height: 40)
                            .recess(10, selected: highlight, color: tint)
                    }.buttonStyle(TouchPoint(quiet: true)).disabled(!unlocked)
                        .help(t(unlocked ? "deskQuickBuild" : "deskLocked"))
                }
            }
        }
    }

    @ViewBuilder private var path: some View {
        let pending = option.outstanding(in: town)
        if pending.count > 1 {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(t("deskStudyPath")).instrument(13, weight: .bold)
                    Spacer()
                    Text(t("deskStudyCost") + "  \(pending.reduce(0) { $0 + $1.points })").instrument(12)
                }.foregroundStyle(dim)
                ForEach(Array(pending.enumerated()), id: \.element) { i, node in
                    Button { choose(node) } label: {
                        HStack {
                            Text("\(i + 1)").instrument(12, weight: .bold).foregroundStyle(tint).frame(width: 22)
                            Text(t(node.rawValue)).instrument(12.5)
                            Spacer()
                            Text("\(node.points)").instrument(12)
                        }.padding(.horizontal, 9).frame(height: 28)
                    }.buttonStyle(TouchPoint(quiet: true))
                }
            }
        }
    }
}
