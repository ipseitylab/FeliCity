import FelicityContracts
import Foundation
import Testing
@testable import Felicity

struct ArchivePositionTests {
    @Test func aSingleInvalidAxisCannotReachSpatialIndexes() throws {
        let land = flatLab()
        let network = try Network(Plan(), land: land)
        let lane = try ShippingLane(start: .zero, direction: [1, 0], via: [[120, 0]], hull: .seineBoat)
        var vessel = Sailing(id: 1, berth: 2, hull: .seineBoat, course: lane)
        #expect(vessel.valid)
        for value: Float in [.nan, .infinity, -.infinity] {
            for point in [V2(value, 1), V2(1, value)] {
                let wharf = Wharf(id: 1, port: 2, kind: .harborLight, origin: [point.x, 8, point.y], axis: [0, 1])
                #expect(!wharf.valid && !FishGround(center: point).valid)
                let fields: [String:Any] = ["site": 1, "hour": 10, "scale": 5, "center": [point.x, point.y]]
                let data = try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
                let rush = try PropertyListDecoder().decode(VenueRush.self, from: data)
                #expect(!rush.valid)
                #expect(ShippingLane.water(point, land) == 0)
                #expect(network.blockBoundary(at: point, land: land) == nil)
                #expect(throws: Violation("channelHint")) {
                    _ = try ShippingLane(start: .zero, direction: [1, 0], via: [point, [120, 0]], hull: .seineBoat)
                }
            }
            for axis in 0..<3 {
                var p = V3.zero
                p[axis] = value
                vessel.previous = p
                #expect(!vessel.valid)
            }
        }
        let edge = WorldScale.half
        #expect(FishGround(center: [edge.nextDown, -edge.nextDown]).valid)
        #expect(!FishGround(center: [0, -edge]).valid)
    }

    @Test func invalidPortWithValidChecksumsCannotReplaceAHealthyBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "海湾.fel")
        var city = City(land: flatLab(), plan: Plan())
        city.town.harbor = Harbor(grounds: [FishGround(center: [12, 34])])
        city.tick = 123
        try WorldFile.write(city, to: file)
        let good = try Data(contentsOf: file)
        var parts = [Archive.Part]()
        let header = try Archive.scan(file) { parts.append($0) }
        let index = try #require(parts.firstIndex { $0.tag == "PORT" })
        let broken = Harbor(grounds: [FishGround(center: [.nan, 34])])
        parts[index] = .init("PORT", payload: try PropertyListEncoder().encode(broken))
        try Archive.write(to: file, header: .init(tick: 124, seed: header.seed, count: header.count)) { parts[$0] }
        #expect(try Archive.scan(file).tick == 124)
        let (copy, fallback) = try WorldFile.recover(file)
        #expect(fallback && copy.tick == 123 && copy.town.harbor == city.town.harbor)
        city.tick = 125
        try WorldFile.write(city, to: file)
        #expect(try Data(contentsOf: Archive.generations(file)[1]) == good)
        #expect(try WorldFile.read(file).tick == 125)
    }
}
