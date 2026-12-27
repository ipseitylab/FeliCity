import Foundation

/// TOWN and FLOW are single property lists with variable-size dictionaries.
/// Preserve v1 exactly when possible. Only oversized objects need v2 and a
/// mandatory page count. The archive's per-frame allocation limit still applies.
public struct PagedProperty {
    public static let maximumPages = 32
    private let bytes: Data
    public let count: Int

    public init(_ bytes: Data) throws {
        guard !bytes.isEmpty, bytes.count <= Self.maximumPages * Archive.maximumPart
        else { throw Violation("capacity") }
        self.bytes = bytes
        count = 1 + (bytes.count - 1) / Archive.maximumPart
    }

    public func part(_ tag: String, _ index: Int) throws -> Archive.Part {
        guard (0..<count).contains(index) else { throw Violation("badFile") }
        if count == 1 { return .init(tag, payload: bytes) }
        let start = bytes.startIndex + index * Archive.maximumPart
        let end = min(start + Archive.maximumPart, bytes.endIndex)
        return .init(tag, version: 2, index: index, payload: bytes.subdata(in: start..<end))
    }

    public struct Reader {
        private var bytes = Data()

        public init() {}

        // Archive.SequenceCheck enforces one contiguous run of the same
        // schema for each tag. Never reserve memory based on a file's claim.
        public mutating func accept(_ p: Archive.Part, declared: Int?) throws -> Data? {
            if p.version == 1 {
                guard p.index == 0, bytes.isEmpty, declared == nil || declared == 1 else { throw Violation("badFile") }
                return p.payload
            }
            guard p.version == 2, p.required, let declared,
                  (2...maximumPages).contains(declared), (0..<declared).contains(p.index),
                  bytes.count == p.index * Archive.maximumPart,
                  (1...Archive.maximumPart).contains(p.payload.count),
                  p.index == declared - 1 || p.payload.count == Archive.maximumPart
            else { throw Violation("badFile") }
            bytes.append(p.payload)
            guard p.index == declared - 1 else { return nil }
            defer { bytes = Data() }
            return bytes
        }
    }
}
