import Darwin
import Foundation
import Testing
@testable import FelicityContracts

struct CommitRecoveryTests {
    private func save(_ tick: UInt64, to file: URL,
                      checkpoint: (Archive.WritePoint) throws -> Void = { _ in }) throws {
        try Archive.write(to: file, header: .init(tick: tick, seed: 971, count: 1), checkpoint: checkpoint) { _ in
            .init("TEST", payload: Data([4, 5, 6]))
        }
    }

    @Test func retryAfterInstalledOrRepeatedSaveRetainsDistinctBackups() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for point in [Archive.WritePoint.installed, .directory] {
            let file = dir.appending(path: "\(point).fel")
            try save(1, to: file)
            try save(2, to: file)
            #expect(throws: POSIXError.self) {
                try save(3, to: file) { if $0 == point { throw POSIXError(.ENOSPC) } }
            }
            let generations = Archive.generations(file)
            #expect(try generations.map { try Archive.scan($0).tick } == [3, 2, 1])
            for _ in 0..<3 { try save(3, to: file) }
            #expect(try generations.map { try Archive.scan($0).tick } == [3, 2, 1])
            try save(4, to: file)
            #expect(try generations.map { try Archive.scan($0).tick } == [4, 3, 2])
        }
    }

    @Test func sameTickDifferentPayloadStillRotates() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "Paused.fel")
        for value: UInt8 in [1, 2, 3, 3] {
            try Archive.write(to: file, header: .init(tick: 9, seed: 971, count: 1), mode: .dense) { _ in
                .init("TEST", payload: Data([value]))
            }
        }
        var result = [UInt8]()
        for generation in Archive.generations(file) {
            try Archive.scan(generation) { result.append(contentsOf: $0.payload) }
        }
        #expect(result == [3, 2, 1])
    }

    @Test func aBackupChangedDuringTheLastCheckpointBlocksCommit() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for index in [1, 2] {
            let file = dir.appending(path: "City-\(index).fel")
            let backup = Archive.generations(file)[index]
            for tick: UInt64 in 1...3 { try save(tick, to: file) }
            let external = Data("External snapshot".utf8)
            #expect(throws: Violation("fileChanged")) {
                try save(4, to: file) { point in
                    if point == .backup { try external.write(to: backup, options: .atomic) }
                }
            }
            #expect(try Archive.scan(file).tick == 3)
            #expect(try Data(contentsOf: backup) == external)
        }
    }
}
