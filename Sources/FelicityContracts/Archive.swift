import Compression
import FelCodec
import CryptoKit
import Darwin
import Foundation
import zlib

extension Data {
  mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
  func le<T: FixedWidthInteger>(at offset: Int, as: T.Type) -> T {
    T(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) })
  }
  fileprivate var checksum: UInt32 {
    withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(count))) }
  }

  func packed(_ context: OpaquePointer?) -> Data? {
    guard count > 1 else { return nil }
    var out = Data(count: count - 1)
    let n = out.withUnsafeMutableBytes { dst in
      withUnsafeBytes { src in
        if let context { return fel_z_pack(context, dst.baseAddress, dst.count, src.baseAddress, src.count) }
        return compression_encode_buffer(
          dst.baseAddress!, dst.count, src.baseAddress!, src.count, nil, COMPRESSION_LZ4_RAW)
      }
    }
    return n == 0 ? nil : Data(out.prefix(n))
  }

  func unpacked(lz4: Bool, length: Int) throws -> Data {
    if !lz4 {
      var raw = Data(count: length)
      let valid = raw.withUnsafeMutableBytes { dst in
        withUnsafeBytes { src in fel_z_read(dst.baseAddress, length, src.baseAddress, src.count) }
      }
      guard valid != 0 else { throw Violation("Invalid Zstandard frame") }
      return raw
    }
    // One extra byte catches data that would be silently clipped to a smaller declared length.
    var raw = Data(count: length + 1)
    let n = raw.withUnsafeMutableBytes { dst in
      withUnsafeBytes { src in
        compression_decode_buffer(
          dst.baseAddress!, dst.count, src.baseAddress!, src.count, nil, COMPRESSION_LZ4_RAW)
      }
    }
    guard n == length else { throw Violation("LZ4 length mismatch") }
    raw.removeLast()
    return raw
  }
}

/// A transport envelope. The world loader independently validates semantic dependencies.
public enum Archive {
  public enum CompressionMode: UInt16, Sendable { case rapid = 0, compact = 1, dense = 2 }
  public enum WritePoint: Equatable, Sendable {
    case header, part(Int), checksum, synced, backup, installed, directory
  }
  private final class Writers: @unchecked Sendable {
    let lock = NSLock()
    private var active = Set<String>()
    func enter(_ paths: Set<String>) throws {
      try lock.withLock {
        guard active.isDisjoint(with: paths) else { throw Violation("Archive slot busy") }
        active.formUnion(paths)
      }
    }
    func leave(_ paths: Set<String>) { lock.withLock { active.subtract(paths) } }
  }
  private static let writers = Writers()
  // Capture the slot before spending time encoding a large city. A sync
  // client can publish another generation while the player is still saving.
  // A sync client may preserve both the length and modification time.
  // Also track the inode change time until the last pre-commit check.
  private struct Generation: Equatable {
    let device: dev_t, inode: ino_t, size: off_t
    let seconds, nanoseconds, changed, changedNanos: Int

