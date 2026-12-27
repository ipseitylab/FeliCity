import Foundation
import FelicityContracts

extension InterfaceCheck {
    /// The Academy sample predates individual degrees. Let its residents
    /// apply before exercising the panel. Never modify the bundled save.
    static func universityChecks(_ s: Studio, show: (String) async throws -> Void) async throws {
        var city = try PlayableCity.academy.read()
        guard let index = city.town.estates.firstIndex(where: { $0.college != nil }) else {
            throw Violation("invalidCampus")
        }
        let id = city.town.estates[index].id
        if let hall = city.town.lots.firstIndex(where: { $0.wing?.campus == id && $0.wing?.unit == .residenceHall }) {
            city.town.lots[hall].campus = CivicBuilding(enabled: false)
        }
        city.town.campuses?[index].college?.policy.rentGrant = 16
        try CampusInspection.advance(&city, hours: (6 - city.town.hour % 24 + 23) % 24 + 8)
        try s.changeCity(city)
        s.showMaps = false
        s.paused = true
        s.panel = true
        s.sun = 3.58
        let college = s.city.town.estates[index]
        guard let year = college.college, year.enrolled > 0, year.valid else { throw Violation("invalidCampus") }
        print("University • \(year.enrolled) locals • \(year.exchange) visitors • \(year.register.housing)")
        s.manageUniversity(college, page: .uniOverview)
        s.viewRig.camera = s.city.rig.marks[2]
        s.viewRig.camera.focus.x -= 66
        try await show("uni-overview")
        for degree in UniversityDegree.allCases {
            s.campus.universityPage = .uniDegrees
            s.campus.degree = degree
            try await show("uni-" + String(describing: degree))
        }
        s.campus.universityPage = .uniHousing
        let before = s.city.town.balance
        s.configureCampus(id) { $0.college?.policy.rentGrant = 0 }
        try await show("uni-without-grant")
        s.configureCampus(id) { $0.college?.policy.rentGrant = 16 }
        try await show("uni-housing")
        guard s.city.town.balance == before, s.activeEstate?.college?.policy.rentGrant == 16 else {
            throw Violation("university preview")
        }
        s.campus.universityPage = .uniResearch
        try await show("uni-research")
        s.campus.universityPage = .uniSports
        try await show("uni-sports")
        let priority: [UniversityDegree] = [.doctorate, .researchMaster, .taughtMaster, .mfa, .bachelor]
        if let actor = priority.compactMap({ year.register.rolls[$0]?.student }).first,
           s.city.people.study(actor) != nil {
            s.changeManagement(5)
            s.observe(actor)
            try await show("uni-transcript")
        } else { throw Violation("student record") }
        guard s.words.missing.isEmpty else { throw Violation("University localization \(s.words.missing)") }
    }
}
