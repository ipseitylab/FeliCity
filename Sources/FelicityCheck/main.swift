import FelicityContracts
import Foundation
import Metal

do {
  // Release audits must count logical pages after expanding dense frames.
  // This path reads the archive without opening the game or using Metal.
  if CommandLine.arguments.dropFirst().first == "--archive" {
    let paths = CommandLine.arguments.dropFirst(2)
    guard !paths.isEmpty else { throw Violation("Supply archive paths") }
    for path in paths {
      let url = URL(fileURLWithPath: path)
      let header = try Archive.scan(url) { part in
        guard part.tag != "TILE" else { throw Violation("Obsolete area record in \(path)") }
      }
      print("\(url.lastPathComponent) • \(header.count) parts • CRC-32 and SHA-256 verified • unrestricted map")
    }
    exit(0)
  }
  for name in ["tick", "frame"] {
    let plan = try Spec.read(name, as: Plan.self)
    let waves = try plan.waves()
    print(
      "\(name) | \(plan.passes.count) passes | \(waves.count) waves | "
        + waves.map { $0.joined(separator: "+") }.joined(separator: " → "))
  }
  print(try SampleAudit.run())
  print(
    "1,000,000 resident rows | page layout only | \(try ResidentPage.footprint(rows:1_000_000)) B")
  guard let gpu = MTLCreateSystemDefaultDevice() else { throw Violation("No Metal device") }
  try Probe(device: gpu).verify(libraries: Array(CommandLine.arguments.dropFirst()))
} catch {
  FileHandle.standardError.write(Data("Contract failure: \(error)\n".utf8))
  exit(1)
}
