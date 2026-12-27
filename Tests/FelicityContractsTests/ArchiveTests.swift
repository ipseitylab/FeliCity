import Foundation
import Testing

@testable import FelicityContracts

private func withSlot(_ body: (URL) throws -> Void) throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: folder) }
  try body(folder.appendingPathComponent("test.fel"))
}

private func write(_ url: URL, _ tick: UInt64) throws {
  try Archive.write(to: url, header: .init(tick: tick, seed: 17, count: 1)) { _ in
    Archive.Part("TEST", payload: Data([3, 5, 7]))
  }
}

@Test func blockStream() throws {
  try withSlot { url in
    let header = Archive.Header(tick: 200, seed: 128, count: 9)
    try Archive.write(to: url, header: header) { i in
      .init("GRID", index: i, payload: Data(repeating: UInt8(i), count: Archive.maximumPart))
    }
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize!
    #expect(size < 200_000)
    var count = 0
    let decoded = try Archive.scan(url) { p in
      #expect(
        p.index == count && p.payload == Data(repeating: UInt8(count), count: Archive.maximumPart))
      count += 1
    }
    #expect(decoded == header && count == 9)
  }
}

@Test func fiscalMigration() throws {
  try withSlot { url in
    var old = Data()
    old.appendLE(UInt32(9999))
    old.appendLE(Int64(-440))
    old.append(0)
    old.appendLE(UInt32(10_030))
    try Archive.write(to: url, header: .init(tick: 19, seed: 1, count: 1)) { _ in
      .init("FISC", payload: old)
    }
    var state = Treasury()
    try Archive.scan(url) { part in state = try Treasury(bytes: part.payload, schema: part.version)
    }
    let p = try state.close(
      population: 10_002, revenue: 0, expenses: 10, dailyEMA: 10, dailyCommitments: 20)
    #expect(state.granted && p.grant == 0 && p.closingCash == -440)
    try Archive.write(to: url, header: .init(tick: 20, seed: 1, count: 1)) { _ in
      .init("FISC", version: 2, payload: state.encode())
    }
    var roundtrip = Treasury()
    try Archive.scan(url) { part in
      roundtrip = try Treasury(bytes: part.payload, schema: part.version)
    }
    #expect(roundtrip == state)
    old[13] = 0
    old[14] = 0
    #expect(throws: Violation.self) { try Treasury(bytes: old, schema: 1) }
    #expect(throws: Violation.self) { try Treasury(bytes: old, schema: 99) }
  }
}

@Test func interruptedWrite() throws {
  try withSlot { url in
    try write(url, 1)
    let original = try Data(contentsOf: url)
    #expect(throws: Violation.self) {
      try Archive.write(to: url, header: .init(tick: 2, seed: 1, count: 3)) { i in
        if i == 2 { throw Violation("Injected failure") }
        return .init("GRID", index: i, payload: Data([1, 2]))
      }
    }
    #expect(try Data(contentsOf: url) == original)
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        .count == 1)
  }
}

@Test func damagedSlot() throws {
  try withSlot { url in
    try write(url, 1)
    try write(url, 2)
    #expect(try Archive.verifiedSlot(url) == url)
    try Data([1]).write(to: url)
    #expect(try Archive.scan(Archive.verifiedSlot(url)).tick == 1)
    try write(url, 3)
    try Data([0]).write(to: url)
    #expect(try Archive.scan(Archive.verifiedSlot(url)).tick == 1)
  }
}

@Test func wireCorruption() throws {
  try withSlot { url in
    try write(url, 4)
    let original = try Data(contentsOf: url)
    #expect(original.prefix(8) == Data("FELICITY".utf8) && original[39] == 0)
    #expect(original[12] == 1 && original[16] == 4 && original.count == 91)
    for offset in [0, 8, 12, 16, 36, 38, 39, 40, 47, 51, 52, 56, 90] {
      var broken = original
      broken[offset] ^= 255
      try broken.write(to: url)
      #expect(throws: Violation.self) { try Archive.scan(url) }
    }
    for n in [0, 31, 48, 56, 89, 90] {
      try original.prefix(n).write(to: url)
      #expect(throws: Violation.self) { try Archive.scan(url) }
    }
    try (original + Data([9])).write(to: url)
    #expect(throws: Violation.self) { try Archive.scan(url) }
  }
}

