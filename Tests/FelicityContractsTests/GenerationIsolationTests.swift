import Darwin
import Foundation
import Testing
@testable import FelicityContracts

struct GenerationIsolationTests {
    private func withCity(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "海港 · Harbor.fel")
        try write(url, tick: 1)
        try test(url)
    }

    private func write(_ url: URL, tick: UInt64, checkpoint: (Archive.WritePoint) throws -> Void = { _ in }) throws {
        try Archive.write(to: url, header: .init(tick: tick, seed: 0, count: 1), checkpoint: checkpoint) { _ in
            .init("GRID", payload: Data(repeating: 7, count: 800))
        }
    }

    /// Some editors and synchronization tools restore mtime after a write.
    private func rewritePreservingDate(_ file: URL, bytes: Data = Data([0, 1])) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var original = stat()
        try #require(fstat(handle.fileDescriptor, &original) == 0)
        try handle.write(contentsOf: bytes)
        let dates = [original.st_atimespec, original.st_mtimespec]
        try #require(futimens(handle.fileDescriptor, dates) == 0)
        var after = stat()
        try #require(fstat(handle.fileDescriptor, &after) == 0)
        try #require(original.st_size == after.st_size)
        try #require(original.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec)
        try #require(original.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec)
    }

    @Test func copyFallbackRequiresTheExactVerifiedGeneration() throws {
        try withCity { file in
            let first = file.appendingPathExtension("copy")
            let second = file.appendingPathExtension("changed")
            let digest = try Archive.scanWithDigest(file, visit: { _ in }).digest
            try Archive.copyBackup(file, to: first, digest: digest)
            #expect(try Archive.scan(first).tick == 1)
            try write(file, tick: 2)
            #expect(throws: Violation("fileChanged")) {
                try Archive.copyBackup(file, to: second, digest: digest)
            }
            #expect(try Archive.scan(first).tick == 1)
        }
    }

    @Test func staleWriterCannotAlterAPublishedBackup() throws {
        try withCity { file in
            let original = try Data(contentsOf: file)
            let writer = try FileHandle(forWritingTo: file)
            defer { try? writer.close() }
            try write(file, tick: 2)
            // This handle still refers to the old primary. A hard link to
            // it would let a late write destroy the last good backup.
            try writer.truncate(atOffset: 0)
            let prior = Archive.generations(file)[1]
            #expect(try Data(contentsOf: prior) == original)
            #expect(try Archive.scan(file).tick == 2)
        }
    }

    @Test(arguments: [0, 1])
    func retrySeparatesLegacyHardLinks(_ linked: Int) throws {
        try withCity { file in
            let slots = Archive.generations(file)
            try write(file, tick: 2)
            if linked == 0 {
                try FileManager.default.moveItem(at: slots[1], to: slots[2])
            }
            // The old writer could stop after linking either generation
            // into the next slot, before installing its replacement.
            try FileManager.default.linkItem(at: slots[linked], to: slots[linked + 1])
            let old = try FileHandle(forWritingTo: slots[linked])
            defer { try? old.close() }
            try write(file, tick: 3)
            try old.truncate(atOffset: 0)
            #expect(try slots.map { try Archive.scan($0).tick } == [3, 2, 1])
        }
    }

    @Test func unreadableLinkedBackupsDoNotBlockASave() throws {
        try withCity { file in
            let slots = Archive.generations(file)
            try Data([0]).write(to: slots[1])
            try FileManager.default.linkItem(at: slots[1], to: slots[2])
            try write(file, tick: 2)
            #expect(try slots.prefix(2).map { try Archive.scan($0).tick } == [2, 1])
            #expect(try Data(contentsOf: slots[2]) == Data([0]))
        }
    }

    @Test(arguments: [false, true])
    func linkedBackupsBecomeIndependentEvenWithoutPrimaryRotation(_ missing: Bool) throws {
        try withCity { file in
            let slots = Archive.generations(file)
            try write(file, tick: 2)
            try FileManager.default.linkItem(at: slots[1], to: slots[2])
            if missing { try FileManager.default.removeItem(at: file) }
            let old = try FileHandle(forWritingTo: slots[1])
            defer { try? old.close() }
            try write(file, tick: 2)
            try old.truncate(atOffset: 0)
            #expect(try Archive.scan(file).tick == 2)
            #expect(try Archive.scan(slots[2]).tick == 1)
        }
    }

    @Test func snapshotCatchesSameLengthEditsEvenWithRestoredModificationTime() throws {
        try withCity { file in
            #expect(throws: Violation("fileChanged")) {
                try FileSnapshot.withReader(file, followLinks: false) { input, count in
                    _ = try input.read(upToCount: count / 2)
                    try rewritePreservingDate(file)
                    _ = try input.readToEnd()
                }
            }
        }
    }

    @Test func concurrentRevisionsCannotBeOverwritten() throws {
        for stage in [Archive.WritePoint.header, .backup] {
            try withCity { file in
                let original = try Data(contentsOf: file)
                #expect(throws: Violation("fileChanged")) {
                    try write(file, tick: 2) { step in
                        if step == stage { try rewritePreservingDate(file) }
                    }
                }
                #expect(try Data(contentsOf: file).starts(with: [0, 1]))
                if stage == .backup {
                    #expect(try Data(contentsOf: Archive.generations(file)[1]) == original)
                }
            }
        }
    }

    @Test func atomicReplacementYieldsOneCoherentSnapshot() throws {
        try withCity { file in
            let original = try Data(contentsOf: file)
            let read = try FileSnapshot.readContents(file, followLinks: false) { input, count in
                let first = try #require(try input.read(upToCount: count / 2))
                try Data([1, 2, 3]).write(to: file, options: .atomic)
                return first + (try input.readToEnd() ?? Data())
            }
            #expect(read == original)
            #expect(try Data(contentsOf: file) == Data([1, 2, 3]))
        }
    }

    @Test func atomicReplacementCannotHideAnEarlierInPlaceEdit() throws {
        try withCity { file in
            let original = Data([1, 2, 3, 4])
            let updated = Data([5, 6, 7, 8])
            try original.write(to: file)
            #expect(throws: Violation("fileChanged")) {
                _ = try FileSnapshot.readContents(file, followLinks: false) { input, count in
                    let first = try #require(try input.read(upToCount: count / 2))
                    try rewritePreservingDate(file, bytes: updated)
                    try updated.write(to: file, options: .atomic)
                    return first + (try input.readToEnd() ?? Data())
                }
            }
            #expect(try FileSnapshot.read(file, limit: 4) == updated)
        }
    }

    @Test func cancelledSearchDoesNotReportCorruption() async throws {
        let check = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try Archive.verifiedSlot(FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        }
        await #expect(throws: CancellationError.self) { try await check.value }
    }
}
