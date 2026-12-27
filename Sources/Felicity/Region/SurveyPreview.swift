import CoreGraphics
import Foundation
import simd
import FelicityContracts

/// Retain only centre lines, not a second simulation or network. In particular
/// a saved landscape owns its roads, even if the original motorway was removed.
struct SurveyRoutes: Sendable {
    let lines: [RoadClass: [[V2]]]
    let hub: V2?
    let frame: SurveyFrame

    init(_ project: MapProject, land: inout Land) throws {
        let spec = project.manifest
        let district = Subdivision(spec)
        let settled = district.blocks > 0 && project.backdrop == nil
        let start = settled ? district.center : spec.start
        var plan = Plan()
        if let landscape = project.backdrop {
            plan = landscape.city.plan
        } else if settled {
            let districtRoads = try CityGenerator.districtRoads(spec, survey: district, land: &land, plan: &plan)
            if !plan.roads.contains(where: { $0.crossOrders?.isEmpty == false }) {
                _ = try plan.regionalAccess(land: land, start: start, preferred: districtRoads.busSections.first)
            }
        } else {
            var town = Town(sandbox: false)
            town.hour = 11
            _ = try plan.foundingRoads(spec, land: land, town: &town, authored: false)
        }
        try Task.checkCancellation()
        var paths = [RoadClass: [[V2]]]()
        for road in plan.roads {
            paths[road.section.kind, default: []].append(road.path.map(\.plane))
        }
        lines = paths
        let anchors = plan.roads.flatMap { $0.crossOrders ?? [] }.map(\.anchor)
        hub = anchors.min { distance_squared($0, start) < distance_squared($1, start) }
        frame = .neighbourhood(start, hub: hub, district: settled ? district.span : 0)
    }
}

/// Serialise full-size surveys. Dragging the pin only updates the road layer
/// and the local crop. It never rebuilds the regional elevation grid.
actor SurveyPreview {
    static let shared = SurveyPreview()
    private var gallery = [String: CGImage]()

    func thumbnail(_ spec: MapManifest) -> CGImage? {
        if let image = gallery[spec.id] { return image }
        guard !Task.isCancelled else { return nil }
        let image = LandscapePreview.thumbnail(spec)
        gallery[spec.id] = image
        return image
    }

    func render(_ input: MapProject) throws -> (Land, CGImage) {
        try Task.checkCancellation()
        var adjusted = input
        adjusted.manifest.layout.blocks = 0
        let land = try adjusted.backdrop?.city.land ?? adjusted.survey().ground()
        try Task.checkCancellation()
        guard let image = LandscapePreview.make(land, zone: input.manifest.effectiveClimate) else {
            throw Violation("invalidSurvey")
        }
        return (land, image)
    }

    func routes(_ input: MapProject, on base: Land) throws -> (SurveyRoutes, Land) {
        try Task.checkCancellation()
        var land = base
        let roads = try SurveyRoutes(input, land: &land)
        return (roads, land)
    }

    func detail(_ frame: SurveyFrame, on land: Land, zone: ClimateZone) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return LandscapePreview.make(land, zone: zone, frame: frame, side: 768)
    }
}
