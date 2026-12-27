import Foundation
import CryptoKit

/// Portable, self-contained assets. The envelope never contains paths, URLs or
/// executable entry points. A host must still validate the contents of each item.
public struct AssetPack: Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case model, blueprint, map, language, preset
        public var byteLimit: Int {
            switch self {
            case .model: 3 << 20
            case .blueprint: 16 << 20
            case .map: 48 << 20
            case .language: 8 << 20
            case .preset: 64 << 10
            }
        }
    }

    public struct Input: Sendable {
        public let key: String, title: String, kind: Kind, data: Data
        public init(key: String, title: String, kind: Kind, data: Data) {
            self.key = key
            self.title = title
            self.kind = kind
            self.data = data
        }
    }

    public struct Entry: Codable, Sendable, Equatable {
        public let key: String, title: String, kind: Kind
        public let bytes: Int, sha256: String
    }

    public struct Manifest: Codable, Sendable, Equatable {
        public let version: Int, id: String, revision: Int, title: String
        public let entries: [Entry]

        fileprivate func validate() throws {
            func label(_ value: String) -> Bool {
                (1...128).contains(value.utf8.count) &&
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }
            guard version == 1, qualified(id), id.utf8.count <= 96, !id.hasPrefix("world."),
                  (1...Int(Int32.max)).contains(revision), label(title),
                  (1...32).contains(entries.count), Set(entries.map(\.key)).count == entries.count
            else { throw Violation("packInvalid") }
            for entry in entries {
                guard qualified(id + "." + entry.key), !entry.key.contains("."), label(entry.title),
                      (1...entry.kind.byteLimit).contains(entry.bytes), entry.sha256.utf8.count == 64
                else { throw Violation("packInvalid") }
            }
        }
    }

    public static let limit = 64 << 20
    private static let magic = Data("FELPK001".utf8)
    public let manifest: Manifest
    public let encoded: Data
    private let payloadOffset: Int

    /// Both initializers compute or verify this SHA-256 over the entire
    /// header and payload. Use it for transient library identities.
    public var contentDigest: String {
        encoded.suffix(32).map { String(format: "%02x", $0) }.joined()
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public init(id: String, revision: Int, title: String, assets: [Input]) throws {
        guard (1...32).contains(assets.count) else { throw Violation("capacity") }
        var available = Self.limit
        let items = try assets.map { item in
            guard item.data.count <= min(available, item.kind.byteLimit) else { throw Violation("capacity") }
            available -= item.data.count
            return Entry(key: item.key, title: item.title, kind: item.kind, bytes: item.data.count,
                         sha256: Self.digest(item.data))
        }
        manifest = Manifest(version: 1, id: id, revision: revision, title: title, entries: items)
        try manifest.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let header = try encoder.encode(manifest)
        payloadOffset = 12 + header.count
        guard header.count <= 65536, payloadOffset + 32 <= available else { throw Violation("capacity") }
        var bytes = Self.magic
        withUnsafeBytes(of: UInt32(header.count).littleEndian) { bytes.append(contentsOf: $0) }
        bytes.append(header)
        for item in assets { bytes.append(item.data) }
        bytes.append(contentsOf: SHA256.hash(data: bytes))
        encoded = bytes
    }

    public init(validating data: Data) throws {
        guard (45...Self.limit).contains(data.count), data.starts(with: Self.magic) else { throw Violation("packInvalid") }
        let body = data.dropLast(32)
        guard data.suffix(32).elementsEqual(SHA256.hash(data: body)) else { throw Violation("packDigest") }
        let size = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self))) }
        guard (1...65536).contains(size), size <= body.count - 12 else { throw Violation("packInvalid") }
        manifest = try JSONDecoder().decode(Manifest.self, from: body.dropFirst(12).prefix(size))
        try manifest.validate()
        payloadOffset = 12 + size
        var cursor = payloadOffset
        for entry in manifest.entries {
            try Task.checkCancellation()
            guard entry.bytes <= body.count - cursor else { throw Violation("packInvalid") }
            let chunk = body.dropFirst(cursor).prefix(entry.bytes)
            guard Self.digest(chunk) == entry.sha256 else { throw Violation("packDigest") }
            cursor += entry.bytes
        }
        guard cursor == body.count else { throw Violation("packInvalid") }
        encoded = data
    }

    public func payload(for key: String) throws -> Data {
        var cursor = encoded.startIndex + payloadOffset
        for entry in manifest.entries {
            if entry.key == key { return encoded.subdata(in: cursor..<(cursor + entry.bytes)) }
            cursor += entry.bytes
        }
        throw Violation("packInvalid")
    }
}
