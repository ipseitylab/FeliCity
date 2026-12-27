import Foundation
import Darwin
import FelicityContracts

/// Packaged files are data only. Blender is used exclusively for explicitly
/// selected source files, never during library discovery or pack activation.
enum PackAsset: Sendable {
    case model(CommunityModel)
    case blueprint(Drawing)
    case map(MapProject)
    case language(LanguagePack)
    case preset(EditorKit)

    static func decode(_ pack: AssetPack, entry: AssetPack.Entry, reference: LanguagePack) throws -> Self {
        let data = try pack.payload(for: entry.key)
        switch entry.kind {
        case .model: return .model(try CommunityModel.unpack(data))
        case .preset:
            let preset = try EditorPreset.load(data)
            var model: CommunityModel?
            if let key = preset.modelKey {
                guard pack.manifest.entries.contains(where: { $0.key == key && $0.kind == .model }) else {
                    throw Violation("presetModel")
                }
                model = try CommunityModel.unpack(pack.payload(for: key))
            }
            return .preset(try EditorKit(preset, model: model))
        case .blueprint: return .blueprint(try Drawing.load(data))
        case .map: return .map(try MapProject.unpack(data))
        case .language:
            let overlay = try JSONDecoder().decode(LanguagePack.self, from: data)
            try overlay.validate(reference: reference, partial: true)
            return .language(overlay)
        }
    }

    private static func withMapFile<T>(_ body: (URL) throws -> T) throws -> T {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        return try body(temp.appending(path: "land.felmap"))
    }

    static func input(_ url: URL, key: String) throws -> AssetPack.Input {
        let suffix = url.pathExtension.lowercased()
        let title = AssetTitle.fitting(url.deletingPathExtension().lastPathComponent, characters: 40, bytes: 128, fallback: key)
        let kind: AssetPack.Kind
        let data: Data
        switch suffix {
        case "gltf", "glb", "usd", "usda", "usdc", "usdz":
            kind = .model
            data = try AssetAdapter.bake(url).export()
        case "felpreset":
            kind = .preset
            data = try AssetAdapter.read(url, limit: kind.byteLimit)
        case "felbp":
            kind = .blueprint
            data = try AssetAdapter.read(url, limit: kind.byteLimit)
        case "felmap":
            kind = .map
            data = try AssetAdapter.read(url, limit: kind.byteLimit)
        case "png", "tif", "tiff":
            kind = .map
            let map = try MapProject.fromElevation(url)
            data = try withMapFile { file in
                try map.write(file)
                return try AssetAdapter.read(file, limit: AssetPack.Kind.map.byteLimit)
            }
        case "json":
            struct Header: Decodable {
                var namespace: String?, form: String?, id: String?
                var api: Int?
            }
            let bytes = try AssetAdapter.read(url, limit: AssetPack.Kind.language.byteLimit)
            let header = try JSONDecoder().decode(Header.self, from: bytes)
            if header.api != nil {
                kind = .preset
                data = bytes
            } else if header.form != nil {
                kind = .map
                let map = try MapManifest.decode(bytes)
                guard map.heights == 0 else { throw Violation("invalidSurvey") }
                data = try withMapFile { file in
                    try MapProject(map).write(file)
                    return try AssetAdapter.read(file, limit: AssetPack.Kind.map.byteLimit)
                }
            } else {
                kind = header.namespace != nil ? .language : header.id != nil ? .blueprint : .model
                data = bytes
            }
        default: throw Violation("packUnsupported")
        }
        var label=title
        if kind == .preset {
            let preset=try EditorPreset.load(data)
            let en=preset.title(locale:"en"),local=preset.title(locale:"zh-Hans")
            let bilingual=local+" · "+en
            label=en != local && bilingual.utf8.count<=128 ? bilingual:en
        }
        return AssetPack.Input(key: key, title: label, kind: kind, data: data)
    }

    static func validate(_ pack: AssetPack, reference: LanguagePack) throws {
        for entry in pack.manifest.entries {
            try Task.checkCancellation()
            try autoreleasepool { _ = try decode(pack, entry: entry, reference: reference) }
        }
    }
}

struct InstalledPack: Identifiable, Sendable {
    let manifest: AssetPack.Manifest
    let url: URL
    let digest: String
    let presetNames: [String: (english: String, chinese: String)]
    let sampleLabels: [String: String]?
    var recoveryCopy: URL?
    var id: String { url.lastPathComponent }
    init(_ pack: AssetPack, folder: URL) {
        manifest = pack.manifest
        url = folder.appending(path: "\(manifest.id)@\(manifest.revision).felpack")
        digest = pack.contentDigest
        sampleLabels = Self.sampleLabels(for: digest)
        var names = [String: (String, String)]()
        for entry in manifest.entries where entry.kind == .preset {
            guard let preset = try? EditorPreset.load(pack.payload(for: entry.key)) else { continue }
            names[entry.key] = (preset.title(locale: "en"), preset.title(locale: "zh-Hans"))
        }
        presetNames = names
    }
}

