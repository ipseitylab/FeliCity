import CryptoKit
import Foundation
import Testing
@testable import FelicityContracts

struct DenseArchiveTests {
    private func archive(_ parts: [Archive.Part], mode: Archive.CompressionMode = .dense) throws -> Data {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var next = 0
        try Archive.write(to: file, header: .init(tick: 417, seed: 812, count: parts.count), mode: mode) { i in
            guard i == next else { throw Violation("Out-of-order page request") }
            next += 1
            return parts[i]
        }
        #expect(next == parts.count)
        return try Data(contentsOf: file)
    }

    private func verify(_ data: Data, matches parts: [Archive.Part]) throws {
        var i = 0
        let header = try Archive.scan(data) { part in
            guard parts.indices.contains(i), parts[i] == part else { throw Violation("Mismatch on page \(i)") }
            i += 1
        }
        #expect(i == parts.count)
        #expect(header == Archive.Header(tick: 417, seed: 812, count: parts.count))
    }

    // Rebuild the trailer so malformed input tests the decoder as well as the digest.
    private func sealed(_ data: Data) -> Data {
        let body = data.dropLast(32)
        return Data(body) + Data(SHA256.hash(data: body))
    }

    @Test func rawBitPatternsAndPageMetadataSurviveEveryFilter() throws {
        var pattern = Data()
        for bits: UInt32 in [0, 0x80000000, 1, 0x807fffff, 0x7f800000, 0x7fc01234, .max] {
            pattern.appendLE(bits)
        }
        var parts = [Archive.Part]()
        for tag in ["ELEV", "LAND", "HYDR", "CITZ", "PHIS", "STUD", "VOLS", "CALS", "CELL", "ECOF",
                    "WARD", "DEMR", "SURF"] {
            let layout = try #require(Archive.Codec.filter(for: tag))
            let width = Int(layout.width)
            var payload = Data(count: width * 2048)
            for row in 0..<2048 {
                for i in 0..<width { payload[row * width + i] = pattern[(i + (row / 64)) % pattern.count] }
                payload[row * width] = UInt8(truncatingIfNeeded: row)
            }
            parts.append(.init(tag, version: 9, required: false, payload: payload))
            // A future schema may have an incomplete final record or an unaligned header.
            parts.append(.init(tag, version: 9, required: false, index: 1, payload: Data(payload.dropFirst())))
        }
        let bytes = try archive(parts)
        let compact = try archive(parts, mode: .compact)
        #expect(bytes.count <= compact.count)
        try verify(bytes, matches: parts)
        try verify(compact, matches: parts)
    }

    @Test func wordDeltaAndShuffleHaveBoundedSelfDescribingWidths() throws {
        for (tag, width, codec, size) in [("LAND", 4, 4, 2048), ("LAND", 4, 6, Archive.maximumPart), ("PHIS", 128, 3, Archive.maximumPart)] {
            var raw = Data(count: size)
            raw.withUnsafeMutableBytes { (p: UnsafeMutableRawBufferPointer) in
                for i in 0..<(p.count / width) {
                    p.storeBytes(of: (UInt32(i) &* 0xffffab57).littleEndian, toByteOffset: i * width, as: UInt32.self)
                }
            }
            let parts = [Archive.Part(tag, payload: raw)]
            let bytes = try archive(parts)
            try #require(bytes[10] == 2 && bytes[39] == codec && bytes[56] == width)
            try verify(bytes, matches: parts)
            for (at, invalid) in [(10, 0), (10, 1), (10, 3), (38, 2), (39, 7), (56, 0), (56, 1), (56, 3), (56, 255)] {
                var bad = bytes
                bad[at] = UInt8(invalid)
                #expect(throws: Violation.self) { _ = try Archive.scan(sealed(bad)) }
            }
            if codec == 6 {
                for period: UInt16 in [0, 1, 65535] {
                    var bad = bytes
                    bad[57] = UInt8(truncatingIfNeeded: period)
                    bad[58] = UInt8(period >> 8)
                    #expect(throws: Violation.self) { _ = try Archive.scan(sealed(bad)) }
                }
            }
            var beyondLimit = bytes
            beyondLimit[44] = 1 // 1 MiB + 1
            beyondLimit[46] = 16
            #expect(throws: Violation.self) { _ = try Archive.scan(sealed(beyondLimit)) }
        }
    }

