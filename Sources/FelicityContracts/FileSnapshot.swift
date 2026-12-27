import Darwin
import Foundation

/// Read one regular file through a single descriptor. A menu entry can be
/// replaced between discovery and selection. An atomic rename is fine, but
/// an in-place edit during the read must not publish a mixed snapshot.
public enum FileSnapshot {
  // Archives verify their own stream. For a raw file, a rename can hide
  // an earlier in-place edit that preserved both the length and mtime.
  // Compare against the still-open file only on this uncommon path.
  static func readContents(
    _ url: URL, followLinks: Bool, _ body: (FileHandle, Int) throws -> Data
  ) throws -> Data {
    try withReader(url, followLinks: followLinks, verifyRetired: { file, data in
      try file.seek(toOffset: 0)
      var start = data.startIndex
      while start < data.endIndex {
        try Task.checkCancellation()
        guard let bytes = try file.read(upToCount: min(1 << 20, data.endIndex - start)),
              !bytes.isEmpty, bytes == data[start..<(start + bytes.count)]
        else { throw Violation("fileChanged") }
        start += bytes.count
      }
    }, body)
  }

  static func withReader<T>(
    _ url: URL, followLinks: Bool,
    verifyRetired: ((FileHandle, T) throws -> Void)? = nil,
    _ body: (FileHandle, Int) throws -> T
  ) throws -> T {
    try Task.checkCancellation()
    guard url.isFileURL else { throw Violation("badFile") }
    let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | (followLinks ? 0 : O_NOFOLLOW)
    let fd = open(url.path, flags)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var before = stat(), after = stat()
    guard fstat(fd, &before) == 0, before.st_mode & S_IFMT == S_IFREG, before.st_size > 0
    else { throw Violation("badFile") }
    let result = try body(handle, Int(before.st_size))
    try Task.checkCancellation()
    guard fstat(fd, &after) == 0, before.st_size == after.st_size,
          before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
          before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
    else { throw Violation("fileChanged") }
    // An in-place update can restore mtime. Distinguish it from an atomic
    // replacement, where the open descriptor is still a coherent old file.
    if before.st_ctimespec.tv_sec != after.st_ctimespec.tv_sec ||
       before.st_ctimespec.tv_nsec != after.st_ctimespec.tv_nsec {
      var current = stat()
      if fstatat(AT_FDCWD, url.path, &current, followLinks ? 0 : AT_SYMLINK_NOFOLLOW) == 0,
         current.st_dev == before.st_dev, current.st_ino == before.st_ino {
        throw Violation("fileChanged")
      }
      if let verifyRetired {
        try verifyRetired(handle, result)
        var checked = stat()
        guard fstat(fd, &checked) == 0, checked.st_size == after.st_size,
              checked.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              checked.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              checked.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              checked.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
        else { throw Violation("fileChanged") }
      }
    }
    return result
  }

  /// FileHandle can return short reads, in particular on network volumes.
  public static func read(_ url: URL, limit: Int, followLinks: Bool = true) throws -> Data {
    try readContents(url, followLinks: followLinks) { file, size in
      guard size <= limit else { throw Violation("capacity") }
      var data = Data()
      data.reserveCapacity(size)
      while data.count < size {
        try Task.checkCancellation()
        guard let bytes = try file.read(upToCount: min(1 << 20, size - data.count)), !bytes.isEmpty
        else { throw Violation("fileChanged") }
        data.append(bytes)
      }
      return data
    }
  }
}
