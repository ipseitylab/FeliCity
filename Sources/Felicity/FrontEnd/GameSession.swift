import AppKit
import FelicityContracts
import Foundation
import QuartzCore

enum MenuPage: String, CaseIterable {
    case home, saves, explore, assets, settings, help
    var title: String { "menu" + rawValue }
    var symbol: String {
        switch self {
        case .home: "house"
        case .saves: "folder"
        case .explore: "map"
        case .assets: "shippingbox"
        case .settings: "gearshape"
        case .help: "questionmark.circle"
        }
    }
}

/// Device preferences are deliberately separate from the simulation and .fel files.
struct GamePreferences: Codable, Equatable, Sendable {
    var chinese = preferredChinese(Locale.preferredLanguages), sound = false, emergencyRadio = true
    var volume: Float = 0.46, radioVolume: Float = 0.85
    var channel = RadioChannel.quietRadio.rawValue
    var scaler = Upscale.temporal.rawValue
    var frameLimit = 0, autosaveMinutes = 3
    var guides = true, includeControls = false, reduceMotion = false
    var controls: KeyBindings?
    static let frames = [0, 120, 60, 30], intervals = [1, 3, 5, 10, 0]
    static let key = "felicity.preferences.v1"

    static func preferredChinese(_ identifiers: [String]) -> Bool {
        for identifier in identifiers {
            switch Locale(identifier: identifier).language.languageCode?.identifier {
            case "zh": return true
            case "en": return false
            default: continue
            }
        }
        return false
    }

    static func read(_ defaults: UserDefaults) -> Self {
        guard let bytes = defaults.data(forKey: key), var value = try? JSONDecoder().decode(Self.self, from: bytes)
        else { return Self() }
        if !frames.contains(value.frameLimit) { value.frameLimit = 0 }
        if !intervals.contains(value.autosaveMinutes) { value.autosaveMinutes = 3 }
        if RadioChannel(rawValue: value.channel) == nil { value.channel = RadioChannel.quietRadio.rawValue }
        if Upscale(rawValue: value.scaler) == nil { value.scaler = Upscale.temporal.rawValue }
        value.controls?.preserveAssignments()
        if value.controls?.valid == false {value.controls=nil}
        value.volume = clamp(value.volume, 0, 1)
        value.radioVolume = clamp(value.radioVolume, 0, 1)
        return value
    }

    func store(_ defaults: UserDefaults) {
        if let bytes = try? JSONEncoder().encode(self) { defaults.set(bytes, forKey: Self.key) }
    }
}

extension GamePreferences {
    // Preferences predate some of these controls. Restore independent fields
    // even if a later version removed a value or a single key was damaged.
    init(from decoder: Decoder) throws {
        self.init()
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        chinese = (try? fields.decode(Bool.self, forKey: .chinese)) ?? chinese
        sound = (try? fields.decode(Bool.self, forKey: .sound)) ?? sound
        emergencyRadio = (try? fields.decode(Bool.self, forKey: .emergencyRadio)) ?? emergencyRadio
        volume = (try? fields.decode(Float.self, forKey: .volume)) ?? volume
        radioVolume = (try? fields.decode(Float.self, forKey: .radioVolume)) ?? radioVolume
        channel = (try? fields.decode(String.self, forKey: .channel)) ?? channel
        scaler = (try? fields.decode(String.self, forKey: .scaler)) ?? scaler
        frameLimit = (try? fields.decode(Int.self, forKey: .frameLimit)) ?? frameLimit
        autosaveMinutes = (try? fields.decode(Int.self, forKey: .autosaveMinutes)) ?? autosaveMinutes
        guides = (try? fields.decode(Bool.self, forKey: .guides)) ?? guides
        includeControls = (try? fields.decode(Bool.self, forKey: .includeControls)) ?? includeControls
        reduceMotion = (try? fields.decode(Bool.self, forKey: .reduceMotion)) ?? reduceMotion
        controls = try? fields.decode(KeyBindings.self, forKey: .controls)
    }
}

