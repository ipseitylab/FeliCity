import Foundation
import CryptoKit
import simd
import FelicityContracts

/// Import, preview and city packing share the same position-only Y-up mesh.
struct CommunityModel: Sendable {
    struct Cluster: Codable, Equatable, Sendable {
        var first: Int
        var count: Int
        var vertices: Int
        var sphere: V4
    }
    struct Bundle: Codable {
        var version: Int
        var descriptor: Descriptor
        var meshes: [Data]
        var digests: [String]
        var clusters: [[Cluster]]
    }
    let extent: V3
    let levels: [Data]
    let meshlets: [[Cluster]]
    let descriptor: Descriptor
    var warnings: [String]

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    func export() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Bundle(version: 1, descriptor: descriptor, meshes: levels,
            digests: levels.map(Self.digest), clusters: meshlets))
    }
    static func unpack(_ data: Data) throws -> CommunityModel {
        guard data.count <= 3 << 20 else { throw Violation("capacity") }
        let package = try JSONDecoder().decode(Bundle.self, from: data)
        try package.descriptor.validate()
        guard package.version == 1, package.meshes.count == 4,
              package.digests == package.meshes.map(digest), let first = package.meshes.first else {
            throw Violation("badFile")
        }
        // Never trust package metadata to determine GPU offsets or physics.
        let result = try CommunityModel(first, format: package.descriptor.source.format)
        guard package.meshes == result.levels, package.clusters == result.meshlets,
              package.descriptor.footprintMM == result.descriptor.footprintMM,
              package.descriptor.id == result.descriptor.id,
              package.descriptor.dependencies.isEmpty else { throw Violation("badFile") }
        return result
    }

    static func points(_ data: Data) -> [V3] {
        data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count / 12, by: 1).map { i in
                V3(bytes.loadUnaligned(fromByteOffset: i*12, as: Float.self),
                   bytes.loadUnaligned(fromByteOffset: i*12+4, as: Float.self),
                   bytes.loadUnaligned(fromByteOffset: i*12+8, as: Float.self))
            }
        }
    }

    init(_ data: Data, format: Descriptor.Source.Format = .recipe) throws {
        guard let budget = try Budget.catalog()[AssetClass.high.rawValue], data.count <= budget.triangles[0]*36,
              data.count > 0, data.count.isMultiple(of: 36) else { throw Violation("capacity") }
        let vertices = Self.points(data)
        guard vertices.allSatisfy({ simd_reduce_max(abs($0)) < 501 && $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw Violation("badFile") }
        let lo = vertices.reduce(vertices[0], simd_min)
        let hi = vertices.reduce(vertices[0], simd_max)
        extent = hi - lo
        guard simd_reduce_max(extent) <= 500 else { throw Violation("capacity") }
        warnings = try Self.lint(vertices)
        let signature = Self.digest(data)
        let footprint = [extent.x, extent.z].map { max(1, Int(ceil($0*1000))) }
        let json = """
        {"version":1,"id":"user.mesh.\(signature)","titleKey":"world.custommodel","kind":"building","budget":"high",
         "source":{"format":"\(format.rawValue)","path":"source.\(format.rawValue)"},"footprintMM":\(footprint),"sockets":[],"dependencies":[],"tags":["ornament"],
         "binding":{"role":"ornament","residents":0,"jobs":0,"powerW":0,"waterMLDay":0,"noiseDB":0,"pollutionMgDay":0},
         "material":{"tintMask":"rgb","roughness":0.65,"emissionNits":0}}
        """
        descriptor = try JSONDecoder().decode(Descriptor.self, from: Data(json.utf8))
        try descriptor.validate()
        var lods = [data.startIndex == 0 ? data : Data(data)]
        var clusters = [Self.clusters(vertices)]
        var current = vertices
        for cap in budget.triangles.dropFirst() {
            // Tiny primitives already below the proxy budget share their data.
            if current.count / 3 > 48 {
                let target = min(cap, max(12, current.count / 9))
                current = Self.reduce(vertices, lo: lo, hi: hi, limit: target)
                guard !current.isEmpty, current.count/3 <= cap else { throw Violation("capacity") }
                lods.append(Self.packed(current))
                clusters.append(Self.clusters(current))
            } else {
                lods.append(lods[lods.count-1])
                clusters.append(clusters[clusters.count-1])
            }
        }
        levels = lods
        meshlets = clusters
    }

    private static func packed(_ vertices: [V3]) -> Data {
        var bytes = Data(capacity: vertices.count * 12)
        for p in vertices {
            withUnsafeBytes(of: p) { bytes.append(contentsOf: $0.prefix(12)) }
        }
        return bytes
    }

    private static func lint(_ vertices: [V3]) throws -> [String] {
        var ids = [V3: Int]()
        var edges = [SIMD2<Int>: Int]()
        var faces = Set<SIMD3<Int>>()
        var surface: Float = 0
        var issues = [String]()
        var topology = [SIMD3<Int>]()
        for i in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[i], b = vertices[i+1], c = vertices[i+2]
            let area = simd_length(cross(b-a,c-a)) * 0.5
            guard area >= 1e-8 else { throw Violation("modelDegenerate") }
            surface += area
            let triangle = [a, b, c].map { point in
                if let id = ids[point] { return id }
                let id = ids.count
                ids[point] = id
                return id
            }
            topology.append(SIMD3(triangle[0], triangle[1], triangle[2]))
            let sorted = triangle.sorted()
            guard faces.insert(SIMD3(sorted[0],sorted[1],sorted[2])).inserted else { throw Violation("modelDuplicate") }
            for j in 0..<3 {
                let x = triangle[j], y = triangle[(j+1)%3]
                let pair = SIMD2(min(x,y),max(x,y))
                edges[pair,default:0] += 1
            }
        }
        guard Float(ids.count) <= max(64,surface*2048) else { throw Violation("modelDensity") }
        guard !edges.values.contains(where: { $0 > 2 }) else { throw Violation("modelNonManifold") }
        if edges.values.contains(1) { issues.append("modelOpen") }
        if try ShellAudit.inspect(vertices, topology:topology, multiplicity:edges) { issues.append("modelShellReview") }
        return issues
    }

    private static func clusters(_ v: [V3]) -> [Cluster] {
        var result = [Cluster]()
        var start = 0
        var points = Set<V3>()
        func flush(_ end: Int) {
            let low = points.reduce(v[start],simd_min)
            let high = points.reduce(v[start],simd_max)
            result.append(.init(first:start/3,count:(end-start)/3,vertices:points.count,
                sphere:V4((low+high)*0.5,distance(low,high)*0.5)))
            points.removeAll(keepingCapacity:true)
            start = end
        }
        for i in stride(from:0,to:v.count,by:3) {
            let face = v[i..<(i+3)]
            if (i-start)/3 >= 124 || points.count + face.filter({ !points.contains($0) }).count > 64 { flush(i) }
            points.formUnion(face)
        }
        flush(v.count)
        return result
    }

    /// Deterministic vertex clustering. Never emit a collapsed or duplicate
    /// face. Very sparse disconnected objects fall back to their outer box.
    private static func reduce(_ vertices: [V3], lo: V3, hi: V3, limit: Int) -> [V3] {
        let span = simd_max(hi-lo,V3(repeating:0.00001))
        for cells: Float in [48,32,24,16,12,8,6,4,3,2,1] {
            let scale = V3(repeating:cells)/span
            var seen = Set<SIMD3<Int>>()
            var output = [V3]()
            for i in stride(from:0,to:vertices.count,by:3) {
                let p = vertices[i..<(i+3)].map { (($0-lo)*scale).rounded(.toNearestOrAwayFromZero) }
                let ids = p.map { Int($0.x)+Int($0.y)*64+Int($0.z)*4096 }.sorted()
                guard ids[0] != ids[1], ids[1] != ids[2],
                      seen.insert(SIMD3(ids[0],ids[1],ids[2])).inserted else { continue }
                let a=lo+p[0]/scale,b=lo+p[1]/scale,c=lo+p[2]/scale
                guard simd_length(cross(b-a,c-a)) >= 2e-8 else { continue }
                output.append(contentsOf:[a,b,c])
                if output.count > 3*limit { break }
            }
            if output.count <= 3*limit && !output.isEmpty { return output }
        }
        let span3 = simd_max(hi-lo,V3(repeating:0.001))
        let corners = (0..<8).map { i in lo + span3*V3(i&1==0 ? 0:1,i&2==0 ? 0:1,i&4==0 ? 0:1) }
        return [0,2,1,1,2,3,4,5,6,5,7,6,0,1,4,1,5,4,2,6,3,3,6,7,0,4,2,2,4,6,1,3,5,3,7,5].map { corners[$0] }
    }
}

