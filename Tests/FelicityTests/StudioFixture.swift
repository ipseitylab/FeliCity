import Testing
@testable import Felicity

/// A click can publish a small edit synchronously or prepare a larger
/// scene on a worker. Assert on the state a player would see after either.
@MainActor
func waitForEdits(_ studio: Studio, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(30)
    while (studio.busy || studio.saving) && clock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    try #require(!studio.busy && !studio.saving, "Timed out during \(studio.busyMessage)", sourceLocation: sourceLocation)
}
