import Foundation
import Testing

@testable import FelicityContracts

@Test func dependencyOrder() throws {
  for (name, count) in [("tick", 18), ("frame", 13)] {
    let graph = try Spec.read(name, as: Plan.self)
    let waves = try graph.waves()
    #expect(waves.flatMap { $0 }.count == count)
    #expect(
      try Plan(
        version: 1, inputs: graph.inputs, exports: graph.exports, passes: graph.passes.reversed()
      ).waves() == waves)
  }
}

@Test func dependencyErrors() throws {
  func plan(_ read: String, _ second: String = "b") -> Plan {
    Plan(
      version: 1, inputs: [], exports: ["a", second],
      passes: [
        .init(id: "1", label: "one", lane: "cpu", reads: [read], writes: ["a"]),
        .init(id: "2", label: "two", lane: "cpu", reads: ["a"], writes: [second]),
      ])
  }
  #expect(try plan("~b").waves() == [["1"], ["2"]])
  for invalid in [plan("b"), plan("~x"), plan("x"), plan("a"), plan("~a", "a")] {
    #expect(throws: Violation.self) { try invalid.waves() }
  }
}

@Test func layout() throws {
  let columns = ResidentPage.Column.allCases
  #expect(columns.last!.offset + 4 * ResidentPage.rows == ResidentPage.bytes)
  #expect(columns.allSatisfy { $0.offset.isMultiple(of: 256) })
  #expect(try ResidentPage.footprint(rows: 0) == 0)
  #expect(try ResidentPage.footprint(rows: 256) == 16384)
  #expect(try ResidentPage.footprint(rows: 257) == 32768)
  #expect(try ResidentPage.footprint(rows: 1_000_000) == 64_012_288)
  #expect(throws: Violation.self) { try ResidentPage.footprint(rows: Int.max) }
}

@Test func partitionAndPressure() throws {
  let gib = UInt64(1 << 30)
  #expect(throws: Violation.self) { try Capacity(physicalBytes: 8 * gib, workingSetBytes: 8 * gib) }
  let cap = try Capacity(physicalBytes: 16 * gib, workingSetBytes: 9 * gib)
  #expect(cap.limitMiB == 4608)
  #expect(Pool.allCases.map({ cap[$0] }).reduce(0, +) == cap.limitMiB)
  var account = Reservations(cap)
  let amount = cap[.textures] << 20
  try account.charge(.textures, bytes: amount)
  #expect(throws: Violation.self) { try account.charge(.textures, bytes: Int.max) }
  account.pressure = .critical
  try account.retire(.textures, bytes: 1)
  #expect(throws: Violation.self) { try account.charge(.textures, bytes: 1) }
  #expect(throws: Violation.self) { try account.retire(.textures, bytes: amount) }
  try account.retire(.textures, bytes: amount - 1)
  #expect(account.high[.textures] == amount)
  #expect(account.used[.textures] == 0)
  try account.charge(.reserve, bytes: cap[.reserve] << 20)
}

@Test func censusBoundary() throws {
  var ledger = Treasury()
  let first = try ledger.close(
    population: 9_999, revenue: 300, expenses: 4_000, dailyEMA: 0, dailyCommitments: 0)
  #expect(first.projected == -3700 && first.closingCash == 0 && first.foundingTransfer == 3700)
  #expect(ledger.regime == .founding)
  let cross = try ledger.close(
    population: 10_000, revenue: 200, expenses: 100, dailyEMA: 2_000_000,
    dailyCommitments: 3_000_000)
  #expect(ledger.regime == .accountable)
  #expect(cross.grant == 90_000_000 && ledger.cash == cross.grant)
  let fall = try ledger.close(
    population: 9_999, revenue: 30, expenses: 50, dailyEMA: 0, dailyCommitments: 0)
  #expect(fall.closingCash == cross.grant - 20 && ledger.regime == .founding)
  var restored = try Treasury(bytes: ledger.encode(), schema: 2)
  #expect(restored == ledger)
  let rebound = try restored.close(
    population: 10_001, revenue: 100, expenses: 90, dailyEMA: 4_000_000, dailyCommitments: 0)
  #expect(rebound.grant == 0 && rebound.closingCash == fall.closingCash)
}

