import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct FleetArchiveTests {
    private func fixture(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appending(path: "Sources/Felicity/Resources/\(name).mesh"))
    }

    private func replacing<T: BitwiseCopyable>(_ data: Data, at offset: Int, with value: T) -> Data {
        var edited = data
        let i = data.startIndex + offset
        withUnsafeBytes(of: value) { edited.replaceSubrange(i..<(i + $0.count), with: $0) }
        return edited
    }

    @Test func indexedLibraryIsValidEvenInsideUnalignedData() throws {
        let src = try fixture("Motors")
        var nested = Data([7, 1, 9])
        nested.append(src)
        nested.append(8)
        let slice = nested.dropFirst(3).dropLast()
        #expect(slice.startIndex == 3)
        let parsed = try MotorArchive(data: slice)
        #expect(parsed.ranges.count == VehicleModel.allCases.count * 4)
        #expect(parsed.vertexBase.first == 0 && parsed.vertexBase.count == parsed.ranges.count)
        #expect(parsed.bytes == src.count - MotorLayout.start)
        #expect(parsed.points.prefix(16) == src.dropFirst(MotorLayout.start).prefix(16))
        #expect(parsed.indices.suffix(16) == src.suffix(16))
    }

    @Test func rejectsInvalidOffsetsJointsAndCrossModelIndices() throws {
        // Minimal legal file with one padded triangle per level.
        let count = MotorLayout.count
        var words = [MotorArchive.version, UInt32(count * 48), UInt32(count * 8)]
        words += Array(repeating: 3, count: count)
        words += (0..<count).map { UInt32($0 * 3) }
        var file = words.withUnsafeBytes { Data($0) }
        for _ in 0..<count {
            let points: [SIMD4<UInt32>] = [.zero, [1, 0, 0, 0], [65536, 0, 0, 0]]
            points.withUnsafeBytes { file.append(contentsOf: $0) }
        }
        let split = file.count
        for _ in 0..<count {
            [UInt16(0), 1, 2, 0].withUnsafeBytes { file.append(contentsOf: $0) }
        }
        #expect(try MotorArchive(data: file).ranges.count == count)
        for bad in [
            file.dropLast(), file.dropFirst(), Data(), replacing(file, at: 4, with: UInt32.max),
            replacing(file, at: 12, with: UInt32.max),
            replacing(file, at: 12 + count * 4, with: UInt32(1)),
            replacing(file, at: MotorLayout.start + 12, with: UInt32(35 << 8)),
            replacing(file, at: MotorLayout.start + 12, with: UInt32(1012 << 8)),
            replacing(file, at: split, with: UInt16(3)),
            replacing(file, at: split + 2, with: UInt16(0)),
            replacing(file, at: split + 6, with: UInt16(1)),
            replacing(file, at: file.count - 4, with: UInt16.max)
        ] {
            #expect(throws: Violation("fleet")) { try MotorArchive(data: bad) }
        }
    }

    @Test func fleetRejectsNonFinitePositionsBadColorsAndBrokenFaces() throws {
        let file = try fixture("Fleet")
        let spans = try FleetLayout(file)
        #expect(spans.spans.count == ScenicBalloon.offset)
        #expect(spans.spans.last?.upperBound == spans.vertexCount)
        var collapsed = file
        collapsed.replaceSubrange(20..<36, with: file[4..<20])
        for bad in [
            collapsed, file.dropLast(), file + Data([0]), replacing(file, at: 0, with: UInt32.max),
            replacing(file, at: 4, with: Float.nan), replacing(file, at: 12, with: Float.infinity),
            replacing(file, at: 16, with: Float(-1)), replacing(file, at: 20, with: Float(1e20))
        ] {
            #expect(throws: Violation("fleet")) { try FleetLayout(bad) }
        }
    }
}
