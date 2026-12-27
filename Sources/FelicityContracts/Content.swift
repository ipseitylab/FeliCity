import Foundation
import simd

public enum AssetKind: String, Codable, Sendable {
  case building, module, road, bridge, pillar, vehicle, rollingStock, prop, decal, tree
  case brush, theme, lut, citizen
}
public enum AssetClass: String, Codable, Sendable, CaseIterable {
  case citizen, vehicle, tree, prop, low, medium, high, landmark, network, decal
}

public struct Budget: Codable, Sendable {
  public let triangles: [Int]
  public let bones: Int
  public let materials: Int
  public let textureKiB: Int

  public static func catalog() throws -> [String: Budget] {
    let table = try Spec.read("budgets", as: [String: Budget].self)
    guard Set(table.keys) == Set(AssetClass.allCases.map(\.rawValue)) else {
      throw Violation("Class coverage")
    }
    for item in table.values {
      guard item.triangles.count == 4, item.triangles.allSatisfy({ $0 > 0 }),
        zip(item.triangles, item.triangles.dropFirst()).allSatisfy({ $0 > $1 }),
        item.bones >= 0, item.materials > 0, (1...16384).contains(item.textureKiB)
      else { throw Violation("Invalid asset class cap") }
    }
    return table
  }
}

public struct Descriptor: Codable, Sendable {
  public struct Source: Codable, Sendable {
    public enum Format: String, Codable, Sendable { case gltf, glb, usd, usdz, radialPost, recipe }
    public let format: Format
    public let path: String?
    public let radiusMM, heightMM: Int?
    public let sides: [Int]?
  }
  public struct Socket: Codable, Sendable {
    public let id, accepts: String
    public let xyzMM: [Int]
    public let yawMilliDegrees: Int
  }
  public struct Binding: Codable, Sendable {
    public let role: String
    public let residents, jobs, powerW, waterMLDay, noiseDB, pollutionMgDay: Int
  }
  public struct Material: Codable, Sendable {
    public let tintMask: String
    public let roughness, emissionNits: Double
  }
  public let version: Int
  public let id, titleKey: String
  public let kind: AssetKind
  public let budget: AssetClass?
  public let source: Source
  public let footprintMM: [Int]
  public let sockets: [Socket]
  public let dependencies, tags: [String]
  public let binding: Binding
  public let material: Material

  public func validate() throws {
    guard version == 1, qualified(id), qualified(titleKey), !dependencies.contains(id),
      dependencies.allSatisfy(qualified), Set(dependencies).count == dependencies.count,
      footprintMM.count == 2, footprintMM.allSatisfy({ (1...2_000_000).contains($0) }),
      sockets.count <= 128, Set(sockets.map(\.id)).count == sockets.count,
      sockets.allSatisfy({ !$0.id.isEmpty && $0.xyzMM.count == 3 && !$0.accepts.isEmpty }),
      min(binding.residents, binding.jobs, binding.noiseDB, binding.pollutionMgDay) >= 0,
      (0...1).contains(material.roughness), (0...100_000).contains(material.emissionNits),
      material.tintMask.allSatisfy({ "rgba".contains($0) })
    else { throw Violation("Invalid asset descriptor") }
    let valid: Bool
    switch kind {
    case .brush, .theme, .lut: valid = budget == nil
    case .citizen: valid = budget == .citizen
    case .tree: valid = budget == .tree
    case .prop: valid = budget == .prop
    case .decal: valid = budget == .decal
    case .vehicle, .rollingStock: valid = budget == .vehicle
    case .road, .bridge, .pillar: valid = budget == .network
    case .building, .module: valid = [.low, .medium, .high, .landmark].contains(budget)
    }
    guard valid else { throw Violation("Incompatible kind and budget") }
    if source.format == .radialPost {
      guard kind == .prop, let r = source.radiusMM, let h = source.heightMM,
        (1...1000).contains(r), (1...5000).contains(h), footprintMM.allSatisfy({ $0 >= 2 * r }),
        let sides = source.sides, sides.count == 4, sides.allSatisfy({ (3...128).contains($0) })
      else { throw Violation("Invalid radial profile") }
    } else {
      guard let path = source.path, !path.isEmpty, !path.hasPrefix("/"), !path.contains(":"),
        !path.contains("\\"), !path.split(separator: "/").contains("..")
      else { throw Violation("Source outside bundle") }
    }
  }

