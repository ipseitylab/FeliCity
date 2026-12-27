import CryptoKit
import Foundation
import Testing
import FelicityContracts

struct AssetPackTests {
    private let item = AssetPack.Input(key: "light", title: "Harbour Light", kind: .model, data: Data([1, 2, 3]))

    @Test func portableEnvelope() throws {
        let pack = try AssetPack(id: "harbour.port", revision: 5, title: "海港", assets: [item])
        let copy = try AssetPack(validating: pack.encoded)
        #expect(copy.manifest == pack.manifest)
        #expect(copy.contentDigest == pack.contentDigest)
        #expect(copy.contentDigest == AssetPack.digest(pack.encoded.dropLast(32)))
        #expect(try copy.payload(for: item.key) == item.data)
        #expect(throws: Violation.self) { try copy.payload(for: "other") }
        var shifted = Data([0, 1])
        shifted.append(pack.encoded)
        #expect(try AssetPack(validating: shifted.dropFirst(2)).payload(for: item.key) == item.data)
    }

    @Test func rejectInvalidMetadataAndConflicts() throws {
        for id in ["../bad", "world.core", "a..b", "a.b/c", "bad", "upper.Case"] {
            #expect(throws: Violation.self) { try AssetPack(id: id, revision: 1, title: "Hi", assets: [item]) }
        }
        #expect(throws: Violation.self) { try AssetPack(id: "hi.there", revision: 0, title: "Hi", assets: [item]) }
        #expect(throws: Violation.self) { try AssetPack(id: "hi.there", revision: 1, title: "Hi", assets: [item, item]) }
        #expect(throws: Violation.self) { try AssetPack(id: "hi.there", revision: 1, title: "Hi", assets: []) }
        let bad = AssetPack.Input(key: "../x", title: "x", kind: .map, data: Data([1]))
        #expect(throws: Violation.self) { try AssetPack(id: "hi.there", revision: 1, title: "Hi", assets: [bad]) }
    }

    @Test func rejectDamagedHeadersLengthsAndDigests() throws {
        let bytes = try AssetPack(id: "user.park", revision: 1, title: "Park", assets: [item]).encoded
        func seal(_ data: Data) -> Data { data + Data(SHA256.hash(data: data)) }
        var contents = bytes.dropLast(32)
        contents[contents.count - 1] ^= 1
        #expect(throws: Violation("packDigest")) { try AssetPack(validating: seal(contents)) }
        contents[8...11] = Data(repeating: 255, count: 4)
        for bad in [Data(), bytes.dropLast(), bytes + Data([1]), seal(contents),
                    seal(bytes.dropLast(33)), seal(bytes.dropLast(32) + Data([0]))] {
            #expect(throws: Violation.self) { try AssetPack(validating: bad) }
        }
    }
}