@Test func rejectHugeAndNoncontiguous() throws {
  try withSlot { url in
    for p in [
      Archive.Part("TEST", index: 2, payload: Data([1])),
      .init("TEST", version: 0, payload: Data([1])), .init("TEST", payload: Data()),
      .init("TEST", payload: Data(count: Archive.maximumPart + 1)),
    ] {
      #expect(throws: Violation.self) {
        try Archive.write(to: url, header: .init(tick: 0, seed: 0, count: 1)) { _ in p }
      }
    }
  }
}
@Test func zstandardCompactAndLegacyReaders()throws {
  try withSlot { url in
    let raw=Data((0..<32768).map{UInt8(($0/16)%251)})
    for mode in [Archive.CompressionMode.compact,.rapid] {
      try Archive.write(to:url,header:.init(tick:11,seed:32,count:5),mode:mode){ i in
        .init("BOOK",index:i,payload:raw)
      }
      let bytes=try Data(contentsOf:url)
      #expect(bytes[10] == (mode == .compact ? 1:0))
      #expect(bytes[39] == (mode == .compact ? 2:1))
      var pages=0
      try Archive.scan(url) { page in
        #expect(page.index==pages && page.payload==raw)
        pages+=1
      }
      #expect(pages==5)
      if mode == .compact {
        #expect(Array(bytes[56..<60]) == [0x28,0xb5,0x2f,0xfd])
        for i in [10,39,44,56,60,67,bytes.count-40] {
          var bad=bytes
          bad[i] ^= i==10 ? 1:255
          try bad.write(to:url)
          #expect(throws:Violation.self){try Archive.scan(url)}
        }
        try bytes.write(to:url)
      }
    }
  }
}
@Test func interruptionsPreserveOneCompleteSlotAndRejectRacingWriters()throws {
  for point in [Archive.WritePoint.header,.part(0),.part(1),.checksum,.synced,.backup,.installed,.directory] {
    try withSlot { url in
      try write(url,1)
      try write(url,2)
      var locked=false
      #expect(throws:POSIXError.self){
        try Archive.write(to:url,header:.init(tick:3,seed:17,count:2),mode:.compact,checkpoint:{ stage in
          if stage == .header {
            do {try write(url,99)} catch is Violation {locked=true}
          }
          if stage==point {throw POSIXError(.ENOSPC)}
        }) { i in .init("GRID",index:i,payload:Data(repeating:0,count:4096)) }
      }
      #expect(locked)
      let committed=point == .installed || point == .directory
      #expect(try Archive.scan(url).tick == (committed ? 3:2))
      let latest=try Archive.verifiedSlot(url)
      #expect(latest==url)
      let content=try FileManager.default.contentsOfDirectory(atPath:url.deletingLastPathComponent().path)
      #expect(!content.contains{$0.hasSuffix(".partial") || $0.hasPrefix(".")})
      try write(url,4)
      #expect(try Archive.scan(url).tick==4)
    }
  }
}
@Test func thirdGenerationFallbackAndRetention()throws {
  try withSlot { url in
    for i in 1...5 {try write(url,UInt64(i))}
    let all=Archive.generations(url)
    let ticks=try all.map{try Archive.scan($0).tick}
    #expect(ticks==[5,4,3])
    try Data([0]).write(to:all[0])
    try Data([0]).write(to:all[1])
    #expect(try Archive.verifiedSlot(url)==all[2])
    try write(url,6)
    #expect(try Archive.scan(all[2]).tick==3)
    #expect(try Archive.scan(all[0]).tick==6)
  }
}
@Test func repeatedInstallFailuresPreserveDistinctGenerations()throws {
  try withSlot { url in
    for tick in 1...3 {try write(url,UInt64(tick))}
    for _ in 0..<4 {
      #expect(throws:POSIXError.self){
        try Archive.write(to:url,header:.init(tick:4,seed:17,count:1),checkpoint:{ stage in
          if stage == .backup {throw POSIXError(.ENOSPC)}
        }) { _ in .init("GRID",index:0,payload:Data(repeating:1,count:4096)) }
      }
    }
    try write(url,5)
    let ticks=try Archive.generations(url).map{try Archive.scan($0).tick}
    #expect(ticks==[5,3,2])
  }
}

@Test func bufferedArchiveHandlesSplitRecords() throws {
  try withSlot { url in
    // The first uncompressed page ends mid-header for the next record.
    var seed: UInt32 = 9
    let sizes = [(128 << 10) - 63, 501, 270_901, 1, Archive.maximumPart, 511]
    let pages = sizes.map { size in
      Data((0..<size).map { _ in
        seed = seed &* 1664525 &+ 1013904223
        return UInt8(truncatingIfNeeded: seed >> 24)
      })
    }
    for mode in [Archive.CompressionMode.compact, .rapid] {
      try Archive.write(to: url, header: .init(tick: 72, seed: 9, count: pages.count), mode: mode) {
        .init("PAGE", index: $0, payload: pages[$0])
      }
      var index = 0
      try Archive.scan(url) { part in
        #expect(part.index == index && part.payload == pages[index])
        index += 1
      }
      #expect(index == pages.count)
    }
  }
}

