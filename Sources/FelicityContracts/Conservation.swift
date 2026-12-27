/// Exact integer allocation. The caller orders recipients by stable ID.
public enum Conservation {
  public static func split(_ units: UInt64, weights: [UInt64]) throws -> [UInt64] {
    guard !weights.isEmpty, weights.count <= 65_536 else {
      throw Violation("Invalid allocation group")
    }
    var total: UInt64 = 0
    for weight in weights {
      let (next, overflow) = total.addingReportingOverflow(weight)
      guard !overflow else { throw Violation("Weight overflow") }
      total = next
    }
    guard total > 0 else { throw Violation("Zero weight") }
    var parts = Array(repeating: UInt64(0), count: weights.count)
    var rank = [(id: Int, remainder: UInt64)]()
    var remaining = units
    for (i, w) in weights.enumerated() {
      let result = total.dividingFullWidth(units.multipliedFullWidth(by: w))
      parts[i] = result.quotient
      remaining -= result.quotient
      rank.append((i, result.remainder))
    }
    rank.sort { $0.remainder == $1.remainder ? $0.id < $1.id : $0.remainder > $1.remainder }
    for r in rank.prefix(Int(remaining)) { parts[r.id] += 1 }
    return parts
  }

  /// Allocate a cell's available stock among competing outward face requests.
  public static func outflow(available: UInt64, requests: [UInt64]) throws -> [UInt64] {
    guard (1...4).contains(requests.count) else { throw Violation("Invalid face count") }
    var left = available
    for request in requests {
      if request > left { return try split(available, weights: requests) }
      left -= request
    }
    return requests
  }
}