struct SavedCity: Identifiable, Sendable {
    struct Backup: Identifiable, Sendable {
        let id: Int
        let modified: Date
        var stamp: FileStamp? = nil
    }
    var url: URL
    var modified: Date
    var primaryMissing: Bool
    var backups: [Backup]
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    static let key = "felicity.savedCities.v1"
    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: BuildOrigin.current.branded ? "Felicity":"Community City", directoryHint: .isDirectory)
    }

    static func slotURL(_ url: URL) -> URL {
        // Resolve the directory independently. The primary file may not
        // exist, in which case resolving the whole URL leaves aliases intact.
        url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent, isDirectory: false)
    }

    /// Explicit reads can follow a link to a city. Remember that city's
    /// identity across launches, without redirecting writes or backup paths.
    static func openedSlot(_ url: URL) -> URL {
        let slot = slotURL(url)
        guard slot.pathExtension.lowercased() == "fel" else { return slot }
        let target = slot.resolvingSymlinksInPath()
        guard target.path != slot.path, target.pathExtension.lowercased() == "fel",
              FileStamp(target, followLinks: false).regular else { return slot }
        return target
    }

    /// Saving the outgoing city here would rotate the backup the player
    /// just selected, even if the slot currently has no primary file.
    static func sameSlot(_ destination: URL, _ pending: URL) -> Bool {
        let target = slotURL(destination)
        let source = slotURL(pending)
        if target.path == source.path || target.path == source.resolvingSymlinksInPath().path { return true }
        guard target.path.caseInsensitiveCompare(source.path) == .orderedSame else { return false }
        let directory = target.deletingLastPathComponent()
        let info = try? directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return info?.volumeSupportsCaseSensitiveNames != true
    }

    static func isTrialSave(_ url: URL, folder: URL = SavedCity.folder) -> Bool {
        guard slotURL(url).deletingLastPathComponent().standardizedFileURL == folder.resolvingSymlinksInPath().standardizedFileURL,
              url.pathExtension.lowercased() == "fel" else { return false }
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts[0] == "Trial",
              parts[1].split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ UInt($0) != nil })
        else { return false }
        return parts.count == 2 || PlayableCity(rawValue: String(parts[2])) != nil ||
            GeneratedExample(rawValue: String(parts[2])) != nil
    }

    static func trial(at url: URL, folder: URL = SavedCity.folder) -> PlayableCity? {
        guard isTrialSave(url, folder: folder),
              let slug = url.deletingPathExtension().lastPathComponent.split(separator: "-").last else { return nil }
        return PlayableCity(rawValue: String(slug))
    }

    static func generated(at url: URL, folder: URL = SavedCity.folder) -> GeneratedExample? {
        guard isTrialSave(url, folder: folder),
              let slug = url.deletingPathExtension().lastPathComponent.split(separator: "-").last else { return nil }
        return GeneratedExample(rawValue: String(slug))
    }

    static func record(_ url: URL, in defaults: UserDefaults) {
        // Resolve filesystem aliases during background discovery. An ejected
        // network volume must not block the main thread after a save.
        let path = url.path
        var paths = defaults.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        defaults.set(Array(paths.prefix(12)), forKey: key)
    }

    /// Keep one logical slot even when an interrupted copy or an accidental
    /// deletion has left only .previous or .previous.2 on disk.
    static func discover(_ paths: [String], folder: URL) -> [Self] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let autosaves = files.compactMap { file -> URL? in
            var url = file
            if url.lastPathComponent.hasSuffix(".fel.previous.2") { url.deletePathExtension() }
            if url.lastPathComponent.hasSuffix(".fel.previous") { url.deletePathExtension() }
            return url.lastPathComponent == "Auto.fel" || isTrialSave(url, folder: folder) ? url : nil
        }
        let bundle = Bundle.module.bundleURL.resolvingSymlinksInPath().path + "/"
        let recent = paths.prefix(12).filter { $0.hasPrefix("/") }.map { openedSlot(URL(fileURLWithPath: $0)) }
        return Set(recent + autosaves.map(slotURL)).compactMap { url -> SavedCity? in
            guard !Task.isCancelled, url.pathExtension.lowercased() == "fel", !url.path.hasPrefix(bundle) else { return nil }
            let versions = Archive.generations(url).enumerated().compactMap { index, file -> Backup? in
                let stamp = FileStamp(file, followLinks: false)
                guard stamp.regular else { return nil }
                return Backup(id: index, modified: stamp.modificationDate, stamp: stamp)
            }
            guard let newest = versions.first else { return nil }
            return Self(url: url, modified: newest.modified, primaryMissing: newest.id != 0,
                        backups: versions.filter { $0.id > 0 })
        }.sorted { $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified > $1.modified }
    }
}

extension Studio {
    var preferences: GamePreferences {
        GamePreferences(chinese: chinese, sound: sound, emergencyRadio: emergencyRadio,
            volume: volume, radioVolume: radioVolume, channel: radioChannel.rawValue, scaler: scaler.rawValue,
            frameLimit: frameLimit, autosaveMinutes: autosaveMinutes, guides: guides,
            includeControls: includeControls, reduceMotion: reduceMotion, controls: bindings==KeyBindings() ? nil:bindings)
    }

    func apply(_ value: GamePreferences) {
        listen(for:nil)
        if let custom=value.controls,custom.valid {bindings=custom} else {bindings=KeyBindings()}
        chinese = value.chinese
        volume = value.volume
        radioVolume = value.radioVolume
        radioChannel = RadioChannel(rawValue: value.channel) ?? .quietRadio
        emergencyRadio = value.emergencyRadio
        scaler = Upscale(rawValue: value.scaler) ?? .temporal
        frameLimit = value.frameLimit
        autosaveMinutes = value.autosaveMinutes
        guides = value.guides
        includeControls = value.includeControls
        reduceMotion = value.reduceMotion
        setSound(value.sound)
        menuChange?()
    }

