import SwiftUI
import CivicCore

extension HUD {
    func degreeLength(_ degree: UniversityDegree, researchMasters: Bool = false) -> String {
        let goal = degree.goal(researchMasters: researchMasters)
        let first = Int(goal.minDays) / AcademicYear.days
        let last = Int(goal.maxDays) / AcademicYear.days
        let span = last == 0 ? "\(first)" : "\(first)–\(last)"
        return span + " " + t(first == 1 && last == 0 ? "uniOneYear" : "uniYears")
    }

    func requirements(_ degree: UniversityDegree, researchMasters: Bool = false, students: Int? = nil) -> some View {
        let goal = degree.goal(researchMasters: researchMasters)
        let label = degree == .doctorate ? (researchMasters ? "uniWithResearch" : "uniOtherEntry") : "uniDuration"
        return VStack(alignment: .leading, spacing: 5) {
            let count = students.map { "\($0) " + t($0 == 1 ? "uniOneStudent" : "uniPeople") + "  ·  " } ?? ""
            row(label, count + degreeLength(degree, researchMasters: researchMasters), StudioPalette.lavender)
            HStack {
                Text(t("uniCredits") + " \(goal.credits)")
                Spacer(minLength: 3)
                Text(t(degree.practical) + " \(goal.practice)")
            }.instrument(11.6).foregroundStyle(dim)
        }
    }
}

extension UniversityPanel {
    private func plan(_ degree: UniversityDegree, _ key: WritableKeyPath<DegreePlan, Int>) -> Binding<Int> {
        Binding(get: { year.policy[degree][keyPath: key] }, set: { value in
            s.configureCampus(campus.id) { $0.college?.policy[degree][keyPath: key] = value }
        })
    }