actor PackLibrary {
    static let shared = PackLibrary(folder: SavedCity.folder.appending(path: "Packs", directoryHint: .isDirectory))
    let folder: URL
    private let fm = FileManager.default
    private let maximum = 128
    private var catalogue = [String: (stamp: FileStamp, item: InstalledPack)]()

    private let publish: @Sendable (URL, URL, UInt32) -> Int32
    init(folder: URL, publish: @escaping @Sendable (URL, URL, UInt32) -> Int32 = { source, target, flags in
        renamex_np(source.path, target.path, flags) == 0 ? 0 : errno
    }) {
        self.folder = folder
        self.publish = publish
    }

    private func syncDirectory(_ fd: Int32) throws {
        if fsync(fd) != 0 {
            let code = errno
            guard [EINVAL, ENOTSUP, EOPNOTSUPP].contains(code) else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
        }
    }

    private func files() throws -> [URL] {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            .filter { $0.pathExtension.lowercased() == "felpack" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    private func read(_ url: URL) throws -> AssetPack {
        try AssetPack(validating: FileSnapshot.read(url, limit: AssetPack.limit, followLinks: false))
    }
    struct Listing: Sendable {
        var items = [InstalledPack]()
        var skipped = [String]()
    }

    func list() throws -> Listing {
        var listing = Listing()
        var current = [String: (stamp: FileStamp, item: InstalledPack)]()
        for url in try files() {
            try Task.checkCancellation()
            do {
                guard listing.items.count < maximum else { throw Violation("capacity") }
                let name = url.lastPathComponent
                let stamp = FileStamp(url, followLinks: false)
                guard stamp.regular else { throw Violation("packInvalid") }
                let item: InstalledPack
                if let previous = catalogue[name], previous.stamp == stamp {
                    item = previous.item
                } else {
                    item = try autoreleasepool { InstalledPack(try read(url), folder: folder) }
                    guard item.id == name, FileStamp(url, followLinks: false) == stamp else {
                        throw Violation("packInvalid")
                    }
                }
                current[name] = (stamp, item)
                listing.items.append(item)
            } catch is CancellationError { throw CancellationError() }
            catch { listing.skipped.append(url.lastPathComponent) }
        }
        try Task.checkCancellation()
        catalogue = current
        return listing
    }

    func install(_ source: URL, reference: LanguagePack) throws -> InstalledPack {
        let pack: AssetPack
        if source.pathExtension.lowercased() == "felpack" {
            pack = try read(source)
        } else {
            let item = try PackAsset.input(source, key: "main")
            let id = "local." + AssetPack.digest(item.data)
            pack = try AssetPack(id: id, revision: 1, title: item.title, assets: [item])
        }
        try PackAsset.validate(pack, reference: reference)
        var record = InstalledPack(pack, folder: folder)
        let entries = try files()
        var damaged: FileStamp?
        if fm.fileExists(atPath: record.url.path) {
            let stamp = FileStamp(record.url, followLinks: false)
            guard stamp.regular else { throw Violation("packConflict") }
            do {
                let old = try read(record.url)
                if old.encoded == pack.encoded || (source.pathExtension.lowercased() != "felpack" &&
                    old.manifest.id == pack.manifest.id && old.manifest.revision == pack.manifest.revision &&
                    old.manifest.entries.map(\.sha256) == pack.manifest.entries.map(\.sha256)) {
                    return InstalledPack(old, folder: folder)
                }
                throw Violation("packConflict")
            } catch let issue as Violation where ["badFile", "packInvalid", "packDigest"].contains(issue.description) {
                damaged = stamp
            } catch is DecodingError {
                damaged = stamp
            }
        }
        // Broken or misnamed files must not prevent a repair or a new install.
        if entries.count >= maximum, try list().items.count >= maximum { throw Violation("capacity") }
        try Task.checkCancellation()
        let suffix = UUID().uuidString
        let staging = folder.appending(path: damaged == nil ? ".install-" + suffix : record.id + "." + suffix + ".damaged")
        try pack.encoded.write(to: staging, options: .withoutOverwriting)
        var retainStaging = false
        defer { if !retainStaging { try? fm.removeItem(at: staging) } }
        do {
            let handle = try FileHandle(forWritingTo: staging)
            defer { try? handle.close() }
            try handle.synchronize()
        }
        guard try FileSnapshot.read(staging, limit: AssetPack.limit, followLinks: false) == pack.encoded else {
            throw Violation("packDigest")
        }
        try Task.checkCancellation()
        let directory = open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directory >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(directory) }
        let unsupported = [ENOTSUP, EOPNOTSUPP, ENOSYS, EINVAL]
        if flock(directory, LOCK_EX | LOCK_NB) != 0 && !unsupported.contains(errno) {
            throw Violation("fileChanged")
        }
        if let damaged, FileStamp(record.url, followLinks: false) != damaged { throw Violation("fileChanged") }
        let code = publish(staging, record.url, UInt32(damaged == nil ? RENAME_EXCL : RENAME_SWAP))
        if code == 0 {
            retainStaging = true
            if damaged != nil { record.recoveryCopy = staging }
        } else if unsupported.contains(code) {
            if let damaged {
                // Preserve the old bytes and directory entry before replacing
                // the primary on volumes without atomic exchange.
                let backup = folder.appending(path: record.id + "." + UUID().uuidString + ".damaged")
                try fm.copyItem(at: record.url, to: backup)
                let copy = try FileHandle(forReadingFrom: backup)
                defer { try? copy.close() }
                try copy.synchronize()
                try syncDirectory(directory)
                guard FileStamp(record.url, followLinks: false) == damaged else { throw Violation("fileChanged") }
                guard rename(staging.path, record.url.path) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                retainStaging = true
                record.recoveryCopy = backup
            } else if link(staging.path, record.url.path) != 0 {
                let reason = errno
                guard unsupported.contains(reason) || reason == EPERM else {
                    throw POSIXError(POSIXErrorCode(rawValue: reason) ?? .EIO)
                }
                // A volume without hard links still supports exclusive creation.
                try pack.encoded.write(to: record.url, options: .withoutOverwriting)
                let file = try FileHandle(forWritingTo: record.url)
                defer { try? file.close() }
                try file.synchronize()
            }
        } else {
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        catalogue.removeValue(forKey: record.id)
        try syncDirectory(directory)
        return record
    }

    private func verified(_ item: InstalledPack) throws -> AssetPack {
        guard item.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL else {
            throw Violation("packInvalid")
        }
        let pack = try read(item.url)
        guard pack.contentDigest == item.digest, pack.manifest == item.manifest else { throw Violation("packDigest") }
        return pack
    }

    func load(_ item: InstalledPack, key: String, reference: LanguagePack) throws -> PackAsset {
        let pack = try verified(item)
        guard let entry = pack.manifest.entries.first(where: { $0.key == key }) else { throw Violation("packInvalid") }
        return try PackAsset.decode(pack, entry: entry, reference: reference)
    }
    func export(_ item: InstalledPack, to url: URL) throws {
        let pack = try verified(item)
        guard SavedCity.slotURL(url) != SavedCity.slotURL(item.url) else { return }
        guard url.deletingLastPathComponent().resolvingSymlinksInPath() != folder.resolvingSymlinksInPath() else {
            throw Violation("packExportFolder")
        }
        try pack.encoded.write(to: url, options: .atomic)
    }
    func remove(_ item: InstalledPack) throws {
        _ = try verified(item)
        try fm.trashItem(at: item.url, resultingItemURL: nil)
        catalogue.removeValue(forKey: item.id)
    }
}

#if !FELICITY_PLAYER
enum CreatorCommand {
    static func run(_ args: [String]) throws {
        let pack: AssetPack
        let reference = try Words().en
        let writer = JSONEncoder()
        writer.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if args[1] == "--preset-catalog", args.count == 3 {
            try writer.encode(EditorKit.catalog).write(to: URL(fileURLWithPath:args[2]), options:.withoutOverwriting)
            return
        }
        if args[1] == "--inspect-pack", args.count == 3 {
            pack = try AssetPack(validating: AssetAdapter.read(URL(fileURLWithPath: args[2]), limit: AssetPack.limit))
            try PackAsset.validate(pack, reference: reference)
        } else if args[1] == "--pack", (7...38).contains(args.count), let revision = Int(args[4]) {
            let output = URL(fileURLWithPath: args[2])
            guard output.pathExtension.lowercased() == "felpack" else { throw Violation("packInvalid") }
            var assets = [AssetPack.Input]()
            var available = AssetPack.limit
            for spec in args.dropFirst(6) {
                let parts = spec.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { throw Violation("packInvalid") }
                let asset = try PackAsset.input(URL(fileURLWithPath: String(parts[1])), key: String(parts[0]))
                available -= asset.data.count
                guard available >= 0 else { throw Violation("capacity") }
                assets.append(asset)
            }
            pack = try AssetPack(id: args[3], revision: revision, title: args[5], assets: assets)
            try PackAsset.validate(pack, reference: reference)
            try pack.encoded.write(to: output, options: .withoutOverwriting)
        } else {
            throw Violation("--pack output.felpack publisher.pack revision title key=file ... | --inspect-pack file.felpack | --preset-catalog schema.json")
        }
        print(String(decoding: try writer.encode(pack.manifest), as: UTF8.self))
    }
}
#endif
