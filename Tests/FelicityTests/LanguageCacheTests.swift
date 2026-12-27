import Foundation
import Testing
import FelicityContracts
@testable import Felicity

struct LanguageCacheTests {
    @Test func sessionsShareOnlyTheValidatedBuiltInData() async throws {
        let result = try await withThrowingTaskGroup(of: (String, [String]).self) { jobs in
            for i in 0..<12 {
                jobs.addTask {
                    let words = try Words()
                    _ = words.text("missing_\(i)", false)
                    return (words.text("city", i.isMultiple(of: 2)), words.missing)
                }
            }
            var result = [(String, [String])]()
            for try await entry in jobs { result.append(entry) }
            return result
        }
        #expect(result.allSatisfy { $0.1.count == 1 })
        #expect(Set(result.flatMap { $0.1 }).count == 12)
        #expect(result.filter { $0.0 == "City" }.count == 6)
        #expect(result.filter { $0.0 == "城市" }.count == 6)
        #expect(try Words().missing.isEmpty)
    }

    @Test func allStaticLabelsMatchTheirLanguageIncludingApostrophes() throws {
        let words = try Words()
        for (pack, chinese) in [(words.en, false), (words.zh, true)] {
            for (id, message) in pack.messages where message.args.isEmpty && id != "world.name" {
                let expected = try CompiledMessage(message, locale: pack.locale).format([:])
                let rendered = words.text(String(id.dropFirst("world.".count)), chinese)
                if rendered != expected { Issue.record("Wrong \(pack.locale) label for \(id)") }
            }
        }
        #expect(words.missing.isEmpty)
    }

    @Test func fileSelectionIdentifiesTheExactSnapshot() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "测试 · City.json")
        func write(_ label: String) throws {
            try Data("""
            {"version":1,"id":"player.city","locale":"zh-Hans","direction":"ltr","namespace":"world",
             "messages":{"world.city":{"args":{},"pattern":"\(label)"}}}
            """.utf8).write(to: url, options: .atomic)
        }
        let base = try Words()
        try write("海港")
        var first = try base.replacingOverlay(at: url)
        #expect(first.sourceStamp == FileStamp(url))
        try write("山城")
        #expect(first.sourceStamp != FileStamp(url))
        let second = try first.replacingOverlay(at: url)
        #expect(second.sourceStamp == FileStamp(url))
        #expect(first.text("city", true) == "海港" && second.text("city", true) == "山城")
        #expect(!first.hasSameSelection(as: second))
        first.overlay = nil
        #expect(first.source == nil && first.sourceStamp == nil)
        #expect(base.text("city", false) == "City" && first.text("city", true) == "城市")
    }
}