@Test func failedValidationLeavesAllGenerationsUntouched() throws {
  try withSlot { url in
    for tick in 1...3 { try write(url, UInt64(tick)) }
    let paths = Archive.generations(url)
    let original = try paths.map { try Data(contentsOf: $0) }
    var staged: URL?
    #expect(throws: Violation("unplayable")) {
      try Archive.write(to: url, header: .init(tick: 4, seed: 0, count: 1), validateStaged: { temp in
        staged = temp
        #expect(try Archive.scan(temp).tick == 4)
        #expect(throws: Violation.self) { try write(paths[1], 999) }
        throw Violation("unplayable")
      }) { _ in .init("TEST", payload: Data([4])) }
    }
    let temp = try #require(staged)
    #expect(!FileManager.default.fileExists(atPath: temp.path))
    #expect(try paths.map { try Data(contentsOf: $0) } == original)
  }
}

@Test func regularFilesOnlyAndNoFollowDuringRotation() throws {
  try withSlot { url in
    let fm = FileManager.default
    let folder = url.deletingLastPathComponent()
    let link = Archive.generations(url)[1]
    let other = folder.appendingPathComponent("other")
    try write(url, 1)
    try write(other, 2)
    try fm.createSymbolicLink(at: link, withDestinationURL: other)
    let bytes = try Data(contentsOf: other)
    #expect(try FileSnapshot.read(link, limit: bytes.count) == bytes)
    #expect(throws: (any Error).self) { try FileSnapshot.read(link, limit: 4096, followLinks: false) }
    #expect(throws: Violation("capacity")) { try FileSnapshot.read(other, limit: bytes.count - 1) }
    #expect(throws: Violation.self) { try Archive.scan(folder) }
    #expect(throws: Violation.self) { try write(url, 3) }
    #expect(try Archive.scan(url).tick == 1)
    #expect(try Data(contentsOf: other) == bytes)
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == other.path)
  }
}

@Test func snapshotRejectsConcurrentInPlaceWrites() throws {
  try withSlot { url in
    try write(url, 1)
    #expect(throws: Violation("fileChanged")) {
      try FileSnapshot.withReader(url, followLinks: false) { handle, size in
        _ = try handle.read(upToCount: size)
        try Data([1, 2]).write(to: url)
      }
    }
  }
}

@Test func aConcurrentFileReplacementIsNeverOverwritten() throws {
  for index in 0..<3 {
    try withSlot { url in
      for tick in 1...3 { try write(url, UInt64(tick)) }
      let slots = Archive.generations(url)
      let before = try slots.map { try Data(contentsOf: $0) }
      let replacement = Data("Another editor's save".utf8)
      #expect(throws: Violation("fileChanged")) {
        try Archive.write(to: url, header: .init(tick: 4, seed: 17, count: 1), validateStaged: { _ in
          try replacement.write(to: slots[index], options: .atomic)
        }) { _ in .init("TEST", payload: Data([4])) }
      }
      for (i, slot) in slots.enumerated() {
        #expect(try Data(contentsOf: slot) == (i == index ? replacement : before[i]))
      }
      #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).count == 3)
    }
  }
}

@Test func postValidationAndCommitRacesRetainExternalData() throws {
  try withSlot { url in
    try write(url, 1)
    let before = try Data(contentsOf: url)
    let other = Data([8, 9, 10])
    #expect(throws: Violation("fileChanged")) {
      try Archive.write(to: url, header: .init(tick: 2, seed: 17, count: 1), validateStaged: { file in
        try other.write(to: file, options: .atomic)
      }) { _ in .init("TEST", payload: Data([2])) }
    }
    #expect(try Data(contentsOf: url) == before)
    #expect(throws: Violation("fileChanged")) {
      try Archive.write(to: url, header: .init(tick: 2, seed: 17, count: 1), checkpoint: { point in
        if point == .backup { try other.write(to: url, options: .atomic) }
      }) { _ in .init("TEST", payload: Data([2])) }
    }
    #expect(try Data(contentsOf: url) == other)
    #expect(try Data(contentsOf: Archive.generations(url)[1]) == before)
  }
}

@Test func cancellationAtLastCheckpointLeavesExistingPrimary() async throws {
  let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: parent) }
  let file = parent.appendingPathComponent("City.fel")
  try write(file, 9)
  let job = Task.detached {
    try Archive.write(to: file, header: .init(tick: 10, seed: 17, count: 1), checkpoint: { stage in
      if stage == .backup { withUnsafeCurrentTask { $0?.cancel() } }
    }) { _ in .init("TEST", payload: Data([10])) }
  }
  await #expect(throws: CancellationError.self) { try await job.value }
  #expect(try Archive.scan(file).tick == 9)
  #expect(try !FileManager.default.contentsOfDirectory(atPath: parent.path).contains { $0.hasSuffix(".partial") })
}
