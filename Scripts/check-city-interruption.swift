import Darwin
import FelicityContracts
import Foundation

@testable import Felicity

// Launch a private world writer, interrupt it after at least one MiB is
// visible in the staged file, then validate both rollback and a real retry.
func ensure(_ ok: Bool, _ message: String) throws {
  if !ok { throw Violation(message) }
}
let args = CommandLine.arguments
func check(_ source: City, slot: URL, expected: [UInt64]) throws {
  for (index, url) in Archive.generations(slot).enumerated() {
    try autoreleasepool {
      var reference = source
      reference.tick = expected[index]
      let result = try WorldFile.read(url)
      try WorldFile.verifySnapshot(result, against: reference)
    }
  }
}

// The game also prepares geometry and reconnects routes. An archive that
// decodes successfully still needs to survive this second stage.
func playBackups(_ seed: URL, folder: URL) throws {
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
  let slot = folder.appending(path: "Fallback.fel")
  let files = Archive.generations(slot)
  let bytes = try Data(contentsOf: seed, options: .mappedIfSafe)
  try ensure(bytes.count > 64, "missing archive")
  let (expected, usedBackup, _) = try WorldFile.recoverForPlay(seed)
  try ensure(!usedBackup, "expected an intact source")
  // Exercise both an incomplete header and a full-size archive whose
  // final checksum byte no longer matches. Only touch private copies.
  let short = bytes.prefix(31)
  try short.write(to: slot, options: .withoutOverwriting)
  for index in 1...2 {
    try bytes.write(to: files[index], options: .withoutOverwriting)
    try autoreleasepool {
      let (actual, recovered, _) = try WorldFile.recoverForPlay(slot)
      try ensure(recovered, "fallback status missing")
      try WorldFile.verifySnapshot(actual, against: expected)
      try ensure(try Data(contentsOf: slot) == short, "primary unexpectedly rewritten")
      print("Playable generation \(index) matched at tick \(actual.tick), \(actual.people.count) residents")
    }
    if index == 1 {
      let edit = try FileHandle(forWritingTo: files[1])
      defer { try? edit.close() }
      try edit.seek(toOffset: UInt64(bytes.count - 1))
      try edit.write(contentsOf: Data([bytes[bytes.count - 1] ^ 1]))
      try edit.synchronize()
    }
  }
  var declined = false
  do { _ = try WorldFile.recoverForPlay(slot, backup: 1) }
  catch is Violation { declined = true }
  try ensure(declined, "explicit damaged generation silently fell through")
  try ensure(try Data(contentsOf: files[2], options: .mappedIfSafe) == bytes, "backup changed")
  print("Explicit damaged backup rejected, remaining good generation unchanged")
}

func launch() throws {
  let manager = FileManager.default
  try ensure(args.count == 4 && ["--test", "--child", "--recover"].contains(args[1]), "bad arguments")
  let folder = URL(fileURLWithPath: args[3], isDirectory: true)
  let seed = URL(fileURLWithPath: args[2])
  if args[1] == "--recover" { return try playBackups(seed, folder: folder) }
  let slot = folder.appending(path: "World.fel")
  let source = try WorldFile.read(seed)
  try ensure(source.people.count > 0, "expected residents")
  if args[1] == "--child" {
    var next = source
    next.tick += 4
    try WorldFile.write(next, to: slot, mode: .dense)
    return
  }
  try ensure(!manager.fileExists(atPath: folder.path), "use a new recovery folder")
  try manager.createDirectory(at: folder, withIntermediateDirectories: false)
  let base = source.tick
  for offset: UInt64 in 1...3 {
    var next = source
    next.tick += offset
    try WorldFile.write(next, to: slot, mode: offset == 2 ? .compact : .rapid)
  }
  let old = Archive.generations(slot)
  let original = try old.map { try Data(contentsOf: $0) }
  let child = Process()
  child.executableURL = URL(fileURLWithPath: args[0])
  child.arguments = ["--child", seed.path, folder.path]
  try child.run()
  defer {
    if child.isRunning {
      _ = kill(child.processIdentifier, SIGKILL)
      child.waitUntilExit()
    }
  }
  let deadline = ContinuousClock.now + .seconds(90)
  var size = 0
  while child.isRunning && size < 1 << 20 {
    let files = try manager.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.fileSizeKey])
    if let stage = files.first(where: { $0.pathExtension == "partial" }) {
      size = try stage.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    }
    try ensure(ContinuousClock.now < deadline, "timeout during write")
    if size < 1 << 20 { usleep(2000) }
  }
  try ensure(
    child.isRunning && kill(child.processIdentifier, SIGKILL) == 0, "writer exited before SIGKILL")
  child.waitUntilExit()
  try ensure(
    child.terminationReason == .uncaughtSignal && child.terminationStatus == SIGKILL,
    "did not interrupt")
  for (index, url) in old.enumerated() {
    try ensure(
      try Data(contentsOf: url) == original[index], "committed bytes changed after interruption")
  }
  let before = [base + 3, base + 2, base + 1]
  try check(source, slot: slot, expected: before)
  let (playable, recovered, _) = try WorldFile.recoverForPlay(slot)
  try ensure(
    !recovered && playable.tick == base + 3 && playable.people == source.people, "recovery mismatch"
  )
  print(
    "WorldFile SIGKILL after \(size) bytes, \(source.people.count) residents, three unchanged files \(before), original slot playable"
  )
  var next = source
  next.tick += 4
  try WorldFile.write(next, to: slot, mode: .dense)
  let after = [base + 4, base + 3, base + 2]
  try check(source, slot: slot, expected: after)
  print("WorldFile retry completed with \(after), all three generations matched the full snapshot")
  try playBackups(seed, folder: folder.appending(path: "fallback", directoryHint: .isDirectory))
}
do { try launch() } catch {
  print("World interruption check failed", error)
  exit(1)
}