    static func inspect(_ url: URL) throws -> Self? {
      var info = stat()
      guard lstat(url.path, &info) == 0 else {
        if errno == ENOENT { return nil }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      return try generation(info)
    }
    static func inspect(_ fd: Int32) throws -> Self {
      var info = stat()
      guard fstat(fd, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      return try generation(info)
    }
    private static func generation(_ info: stat) throws -> Self {
      guard info.st_mode & S_IFMT == S_IFREG else { throw Violation("badFile") }
      return Self(device: info.st_dev, inode: info.st_ino, size: info.st_size,
                  seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec,
                  changed: info.st_ctimespec.tv_sec, changedNanos: info.st_ctimespec.tv_nsec)
    }

    // Replacing a directory entry can change ctime on both the installed
    // file and any remaining hard links to the displaced file.
    func afterRename(at path: URL) throws -> Self {
      guard let current = try Self.inspect(path), current.device == device, current.inode == inode,
            current.size == size, current.seconds == seconds, current.nanoseconds == nanoseconds
      else { throw Violation("fileChanged") }
      return current
    }

    func removeIfOwned(_ file: URL) {
      // The name may have been reused. Never recursively remove a path
      // that another writer replaced with its own file or directory.
      guard let current = try? Self.inspect(file), current.device == device, current.inode == inode else { return }
      _ = unlink(file.path)
    }
  }
  public static func generations(_ url: URL) -> [URL] {
    let prior = url.appendingPathExtension("previous")
    return [url,prior,prior.appendingPathExtension("2")]
  }
  public struct Header: Equatable, Sendable {
    public let tick: UInt64
    public let seed: UInt64
    public let count: Int
    public init(tick: UInt64, seed: UInt64, count: Int) {
      self.tick = tick
      self.seed = seed
      self.count = count
    }
  }
  public struct Part: Equatable, Sendable {
    public let tag: String
    public let version: UInt16
    public let required: Bool
    public let index: Int
    public let payload: Data
    public init(
      _ tag: String, version: UInt16 = 1, required: Bool = true, index: Int = 0, payload: Data
    ) {
      self.tag = tag
      self.version = version
      self.required = required
      self.index = index
      self.payload = payload
    }
  }
  public static let maximumPart = 1 << 20
  private static let maximumCount = 131_072
  private static let magic = Data("FELICITY".utf8)

  private struct SequenceCheck {
    var expected = [String: Int]()
    var last = ""
    var schema: UInt16 = 0
    var required = false
    var total = 0
    mutating func accept(
      _ tag: String, _ version: UInt16, _ mandatory: Bool, _ index: Int, _ length: Int
    ) throws {
      guard tag.utf8.count == 4, tag.utf8.allSatisfy({ (65...90).contains($0) }),
        version > 0, expected[tag, default: 0] == index, (1...maximumPart).contains(length),
        total <= (32 << 30) - length, expected.count < 256 || expected[tag] != nil,
        index == 0 || (last == tag && version == schema && required == mandatory)
      else { throw Violation("Invalid part: \(tag)[\(index)]") }
      expected[tag] = index + 1
      last = tag
      schema = version
      required = mandatory
      total += length
    }
  }

  /// Serialize just the stat + rename critical section with another game
  /// process. No encoding, callbacks, copies or syncs run under this lock.
  /// Some providers have no advisory locks. The generation checks and
  /// exclusive creation of an absent file still apply on those volumes.
  private static func commit(_ directory: Int32, _ body: () throws -> Void) throws {
    for attempt in 0..<40 {
      try Task.checkCancellation()
      if flock(directory, LOCK_EX | LOCK_NB) == 0 {
        defer { _ = flock(directory, LOCK_UN) }
        return try body()
      }
      let reason = errno
      if [ENOTSUP, EOPNOTSUPP, ENOSYS, EINVAL].contains(reason) { return try body() }
      guard reason == EWOULDBLOCK || reason == EINTR else {
        throw POSIXError(POSIXErrorCode(rawValue: reason) ?? .EIO)
      }
      if attempt < 39 { usleep(5_000) }
    }
    throw Violation("fileChanged")
  }

  private static func replace(_ file: URL, with new: URL, absent: Bool) throws {
    if absent {
      if renamex_np(new.path, file.path, UInt32(RENAME_EXCL)) == 0 { return }
      let reason = errno
      if reason == EEXIST { throw Violation("fileChanged") }
      guard [ENOTSUP, EOPNOTSUPP, ENOSYS, EINVAL].contains(reason) else {
        throw POSIXError(POSIXErrorCode(rawValue: reason) ?? .EIO)
      }
      guard try Generation.inspect(file) == nil else { throw Violation("fileChanged") }
    }
    guard rename(new.path, file.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  /// Only one writer may own a slot. next is invoked exactly once per part in wire order.
  public static func write(
    to destination: URL, header: Header, mode: CompressionMode = .rapid,
    validateStaged: (URL) throws -> Void = { _ in },
    backupIsUsable: (URL, Data) throws -> Bool = { _, _ in true },
    checkpoint: (WritePoint) throws -> Void = { _ in },
    next: (Int) throws -> Part
  ) throws {
    guard destination.isFileURL, (1...maximumCount).contains(header.count) else { throw Violation("badFile") }
    let urls = generations(destination)
    let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath()
    let sensitive = (try? parent.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?
      .volumeSupportsCaseSensitiveNames == true
    let keys = Set(urls.map { file in
      let path = parent.appendingPathComponent(file.lastPathComponent, isDirectory: false).path
      return sensitive ? path : path.lowercased()
    })
    try writers.enter(keys)
    defer { writers.leave(keys) }
    try Task.checkCancellation()
    let original = try urls.map(Generation.inspect)
    var expected = original
    func unchanged(_ index: Int) throws {
      guard try Generation.inspect(urls[index]) == expected[index] else { throw Violation("fileChanged") }
    }
    let context = mode == .rapid ? nil : fel_z_create()
    guard mode == .rapid || context != nil else { throw Violation("Compression allocation failed") }
    defer { if let context { fel_z_destroy(context) } }
    let directory = destination.deletingLastPathComponent()
    let temp = directory.appendingPathComponent(".\(UUID().uuidString).partial")
    let fd = open(temp.path, O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    let owner = try Generation.inspect(fd)
    defer {
      owner.removeIfOwned(temp)
      try? stream.close()
    }
    // A city may contain thousands of small road and trip records. Coalesce
    // those writes without copying the large terrain or population pages.
    var digest = SHA256(), pending = Data()
    let bufferSize = 128 << 10
    func flush() throws {
      guard !pending.isEmpty else { return }
      try stream.write(contentsOf: pending)
      digest.update(data: pending)
      pending.removeAll(keepingCapacity: true)
    }
    func emit(_ data: Data) throws {
      if pending.count + data.count > bufferSize { try flush() }
      if data.count < bufferSize { pending.append(data); return }
      try stream.write(contentsOf: data)
      digest.update(data: data)
    }
    var head = magic
    head.appendLE(UInt16(1))
    head.appendLE(mode.rawValue)
    head.appendLE(UInt32(header.count))
    head.appendLE(header.tick)
    head.appendLE(header.seed)
    try emit(head)
    try checkpoint(.header)
    func writeFrame(_ frame: Frame) throws {
      let p = frame.part
      var wire = Data(p.tag.utf8)
      wire.appendLE(p.version)
      wire.append(p.required ? 1 : 0)
      wire.append(frame.codec.rawValue)
      wire.appendLE(UInt32(p.index))
      wire.appendLE(UInt32(p.payload.count))
      wire.appendLE(UInt32(frame.stored.count))
      wire.appendLE(p.payload.checksum)
      try emit(wire)
      try emit(frame.stored)
    }
    var sequence = SequenceCheck(), group = Group()
    for i in 0..<header.count {
      try autoreleasepool {
        try Task.checkCancellation()
        let p = try next(i)
        try sequence.accept(p.tag, p.version, p.required, p.index, p.payload.count)
        let frame = try Codec.encode(p, mode: mode, context: context)
        if mode == .dense, frame.canGroup {
          if !group.fits(frame) { try group.flush(context: context, emit: writeFrame) }
          group.append(frame)
        } else {
          try group.flush(context: context, emit: writeFrame)
          try writeFrame(frame)
        }
        try checkpoint(.part(i))
      }
    }
    try group.flush(context: context, emit: writeFrame)
    try flush()
    let stagedDigest = Data(digest.finalize())
    try stream.write(contentsOf: stagedDigest)
    // Bind the snapshot to the exclusively opened file before any callback
    // can replace the directory entry with a different, valid archive.
    let staged = try Generation.inspect(fd)
    guard try stream.offset() == staged.size else { throw Violation("fileChanged") }
    try checkpoint(.checksum)
    try stream.synchronize()
    try checkpoint(.synced)
    func checkStaged() throws {
      guard try Generation.inspect(temp) == staged else { throw Violation("fileChanged") }
    }
    try checkStaged()
    try verifyWrittenBytes(stream, size: Int(staged.size), digest: stagedDigest)
    try stream.close()
    try checkStaged()
    // The world loader can reject an inconsistent snapshot before touching
    // any of the three published generations.
    try validateStaged(temp)
    try Task.checkCancellation()
    try checkStaged()
    for i in urls.indices { try unchanged(i) }
    let dirFD = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard dirFD >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { close(dirFD) }
    var verified = [Int: Data]()
    func usableDigest(_ index: Int) throws -> Data? {
      guard original[index] != nil else { return nil }
      do {
        let checked = try FileSnapshot.withReader(urls[index], followLinks: false) { file, size in
          try scan(file, size: size, visit: { _ in })
        }
        try unchanged(index)
        // A complete envelope can still contain an unsupported schema
        // or a broken world. Keep the older fallback in that case.
        let usable = try backupIsUsable(urls[index], checked.digest)
        try unchanged(index)
        guard usable else { return nil }
        verified[index] = checked.digest
        return checked.digest
      } catch let issue as Violation where issue.description != "fileChanged" {
        // An invalid generation is not a backup candidate. Propagate I/O
        // errors and cancellation instead of treating them as corruption.
        try unchanged(index)
        return nil
      } catch {
        try unchanged(index)
        throw error
      }
    }
    // An older open descriptor must never be able to mutate the backup.
    // A clone shares disk blocks until written, but has a separate inode.
    func rotate(_ index: Int, digest: Data) throws {
      let source = urls[index], prior = urls[index + 1]
      let copy = directory.appendingPathComponent(".\(UUID().uuidString).previous")
      try unchanged(index)
      try checkStaged()
      var ownedCopy: Generation?
      defer { ownedCopy?.removeIfOwned(copy) }
      if clonefile(source.path, copy.path, UInt32(CLONE_NOFOLLOW)) != 0 {
        let reason = errno
        // APFS can report ENOENT if a competing rename retires the
        // source inode during clonefile. Distinguish this from an I/O
        // error before deciding whether an ordinary copy is safe.
        for i in urls.indices { try unchanged(i) }
        guard [ENOTSUP, EOPNOTSUPP, EPERM, EXDEV, EINVAL, ENOSYS].contains(reason)
        else { throw POSIXError(POSIXErrorCode(rawValue: reason) ?? .EIO) }
        do { try copyBackup(source, to: copy, digest: digest) }
        catch {
          for i in urls.indices { try unchanged(i) }
          throw error
        }
      }
      guard let snapshot = try Generation.inspect(copy) else { throw Violation("fileChanged") }
      ownedCopy = snapshot
      let displaced = expected[index + 1]
      let alias = displaced.flatMap { old in urls.indices.first { $0 != index + 1 && expected[$0] == old } }
      try Task.checkCancellation()
      try commit(dirFD) {
        try checkStaged()
        for i in urls.indices { try unchanged(i) }
        guard try Generation.inspect(copy) == snapshot, snapshot.size == original[index]?.size
        else { throw Violation("fileChanged") }
        try replace(prior, with: copy, absent: displaced == nil)
        expected[index + 1] = try snapshot.afterRename(at: prior)
        if let displaced, let alias {
          let current = try displaced.afterRename(at: urls[alias])
          for i in urls.indices where expected[i] == displaced { expected[i] = current }
        }
      }
      // Don't let the link count change mask an in-place edit with a
      // restored mtime. Recheck any verified source outside the lock.
      if let alias, let originalDigest = verified[alias] {
        try FileSnapshot.withReader(urls[alias], followLinks: false) { file, size in
          try verifyWrittenBytes(file, size: size, digest: originalDigest)
        }
        try unchanged(alias)
      }
    }
    // A retry after a failed install can have two identical generations.
    // Keep the last distinct fallback, including slots made by old writers.
    // Retrying after a successful rename but failed directory sync must
    // not evict the oldest distinct recovery point with an identical file.
    // Interrupted legacy saves can leave adjacent slots hard-linked.
    // Replace even identical linked backups so stale writers lose access.
    let linked = original[0] != nil && original[0] == original[1]
    let linkedBackups = original[1] != nil && original[1] == original[2]
    let primary = try usableDigest(0)
    let rotatePrimary = primary != nil && (primary != stagedDigest || linked)
    if rotatePrimary || linkedBackups {
      let previous = linked ? primary : try usableDigest(1)
      if let previous, linkedBackups || previous != primary {
        try rotate(1, digest: previous)
      }
      if rotatePrimary, let primary, previous != primary || linked { try rotate(0, digest: primary) }
    }
    try Task.checkCancellation()
    try checkpoint(.backup)
    try Task.checkCancellation()
    try commit(dirFD) {
      for i in urls.indices { try unchanged(i) }
      try checkStaged()
      try replace(destination, with: temp, absent: expected[0] == nil)
    }
    try checkpoint(.installed)
    try checkpoint(.directory)
    if fsync(dirFD) < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  }

  // A same-length edit during encoding can predate the final fstat. Hash
  // the exact bytes on the open descriptor, without decoding another city
  // or allocating a second copy of the archive.
  private static func verifyWrittenBytes(_ file: FileHandle, size: Int, digest: Data) throws {
    try file.seek(toOffset: 0)
    var hash = SHA256(), remaining = size - digest.count
    guard remaining > 0 else { throw Violation("fileChanged") }
    while remaining > 0 {
      try Task.checkCancellation()
      guard let bytes = try file.read(upToCount: min(remaining, maximumPart)), !bytes.isEmpty
      else { throw Violation("fileChanged") }
      hash.update(data: bytes)
      remaining -= bytes.count
    }
    guard Data(hash.finalize()) == digest else { throw Violation("fileChanged") }
    var trailer = Data()
    while trailer.count < digest.count {
      guard let bytes = try file.read(upToCount: digest.count - trailer.count), !bytes.isEmpty
      else { throw Violation("fileChanged") }
      trailer.append(bytes)
    }
    guard trailer == digest else { throw Violation("fileChanged") }
  }

  /// Volumes without copy-on-write cloning still publish an independent,
  /// verified sibling. Never promote a different but valid archive.
  static func copyBackup(_ source: URL, to destination: URL, digest: Data) throws {
    try FileManager.default.copyItem(at: source, to: destination)
    guard let copy = try Generation.inspect(destination) else { throw Violation("fileChanged") }
    var verified = false
    defer { if !verified { copy.removeIfOwned(destination) } }
    try FileSnapshot.withReader(destination, followLinks: false) { file, size in
      try verifyWrittenBytes(file, size: size, digest: digest)
      try file.synchronize()
    }
    guard try Generation.inspect(destination) == copy else { throw Violation("fileChanged") }
    verified = true
  }

  /// Only stage data in visit. Publish after this method returns successfully, never inside visit.
  @discardableResult
  public static func scan(_ url: URL, visit: (Part) throws -> Void = { _ in }) throws -> Header {
    try scanWithDigest(url, visit: visit).header
  }

  /// Return the content identity only after the entire stream, trailer
  /// and descriptor have been checked. The payloads need not be retained.
  public static func scanWithDigest(_ url: URL, visit: (Part) throws -> Void) throws -> (header: Header, digest: Data) {
    try FileSnapshot.withReader(url, followLinks: true) { file, size in
      try scan(file, size: size, visit: visit)
    }
  }

  /// Decode an embedded archive without exporting it to the filesystem.
  /// A Data slice from a pack may have a nonzero start index.
  @discardableResult
  public static func scan(_ bytes: Data, visit: (Part) throws -> Void = { _ in }) throws -> Header {
    var start = bytes.startIndex
    return try scan(size: bytes.count, chunk: { requested in
      guard start < bytes.endIndex else { return nil }
      let end = start + min(requested, bytes.endIndex - start)
      defer { start = end }
      return bytes.subdata(in: start..<end)
    }, visit: visit).header
  }

  private static func scan(_ file: FileHandle, size: Int, visit: (Part) throws -> Void) throws -> (header: Header, digest: Data) {
    try scan(size: size, chunk: { try file.read(upToCount: $0) }, visit: visit)
  }

  private static func scan(
    size: Int, chunk: (Int) throws -> Data?, visit: (Part) throws -> Void
  ) throws -> (header: Header, digest: Data) {
    try Task.checkCancellation()
    // Hash blocks as they enter the buffer. The final 32 bytes are excluded
    // even if several small records share a single read.
    var digest = SHA256(), buffer = Data(), cursor = 0, remaining = size - 32
    func read(_ n: Int) throws -> Data {
      guard n <= remaining + buffer.count - cursor else { throw Violation("Truncated archive") }
      if n <= buffer.count - cursor {
        defer { cursor += n }
        return buffer.subdata(in: cursor..<(cursor + n))
      }
      var data = cursor == buffer.count ? Data() : buffer.subdata(in: cursor..<buffer.count)
      repeat {
        let count = min(remaining, max(128 << 10, n - data.count))
        guard let part = try chunk(count), !part.isEmpty else {
          throw Violation("Truncated archive")
        }
        digest.update(data: part)
        remaining -= part.count
        buffer = part
        cursor = min(n - data.count, buffer.count)
        if data.isEmpty && cursor == n && n == buffer.count { return buffer }
        data.append(buffer.prefix(cursor))
      } while data.count < n
      return data
    }
    let head = try read(32)
    let count = Int(head.le(at: 12, as: UInt32.self))
    guard head.prefix(8) == magic, head.le(at: 8, as: UInt16.self) == 1,
      let mode = CompressionMode(rawValue: head.le(at: 10, as: UInt16.self)),
      (1...maximumCount).contains(count)
    else { throw Violation("Unsupported envelope") }
    let perFrame = mode == .dense ? Group.limit : 1
    guard (count + perFrame - 1) / perFrame <= (size - 64) / 25 else { throw Violation("Truncated archive") }
    var sequence = SequenceCheck(), visited = 0
    while visited < count {
      try autoreleasepool {
        try Task.checkCancellation()
        let h = try read(24)
        let tag = String(decoding: h.prefix(4), as: UTF8.self)
        let version = h.le(at: 4, as: UInt16.self)
        let index = Int(h.le(at: 8, as: UInt32.self))
        let length = Int(h.le(at: 12, as: UInt32.self))
        let n = Int(h.le(at: 16, as: UInt32.self))
        guard h[6] <= 1, let codec = Codec(rawValue: h[7]), codec.allowed(in: mode),
              (1...maximumPart).contains(length), n > 0,
              codec == .raw ? n == length : n < length
        else { throw Violation("Invalid flags, codec or length") }
        let mandatory = h[6] == 1
        if codec != .group { try sequence.accept(tag, version, mandatory, index, length) }
        let raw = try codec.decode(read(n), length: length)
        guard raw.checksum == h.le(at: 20, as: UInt32.self) else {
          throw Violation("CRC32 mismatch")
        }
        if codec == .group {
          let ranges = try Group.ranges(in: raw, remaining: count - visited)
          for (offset, range) in ranges.enumerated() {
            try Task.checkCancellation()
            try sequence.accept(tag, version, mandatory, index + offset, range.count)
            try visit(Part(tag, version: version, required: mandatory, index: index + offset, payload: raw.subdata(in: range)))
          }
          visited += ranges.count
        } else {
          try visit(Part(tag, version: version, required: mandatory, index: index, payload: raw))
          visited += 1
        }
      }
    }
    try Task.checkCancellation()
    guard remaining == 0, cursor == buffer.count else { throw Violation("Trailing data") }
    var tail = Data()
    while tail.count < 32 {
      guard let piece = try chunk(32 - tail.count), !piece.isEmpty
      else { throw Violation("Truncated archive") }
      tail.append(piece)
    }
    guard Data(digest.finalize()) == tail, (try chunk(1) ?? Data()).isEmpty
    else { throw Violation("SHA-256 mismatch or trailing data") }
    return (Header(
      tick: head.le(at: 16, as: UInt64.self), seed: head.le(at: 24, as: UInt64.self), count: count), tail)
  }

  public static func verifiedSlot(_ main: URL) throws -> URL {
    for url in generations(main) {
      try Task.checkCancellation()
      do { try scan(url); return url }
      catch is CancellationError { throw CancellationError() }
      catch { continue }
    }
    try Task.checkCancellation()
    throw Violation("No intact archive generation")
  }
}
