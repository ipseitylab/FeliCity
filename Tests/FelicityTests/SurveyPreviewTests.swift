import Foundation
import CoreGraphics
import Testing
import simd
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct SurveyPreviewTests {
    @Test func frameRoundTripsAndStaysWithinTheWorld() {
        for point: V2 in [.zero, [-200,-40], [16378,16378], [-16378,16000], [0,-16378]] {
            let zoom = SurveyFrame.neighbourhood(point, hub: point * 0.94, district: 1400)
            for frame in [SurveyFrame.region, zoom] {
                #expect(simd_reduce_min(frame.corner) >= -WorldScale.half)
                #expect(simd_reduce_max(frame.corner + frame.span) <= WorldScale.half)
                let xy = frame.project(point, side: 513)
                #expect(distance(frame.position(xy, side: 513), point) < 0.01)
            }
        }
        #expect(SurveyFrame.region.position(CGPoint(x: -20, y: 650), side: 512) == V2(-16378, 16378))
    }

    @Test func galleryAndRoutesMatchTheSevenOpeningSurveys() throws {
        for preset in try MapCatalogue.bundled() {
            let preview = try #require(LandscapePreview.thumbnail(preset))
            #expect(preview.width == preview.height)
            let sheet = try SurveySheet(preset)
            var land = sheet.ground()
            let start = preset.layout.blocks == 0 ? preset.start : preset.layout.center
            let overlays = try SurveyRoutes(MapProject(preset), land: &land)
            let hub = try #require(overlays.hub)
            #expect(overlays.lines[.slip]?.count == 8)
            for position in [start, hub] {
                let xy = overlays.frame.project(position, side: 700)
                #expect(CGRect(x: 0, y: 0, width: 700, height: 700).contains(xy))
            }
            try compareRoads(overlays, sheet: sheet)
        }
    }

    private func compareRoads(_ overlay: SurveyRoutes, sheet: SurveySheet) throws {
        let prepared = try CityGenerator.layout(sheet, seedTraffic: false)
        for kind in RoadClass.allCases {
            let lines = prepared.city.plan.roads.filter { $0.section.kind == kind }.map { $0.path.map(\.plane) }
            #expect((overlay.lines[kind] ?? []) == lines, Comment(rawValue: sheet.manifest.id + " " + kind.rawValue))
        }
    }

    @Test func authoredLandscapeKeepsItsRoadsAndEditedWater() throws {
        var land = Land.valley()
        var plan = Felicity.Plan()
        try plan.make(.straight, [[-400,0], [-200,0]], .preset(.street), land)
        let region = SurveyFrame(corner: [-256,-256], span: 512)
        let dry = try #require(LandscapePreview.make(land, zone: .Cw, frame: region, side: 64))
        let point = V2(-196, 4)
        land.water[Land.index(point)] = V4(12, 0, 0, 0)
        let saved = MapProject(mapFrom: City(land: land, plan: plan), title: "Harbour")
        let lines = try SurveyRoutes(saved, land: &land).lines
        #expect(lines[.street]?.count == 1)
        #expect(lines[.freeway] == nil)
        let wet = try #require(LandscapePreview.make(land, zone: .Cw, frame: region, side: 64))
        let before = try #require(dry.dataProvider?.data as Data?)
        let after = try #require(wet.dataProvider?.data as Data?)
        #expect(before != after)
    }
}
