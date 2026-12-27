import Foundation
import Testing
@testable import FelicityContracts

struct MemoryArchiveTests {
    @Test(arguments: [Archive.CompressionMode.rapid, .compact, .dense])
    func slicesAndFilesUseIdenticalChecks(_ mode: Archive.CompressionMode) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let header = Archive.Header(tick: 57, seed: 13, count: 3)
        // Incompressible material spanning multiple read buffers, followed
        // by a tiny page and a highly compressible page.
        var seed: UInt64 = 0x48bae
        var noise = Data(count: 331_757)
        noise.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            for i in bytes.indices {
                seed = seed &* 6364136223846793005 &+ 1
                bytes[i] = UInt8(truncatingIfNeeded: seed >> 37)
            }
        }
        let pages = [noise, Data([42]), Data(repeating: 9, count: Archive.maximumPart)]
        try Archive.write(to: url, header: header, mode: mode) { i in
            .init("GRID", index: i, payload: pages[i])
        }
        var disk = [Archive.Part]()
        #expect(try Archive.scan(url) { disk.append($0) } == header)
        let payload = try Data(contentsOf: url)
        let framed = Data([1, 3, 5]) + payload + Data([7])
        let embedded = framed.dropFirst(3).dropLast()
        #expect(embedded.startIndex != 0)
        var unpacked = [Archive.Part]()
        #expect(try Archive.scan(embedded) { unpacked.append($0) } == header)
        #expect(unpacked == disk && unpacked.map(\.payload) == pages)
        for end in [0, 1, 31, 63, 128 << 10, payload.count - 1] {
            #expect(throws: Violation.self) { try Archive.scan(embedded.prefix(end)) }
        }
        #expect(throws: Violation.self) { try Archive.scan(framed.dropFirst(3)) }
        var damaged = embedded
        damaged[damaged.endIndex - 1] ^= 1
        #expect(throws: Violation.self) { try Archive.scan(damaged) }
    }
}