    @Test func groupsSplitOnByteAndRecordLimitsWithoutChangingLogicalOrder() throws {
        var parts = [Archive.Part]()
        for i in 0..<(2 * Archive.Group.limit + 1) {
            parts.append(.init("TRIP", version: 2, required: false, index: i, payload: Data([1, 2, 3, UInt8(truncatingIfNeeded: i)])))
        }
        let half = Data(repeating: 82, count: Archive.maximumPart / 2 - 4)
        for (i, page) in [half, half, Data([3]), Data(repeating: 4, count: Archive.maximumPart)].enumerated() {
            parts.append(.init("NETW", index: i, payload: page))
        }
        parts.append(.init("FUTR", version: 42, required: false, payload: Data([5])))
        let bytes = try archive(parts)
        try #require(bytes[39] == 5)
        try verify(bytes, matches: parts)
        #expect(try bytes.count < archive(parts, mode: .compact).count)
        for (at, invalid) in [(10, 0), (10, 1), (12, 0), (36, 0), (40, 1), (52, Int(bytes[52] ^ 1))] {
            var bad = bytes
            bad[at] = UInt8(invalid)
            #expect(throws: Violation.self) { _ = try Archive.scan(sealed(bad)) }
        }
    }

    @Test func validZstdAndCRCStillRejectInvalidNestedTables() throws {
        func record(_ size: UInt32 = 300) -> Data {
            var bytes = Data()
            bytes.appendLE(size)
            bytes.append(Data(repeating: 6, count: 300))
            return bytes
        }
        var excessive = Data()
        for _ in 0...Archive.Group.limit { excessive.append(record()) }
        for (raw, count) in [(record(), 1), (record() + record(), 1), (record() + record(), 3),
                             (record() + record(0), 2), (record() + record(.max), 2),
                             (record() + record() + Data([1]), 3), (excessive, Archive.Group.limit + 1)] {
            var bytes = try archive([.init("TEST", payload: raw)])
            try #require(bytes[39] == 2)
            bytes[12] = UInt8(count)
            bytes[39] = 5
            #expect(throws: Violation.self) { _ = try Archive.scan(sealed(bytes)) }
        }
    }

    @Test func propertyPagesHandleExactBoundariesAndSlicedData() throws {
        let limit = Archive.maximumPart
        for length in [1, limit - 1, limit, limit + 1, 2 * limit] {
            var input = Data(repeating: 19, count: length + 11)
            input[11] = 13
            input[input.endIndex - 1] = 98
            let bytes = input.dropFirst(11)
            let value = try PagedProperty(bytes)
            #expect(value.count == (length <= limit ? 1 : 2))
            var reader = PagedProperty.Reader()
            for index in 0..<value.count {
                let part = try value.part("FLOW", index)
                #expect(part.index == index && part.version == (length <= limit ? 1 : 2))
                let output = try reader.accept(part, declared: value.count)
                if index + 1 == value.count { #expect(output == bytes) }
                else { #expect(output == nil) }
            }
            #expect(throws: Violation.self) { _ = try value.part("FLOW", value.count) }
        }
        #expect(throws: Violation.self) { _ = try PagedProperty(Data()) }
        #expect(throws: Violation.self) { _ = try PagedProperty(Data(count: limit * PagedProperty.maximumPages + 1)) }
        let page = Archive.Part("FLOW", version: 2, payload: Data(count: limit))
        for claimed: Int? in [nil, 0, 1, PagedProperty.maximumPages + 1, Int.max] {
            var reader = PagedProperty.Reader()
            #expect(throws: Violation.self) { _ = try reader.accept(page, declared: claimed) }
        }
    }

    @Test func cancellationDuringAGroupStopsBeforeTheNextVisitor() async throws {
        let parts = (0..<64).map { Archive.Part("NETW", index: $0, payload: Data(repeating: 1, count: 50)) }
        let bytes = try archive(parts)
        try #require(bytes[39] == 5)
        let task = Task {
            var visits = 0
            do {
                try Archive.scan(bytes) { _ in
                    visits += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                }
                return -1
            } catch is CancellationError { return visits }
        }
        #expect(try await task.value == 1)
    }
}
