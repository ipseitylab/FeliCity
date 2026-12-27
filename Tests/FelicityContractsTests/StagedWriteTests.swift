import Darwin
import Foundation
import Testing
@testable import FelicityContracts

struct StagedWriteTests {
    private func withSlot(_ body: (URL, URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder, folder.appending(path: "Place.fel"))
    }

    private func save(_ tick: UInt64, to slot: URL, checkpoint: (Archive.WritePoint) throws -> Void = { _ in }) throws {
        try Archive.write(to: slot, header: .init(tick: tick, seed: 41, count: 1), checkpoint: checkpoint) { _ in
            .init("TEST", payload: Data([1, 2, 3, 4]))
        }
    }

    private func partial(_ folder: URL) throws -> URL {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return try #require(files.first { $0.pathExtension == "partial" })
    }

    @Test func replacementBeforeValidationCannotBecomeTheNewPrimary() throws {
        for at in [Archive.WritePoint.header, .checksum, .synced] {
            try withSlot { folder, slot in
                for tick: UInt64 in 1...3 { try save(tick, to: slot) }
                let foreign = folder.appending(path: "Other.fel")
                try save(8, to: foreign)
                let contents = try Data(contentsOf: foreign)
                var replaced: URL?
                #expect(throws: Violation("fileChanged")) {
                    try save(4, to: slot) { point in
                        guard point == at else { return }
                        let file = try partial(folder)
                        try contents.write(to: file, options: .atomic)
                        replaced = file
                    }
                }
                #expect(try Archive.generations(slot).map { try Archive.scan($0).tick } == [3, 2, 1])
                let file = try #require(replaced)
                #expect(try Data(contentsOf: file) == contents)
            }
        }
    }

    @Test func cleanupCannotRemoveAnUnrelatedDirectoryOrFilesInsideIt() throws {
        try withSlot { folder, slot in
            try save(1, to: slot)
            var note: URL?
            #expect(throws: POSIXError(.EIO)) {
                try save(2, to: slot) { point in
                    guard point == .part(0) else { return }
                    let file = try partial(folder)
                    try FileManager.default.removeItem(at: file)
                    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
                    let marker = file.appending(path: "leave-me.txt")
                    try Data([7]).write(to: marker)
                    note = marker
                    throw POSIXError(.EIO)
                }
            }
            #expect(try Archive.scan(slot).tick == 1)
            let marker = try #require(note)
            #expect(try Data(contentsOf: marker) == Data([7]))
        }
    }

    @Test func aSameLengthInPlaceEditDuringEmissionIsDetected() throws {
        try withSlot { folder, slot in
            try save(1, to: slot)
            var changed = false
            #expect(throws: Violation("fileChanged")) {
                try Archive.write(to: slot, header: .init(tick: 2, seed: 41, count: 2), checkpoint: { point in
                    if point == .part(0) {
                        let file = try FileHandle(forWritingTo: partial(folder))
                        defer { try? file.close() }
                        try file.seek(toOffset: 8)
                        try file.write(contentsOf: Data([0x7f]))
                        changed = true
                    }
                }) { i in
                    // A fixed, poorly compressible sequence forces the
                    // initial buffer to flush before this checkpoint.
                    var bytes = Data(count: 256 << 10)
                    bytes.withUnsafeMutableBytes { raw in
                        var word: UInt64 = 971
                        for offset in stride(from: 0, to: raw.count, by: 8) {
                            word = word &* 6_364_136_223_846_793_005 &+ 1
                            raw.storeBytes(of: word.littleEndian, toByteOffset: offset, as: UInt64.self)
                        }
                    }
                    return .init("TEST", index: i, payload: bytes)
                }
            }
            #expect(changed && !FileManager.default.fileExists(atPath: Archive.generations(slot)[1].path))
            #expect(try Archive.scan(slot).tick == 1)
        }
    }
}
