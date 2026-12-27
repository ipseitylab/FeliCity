import SwiftUI

extension UniversityPanel {
    @ViewBuilder var research: some View {
        let work = ResearchPlan(offer, kind: campus.kind, programs: year.programs,
                                exchange: year.exchange, rolls: register.rolls)
        let focus = year.policy.focus
        panel.separator("uniStaffPlan", "person.2.fill")
        Picker(t("uniStaffPlan"), selection: setting(\.policy.priority)) {
            ForEach(FacultyPriority.allCases, id: \.self) { item in
                Text(t(item.rawValue)).tag(item)
            }
        }.pickerStyle(.segmented).labelsHidden()
        h.row("uniTaughtPlaces", offer.staffedSeats.formatted())
        h.row("uniSupervision", "\(offer.supervision(focus))%", tone)
        panel.note("uniPriorityHelp")
        panel.separator("uniResearchPlan", "flask.fill")
        h.intSlider("researchFunding", setting(\.researchGrant), 0...200, 5)
        h.row("uniDailyResearch", h.preciseMoney(work.dailyCost))
        if !offer.subjects.isEmpty {
            Picker(t("uniFocus"), selection: setting(\.policy.focus)) {
                Text(t("uniEven")).tag(Subject?.none)
                ForEach(offer.subjects, id: \.self) { subject in
                    Text(t(subject.rawValue)).tag(Optional(subject))
                }
                if let focus, !offer.subjects.contains(focus) {
                    Text(t(focus.rawValue) + " · " + t("uniDormant")).tag(Optional(focus))
                }
            }
            panel.note("uniFocusHelp")
        }
        if year.researchGrant == 0 { panel.note("uniNoGrant", StudioPalette.amber) }
        if offer.subjects.isEmpty { panel.note("uniStart"); place(.labSchool, subject: .lifeSciences) }
        ForEach(offer.subjects, id: \.self) { subject in
            department(subject, rate: work.hourly[subject] ?? 0)
        }
        panel.separator("campusWorks", "books.vertical.fill")
        h.row("uniLifetimeWorks", year.works.formatted(), accent)
        h.row("uniYearXP", "+\(current.xp) XP", tone)
        if year.catalogue.isEmpty { panel.note("facultyHint") }
        ForEach(Array(year.catalogue.prefix(5).enumerated()), id: \.offset) { _, entry in
            HStack {
                Text(t(entry.subject.rawValue))
                Spacer()
                Text(t("dayShort") + " \(entry.hour / 24 + 1)").foregroundStyle(dim)
                Text("+\(entry.experience) XP").foregroundStyle(tone)
            }.instrument(12.2)
        }
        panel.note("uniFacilities")
        if !offer.library { place(.readingRoom) }
        if !offer.museum { place(.studyMuseum) }
        if !offer.laboratory && !offer.subjects.isEmpty { place(.labSchool, subject: .computing) }
    }

    private func department(_ subject: Subject, rate: Int) -> some View {
        let course = year.programs[subject] ?? TeachingProgram()
        let target = AcademicYear.publicationGoal
        let hours = max(0, target - course.progress + rate - 1) / max(1, rate)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                if year.policy.focus == subject { Image(systemName: "scope").foregroundStyle(tone) }
                Text(t(subject.rawValue)).instrument(13.5, weight: .bold)
                Spacer()
                Label("\(course.publications)", systemImage: "doc.plaintext").instrument(12).foregroundStyle(dim)
                if let site = offer.classrooms.first(where: { $0.wing?.faculty == subject }) {
                    h.icon("fieldOfStudy", "pencil") {
                        s.setEstateTool(.addFacilities)
                        s.siteID = site.id
                        s.jumpTo(site.center, range: 230)
                    }
                }
            }
            h.row("uniTeam", "\(course.staff)  ·  \(course.enrolled)")
            ProgressView(value: Double(min(target, course.progress)), total: Double(target)).tint(tone)
            h.row("uniNextPaper", rate == 0 ? t("uniDormant") : "≈ \(hours) h", rate > 0 ? accent : dim)
        }.padding(10).recess(11)
    }

    @ViewBuilder var athletics: some View {
        let season = year.athletics
        let event = season.sport
        let ground = offer.active.first { $0.wing?.unit == event.ground && $0.workers > 0 }
        let locked = season.fixture != nil && season.reserved > 0
        panel.separator("sportsSeason", "trophy.fill")
        Picker(t("sportsSeason"), selection: setting(\.athletics.sport)) {
            ForEach(VarsitySport.allCases, id: \.self) { sport in Text(t(sport.rawValue)).tag(sport) }
        }.labelsHidden().pickerStyle(.segmented).disabled(locked)
        if let ground {
            h.row(event.ground.rawValue, "#\(ground.id)  ·  \(event.capacity.formatted())", tone)
        } else if units.contains(where: { $0.wing?.unit == event.ground }) {
            panel.note("uniOpenVenue")
        } else {
            panel.note("needGround")
            place(event.ground)
        }
        if locked { panel.note("uniLockedGame", StudioPalette.amber) }
        VStack(alignment: .leading, spacing: 9) {
            h.intSlider("coachBudget", setting(\.athletics.coaching), 0...200, 5)
            Picker(t("matchDay"), selection: setting(\.athletics.weekday)) {
                ForEach(0...6, id: \.self) { i in Text(t("weekday\(i)")).tag(i) }
            }
            h.intSlider("kickoff", setting(\.athletics.matchHour), 13...21, 1, ":00")
            h.intSlider("studentTicket", ticket, 0...120, 1, " ₣")
        }.disabled(locked)
        if ground != nil && season.coaching > 0 {
            h.row("uniDailyCoaching", h.preciseMoney(season.dailyCost))
            h.row("nextMatch", "\(season.next(hour) - hour) h", tone)
            if season.fixture != nil {
                h.row("sportsArrived", "\(season.attended) / \(season.reserved)")
                h.row("matchGate", h.preciseMoney(season.gate), accent)
            }
        }
        panel.note("uniMatchHelp")
        if season.lastMatch != nil {
            panel.separator("uniLastGame", "sportscourt")
            if let result = season.lastReport {
                h.row(result.sport.rawValue, "\(season.home)  –  \(season.visitors)", tone)
                h.row("sportsArrived", "\(result.attended) / \(result.reserved)")
                h.row("matchGate", h.preciseMoney(result.gate), accent)
            } else { h.row("matchResult", "\(season.home)  –  \(season.visitors)") }
            h.row("uniPlayed", "\(season.tournaments)  ·  \(season.streak)")
            h.row("campusCups", String(season.trophies), StudioPalette.amber)
        }
    }

    private var ticket: Binding<Int> {
        Binding(get: { year.athletics.ticket / 100 }, set: { value in
            s.configureCampus(campus.id) { $0.college?.athletics.ticket = value * 100 }
        })
    }
}
