import Foundation

/// All cash fields are cents. Posting and milestone recognition form one transaction.
public struct Treasury: Equatable, Sendable {
  public enum Regime: String, Sendable { case founding, accountable, sandbox }
  public static let threshold = 10_000
  public static let minimumGrant: Int64 = 50_000_000
  public let sandbox: Bool
  public private(set) var population: Int
  public private(set) var cash: Int64
  public private(set) var granted: Bool
  public var regime: Regime {
    sandbox ? .sandbox : population < Self.threshold ? .founding : .accountable
  }

  public init(sandbox: Bool = false) {
    self.sandbox = sandbox
    population = 0
    cash = 0
    granted = false
  }

  public struct Posting: Sendable {
    public let projected: Int64
    public let foundingTransfer: Int64
    public let grant: Int64
    public let closingCash: Int64
  }

  /// Pay orders under opening rules. The closing census controls the next tick.
  public mutating func close(
    population next: Int, revenue: Int64, expenses: Int64,
    dailyEMA: Int64, dailyCommitments: Int64
  ) throws -> Posting {
    guard (0...Int(UInt32.max)).contains(next),
      min(revenue, expenses, dailyEMA, dailyCommitments) >= 0
    else { throw Violation("Invalid fiscal input") }
    let net = revenue - expenses
    let transfer = regime == .accountable ? 0 : -net
    var grant: Int64 = 0
    if !sandbox && !granted && next >= Self.threshold {
      let (scaled, overflow) = max(dailyEMA, dailyCommitments).multipliedReportingOverflow(by: 30)
      guard !overflow else { throw Violation("Grant overflow") }
      grant = max(Self.minimumGrant, scaled)
    }
    let (operating, o1) = cash.addingReportingOverflow(net + transfer)
    let (final, o2) = operating.addingReportingOverflow(grant)
    guard !o1 && !o2 else { throw Violation("Treasury overflow") }
    cash = final
    population = next
    granted = granted || grant != 0
    return Posting(projected: net, foundingTransfer: transfer, grant: grant, closingCash: cash)
  }

  /// Edits record the actual cash difference after any founding subsidy.
  /// Replaying that receipt must neither subsidize it twice nor create debt.
  public mutating func replayPayment(_ delta: Int64) throws {
    let (balance, overflow) = cash.addingReportingOverflow(delta)
    guard !overflow, delta >= 0 || balance >= 0 else { throw Violation("funds") }
    cash = balance
  }

  public func encode() -> Data {
    var bytes = Data()
    bytes.appendLE(UInt32(population))
    bytes.appendLE(cash)
    bytes.append(sandbox ? 1 : 0)
    bytes.append(granted ? 1 : 0)
    return bytes
  }

  /// Schema 1 stores the historical peak instead of the grant bit.
  public init(bytes: Data, schema: UInt16) throws {
    guard (schema == 1 && bytes.count == 17) || (schema == 2 && bytes.count == 14),
      bytes[bytes.startIndex + 12] < 2
    else { throw Violation("Invalid FISC") }
    population = Int(bytes.le(at: 0, as: UInt32.self))
    cash = bytes.le(at: 4, as: Int64.self)
    sandbox = bytes[bytes.startIndex + 12] == 1
    if schema == 1 {
      let peak = Int(bytes.le(at: 13, as: UInt32.self))
      guard peak >= population else { throw Violation("Invalid census peak") }
      granted = !sandbox && peak >= Self.threshold
    } else {
      guard bytes[bytes.startIndex + 13] < 2 else { throw Violation("Invalid grant flag") }
      granted = bytes[bytes.startIndex + 13] == 1
    }
    guard !(sandbox && granted), sandbox || granted || population < Self.threshold else {
      throw Violation("Inconsistent funding history")
    }
  }
}

public enum Rules {
  /// Seconds including generalized penalties. Zero-capacity arcs do not participate.
  public static func cost(
    freeSeconds: Double, flow: Double, capacity: Double,
    feeCents: Double, centsPerHour: Double, penaltySeconds: Double
  ) -> Double {
    guard
      [freeSeconds, flow, capacity, feeCents, centsPerHour, penaltySeconds].allSatisfy(\.isFinite),
      capacity > 0, centsPerHour > 0, min(freeSeconds, flow, feeCents, penaltySeconds) >= 0
    else { return .infinity }
    let ratio = min(4, flow / capacity)
    return freeSeconds * (1 + 0.15 * ratio * ratio * ratio * ratio)
      + feeCents / centsPerHour * 3600 + penaltySeconds
  }

  /// Integer batch sizes, one output unit per batch. Remainders stay in stock.
  public static func production(stock: [Int], recipe: [Int], capacity: Int) throws -> (
    count: Int, remaining: [Int]
  ) {
    guard recipe.count == stock.count, !recipe.isEmpty, capacity >= 0,
      stock.allSatisfy({ $0 >= 0 }), recipe.allSatisfy({ $0 > 0 })
    else { throw Violation("Invalid recipe") }
    let batches = zip(stock, recipe).reduce(capacity) { min($0, $1.0 / $1.1) }
    return (batches, zip(stock, recipe).map { $0 - batches * $1 })
  }

  /// Reflecting boundaries. Each directed transfer is at most one eighth of donor depth.
  public static func exchange(_ h: [UInt32], width: Int) throws -> [UInt32] {
    guard width > 0, !h.isEmpty, h.count % width == 0 else { throw Violation("Invalid grid") }
    return h.indices.map { i in
      let l = i % width == 0 ? i : i - 1
      let r = (i + 1) % width == 0 ? i : i + 1
      let u = i < width ? i : i - width
      let d = i >= h.count - width ? i : i + width
      let base = Int(h[i])
      var next = base
      for j in [l, r, u, d] { next += (Int(h[j]) - base) / 8 }
      return UInt32(next)
    }
  }
}
