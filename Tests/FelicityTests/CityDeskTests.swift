import FelicityContracts
import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Suite(.serialized) @MainActor
struct CityDeskTests {
    private func studio() throws -> Studio {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        var c = try StopContinuityTests().bus()
        c.town.lines[0].name = "北门·Café"
        c.town.districts[1].name = "西苑"
        try s.changeCity(c)
        s.inspectMap()
        return s
    }

    @Test func searchEitherLanguageAndKeepUnfinishedWork() throws {
        let s = try studio()
        s.paused = false
        s.speed = 5
        s.changeTool(.road)
        s.anchors = [[21, 24]]
        let version = s.modelEpoch
        let before = s.city.tick
        s.openDesk()
        let d = try #require(s.desk)
        #expect(!s.simulationRunning && !s.paused)
        #expect(s.words.missing.isEmpty)
        d.search("ｍｅｔｒｏ", in: s)
        #expect(!d.results.isEmpty)
        d.search("市区公交", in: s)
        #expect(d.results.contains { $0.target == .lineType(.bus) })
        d.search("北门 cafe", in: s)
        try #require(d.results.first?.target == .line(1))
        d.activate(in: s)
        #expect(d.pending == .line(1) && s.desk === d)
        #expect(s.anchors.count == 1 && s.tool == .road)
        s.back()
        #expect(d.pending == nil && s.desk === d)
        s.back()
        #expect(s.anchors.count == 1 && s.desk == nil && s.simulationRunning && s.speed == 5)
        #expect(s.city.tick == before && s.modelEpoch == version)
        d.open(.page(3), in: s)
        #expect(s.tool == .road)
        s.openDesk(.directory)
        let again = try #require(s.desk)
        again.search("北门 cafe", in: s)
        try #require(again.results.first?.target == .line(1))
        again.activate(in: s)
        again.open(.page(8), in: s, confirmed: true)
        #expect(s.tool == .road)
        again.open(.line(1), in: s, confirmed: true)
        #expect(s.desk == nil && s.tool == .manage && s.page == 1 && s.transit.selected == 1 && s.anchors.isEmpty)
        #expect(s.city.town.lines.count == 1 && s.modelEpoch == version)
    }

    @Test func everyItemHasTextAndNavigationNeverBuilds() throws {
        let s = try studio()
        let count = s.city.town.lots.count
        let cash = s.city.town.balance
        let roads = s.city.plan.roads.count
        let lines = s.city.town.lines.count
        for zh in [true, false] {
            s.chinese = zh
            let directory = CityDirectory(s)
            #expect(directory.items.count > 300)
            #expect(directory.items.allSatisfy { !$0.title.isEmpty && !$0.subtitle.isEmpty })
            #expect(s.words.missing.isEmpty)
            let selected = directory.search("西苑", group: .places, in: s)
            #expect(selected.first?.target == .district(1))
            let street = directory.search("#1", group: .places, in: s)
            #expect(street.contains { $0.target == .street(1) })
            #expect(!directory.search("999999999999999999999999999", group: .places, in: s).contains { $0.target == .street(1) })
            for row in directory.items {
                s.follow(row.target)
                switch row.target {
                case .asset(let model):
                    if model.specialization?.areaOnly == true {
                        #expect(s.tool == .city && s.action == .zoneUpgrade && s.planning.focus == model.specialization)
                    } else {
                        #expect(s.tool == .city && s.action == .site && s.selectedAsset == model)
                    }
                case .layer(let mode): #expect(s.showInformation && s.activeLayer == mode)
                case .lineType(let kind): #expect(s.page == 1 && s.tool == .manage && s.lineType == kind)
                case .page(let i): #expect(s.tool == .manage && s.page == i)
                case .craft(let value): #expect(s.tool == .workshop && s.craft == value)
                case .roadMode(let mode): #expect(s.tool == .road && s.mode == mode)
                case .signals(let page): #expect(s.tool == .traffic && s.director.page == page)
                default: break
                }
            }
        }
        #expect(s.city.town.lots.count == count && s.city.town.balance == cash)
        #expect(s.city.plan.roads.count == roads && s.city.town.lines.count == lines)
        #expect(!s.armed && !s.canUndo && !s.dirty)
    }

    @Test func aLockedAssetLeadsToPrerequisitesThenTheExactTool() throws {
        let s = try studio()
        s.city.town = Town()
        s.city.town.xp = 8100
        s.paused = true
        s.openDesk(.directory)
        let desk = try #require(s.desk)
        let project = SpecialUse.researchPark
        let asset = BuildingAsset(project.primary.principal, project.preferredSize, branch: project)
        let option = try #require(project.unlock)
        desk.open(.asset(asset), in: s)
        #expect(desk.tab == .development && desk.technology == option && s.desk === desk)
        #expect(s.city.town.points == 9 && s.city.town.development.isEmpty)
        for node in option.outstanding(in: s.city.town) {
            try #require(s.city.town.canStudy(node))
            s.study(node)
        }
        desk.open(.asset(asset), in: s)
        #expect(s.desk == nil && s.selectedAsset == asset && s.paused && !s.wholeRow)
        #expect(s.city.town.lots.isEmpty && s.city.town.development.contains(option.rawValue))
    }

    @Test func diagnosticsDoNotPersistAfterARepair() throws {
        var c = try StopContinuityTests().bus()
        var first = Lot(id: 1, kind: .apartment, center: [-100, -16], tangent: [1, 0], road: 1, index: 5, district: 0, born: 0)
        first.delivery = Availability(electric: 0.72, water: 0.7)
        var second = first
        second.id = 2
        second.center = [100, -16]
        second.residents = 12
        second.delivery = Availability(electric: 0.1, water: 1)
        var site = first
        site.id = 3
        site.born = c.town.hour
        c.town.lots = [first, second, site]
        c.town.lines[0].callsAt?[1].problem = .postRemoved
        let report = DeskProblem.summary(c)
        let shortage = try #require(report.problems.first { $0.id == "deskPower" })
        #expect(shortage.number == 2 && shortage.destination == .site(2))
        #expect(report.sites == 1 && report.hours == 3)
        #expect(report.problems.contains { $0.destination == .line(1) })
        #expect(report.problems.contains { $0.alternative == .layer(.waterGrid) && $0.number == 1 })
        c.town.lines[0].callsAt?[1].problem = nil
        for i in c.town.lots.indices { c.town.lots[i].delivery = Availability(electric: 1, water: 1) }
        #expect(DeskProblem.summary(c).problems.isEmpty)
    }
}
