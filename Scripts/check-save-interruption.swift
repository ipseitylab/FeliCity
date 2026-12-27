// Built by check-save-replay.sh. Exercise real process death and competing
// applications in a private directory. Only the children we launch are killed.
import Darwin
import Foundation
import FelicityContracts

private let fm = FileManager.default

private func require(_ ok: Bool, _ message: String) throws {
    if !ok { throw Violation(message) }
}

private func stageName(_ point: Archive.WritePoint) -> String {
    switch point {
    case .header: "header"
    case .part(let index): "part-\(index)"
    case .checksum: "checksum"
    case .synced: "synced"
    case .backup: "backup"
    case .installed: "installed"
    case .directory: "directory"
    }
}

private func waitFor(_ marker: URL) throws {
    let deadline = ContinuousClock.now + .seconds(15)
    while !fm.fileExists(atPath: marker.path) {
        try require(ContinuousClock.now < deadline, "timeout waiting for \(marker.lastPathComponent)")
        usleep(5_000)
    }
}

private func save(_ folder: URL, tick: UInt64, stop: String? = nil) throws {
    let slot = folder.appending(path: "city.fel")
    let mode = [Archive.CompressionMode.rapid, .compact, .dense][Int(tick % 3)]
    try Archive.write(to: slot, header: .init(tick: tick, seed: 971, count: 2), mode: mode, checkpoint: { point in
        guard stageName(point) == stop else { return }
        try Data().write(to: folder.appending(path: "ready-\(tick)"))
        try waitFor(folder.appending(path: "release"))
    }) { i in
        .init("TEST", index: i, payload: Data(repeating: UInt8(tick), count: i == 0 ? 257 : 513))
    }
}

private func readGeneration(_ url: URL, afterFirst: () throws -> Void = {}) throws -> UInt64 {
    var parts = [Archive.Part]()
    let header = try Archive.scan(url) { part in
        parts.append(part)
        if parts.count == 1 { try afterFirst() }
    }
    try require(parts.map(\.index) == [0, 1] && parts.allSatisfy { part in
        part.payload.count == (part.index == 0 ? 257 : 513) && part.payload.allSatisfy { $0 == header.tick }
    }, "mixed generations")
    return header.tick
}

private func read(_ folder: URL) throws -> [UInt64] {
    try Archive.generations(folder.appending(path: "city.fel")).map { try readGeneration($0) }
}

private func stop(_ child: Process) {
    if child.isRunning { _ = kill(child.processIdentifier, SIGKILL) }
    child.waitUntilExit()
}

// These are small two-page archives. Try every possible point of
// truncation, including the checksum, and one flipped bit at each byte.
private func rejectDamagedCopies(in folder: URL) throws {
    let slot = folder.appending(path: "city.fel")
    let modes: [Archive.CompressionMode] = [.rapid, .compact, .dense]
    for url in Archive.generations(slot) {
        let bytes = try Data(contentsOf: url)
        let header = try Archive.scan(bytes)
        let mode = modes[Int(header.tick % 3)]
        func expectRejected(_ copy: Data) throws {
            do { _ = try Archive.scan(copy) }
            catch is Violation { return }
            throw Violation("accepted damaged \(mode) archive at size \(copy.count)")
        }
        for i in bytes.indices {
            try expectRejected(bytes.prefix(i))
            var changed = bytes
            changed[i] ^= 1
            try expectRejected(changed)
        }
        try expectRejected(bytes + Data([0]))
        print("\(mode) rejected \(bytes.count) truncations, \(bytes.count) single-bit changes and trailing data")
    }
}

private func start(_ folder: URL, tick: UInt64, stage: String) throws -> Process {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["--writer", folder.path, String(tick), stage]
    try child.run()
    do {
        try waitFor(folder.appending(path: "ready-\(tick)"))
        return child
    } catch {
        stop(child)
        throw error
    }
}

private func release(_ children: [Process], in folder: URL) throws {
    try Data().write(to: folder.appending(path: "release"))
    let deadline = ContinuousClock.now + .seconds(20)
    while children.contains(where: { $0.isRunning }) {
        try require(ContinuousClock.now < deadline, "concurrent commit timeout")
        usleep(5_000)
    }
}

// Pause the reader after one logical page. A separate game process rotates
// all three names before we read the rest and verify the original checksum.
private func rotateWhileReading(_ folder: URL, index: Int) throws {
    let child = try start(folder, tick: 4, stage: "synced")
    defer { if child.isRunning { stop(child) } }
    let slot = Archive.generations(folder.appending(path: "city.fel"))[index]
    let before = try readGeneration(slot) {
        try release([child], in: folder)
        try require(child.terminationReason == .exit && child.terminationStatus == 0, "rotation failed")
        try require(try read(folder) == [4, 3, 2], "rotation not visible to new readers")
    }
    try require(before == UInt64(3 - index), "reader switched generations")
    print("Open generation \(index) read tick \(before) throughout rotation, new readers saw [4, 3, 2]")
}

private func exercise() throws {
    let root = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    func prepare(_ name: String) throws -> URL {
        let folder = root.appending(path: name, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        for tick: UInt64 in 1...3 { try save(folder, tick: tick) }
        return folder
    }
    try rejectDamagedCopies(in: prepare("damaged"))
    for index in 0..<3 {
        try rotateWhileReading(prepare("reader-\(index)"), index: index)
    }
    for stage in ["header", "part-0", "part-1", "checksum", "synced", "backup", "installed", "directory"] {
        let folder = try prepare(stage)
        let child = try start(folder, tick: 4, stage: stage)
        stop(child)
        try require(child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL, "missed checkpoint")
        let before = try read(folder)
        let installed = stage == "installed" || stage == "directory"
        let expected: [UInt64] = installed ? [4, 3, 2] : (stage == "backup" ? [3, 3, 2] : [3, 2, 1])
        try require(before == expected, "interruption at \(stage): \(before)")
        try save(folder, tick: 4)
        try require(try read(folder) == [4, 3, 2], "retry lost a generation")
        print("SIGKILL at \(stage) -> \(before), retry -> [4, 3, 2]")
    }
    // Every writer has observed the same initial files before any may commit.
    let folder = try prepare("concurrent")
    var children = [Process]()
    defer { for child in children where child.isRunning { stop(child) } }
    for tick: UInt64 in 4...11 { children.append(try start(folder, tick: tick, stage: "synced")) }
    try release(children, in: folder)
    let statuses = children.map { $0.terminationStatus }
    let winners = statuses.indices.filter { statuses[$0] == 0 }
    try require(winners.count == 1 && statuses.filter { $0 == 73 }.count == 7, "writer results \(statuses)")
    let final = try read(folder)
    try require(final == [UInt64(4 + winners[0]), 3, 2], "unexpected generations \(final)")
    let names = try fm.contentsOfDirectory(atPath: folder.path)
    try require(!names.contains { $0.hasPrefix(".") }, "concurrent writers left temporary files")
    print("8 concurrent processes -> one winner, seven conflicts, generations \(final)")
}

do {
    let args = CommandLine.arguments
    if args.count == 1 { try exercise() }
    else if args.count == 5, args[1] == "--writer", let tick = UInt64(args[3]), (4...11).contains(tick) {
        do { try save(URL(fileURLWithPath: args[2], isDirectory: true), tick: tick, stop: args[4]) }
        catch let issue as Violation where issue.description == "fileChanged" { exit(73) }
    } else { throw Violation("unexpected probe arguments") }
} catch {
    FileHandle.standardError.write(Data("Archive probe failed: \(error)\n".utf8))
    exit(1)
}
