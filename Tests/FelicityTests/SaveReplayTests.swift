import Foundation
import Testing
import FelicityContracts
@testable import Felicity

/// Expensive gates run explicitly. Checkpoints are produced by independent
/// processes. Dictionary encoding order may differ across those processes.
@Suite(.serialized)
struct SaveReplayTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_REPLAY_DIRECTORY"] != nil))
    func continuousAndRestartedRunsAgree() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["FEL_REPLAY_DIRECTORY"])
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let checkpoint = folder.appending(path: "continuous.h56.fel")
        try await verifyPlayable(checkpoint)
        try compareRuns(in: folder)
    }

    // Use the same worker boundary as GameSession. In Debug, retaining several
    // cities on the worker stack during geometry construction can exhaust it.
    private func verifyPlayable(_ checkpoint: URL, against source: City? = nil) async throws {
        let onDisk = try WorldFile.read(checkpoint)
        if let source { try WorldFile.verifySnapshot(onDisk, against: source) }
        let (playable, usedBackup, _) = try await prepareContent { try WorldFile.recoverForPlay(checkpoint) }
        try #require(!usedBackup)
        // Empty maps intentionally have no bound native reservation index.
        if playable.people.isEmpty {
            try #require(playable.town.population == 0 && playable.census.net == 0)
        } else {
            try #require(playable.people.validReservations)
        }
        try WorldFile.verifySnapshot(playable, against: onDisk)
    }

    private func compareRuns(in folder: URL) throws {
        let expected = try WorldFile.read(folder.appending(path: "continuous.fel"))
        let actual = try WorldFile.read(folder.appending(path: "resumed.fel"))
        guard expected.people.count > 0, expected.tick > 0, expected.town.hour == actual.town.hour,
              expected.town.population == actual.town.population, expected.town.employed == actual.town.employed,
              expected.town.hour == 80, actual.people.validReservations, expected.people.validReservations,
              expected.town.roadIncome == actual.town.roadIncome,
              expected.traffic.arrivals == actual.traffic.arrivals, expected.traffic.denied == actual.traffic.denied,
              expected.traffic.simulationTime == actual.traffic.simulationTime,
              expected.traffic.running.map(\.position) == actual.traffic.running.map(\.position),
              expected.traffic.running.map(\.driver?.passengerID) == actual.traffic.running.map(\.driver?.passengerID)
        else { throw Violation("checkpoint replay drift") }
        try WorldFile.verifySnapshot(actual, against: expected)
        print("Restart matched at hour \(expected.town.hour), tick \(expected.tick), \(expected.people.count) residents, \(expected.town.lots.count) lots, \(expected.traffic.reservedCount) vehicles")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FEL_REPLAY_DIRECTORY"] != nil))
    func bundledCitiesOpenAndMigrateWithoutChangingOriginals() async throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/Felicity/Resources")
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        for group in ["Examples", "Practice"] {
            let files = try FileManager.default.contentsOfDirectory(at: resources.appending(path: group),
                                                                    includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "fel" }.sorted { $0.path < $1.path }
            try #require(!files.isEmpty)
            for file in files {
                let original = try Data(contentsOf: file)
                let slot = folder.appending(path: group + "-" + file.lastPathComponent)
                let (city, fallback, _) = try await prepareContent { try WorldFile.recoverForPlay(file) }
                try #require(!fallback)
                try autoreleasepool { try WorldFile.write(city, to: slot, mode: .dense) }
                try await verifyPlayable(slot, against: city)
                guard try Data(contentsOf: file) == original else { throw Violation("source city changed") }
                print("Migrated \(group)/\(file.lastPathComponent), hour \(city.town.hour), \(city.people.count) residents")
            }
        }
    }
}
