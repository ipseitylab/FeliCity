import Foundation
import FelicityContracts
import Metal
import Testing
@testable import Felicity

@MainActor
@Suite(.serialized)
struct ContentLoadingTests {
    /// Hold a decoder across Cancel and the start of a second request.
    /// No sleeps or timing assumptions about the CPU or disk are needed.
    @Test func cancelledDecoderCannotPublishOrUnlockTheNextRequest() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        let (signals, signal) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var iterator = signals.makeAsyncIterator()
        var results = [Int]()
        func start(_ number: Int) {
            s.loadContent("cityLoading") {
                await withCheckedContinuation { gate in _ = signal.yield(gate) }
                return number
            } apply: { results.append($0) }
            failed: { error in Issue.record("Unexpected error \(error)") }
        }
        start(1)
        let first = try #require(s.contentTask)
        let finishFirst = try #require(await iterator.next())
        #expect(s.busy && s.loadingContent && s.busyMessage == "cityLoading")
        s.back()
        #expect(!s.busy && !s.loadingContent && first.isCancelled)
        start(2)
        let second = try #require(s.contentTask)
        let finishSecond = try #require(await iterator.next())
        finishFirst.resume()
        await first.value
        #expect(results.isEmpty && s.busy && s.loadingContent)
        finishSecond.resume()
        await second.value
        #expect(results == [2])
        #expect(!s.busy && !s.loadingContent && s.busyMessage == "busy")

        start(3)
        let third = try #require(s.contentTask)
        let finishThird = try #require(await iterator.next())
        s.dirty = true
        finishThird.resume()
        await third.value
        #expect(results == [2] && s.dirty && s.message == "loadChanged")
        #expect(s.words.text(s.message, false) != s.words.text(s.message, true))
        #expect(s.words.missing.isEmpty)
        signal.finish()
    }

    @Test func cancellingBeforeDecodePreservesTheMenuAndPlayerProgress() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.presentMenu()
        let progress = s.progress, revision = s.revision, page = s.menuPage
        s.startCity {
            Issue.record("An already cancelled city should not start generating")
            return City(land: flatLab(), plan: Plan())
        }
        let request = try #require(s.contentTask)
        s.cancelContentLoad()
        await request.value
        #expect(!s.busy && !s.loadingContent && s.menuPage == page)
        #expect(s.progress == progress && s.revision == revision)
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".fel")
        s.openCity(missing)
        let load = try #require(s.contentTask)
        await load.value
        #expect(!s.busy && !s.loadingContent && s.menuPage == page)
        #expect(s.message == "saveMissing" && s.revision == revision && s.progress == progress)
        s.saving = true
        s.busy = true
        s.cancelContentLoad()
        #expect(s.saving && s.busy)
    }

    @Test(arguments: [nil, 1, 2] as [Int?])
    func cancelledRecoveryNeverReadsAnotherFile(_ backup: Int?) async throws {
        let request = Task { @MainActor in
            try WorldFile.recoverGeneration(URL(fileURLWithPath: "/unused.fel"), backup: backup) { _, _ -> Void in
                Issue.record("A cancelled read accessed the filesystem")
            }
        }
        request.cancel()
        do {
            try await request.value
            Issue.record("Expected cancellation")
        } catch is CancellationError {}
    }
}