    func beginPlayerSession() {
        usesPlayerSettings = !isValidation
        discoveringSaves = usesPlayerSettings && !trialLaunch
        inspectMap()
        if !trialLaunch {
            hasSession = false
            presentMenu()
        }
        if usesPlayerSettings { apply(.read(.standard)) }
        if trialLaunch { toast("exampleAutosave") }
    }

    func refreshSaves() async {
        guard usesPlayerSettings else { return }
        saveListRevision &+= 1
        let revision = saveListRevision
        discoveringSaves = true
        defer { if revision == saveListRevision { discoveringSaves = false } }
        let paths = UserDefaults.standard.stringArray(forKey: SavedCity.key) ?? []
        let work = Task.detached(priority: .utility) {
            SavedCity.discover(paths, folder: SavedCity.folder)
        }
        let items = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
        if !Task.isCancelled, revision == saveListRevision { updateSaveLists(items) }
    }

    func updateSaveLists(_ items: [SavedCity], folder: URL = SavedCity.folder) {
        let split = Dictionary(grouping: items) { SavedCity.isTrialSave($0.url, folder: folder) }
        recentSaves = split[false] ?? []
        explorationSaves = split[true] ?? []
    }

    func startOrResume() {
        guard !busy, !saving, hasSession || !discoveringSaves else { return }
        if !hasSession, let save = recentSaves.first { openCity(save.url) }
        else { leaveMenu() }
    }

    func presentMenu(_ page: MenuPage = .home) {
        guard !busy, !showMaps, !showAtlas, exhibit == nil, optionBook == nil else { return }
        if desk != nil { closeDesk() }
        if menuPage == nil {
            stopMoving()
            motion = nil
            playback.rebase()
            radioReceiver.stop()
            soundscape?.stop()
            message = ""
        }
        listen(for:nil)
        menuPage = page
        menuChange?()
    }

    func leaveMenu() {
        guard menuPage != nil else { return }
        listen(for:nil)
        hasSession = true
        menuPage = nil
        message = ""
        playback.rebase()
        wall = CACurrentMediaTime()
        if autosave == 0 { autosave = wall }
        sampled = wall
        frozen = nil
        lastTick = city.tick
        frames = 0
        if sound { setSound(true) }
        menuChange?()
    }

    func menuBack() {
        guard !busy else { return }
        if showMaps { showMaps = false }
        else if menuPage != .home { presentMenu() }
        else if hasSession { leaveMenu() }
    }

    func openDocument(_ urls: [URL]) {
        guard urls.count == 1, let url = urls.first else { toast("openOneCity"); return }
        guard url.isFileURL, url.pathExtension.lowercased() == "fel" else { toast("badFile"); return }
        guard !showMaps else { toast("closeMapEditor"); return }
        openCity(url)
    }

    func openCity(_ url: URL, backup: Int? = nil, expected: FileStamp? = nil) {
        guard confirmReplace(protecting: url, resume: {
            self.openCity(url, backup: backup, expected: expected)
        }) else { return }
        loadContent("cityLoading") {
            // A shortcut may be retargeted while the geometry is built.
            // Keep the identity and the decoder on the same selected path.
            let source = backup == nil ? SavedCity.openedSlot(url) : url
            return (source, try WorldFile.recoverForPlay(source, backup: backup, expected: expected))
        } apply: { [self] loaded in
            let (url, (snapshot, recovered, world)) = loaded
            var city = snapshot
            // Before generated scenes had a META identifier, only the
            // original trial autosave filename distinguished their slots.
            if city.generatedExample == nil, city.workshop == nil, city.tour == nil {
                city.generatedExample = SavedCity.generated(at: url)
            }
            publishCity(city, world: world)
            speed = 1
            resumedTrial = SavedCity.isTrialSave(url)
            if city.generatedExample == nil, let trial = city.workshop ?? city.tour ?? SavedCity.trial(at: url) {
                example = trial
                // Old tour autosaves carry a stable identifier only in
                // their filename. Keep it when saving a renamed copy.
                if city.tour == nil, trial.workshopFile == nil, (try? city.town.treasury.regime) == .sandbox {
                    self.city.tour = trial
                }
                retainsExampleViews = marks.count >= trial.views.count &&
                    (city.rig.presetViews ?? (marks.count == trial.views.count))
                if trial.workshopFile != nil {paused=true;speed=1}
            }
            if recovered { paused = true; speed = 1 }
            if usesPlayerSettings && !resumedTrial { SavedCity.record(url, in: .standard) }
            toast(recovered ? "restored" : "opened")
        } failed: { [self] error in
            let message = fileMessage(error, writing: false)
            toast(message)
            if message == "fileChanged", menuPage != nil { Task { await refreshSaves() } }
        }
    }
}
