import Darwin
import Foundation

/// A discovery hint only. Opening a pack still checks all of its bytes.
/// Include ctime so replacing bytes while retaining the modification date
/// also invalidates a cached menu entry.
struct FileStamp: Equatable, Sendable {
    let regular: Bool
    private let device: dev_t, inode: ino_t, size: off_t
    private let modified, modifiedNanos, changed, changedNanos: Int

    var modificationDate: Date {
        Date(timeIntervalSince1970: Double(modified) + Double(modifiedNanos) / 1_000_000_000)
    }

    func isReadableSource(limit: Int) -> Bool {
        regular && size > 0 && size <= limit
    }

    init(_ file: URL, followLinks: Bool = true) {
        var info = stat()
        let flags = followLinks ? 0 : AT_SYMLINK_NOFOLLOW
        let result = fstatat(AT_FDCWD, file.path, &info, flags)
        regular = result == 0 && info.st_mode & S_IFMT == S_IFREG
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        modified = info.st_mtimespec.tv_sec
        modifiedNanos = info.st_mtimespec.tv_nsec
        changed = info.st_ctimespec.tv_sec
        changedNanos = info.st_ctimespec.tv_nsec
    }
}
