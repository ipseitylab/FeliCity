import SwiftUI

struct UniversityPanel: View {
    @ObservedObject var s: Studio
    @State var selectedStudent: Int?
    let campus: Campus
    let year: AcademicYear
    let units: [Lot]
    let offer: UniversityOffer

    init(s: Studio, campus: Campus, year: AcademicYear) {
        self.s = s
        self.campus = campus
        self.year = year
        let buildings = s.city.town.members(campus.id)
        units = buildings
        offer = UniversityOffer(year, active: buildings.filter { $0.campusOpen(at: s.city.town.hour) })
    }

    var panel: CampusPanel { CampusPanel(s: s) }
    var h: HUD { HUD(s: s) }
    var tone: Color { StudioPalette.lavender }
    var page: UniversityPage { s.campus.universityPage }
    var register: UniversityRecords { year.register }
    var current: UniversityReview { register.current }
    var hour: Int { s.city.town.hour }
    func t(_ key: String) -> String { s.text(key) }

    func setting<T>(_ key: WritableKeyPath<AcademicYear, T>) -> Binding<T> {
        Binding(get: { year[keyPath: key] }, set: { value in
            s.configureCampus(campus.id) { $0.college?[keyPath: key] = value }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 4) {
                ForEach(UniversityPage.allCases, id: \.self) { tab in
                    Button { s.campus.universityPage = tab } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tab.symbol).font(.system(size: 13, weight: .medium))
                            Text(t(tab.rawValue)).instrument(11.2)
                        }.frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(TouchPoint(on: page == tab, hue: tone))
                        .accessibilityLabel(t(tab.rawValue))
                        .accessibilityAddTraits(page == tab ? .isSelected : [])
                }
            }
            switch page {
            case .uniOverview: overview
            case .uniDegrees: admissions
            case .uniHousing: housing
            case .uniResearch: research
            case .uniSports: athletics
            }
        }
    }

    func metric(_ key: String, _ value: String, _ color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t(key)).instrument(11.4, weight: .medium).foregroundStyle(dim)
            Text(value).instrument(18, weight: .bold).foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    func place(_ unit: CampusUnit, subject: Subject? = nil) -> some View {
        Button {
            s.selectUnit(unit)
            if let subject { s.campus.placement.faculty = subject }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill").foregroundStyle(tone)
                Text(t(unit.rawValue))
                if let subject { Text(t(subject.rawValue)).foregroundStyle(dim) }
                Spacer(minLength: 2)
                Text(h.compactMoney(unit.price)).foregroundStyle(StudioPalette.amber)
            }.instrument(12.2).padding(.horizontal, 10).frame(minHeight: 32)
        }.buttonStyle(TouchPoint())
    }

    func link(_ key: String, _ target: UniversityPage, _ value: String = "", degree: UniversityDegree? = nil) -> some View {
        Button {
            if let degree { s.campus.degree = degree }
            s.campus.universityPage = target
        } label: {
            HStack {
                Image(systemName: target.symbol).foregroundStyle(tone)
                Text(t(key))
                Spacer(minLength: 2)
                if !value.isEmpty { Text(value).foregroundStyle(StudioPalette.amber) }
                Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(dim)
            }.instrument(12.3).padding(.horizontal, 10).frame(minHeight: 33)
        }.buttonStyle(TouchPoint())
    }

    private var calendar: some View {
        let elapsed = max(0, hour - campus.founded) % AcademicYear.hours
        let day = elapsed / 24
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(t("teachingYear") + " \(year.cycle)").instrument(14.5, weight: .bold)
                Spacer()
                Text(t("academicTerm") + " \(day / 7 + 1)    ·    \(day + 1) / \(AcademicYear.days) " + t("dayShort"))
                    .instrument(11.5).foregroundStyle(dim)
            }
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { term in
                    let ratio = min(1, max(0, Double(elapsed - term * 168) / 168))
                    GeometryReader { proxy in
                        Capsule().fill(.white.opacity(0.12)).overlay(alignment: .leading) {
                            Capsule().fill(tone).frame(width: proxy.size.width * ratio)
                        }
                    }.frame(height: 5)
                }
            }.accessibilityHidden(true)
            HStack {
                metric("uniLocal", year.enrolled.formatted(), tone)
                metric("uniVisitors", year.exchange.formatted(), StudioPalette.sky)
                metric("academicQuality", "\(year.openness)%", accent)
            }
        }.padding(11).recess(12)
    }

    @ViewBuilder private var overview: some View {
        calendar
        if offer.classrooms.isEmpty {
            if units.contains(where: { $0.teachingSeats > 0 }) { panel.note("uniOpening") }
            else { panel.note("uniStart"); place(.facultyBlock, subject: .computing) }
        } else {
            h.row("uniTaughtPlaces", offer.staffedSeats.formatted())
            h.row("uniTeachingStaff", "\(offer.staff) / \(offer.jobs)")
            if let rate = current.attendance { h.row("uniAttendance", "\(rate)%") }
            if register.admissionsHour == nil { panel.note("uniAwaiting") }
            if offer.staff == 0 { panel.note("uniRecruit", StudioPalette.amber) }
            let pending = UniversityDegree.allCases.max { demand($0) < demand($1) } ?? .bachelor
            if demand(pending) > 0 {
                link("uniApplicants", .uniDegrees, t(pending.label) + "  \(demand(pending))", degree: pending)
            } else {
                link("uniManageDegrees", .uniDegrees)
            }
            if year.exchangeEnabled && register.housing.remaining > 0 {
                link("uniNeedHousing", .uniHousing, "\(register.housing.remaining)")
            }
        }
        panel.separator("uniReview", "chart.line.uptrend.xyaxis")
        HStack {
            metric("uniGraduates", current.graduates.formatted())
            metric("uniPublished", current.works.formatted())
            metric("campusCups", current.cups.formatted(), StudioPalette.amber)
        }
        let next = min(5, year.level + 1)
        let needed = UniversityReview.thresholds[next - 1]
        h.row("uniScore", "\(current.score) / \(needed)   ·   \(next) ★", tone)
        panel.note("uniRatingHelp")
        panel.separator("uniBudget", "banknote")
        budget(current.budget)
        panel.note("uniOtherCosts")
        if !register.history.isEmpty {
            panel.separator("uniArchive", "clock.arrow.circlepath")
            ForEach(register.history, id: \.year) { review in
                DisclosureGroup {
                    VStack(spacing: 7) {
                        h.row("academicQuality", "\(review.quality)%")
                        h.row("uniGraduates", review.graduates.formatted())
                        h.row("campusWorks", "\(review.works)  ·  +\(review.xp) XP")
                        h.row("campusCups", review.cups.formatted())
                        budget(review.budget)
                    }.padding(.vertical, 7)
                } label: {
                    HStack {
                        Text(t("teachingYear") + " \(review.year)")
                        Spacer()
                        Text("\(review.from) → \(review.to) ★").foregroundStyle(StudioPalette.amber)
                        Text(h.compactMoney(review.budget.net))
                    }.instrument(12)
                }
            }
        }
        h.row("uniAllGraduates", year.graduates.formatted())
    }

    private func demand(_ degree: UniversityDegree) -> Int {
        guard let data = register.rolls[degree] else { return 0 }
        return data.waitlisted + data.unaffordable
    }

    private func budget(_ bill: UniversityBudget) -> some View {
        VStack(spacing: 7) {
            h.row("uniFees", h.preciseMoney(bill.tuition))
            h.row("uniVisitFees", h.preciseMoney(bill.exchange))
            h.row("matchGate", h.preciseMoney(bill.gate))
            h.row("uniPaidGrants", h.preciseMoney(-bill.grants))
            h.row("researchFunding", h.preciseMoney(-bill.research))
            h.row("coachBudget", h.preciseMoney(-bill.coaching))
            Divider()
            h.row("uniOperatingNet", h.preciseMoney(bill.net), bill.net < 0 ? StudioPalette.amber : accent)
        }.padding(10).recess(11)
    }
}
