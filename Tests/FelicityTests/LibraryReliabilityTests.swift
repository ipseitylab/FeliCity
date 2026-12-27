import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct LibraryReliabilityTests {
    private struct Shelf {
        let root, folder, source: URL
        let library: PackLibrary
        let english: LanguagePack
        let pack: AssetPack
        init() throws {
            root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            folder = root.appending(path: "资产库", directoryHint: .isDirectory)
            source = root.appending(path: "原文件.felpack")
            library = PackLibrary(folder: folder)
            english = try Words().en
            let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures/Courtyard.json")
            let asset = try PackAsset.input(fixture, key: "court")
            pack = try AssetPack(id: "city.courtyard", revision: 1, title: "庭院 · Courtyard", assets: [asset])
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try pack.encoded.write(to: source)
        }
        func install() async throws -> InstalledPack {
            try await library.install(source, reference: english)
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    @Test func refreshNoticesChangedContentAndReinstallRetainsOriginal() async throws {
        let shelf = try Shelf()
        defer { shelf.remove() }
        let item = try await shelf.install()
        #expect(try await shelf.library.list().items.first?.digest == item.digest)
        #expect(try await shelf.library.list().items.first?.digest == item.digest)
        let fm = FileManager.default
        let saved = try fm.attributesOfItem(atPath: item.url.path)
        let mtime = try #require(saved[.modificationDate] as? Date)
        var corrupt = shelf.pack.encoded
        corrupt[corrupt.count - 33] ^= 1
        try corrupt.write(to: item.url)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: item.url.path)
        await #expect(throws: Violation("packDigest")) {
            try await shelf.library.load(item, key: "court", reference: shelf.english)
        }
        #expect(try await shelf.library.list().skipped == [item.id])
        let repaired = try await shelf.install()
        let previous = try #require(repaired.recoveryCopy)
        #expect(previous.pathExtension == "damaged" && repaired.digest == item.digest)
        #expect(try Data(contentsOf: previous) == corrupt)
        #expect(try Data(contentsOf: item.url) == shelf.pack.encoded)
        #expect(try await shelf.library.list().items.count == 1)
        #expect(try await shelf.install().recoveryCopy == nil)
        try Data().write(to: item.url)
        let next = try await shelf.install()
        let empty = try #require(next.recoveryCopy)
        #expect(empty != previous)
        #expect(try Data(contentsOf: empty).isEmpty)
        #expect(try Data(contentsOf: previous) == corrupt)
        _ = try await shelf.library.load(item, key: "court", reference: shelf.english)
    }

    @Test func unsupportedAtomicRenameStillPreservesDamagedBytes() async throws {
        let shelf = try Shelf()
        defer { shelf.remove() }
        let fallback = PackLibrary(folder: shelf.folder, publish: { _, _, _ in ENOTSUP })
        let installed = try await fallback.install(shelf.source, reference: shelf.english)
        #expect(try Data(contentsOf: installed.url) == shelf.pack.encoded)
        let broken = Data([1, 2, 3])
        try broken.write(to: installed.url)
        let repaired = try await fallback.install(shelf.source, reference: shelf.english)
        let copy = try #require(repaired.recoveryCopy)
        #expect(try Data(contentsOf: copy) == broken)
        #expect(try Data(contentsOf: repaired.url) == shelf.pack.encoded)
    }

    @Test func damagedEntriesDoNotExhaustCapacityOrReplaceLinks() async throws {
        let shelf = try Shelf()
        defer { shelf.remove() }
        for i in 0..<128 {
            try Data([4]).write(to: shelf.folder.appending(path: "\(i).felpack"))
        }
        let item = try await shelf.install()
        let listing = try await shelf.library.list()
        #expect(listing.skipped.count == 128 && listing.items.count == 1)
        let fm = FileManager.default
        try fm.removeItem(at: item.url)
        let original = shelf.root.appending(path: "notes")
        try Data([3, 1, 4]).write(to: original)
        try fm.createSymbolicLink(at: item.url, withDestinationURL: original)
        await #expect(throws: Violation("packConflict")) { try await shelf.install() }
        #expect(try Data(contentsOf: original) == Data([3, 1, 4]))
        #expect(try fm.destinationOfSymbolicLink(atPath: item.url.path) == original.path)
        #expect(try await shelf.library.list().items.isEmpty)
    }

    @Test func exportCannotOverwriteAnotherManagedPack() async throws {
        let shelf = try Shelf()
        defer { shelf.remove() }
        let item = try await shelf.install()
        let dst = shelf.folder.appending(path: "other@1.felpack")
        try Data([5]).write(to: dst)
        let alias = shelf.root.appending(path: "alias", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: shelf.folder)
        for url in [dst, alias.appending(path: dst.lastPathComponent)] {
            await #expect(throws: Violation("packExportFolder")) { try await shelf.library.export(item, to: url) }
        }
        #expect(try Data(contentsOf: dst) == Data([5]))
        let output = shelf.root.appending(path: "copy.felpack")
        try await shelf.library.export(item, to: output)
        #expect(try Data(contentsOf: output) == shelf.pack.encoded)
    }
}