  /// Closed fixture with shared vertices. The last LOD is a triangular prism (8 faces).
  public func bakePost() throws -> [Mesh] {
    try validate()
    guard source.format == .radialPost, let r = source.radiusMM, let h = source.heightMM,
      let sides = source.sides
    else { throw Violation("Expected radialPost") }
    return sides.map { n in
      var points = [SIMD3<Float>]()
      var faces = [SIMD3<Int>]()
      for y in [0, Float(h) / 1000] {
        for i in 0..<n {
          let angle = 2 * Float.pi * Float(i) / Float(n)
          points.append(SIMD3(Float(r) * cos(angle) / 1000, y, Float(r) * sin(angle) / 1000))
        }
      }
      for i in 0..<n {
        let j = (i + 1) % n
        faces.append([i, i + n, j])
        faces.append([j, i + n, j + n])
      }
      for i in 1..<(n - 1) {
        faces.append([0, i, i + 1])
        faces.append([n, n + i + 1, n + i])
      }
      return Mesh(vertices: points, faces: faces)
    }
  }
}

public struct Mesh: Sendable {
  public var vertices: [SIMD3<Float>]
  public var faces: [SIMD3<Int>]
  public init(vertices: [SIMD3<Float>], faces: [SIMD3<Int>]) {
    self.vertices = vertices
    self.faces = faces
  }
}

public enum Lint {
  /// For closed, single-shell geometry. Authoring seams are welded before this pass.
  public static func closed(
    _ lods: [Mesh], cap: Budget, bones: Int, materials: Int, textureBytes: Int
  ) throws {
    guard lods.count == 4, cap.triangles.count == 4, cap.bones >= 0, cap.materials > 0,
      (1...16384).contains(cap.textureKiB), (0...cap.bones).contains(bones),
      (1...cap.materials).contains(materials), (0...cap.textureKiB * 1024).contains(textureBytes)
    else { throw Violation("LOD, material, skeleton or texture cap") }
    var previous = Int.max
    for (level, mesh) in lods.enumerated() {
      let v = mesh.vertices
      let f = mesh.faces
      guard !f.isEmpty, f.count <= cap.triangles[level], f.count < previous,
        v.count <= 3 * f.count,
        v.allSatisfy({ simd_length_squared($0).isFinite && simd_length_squared($0) <= 4e6 })
      else { throw Violation("Geometry cap L\(level)") }
      previous = f.count
      var edges = [SIMD2<Int>: Int]()
      var links = Array(repeating: [Int](), count: v.count)
      var area: Float = 0
      var volume6: Float = 0
      for face in f {
        let (a, b, c) = (face.x, face.y, face.z)
        guard [a, b, c].allSatisfy(v.indices.contains) else {
          throw Violation("Index outside mesh")
        }
        let normal = simd_cross(v[b] - v[a], v[c] - v[a])
        let surface = simd_length(normal) * 0.5
        guard surface >= 1e-8 else { throw Violation("Degenerate face") }
        area += surface
        volume6 += simd_dot(v[a], normal)
        for (u, w) in [(a, b), (b, c), (c, a)] {
          let edge = SIMD2(u, w)
          guard edges[edge] == nil else { throw Violation("Non-manifold edge") }
          edges[edge] = 1
          links[u].append(w)
        }
      }
      guard volume6 > 1e-9, edges.keys.allSatisfy({ edges[SIMD2($0.y, $0.x)] != nil }),
        Float(v.count) <= max(64, area * 2048)
      else { throw Violation("Open, inverted or excessively dense shell") }
      var seen = Set<Int>()
      var pending = [0]
      while let i = pending.popLast() {
        if seen.insert(i).inserted { pending.append(contentsOf: links[i]) }
      }
      guard seen.count == v.count else { throw Violation("Disconnected shell or orphan vertex") }
    }
  }
}

func qualified(_ key: String) -> Bool {
  key.utf8.count <= 160 && key.contains(".")
    && key.split(separator: ".", omittingEmptySubsequences: false)
      .allSatisfy {
        !$0.isEmpty
          && $0.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45
          }
      }
}
