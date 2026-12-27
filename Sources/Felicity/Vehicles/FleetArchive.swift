import Foundation
import simd
import FelicityContracts

/// Offsets into the file are relative to its first byte. A Data slice can
/// have a nonzero startIndex, or an address without natural word alignment.
struct MotorLayout {
    static let count = MotorArchive.models.count * 4
    static let start = 4 * (count * 2 + 3)
    static let byteLimit = (96 << 20) - 1
    let indexOffset: Int
    let ranges: [Range<Int>]
    let vertexBase: [Int]

    init(_ raw: UnsafeRawBufferPointer) throws {
        let count = Self.count, start = Self.start
        guard raw.count > start, raw.count <= Self.byteLimit else { throw Violation("fleet") }
        func word(_ i: Int) -> Int {
            Int(raw.loadUnaligned(fromByteOffset: 4 * i, as: UInt32.self))
        }
        let v = word(1), k = word(2)
        guard word(0) == MotorArchive.version, v > 0, k > 0, v % 16 == 0, k % 4 == 0,
              start + v + k == raw.count else { throw Violation("fleet") }
        let offset = start + v
        var ranges = [Range<Int>](), bases = [Int]()
        ranges.reserveCapacity(count)
        bases.reserveCapacity(count)
        var cursor = 0
        for i in 0..<count {
            let length = word(3 + i), base = word(3 + count + i)
            let finish = cursor + length
            guard length > 0, length % 3 == 0, finish <= k / 2, base < v / 16,
                  i == 0 ? base == 0 : base > bases[i - 1] else { throw Violation("fleet") }
            ranges.append(cursor..<finish)
            bases.append(base)
            cursor = finish + finish % 2
        }
        guard cursor == k / 2 else { throw Violation("fleet") }

        // Joint numbers below 1024 are either a direct key (0...34)
        // or a 3×3×3 tile plus that key. The remaining codes are reserved.
        for i in stride(from: start + 12, to: offset, by: 16) {
            let joint = raw.loadUnaligned(fromByteOffset: i, as: UInt32.self) >> 8
            guard joint < 35 || (64..<1009).contains(joint) || joint >= 1024 else { throw Violation("fleet") }
        }
        func index(_ i: Int) -> Int {
            Int(raw.loadUnaligned(fromByteOffset: offset + i * 2, as: UInt16.self))
        }
        for i in 0..<count {
            let range = ranges[i]
            let n = (i + 1 == count ? v / 16 : bases[i + 1]) - bases[i]
            guard (3...65535).contains(n), n <= range.count else { throw Violation("fleet") }
            for j in stride(from: range.lowerBound, to: range.upperBound, by: 3) {
                let a = index(j), b = index(j + 1), c = index(j + 2)
                guard a < n, b < n, c < n, a != b, b != c, a != c else { throw Violation("fleet") }
            }
            if range.upperBound % 2 == 1, index(range.upperBound) != 0 { throw Violation("fleet") }
        }
        indexOffset = offset
        self.ranges = ranges
        vertexBase = bases
    }
}

/// Each Fleet.mesh record has one vertex count followed by float4
/// positions and a 24-bit livery. Validate before allocating GPU storage.
struct FleetLayout {
    static let count = ScenicBalloon.offset
    static let byteLimit = count * (4 + 60_000 * 16)
    let spans: [Range<Int>]
    let fileOffsets: [Int]
    let vertexCount: Int

    init(_ data: Data) throws {
        var spans = [Range<Int>](), offsets = [Int]()
        var offset = 0, total = 0
        try data.withUnsafeBytes { raw in
            func point(_ at: Int) -> V4 { raw.loadUnaligned(fromByteOffset: at, as: V4.self) }
            for _ in 0..<Self.count {
                guard offset + 4 <= raw.count else { throw Violation("fleet") }
                let n = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                offset += 4
                let end = offset + n * 16
                guard n > 0, n < 60_000, n % 3 == 0, end <= raw.count else { throw Violation("fleet") }
                spans.append(total..<(total + n))
                offsets.append(offset)
                total += n
                for j in stride(from: offset, to: end, by: 48) {
                    let a = point(j), b = point(j + 16), c = point(j + 32)
                    guard a.w == b.w, a.w == c.w, (0...16_777_215).contains(a.w), a.w.rounded() == a.w,
                          Self.valid(a), Self.valid(b), Self.valid(c),
                          length_squared(cross(b.xyz3 - a.xyz3, c.xyz3 - a.xyz3)) > 1e-15
                    else { throw Violation("fleet") }
                }
                offset = end
            }
            guard offset == raw.count else { throw Violation("fleet") }
        }
        self.spans = spans
        fileOffsets = offsets
        vertexCount = total
    }
    private static func valid(_ vertex: V4) -> Bool {
        abs(vertex.x) < 501 && abs(vertex.y) < 501 && abs(vertex.z) < 501
    }
}