@Test func postingConservation() throws {
  for sandbox in [false, true] {
    var ledger = Treasury(sandbox: sandbox)
    var totalGrants: Int64 = 0
    for i in 0..<4000 {
      let opening = ledger.cash
      let line = try ledger.close(
        population: 9_500 + (i * 31) % 1003, revenue: Int64(i % 31), expenses: Int64(i % 37),
        dailyEMA: 120, dailyCommitments: 50)
      guard opening + line.projected + line.foundingTransfer + line.grant == ledger.cash else {
        Issue.record("Unbalanced posting at \(i)")
        return
      }
      totalGrants += line.grant
    }
    #expect(totalGrants == (sandbox ? 0 : Treasury.minimumGrant))
    if sandbox { #expect(ledger.cash == 0 && ledger.regime == .sandbox) }
  }
}

@Test func checkedPostingIsAtomic() throws {
  var ledger = Treasury()
  #expect(throws: Violation.self) {
    try ledger.close(
      population: 10_000, revenue: 0, expenses: 0, dailyEMA: .max, dailyCommitments: 0)
  }
  #expect(ledger == Treasury())
  _ = try ledger.close(
    population: 10_000, revenue: 0, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
  let before = ledger
  #expect(throws: Violation.self) {
    try ledger.close(population: 9999, revenue: .max, expenses: 0, dailyEMA: 0, dailyCommitments: 0)
  }
  #expect(ledger == before)
}

@Test func travelImpedance() {
  func cost(_ volume: Double, _ fare: Double = 0, _ cap: Double = 100) -> Double {
    Rules.cost(
      freeSeconds: 200, flow: volume, capacity: cap, feeCents: fare, centsPerHour: 3600,
      penaltySeconds: 10)
  }
  #expect(cost(0) == 210)
  #expect(abs(cost(100, 5) - 245) < 1e-8)
  #expect(cost(200) > cost(100))
  #expect(cost(400) == cost(900))
  #expect(cost(1, 0, 0).isInfinite && cost(.nan).isInfinite)
}

@Test func discreteRecipe() throws {
  for n in 0..<100 {
    let before = [7 * n, 5 * n + 2, 19]
    let recipe = [3, 5, 1]
    let result = try Rules.production(stock: before, recipe: recipe, capacity: 38)
    #expect(result.count == min(n, 19))
    #expect(zip(result.remaining, recipe).map { $0 + $1 * result.count } == before)
  }
  #expect(throws: Violation.self) { try Rules.production(stock: [4], recipe: [0], capacity: 2) }
}

@Test func reflectingGrid() throws {
  #expect(try Rules.exchange([.max], width: 1) == [.max])
  var values: [UInt32] = [0, .max, 0, .max, 0, .max, 0, .max, 0]
  let sum = { (x: [UInt32]) in x.reduce(UInt64(0)) { $0 + UInt64($1) } }
  let total = sum(values)
  for _ in 0..<128 {
    let next = try Rules.exchange(values, width: 3)
    #expect(sum(next) == total)
    #expect(next.max()! <= values.max()! && next.min()! >= values.min()!)
    values = next
  }
  #expect(throws: Violation.self) { try Rules.exchange(values, width: 2) }
}

@Test func exactCohortSplit() throws {
  #expect(try Conservation.split(11, weights: [1, 1, 1]) == [4, 4, 3])
  #expect(try Conservation.split(.max, weights: [0, .max]) == [0, .max])
  #expect(try Conservation.split(.max, weights: [2, 1]).reduce(0, +) == .max)
  #expect(throws: Violation.self) { try Conservation.split(40, weights: [0, 0]) }
  #expect(throws: Violation.self) { try Conservation.split(1, weights: [.max, 1]) }
}

@Test func nonnegativeDonors() throws {
  for i in UInt64(0)..<1024 {
    let requests: [UInt64] = [i % 7, i % 19, i % 37, i % 43]
    let actual = try Conservation.outflow(available: i % 97, requests: requests)
    #expect(actual.reduce(0, +) == min(i % 97, requests.reduce(0, +)))
    #expect(zip(actual, requests).allSatisfy { $0 <= $1 })
  }
}
