import Foundation

public enum Pool: String, CaseIterable, Codable, Sendable {
  case simulation, terrain, fields, meshes, textures, frame, audio, history, reserve
  public var shares: Int {
    switch self {
    case .simulation: 16
    case .terrain: 8
    case .fields: 7
    case .meshes: 6
    case .textures: 9
    case .frame: 10
    case .audio: 1
    case .history: 4
    case .reserve: 3
    }
  }
}

public struct Capacity: Sendable {
  public static let mib: UInt64 = 1 << 20
  public let limitMiB: Int
  public init(physicalBytes: UInt64, workingSetBytes: UInt64, requestedMiB: Int = 12_288) throws {
    let ram = Int(physicalBytes / Self.mib)
    let gpu = Int(workingSetBytes / Self.mib)
    let ceiling = min(ram * 3 / 8, gpu / 2, requestedMiB)
    guard ceiling >= 4096 else { throw Violation("Insufficient headroom for the baseline profile") }
    limitMiB = ceiling / 64 * 64
  }
  public subscript(_ pool: Pool) -> Int { (limitMiB / 64) * pool.shares }
}

/// The owner serializes admission. A reservation is charged until the final user retires.
public struct Reservations: Sendable {
  public enum Pressure: Int, Sendable {
    case normal = 100
    case warning = 80
    case critical = 65
  }
  public let capacity: Capacity
  public var pressure: Pressure = .normal
  public private(set) var used = [Pool: Int]()
  public private(set) var high = [Pool: Int]()
  public init(_ capacity: Capacity) { self.capacity = capacity }

  public mutating func charge(_ pool: Pool, bytes: Int) throws {
    let factor = pool == .reserve ? 100 : pressure.rawValue
    let available = capacity[pool] * Int(Capacity.mib)
    let cap = (available / 100) * factor + (available % 100) * factor / 100
    let current = used[pool, default: 0]
    guard bytes > 0, bytes <= cap - current else {
      throw Violation("Pressure or cap: \(pool.rawValue)")
    }
    used[pool] = current + bytes
    high[pool] = max(high[pool, default: 0], current + bytes)
  }

  public mutating func retire(_ pool: Pool, bytes: Int) throws {
    guard bytes > 0, used[pool, default: 0] >= bytes else {
      throw Violation("Unmatched retirement")
    }
    used[pool, default: 0] -= bytes
  }
}

public enum ResidentPage {
  public static let bytes = 16_384
  public static let header = 1024
  public static let rows = 256
  public enum Column: Int, CaseIterable, Sendable {
    case slot, household, home, job, birthday, traits, health, skills, activity
    case destination, route, nextTick, tile, localXZ, lifeLog
    public var offset: Int { ResidentPage.header + rawValue * ResidentPage.rows * 4 }
  }

  public static func footprint(rows count: Int) throws -> Int {
    guard count >= 0, count <= Int(UInt32.max) else { throw Violation("Resident slot overflow") }
    return (count + rows - 1) / rows * bytes
  }
}