extension CommunityModel {
    /// Bound static geometry growth for repeated user models. Derive each
    /// required LOD once per rebuild and share it across all its sites.
    static let sceneTriangleBudget = 260_000
    static func renderMeshes(_ art: [Data], for sites: [ObjectSite]) -> [Data] {
        guard !art.isEmpty else { return [] }
        var copies = Array(repeating: 0, count: art.count)
        var total = 0, reserved = 0
        // At the site limit this leaves 63,392 triangles for fine detail.
        let minimum = 48
        for site in sites where site.kind == .customModel && art.indices.contains(site.mesh) {
            copies[site.mesh] += 1
            let faces = art[site.mesh].count / 36
            total += faces
            reserved += min(minimum, faces)
        }
        let cap = sceneTriangleBudget
        guard total > cap else { return art }
        var result = art
        for i in art.indices where copies[i] > 0 && art[i].count/36 > minimum {
            // Charge the minimum first, then apportion what remains. A
            // small mesh repeated many times must not overdraw the cap.
            let extra = art[i].count/36 - minimum
            let budget = minimum + extra * max(0, cap - reserved) / (total - reserved)
            // Old saves can contain finite triangle streams predating the
            // topology linter. Reduce them too, without re-importing assets
            // and generating all four preview levels on each rebuild.
            let vertices = points(art[i])
            guard vertices.count.isMultiple(of: 3), let first = vertices.first,
                  vertices.allSatisfy({ abs($0.x)<501 && abs($0.y)<501 && abs($0.z)<501 })
            else { result[i] = Data(); continue }
            let lo = vertices.reduce(first, simd_min), hi = vertices.reduce(first, simd_max)
            result[i] = packed(reduce(vertices, lo: lo, hi: hi, limit: budget))
        }
        return result
    }
}