    @ViewBuilder var admissions: some View {
        let degree = s.campus.degree
        let roll = register.rolls[degree] ?? DegreeRoll()
        let allowed = offer.capacity(for: degree)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible())], spacing: 5) {
            ForEach(UniversityDegree.allCases, id: \.self) { option in
                let count = register.rolls[option]?.enrolled ?? 0
                let selected = option == degree
                Button { selectedStudent = nil; s.campus.degree = option } label: {
                    HStack(spacing: 5) {
                        Image(systemName: option.symbol).font(.system(size: 12))
                        Text(t(option.label)).instrument(12.3)
                        Spacer(minLength: 0)
                        Text(count.formatted()).instrument(11.6).opacity(selected ? 0.9 : 0.76)
                    }.padding(.horizontal, 8).frame(minHeight: 32)
                }.buttonStyle(TouchPoint(on: selected, hue: tone))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help(t("uniCurrentRoll") + "  " + count.formatted())
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            if degree == .doctorate {
                h.requirements(degree, researchMasters: true, students: roll.priorResearch)
                Divider()
            }
            h.requirements(degree, students: degree == .doctorate ? roll.enrolled - roll.priorResearch : nil)
            panel.note(degree.label + "Help")
        }.padding(10).recess(11)
        if allowed == 0 && year.policy[degree].intake > 0 { eligibility(degree) }
        panel.separator("uniIntake", "person.badge.plus")
        h.row("uniProgrammePlaces", "\(roll.enrolled) / \(allowed)", tone)
        if roll.waitlisted > 0 { h.row("uniWaiting", roll.waitlisted.formatted(), StudioPalette.amber) }
        if roll.unaffordable > 0 { h.row("uniPricedOut", roll.unaffordable.formatted(), StudioPalette.amber) }
        h.intSlider("uniIntakeRate", plan(degree, \.intake), 0...100, 5)
        h.intSlider("uniDailyFee", plan(degree, \.fee), 0...120, 1, " ₣")
        panel.note(year.policy[degree].intake == 0 ? "uniTeachOut" : "uniSharedSeats")
        if let id = currentStudent(degree, roll: roll), let study = s.city.people.study(id) {
            student(id, study, count: roll.enrolled)
        }
        h.row("uniAllJoined", roll.joined.formatted())
        h.row("uniAllGraduates", roll.graduates.formatted(), accent)
        if roll.expired > 0 { h.row("uniExpiredCount", roll.expired.formatted(), StudioPalette.amber) }
        if let id = roll.alumnus, s.city.people.find(id) != nil {
            person("uniLatestGraduate", id: id)
        }
        panel.separator("uniAid", "hand.raised.fill")
        h.intSlider("uniWaiver", setting(\.policy.waiver), 0...100, 5)
        h.row("uniWaived", h.preciseMoney(current.budget.waived))
        panel.note("uniAidHint")
    }

    private func currentStudent(_ degree: UniversityDegree, roll: DegreeRoll) -> Int? {
        for candidate in [selectedStudent, roll.student] {
            if let id = candidate, s.city.people.study(id)?.degree == degree,
               let site = s.city.people.card(id)?.campus, units.contains(where: { $0.id == site }) {
                return id
            }
        }
        return nil
    }

    private func browse(_ id: Int, direction: Int32) {
        let sites = units.compactMap { $0.teachingSeats > 0 ? Int32($0.id) : nil }
        selectedStudent = s.city.people.classmate(in: s.campus.degree, sites: sites, after: id, direction: direction)
    }

    private func student(_ id: Int, _ study: FelStudy, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                if count > 1 { h.icon("uniPrevious", "chevron.left") { browse(id, direction: -1) } }
                person("uniStudentFile", id: id)
                if count > 1 { h.icon("uniNext", "chevron.right") { browse(id, direction: 1) } }
            }
            h.studyProgress(study)
        }.padding(10).recess(12)
    }

    private func person(_ label: String, id: Int) -> some View {
        Button {
            s.changeManagement(5)
            s.observe(id)
        } label: {
            HStack {
                Image(systemName: "person.text.rectangle.fill")
                Text(t(label))
                Spacer()
                Text("#\(id)")
                Image(systemName: "chevron.forward")
            }.instrument(12.5).padding(.horizontal, 8).frame(minHeight: 30)
        }.buttonStyle(TouchPoint())
    }

    @ViewBuilder private func eligibility(_ degree: UniversityDegree) -> some View {
        if offer.classrooms.isEmpty {
            panel.note("uniStart")
            if degree == .mfa { place(.artsStudio, subject: .performingArts) }
            else if degree.research { place(.labSchool, subject: .lifeSciences) }
            else { place(.facultyBlock, subject: degree == .mba ? .businessSchool : .computing) }
        } else if offer.staff == 0 {
            panel.note("uniRecruit")
        } else if degree.research && year.researchGrant == 0 {
            panel.note("uniNoGrant")
            link("researchFunding", .uniResearch)
        } else if offer.classrooms.contains(where: { offer.supported(degree, at: $0) > 0 }) {
            panel.note("uniIntakeSmall")
        } else if degree == .mba && !offer.subjects.contains(.businessSchool) {
            panel.note("uniBusinessHint")
            reassign(.businessSchool, in: units.filter { $0.wing?.unit == .facultyBlock })
            place(.facultyBlock, subject: .businessSchool)
        } else if degree == .mfa && !offer.classrooms.contains(where: { site in
            site.wing?.unit == .artsStudio && [.designStudio, .performingArts].contains(site.wing?.faculty)
        }) {
            panel.note("uniStudioHint")
            reassign(.performingArts, in: units.filter { $0.wing?.unit == .artsStudio })
            place(.artsStudio, subject: .performingArts)
        } else if degree.research {
            panel.note("uniFacilities")
            if !offer.laboratory { place(.labSchool, subject: .lifeSciences) }
            if !offer.library { place(.readingRoom) }
            link("uniResearch", .uniResearch)
        } else if degree == .taughtMaster && offer.subjects.isEmpty {
            place(.facultyBlock, subject: .humanities)
        } else {
            panel.note("uniIntakeSmall")
        }
    }

    @ViewBuilder private func reassign(_ subject: Subject, in buildings: [Lot]) -> some View {
        if !buildings.isEmpty {
            Button {
                let selection = Binding<Int>(get: { 0 }, set: { id in
                    guard let site = s.city.town.lots.first(where: {
                        $0.id == id && $0.wing?.campus == campus.id && $0.wing?.unit.faculty == true
                    }) else { return }
                    s.amendWing(site, subject: subject)
                })
                let byID = Dictionary(uniqueKeysWithValues: buildings.map { ($0.id, $0) })
                s.presentOptions(t("uniReassign") + " · " + t(subject.rawValue), hint: t("uniReassignHelp"),
                                 selection, buildings.map(\.id)) { id in
                    guard let site = byID[id], let wing = site.wing else { return GameOption("—", "building.2") }
                    let from = wing.faculty.map { t($0.rawValue) } ?? t("fieldOfStudy")
                    let to = t(subject.rawValue)
                    let count = site.settlement?.enrolled ?? 0
                    return GameOption(from + " → " + to, "arrow.triangle.2.circlepath",
                                      t("uniLocal") + "  \(count)", art: wing.unit.artwork, hue: tone, badge: "#\(id)")
                }
            } label: {
                Label(t("uniReassign") + " · " + t(subject.rawValue), systemImage: "arrow.triangle.2.circlepath")
                    .instrument(12).frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(TouchPoint(on: true, hue: tone))
        }
    }
}
