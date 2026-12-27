import SwiftUI

struct DeskToday: View {
    @ObservedObject var s: Studio
    @ObservedObject var desk: CityDesk
    private var town: Town { s.city.town }
    private var h: HUD { HUD(s: s) }
    private func t(_ key: String) -> String { s.text(key) }
    private func open(_ target: CityDestination) { desk.open(target, in: s) }

    var body: some View {
        VStack(spacing: 17) {
            summary
            HStack(alignment: .top, spacing: 17) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(t("deskAttention")).instrument(15, weight: .bold)
                        Text(String(desk.problems.count)).instrument(12).foregroundStyle(dim)
                        Spacer()
                        Button { open(.page(8)) } label: {
                            Label(t("cityBulletins"), systemImage: "bell.fill").instrument(12)
                                .padding(.horizontal, 10).frame(height: 27)
                        }.buttonStyle(TouchPoint())
                    }.padding(.trailing, 7)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if desk.problems.isEmpty { allClear }
                            ForEach(desk.problems) { problem in issue(problem) }
                            if desk.underConstruction > 0 { construction }
                            if desk.problems.isEmpty || s.city.decor.goal > 0 { scenario }
                            if desk.problems.isEmpty { research }
                        }.padding(.trailing, 7)
                    }
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        if desk.steps.count < DistrictStep.allCases.count {
                            checklist
                        } else {
                            services
                        }
                        if !desk.problems.isEmpty { research }
                        if !desk.problems.isEmpty && s.city.decor.goal == 0 { scenario }
                    }.padding(.trailing, 7)
                }
                .frame(width: 333)
            }
        }.padding(.horizontal, 21).padding(.top, 18).padding(.bottom, 12)
    }

    private var summary: some View {
        let net = town.revenue - town.expenses
        let rate = ScenarioProgress.reliability(town)
        let measured = (town.reports?[.electricity].requested ?? 0) > 0 && (town.reports?[.drinking].requested ?? 0) > 0
        return HStack(spacing: 10) {
            metric("deskCitizenCount", town.population.formatted(.number.locale(s.activeLocale)), "person.2.fill",
                   StudioPalette.sky, .page(5))
            metric("happiness", town.population == 0 ? "—" : "\(Int((town.happiness * 100).rounded()))%", "face.smiling",
                   StudioPalette.lavender, .layer(.happiness))
            metric("deskDailyNet", h.compactMoney(net), "chart.xyaxis.line", net < 0 ? StudioPalette.coral : StudioPalette.meadow, .reports)
            metric("deskReliability", measured ? "\(rate)%" : "—", "bolt.fill",
                   measured && rate < 90 ? StudioPalette.amber : StudioPalette.aqua, .page(4))
                .help(t("deskReliabilityHelp"))
        }
    }

    private func metric(_ key: String, _ value: String, _ icon: String, _ color: Color, _ action: CityDestination) -> some View {
        Button { open(action) } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: icon).foregroundStyle(color)
                    Text(t(key)).instrument(12, weight: .medium).foregroundStyle(dim)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)).foregroundStyle(dim)
                }
                Text(value).instrument(22, weight: .bold).foregroundStyle(color)
            }.padding(.horizontal, 15).frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                .background(color.opacity(0.068), in: RoundedRectangle(cornerRadius: 14))
                .recess(14)
        }.buttonStyle(TouchPoint(radius: 14, quiet: true))
    }

    private var allClear: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(StudioPalette.meadow)
            VStack(alignment: .leading, spacing: 5) {
                Text(t("deskQuiet")).instrument(14)
                Text(t("deskQuietNote")).font(.system(size: 12.5)).foregroundStyle(dim)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(15).recess(13)
    }

    private func issue(_ issue: DeskProblem) -> some View {
        let color = issue.urgent ? StudioPalette.coral : StudioPalette.amber
        let deficit = issue.id == CityTopic.fiscalShortfall.label
        let incident = issue.id == CityTopic.incidentWatch.label
        let amount = deficit ? h.compactMoney(issue.number) :
            (incident ? (issue.number > 0 ? "\(issue.number) h" : t("response")) : issue.number.formatted(.number.locale(s.activeLocale)))
        return HStack(alignment: .center, spacing: 7) {
            Button { open(issue.destination) } label: {
                HStack(spacing: 11) {
                    Image(systemName: issue.icon).foregroundStyle(color).font(.system(size: 15, weight: .semibold))
                        .frame(width: 32, height: 32).background(color.opacity(0.11), in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(t(issue.id)).instrument(13.5, weight: .bold)
                            Text(amount).instrument(13, weight: .bold).foregroundStyle(color)
                        }
                        Text(t(issue.hint)).font(.system(size: 12)).foregroundStyle(dim)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: deficit ? "chart.xyaxis.line" : "scope").foregroundStyle(color)
                }.padding(.leading, 11).padding(.trailing, 8).padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(TouchPoint(radius: 11, quiet: true))
                .help(t(deficit ? "deskLedger" : "deskSubject"))
            if let target = issue.alternative, let label = issue.secondaryLabel {
                Button { open(target) } label: {
                    Text(t(label)).instrument(11.6).padding(.horizontal, 9).frame(height: 30)
                }.buttonStyle(TouchPoint()).frame(maxWidth: 107).padding(.trailing, 7)
            }
        }.recess(12)
    }

    private var construction: some View {
        HStack(spacing: 9) {
            Image(systemName: "hammer.fill").foregroundStyle(StudioPalette.sky)
            Text(t("deskWaiting")).instrument(12)
            Text(String(desk.underConstruction)).instrument(14, weight: .bold)
            Spacer()
            Text(t("deskNextOpening")).instrument(11.5, weight: .medium).foregroundStyle(dim)
            Text("\(desk.nextOpening ?? 0) h").instrument(13)
        }.padding(13).recess(11)
    }

    private var checklist: some View {
        let next = DistrictStep.allCases.first { !desk.steps.contains($0) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(t("deskFirst")).instrument(15, weight: .bold)
                Spacer()
                Text("\(desk.steps.count) / \(DistrictStep.allCases.count)").instrument(12).foregroundStyle(StudioPalette.aqua)
            }.frame(minHeight: 27)
            ProgressView(value: Double(desk.steps.count), total: Double(DistrictStep.allCases.count))
                .tint(StudioPalette.aqua).padding(.vertical, 3)
            ForEach(DistrictStep.allCases, id: \.self) { step in
                let done = desk.steps.contains(step)
                let active = step == next
                Button { open(.first(step)) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(done ? StudioPalette.meadow : active ? StudioPalette.aqua : dim)
                        Text(t(step.title)).instrument(12.5).foregroundStyle(done ? dim : StudioPalette.paper)
                        Spacer()
                        if active { Text(t("deskGuideNext")).instrument(11.5).foregroundStyle(StudioPalette.aqua) }
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(dim)
                    }.padding(.horizontal, 10).frame(height: 31).recess(9, selected: active, color: StudioPalette.aqua)
                }.buttonStyle(TouchPoint(quiet: true)).help(t(step.hint))
            }
            if let next {
                Text(t(next.hint)).font(.system(size: 12.5)).foregroundStyle(dim).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            }
        }
    }

    private var services: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(t("deskCapacity")).instrument(15, weight: .bold).frame(minHeight: 27)
            ForEach([UtilityBand.electricity, .drinking, .sewer, .heat, .telemetry], id: \.self) { band in
                let data = town.reports?[band]
                let used = data?.used ?? 0, required = data?.requested ?? 0
                let fraction = required > 0 ? min(1, Double(used) / Double(required)) : 0
                let color = required == 0 ? dim : fraction >= 0.95 ? StudioPalette.aqua : StudioPalette.amber
                Button { open(.page(4)) } label: {
                    HStack(spacing: 10) {
                        Text(t(band.title)).instrument(12.5).frame(width: 98, alignment: .leading)
                        ProgressView(value: fraction).tint(color)
                        Text(required > 0 ? "\(Int(100 * fraction))%" : "—").instrument(12).foregroundStyle(color)
                            .frame(width: 42, alignment: .trailing)
                    }.padding(.horizontal, 7).frame(height: 28)
                }.buttonStyle(TouchPoint(quiet: true))
            }
        }.padding(.bottom, 3)
    }

    private var research: some View {
        Button { desk.select(.development, in: s) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(t("deskDevelopment"), systemImage: "lightbulb.fill").instrument(13.5, weight: .bold)
                        .foregroundStyle(StudioPalette.lavender)
                    Spacer()
                    Text(t("deskStudyCount") + "  \(town.points)").instrument(11.5)
                    Image(systemName: "chevron.right").font(.system(size: 10))
                }
                Text(t("deskGrowthHelp")).font(.system(size: 12)).foregroundStyle(dim)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }.padding(13).recess(12)
        }.buttonStyle(TouchPoint(radius: 12, quiet: true))
    }

    private var scenario: some View {
        let active = s.city.decor
        let started = active.goal > 0
        return Button { open(.craft(.scenario)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(t(started ? "target" : "scenario"), systemImage: "flag.checkered").instrument(13.5, weight: .bold)
                        .foregroundStyle(StudioPalette.sky)
                    Spacer()
                    if started {
                        Text("\(town.population) / \(active.goal)").instrument(13)
                    } else { Text(t("beginScenario")).instrument(12) }
                    Image(systemName: "chevron.right").font(.system(size: 10))
                }
                if started {
                    ProgressView(value: min(1, Double(town.population) / Double(active.goal))).tint(StudioPalette.sky)
                    HStack {
                        if active.outcome == 0 {
                            Text(t("deadline") + "  \(max(0, active.deadline - town.day)) " + t("days"))
                            Spacer()
                            if let progress = active.challenge { Text("\(progress.elapsed) / \(progress.rules.consecutive) h") }
                        } else { Text(t(active.outcome > 0 ? "succeeded" : active.challenge?.failedTarget ?? "lost")) }
                    }.instrument(11.5).foregroundStyle(dim)
                }
            }.padding(13).recess(12)
        }.buttonStyle(TouchPoint(radius: 12, quiet: true))
    }
}
