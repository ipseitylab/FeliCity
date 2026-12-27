import CivicCore
import SwiftUI

extension HUD {
    func qualification(_ resident: Resident) -> String {
        if let degree = s.city.people.study(resident.number)?.awarded { return t(degree.awardLabel) }
        return t(["noDiploma", "fundamentals", "highSchool", "associate", "degreeHolder"][clamp(resident.degree, 0, 4)])
    }

    @ViewBuilder func studyProgress(_ study: FelStudy) -> some View {
        if let degree = study.degree {
            let goal = study.goal
            let hasMaster = study.hasResearchMaster
            let duration = degreeLength(degree, researchMasters: hasMaster)
            let path = degree == .doctorate ? (hasMaster ? "uniWithResearch" : "uniOtherEntry") : "uniDuration"
            row(path, duration, StudioPalette.lavender)
            let days = Int(study.days)
            let total = max(Int(goal.minDays), Int(goal.maxDays))
            row("uniStudyDays", "\(days) / \(total) " + t("dayShort"))
            transcriptBar("uniCredits", study.credits, goal.credits, accent)
            transcriptBar(degree.practical, study.practice, goal.practice, StudioPalette.lavender)
            if degree == .doctorate {
                if days < goal.minDays {
                    row("uniDefenceOpens", "\(Int(goal.minDays) - days + 1) " + t("dayShort"))
                } else if study.credits >= goal.credits && study.practice >= goal.practice {
                    row("uniDefence", t("uniReady"), accent)
                } else {
                    row("uniTimeLeft", "\(Int(goal.maxDays) - days + 1) " + t("dayShort"), StudioPalette.amber)
                }
            }
        }
    }

    private func transcriptBar(_ label: String, _ done: UInt8, _ goal: UInt8, _ color: Color) -> some View {
        VStack(spacing: 4) {
            row(label, "\(done) / \(goal)")
            ProgressView(value: Double(done), total: Double(max(1, goal))).tint(color)
                .accessibilityLabel(t(label))
        }
    }

    @ViewBuilder func universityRecord(_ student: Resident, _ card: FelCard) -> some View {
        if let study = s.city.people.study(student.number) {
            VStack(alignment: .leading, spacing: 8) {
                title("uniStudentFile", "graduationcap.fill")
                if let award = study.awarded { row("uniAward", t(award.awardLabel), accent) }
                ForEach(UniversityDegree.allCases, id: \.self) { prior in
                    if prior != study.awarded && (study.history & (1 << (prior.rawValue - 1))) != 0 {
                        row("uniEarlierAward", t(prior.awardLabel))
                    }
                }
                if study.expired {
                    Text(t("uniExpired")).font(.caption).foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let degree = study.degree {
                    row("uniStudying", t(degree.label), StudioPalette.lavender)
                    studyProgress(study)
                    if study.grant > 0 { row("uniRentSupport", preciseMoney(Int64(study.grant)), accent) }
                    if card.campus == 0 {
                        Text(t("uniOnLeave")).font(.caption).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
                    } else if let site = town.lots.first(where: { $0.id == card.campus }),
                              let wing = site.wing, let campus = town.estates.first(where: { $0.id == wing.campus }) {
                        if let subject = wing.faculty { row("fieldOfStudy", t(subject.rawValue)) }
                        HStack {
                            chip("manageCampus", false) { s.manageUniversity(campus, page: .uniDegrees, degree: degree) }
                            chip("uniJourney", false) { s.inspectPath(student, center: false, school: true) }
                        }
                    }
                }
            }.padding(10).recess(11)
        }
    }
}