extension Studio {
    func validateCommunitySites(_ sites:[ObjectSite],art:[Data]) throws {
        struct Placement: Hashable {
            var mesh: Int
            var flipped: Bool
            var point: V2
            var yaw, height, size: Float
            init(_ object: ObjectSite) {
                flipped=object.flipped==true;mesh=object.mesh;point=object.point;yaw=object.yaw;height=object.height;size=object.size
            }
        }
        var previous = [Placement:Int]()
        for item in city.decor.sites where item.kind == .customModel { previous[Placement(item),default:0] += 1 }
        var current = [Placement]()
        for item in sites where item.kind == .customModel {
            guard item.valid, art.indices.contains(item.mesh) else { throw Violation("badFile") }
            current.append(Placement(item))
        }
        var bounds=[Int:(low:V3,high:V3)]()
        var changed = [Int]()
        var plots = [(outline: Plot, bottom: Float, top: Float)]()
        for record in current {
            let existed = previous[record,default:0] > 0
            if existed { previous[record,default:0] -= 1 }
            else { changed.append(plots.count) }
            if bounds[record.mesh]==nil {
                let points=CommunityModel.points(art[record.mesh])
                guard let first=points.first else{throw Violation("badFile")}
                bounds[record.mesh]=(points.reduce(first,simd_min),points.reduce(first,simd_max))
            }
            guard let box=bounds[record.mesh] else{throw Violation("badFile")}
            let size=(box.high-box.low)*record.size
            let offset=(box.high+box.low)*record.size*0.5
            let base=city.land.h(record.point)+record.height+box.low.y*record.size
            let axis=V2(cos(record.yaw),sin(record.yaw))
            let center=record.point+axis*offset.x+perp(axis)*(record.flipped ? -offset.z:offset.z)
            plots.append((Plot(center:center,axis:axis,half:size.plane*0.5),base,base+size.y))
        }
        for i in changed {
            let proposal = plots[i]
            guard proposal.outline.corners.allSatisfy({city.land.territory.allows($0)}) else { throw Violation("tileBoundary") }
            if overrideCollision { continue }
            guard !proposal.outline.overlapsRoad(built.net,base:proposal.bottom,top:proposal.top),
                  !built.geometry.cache.parcels.overlaps(proposal.outline,city.town.lots) else { throw Violation("plotOccupied") }
            for j in plots.indices where j != i && plots[j].top > proposal.bottom && plots[j].bottom < proposal.top {
                if plots[j].outline.overlaps(proposal.outline,clearance:0) { throw Violation("plotOccupied") }
            }
        }
    }
}
