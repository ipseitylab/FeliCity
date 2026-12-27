import Foundation

public struct Violation: Error, CustomStringConvertible, Sendable, Equatable {
  public let description: String
  public init(_ description: String) { self.description = description }
}

public enum Spec {
  public static func read<T: Decodable>(_ name: String, as: T.Type) throws -> T {
    guard
      let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Specs")
    else {
      throw Violation("Missing contract: \(name)")
    }
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
  }
}

/// Each value has one producer in an epoch. A "~" input explicitly references a prior epoch.
public struct Plan: Codable, Sendable {
  public struct Pass: Codable, Sendable {
    public let id: String
    public let label: String
    public let lane: String
    public let reads: [String]
    public let writes: [String]
  }
  public let version: Int
  public let inputs: [String]
  public let exports: [String]
  public let passes: [Pass]

  public func waves() throws -> [[String]] {
    let external = Set(inputs)
    guard version == 1, !passes.isEmpty, !exports.isEmpty, Set(exports).count == exports.count,
      external.count == inputs.count, inputs.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("~") })
    else { throw Violation("Invalid graph header") }
    var producers = [String: String]()
    var ids = Set<String>()
    var dependencies = [String: Set<String>]()
    for p in passes {
      guard !p.id.isEmpty, ids.insert(p.id).inserted, !p.label.isEmpty,
        ["cpu", "compute", "render", "blit", "present"].contains(p.lane),
        !p.writes.isEmpty, Set(p.reads).count == p.reads.count
      else { throw Violation("Invalid pass \(p.id)") }
      for output in p.writes {
        guard !output.isEmpty, !output.hasPrefix("~"), !external.contains(output),
          producers.updateValue(p.id, forKey: output) == nil
        else { throw Violation("Multiple writers or illegal resource \(output)") }
      }
    }
    var used = Set(exports)
    for name in exports where producers[name] == nil { throw Violation("No export \(name)") }
    for p in passes {
      var upstream = Set<String>()
      for read in p.reads {
        let previous = read.hasPrefix("~")
        let key = previous ? String(read.dropFirst()) : read
        used.insert(key)
        if !previous && external.contains(key) { continue }
        guard let writer = producers[key] else { throw Violation("Unbound \(p.id).\(read)") }
        if !previous { upstream.insert(writer) }
      }
      dependencies[p.id] = upstream
    }
    let unused = Set(producers.keys).union(external).subtracting(used)
    guard unused.isEmpty else { throw Violation("Unused: \(unused.sorted())") }
    var waves = [[String]]()
    while !dependencies.isEmpty {
      let ready = dependencies.keys.filter { dependencies[$0]!.isEmpty }.sorted()
      guard !ready.isEmpty else { throw Violation("Cycle: \(dependencies.keys.sorted())") }
      waves.append(ready)
      for id in ready { dependencies.removeValue(forKey: id) }
      for id in Array(dependencies.keys) { dependencies[id]?.subtract(ready) }
    }
    return waves
  }
}
