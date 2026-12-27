import FelCodec
import Foundation

extension Archive {
  enum Codec: UInt8 {
    case raw = 0, lz4, zstd, columns, differences, group, gradient

    func allowed(in mode: CompressionMode) -> Bool {
      switch self {
      case .raw, .lz4: true
      case .zstd: mode != .rapid
      case .columns, .differences, .group, .gradient: mode == .dense
      }
    }

    /// Only the encoder uses this table. A decoder needs the wire width
    /// and the codec, never a particular game's struct layout or tag list.
    static func filter(for tag: String) -> (width: UInt8, period: Int)? {
      switch tag {
      case "LAND": (4, 513)
      case "ELEV": (4, 129)
      case "HYDR": (16, 513)
      case "DEMR": (2, 0)
      case "WARD", "SURF": (4, 0)
      case "STUD": (8, 0)
      case "CITZ", "VOLS": (32, 0)
      case "CALS", "ECOF": (48, 0)
      case "CELL": (56, 0)
      case "PHIS": (128, 0)
      default: nil
      }
    }

    private static func reorder(_ input: Data, width: UInt8, period: Int, reverse: Bool) throws -> Data {
      var output = Data(count: input.count)
      let ok = output.withUnsafeMutableBytes { dst in
        input.withUnsafeBytes { src in
          fel_columns(dst.baseAddress, src.baseAddress, src.count, Int(width), period, reverse ? 1 : 0)
        }
      }
      guard ok != 0 else { throw Violation("Invalid column layout") }
      return output
    }

    func decode(_ stored: Data, length: Int) throws -> Data {
      switch self {
      case .raw: return stored
      case .lz4, .zstd, .group: return try stored.unpacked(lz4: self == .lz4, length: length)
      case .columns, .differences, .gradient:
        let prefix = self == .gradient ? 3 : 1
        guard let width = stored.first, stored.count > prefix else { throw Violation("Missing column layout") }
        let period: Int
        if self == .gradient {
          period = Int(stored.le(at: 1, as: UInt16.self))
          guard period > 1 else { throw Violation("Invalid grid period") }
        } else {
          period = self == .differences ? 1 : 0
        }
        let columns = try stored.dropFirst(prefix).unpacked(lz4: false, length: length)
        return try Self.reorder(columns, width: width, period: period, reverse: true)
      }
    }

    static func encode(_ part: Part, mode: CompressionMode, context: OpaquePointer?) throws -> Frame {
      let data = part.payload
      let compressed = data.packed(context)
      let ordinary = Frame(part: part, codec: compressed == nil ? .raw : (context == nil ? .lz4 : .zstd),
                           stored: compressed ?? data)
      guard mode == .dense, let filter = filter(for: part.tag), data.count >= 256,
            data.count.isMultiple(of: Int(filter.width)) else { return ordinary }
      let period = data.count / Int(filter.width) > filter.period ? filter.period : 1
      let codec: Codec = period == 0 ? .columns : (period == 1 ? .differences : .gradient)
      var prefix = Data([filter.width])
      if period > 1 { prefix.appendLE(UInt16(period)) }
      let planes = try reorder(data, width: filter.width, period: period, reverse: false)
      guard let encoded = planes.packed(context), encoded.count + prefix.count < ordinary.stored.count
      else { return ordinary }
      return Frame(part: part, codec: codec, stored: prefix + encoded)
    }
  }

  struct Frame {
    let part: Part
    let codec: Codec
    let stored: Data

    var canGroup: Bool {
      switch part.tag {
      case "TRIP", "NETW", "JUNC", "LOTS", "HAUL", "TUBE", "BAYS", "SHIP", "SVCS", "ORDR":
        part.payload.count <= maximumPart - 4
      default: false
      }
    }
  }

  /// A group holds consecutive pages of a single table. The nested lengths,
  /// not just the payloads, are covered by the frame CRC. The archive header
  /// and the caller's page callbacks still count individual logical pages.
  struct Group {
    static let limit = 128
    private var pages = [Frame]()
    private var length = 0

    func fits(_ page: Frame) -> Bool {
      pages.count < Self.limit && (pages.isEmpty || pages.first?.part.tag == page.part.tag) &&
        length + 4 + page.part.payload.count <= maximumPart
    }

    mutating func append(_ page: Frame) {
      pages.append(page)
      length += 4 + page.part.payload.count
    }

    mutating func flush(context: OpaquePointer?, emit: (Frame) throws -> Void) throws {
      guard let first = pages.first?.part else { return }
      defer { pages.removeAll(keepingCapacity: true); length = 0 }
      if pages.count > 1 {
        var raw = Data()
        raw.reserveCapacity(length)
        var separate = 0
        for page in pages {
          raw.appendLE(UInt32(page.part.payload.count))
          raw.append(page.part.payload)
          separate += 24 + page.stored.count
        }
        // A group can never make the file larger than individual Zstd frames.
        if let encoded = raw.packed(context), 24 + encoded.count < separate {
          let part = Part(first.tag, version: first.version, required: first.required, index: first.index, payload: raw)
          try emit(Frame(part: part, codec: .group, stored: encoded))
          return
        }
      }
      for page in pages { try emit(page) }
    }

    static func ranges(in raw: Data, remaining: Int) throws -> [Range<Int>] {
      var spans = [Range<Int>]()
      var cursor = raw.startIndex
      while cursor < raw.endIndex {
        guard spans.count < min(remaining, limit), raw.endIndex - cursor >= 4
        else { throw Violation("Invalid page count or prefix") }
        let size = Int(raw.le(at: cursor - raw.startIndex, as: UInt32.self))
        cursor += 4
        guard size > 0, size <= raw.endIndex - cursor else { throw Violation("Invalid grouped length") }
        spans.append(cursor..<(cursor + size))
        cursor += size
      }
      guard spans.count >= 2 else { throw Violation("Incomplete group") }
      return spans
    }
  }
}
