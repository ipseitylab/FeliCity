import Foundation
import Testing
import simd
@testable import Felicity

@Suite struct CommunityModelTests {
    private func data(_ vertices:[V3]) -> Data {
        var bytes = Data()
        for vertex in vertices {withUnsafeBytes(of: vertex) { bytes.append(contentsOf:$0.prefix(12)) }}
        return bytes
    }
    private func panel(_ n:Int) -> Data {
        var points=[V3]()
        for i in 0..<n {
            for j in 0..<n {
                let p=V3(Float(i),0,Float(j)), x=V3(1,0,0), z=V3(0,0,1)
                points += [p,p+z,p+x,p+x,p+z,p+x+z]
            }
        }
        return data(points)
    }

    @Test func bakePackageAndRestore() throws {
        let raw = panel(30)
        let model = try CommunityModel(raw)
        #expect(model.descriptor.footprintMM == [30000,30000])
        #expect(model.levels.count == 4)
        #expect(model.levels[0] == raw && model.levels[3].count <= 48*36)
        #expect(model.warnings.contains("modelOpen"))
        for (i,clusters) in model.meshlets.enumerated() {
            #expect(clusters.allSatisfy { $0.count <= 124 && $0.vertices <= 64 })
            #expect(clusters.map(\.count).reduce(0,+)*36 == model.levels[i].count)
        }
        let portable = try model.export()
        let imported = try CommunityModel.unpack(portable)
        #expect(imported.descriptor.id == model.descriptor.id)
        #expect(imported.levels == model.levels)
        var damaged = try JSONDecoder().decode(CommunityModel.Bundle.self,from:portable)
        damaged.meshes[1][0] ^= 1
        #expect(throws:(any Error).self) {try CommunityModel.unpack(JSONEncoder().encode(damaged))}
        let sites=Array(repeating:ObjectSite(kind:.customModel,point:.zero),count:2000)
        let lighter=CommunityModel.renderMeshes([raw],for:sites)
        #expect(lighter[0].count<raw.count)
        #expect(lighter[0].count/36*sites.count<=260000)
    }

    @Test func leanImportValidation() throws {
        let p=V3(0,0,0),u=V3(1,0,0),v=V3(0,1,0),w=V3(0,0,1)
        let shell=[p,u,v,p,w,u,p,v,w,u,w,v]
        #expect(throws:(any Error).self) {try CommunityModel(data([p,u,v,v,u,p]))}
        #expect(throws:(any Error).self) {try CommunityModel(data([p,p,p]))}
        #expect(throws:(any Error).self) {try CommunityModel(data(shell+[p,u,-v]))}
        #expect(throws:(any Error).self) {try CommunityModel(data([p,u,V3(Float.nan,0,1)]))}
        let hidden=try CommunityModel(data(shell+shell.map{$0*0.1+V3(repeating:0.2)}))
        #expect(hidden.warnings.contains("modelShellReview"))
    }

    @Test func mixedAndLegacyGeometryKeepTheirSceneBudget() throws {
        let small=panel(4)
        let large=panel(80)
        var legacy=panel(28)
        legacy.append(legacy.prefix(36)) // once permitted in saved cities
        let art=[small,large,legacy,panel(8)]
        let sites=(0..<Scenery.siteLimit).map { i in
            ObjectSite(kind:.customModel,point:.zero,mesh:i<2700 ? 0 : i<3600 ? 1 : 2)
        }
        var scenery=Scenery()
        scenery.names=["small","large","legacy","unused"]
        scenery.sites=sites
        try scenery.validate(art)
        let visible=CommunityModel.renderMeshes(art,for:sites)
        let cost=sites.reduce(0) { $0 + visible[$1.mesh].count/36 }
        #expect(cost <= CommunityModel.sceneTriangleBudget)
        #expect(visible[0] == small && visible[3] == art[3])
        #expect(!visible[1].isEmpty && !visible[2].isEmpty)
        #expect(visible[1].count < large.count && visible[2].count < legacy.count)
        let again=CommunityModel.renderMeshes(art,for:sites.reversed())
        #expect(again == visible)
    }

    @Test func modelStreamSlicesHaveCanonicalOffsets() throws {
        let raw=panel(8)
        let padded=Data([1,2,3])+raw
        let model=try CommunityModel(padded.dropFirst(3))
        #expect(model.levels[0] == raw)
        #expect(model.levels.allSatisfy{$0.startIndex==0})
        #expect(try CommunityModel.unpack(model.export()).levels==model.levels)
    }

    @Test func modelReloadRejectsInvalidSources() async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer{try? FileManager.default.removeItem(at:root)}
        let url=root.appendingPathComponent("probe.json")
        let raw=panel(3)
        try CommunityModel(raw).export().write(to:url)
        let loaded=try await AssetAdapter.reload(url)
        #expect(loaded.asset.levels[0]==raw && loaded.stamp==FileStamp(url))
        try Data([1]).write(to:url,options:.atomic)
        #expect(loaded.stamp != FileStamp(url))
        await #expect(throws:(any Error).self){try await AssetAdapter.reload(url)}
        let pipe=root.appendingPathComponent("pipe.gltf")
        try #require(mkfifo(pipe.path,0o600)==0)
        #expect(throws:(any Error).self){try AssetAdapter.bake(pipe)}
    }
}

@Test func boundedFileReadsIgnoreCachedSizes() throws {
    let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:url)}
    try Data(repeating:6,count:256).write(to:url)
    #expect(try AssetAdapter.read(url,limit:256).count==256)
    try Data(repeating:7,count:257).write(to:url,options:.atomic)
    #expect(throws:(any Error).self){try AssetAdapter.read(url,limit:256)}
}
