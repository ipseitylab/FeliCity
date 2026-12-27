import Foundation
import FelicityContracts
import Metal
import Testing
@testable import Felicity

struct FrontEndTests {
    private func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Fixtures/" + name)
    }

    @Test func mixedPackRoundTripAndAtomicRejection() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: dir) }
        let folder = dir.appending(path: "Packs", directoryHint: .isDirectory)
        let shelf = PackLibrary(folder: folder)
        let words = try Words()
        let english = words.en
        let src = dir.appending(path: "pack.felpack")
        let dst = dir.appending(path: "copy.felpack")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let map = try #require(MapCatalogue.builtIn).appending(path: "00-valley.json")
        let model = try CommunityModel(PortableDrawingTests().tetrahedron())
        let items: [AssetPack.Input] = [
            try PackAsset.input(fixture("Courtyard.json"), key: "court"),
            try PackAsset.input(fixture("Community.json"), key: "translation"),
            try PackAsset.input(map, key: "land"),
            .init(key: "mesh", title: "Model", kind: .model, data: try model.export())]
        let pack = try AssetPack(id: "test.bundle", revision: 1, title: "Sample", assets: items)
        try pack.encoded.write(to: src)
        let stored = try await shelf.install(src, reference: english)
        let second = try await shelf.install(src, reference: english)
        #expect(stored.id == second.id)
        #expect(try await shelf.list().items.count == 1)
        try await shelf.export(stored, to: dst)
        #expect(try Data(contentsOf: dst) == pack.encoded)
        guard case .blueprint(let drawing) = try await shelf.load(stored, key: "court", reference: english),
              case .map(let project) = try await shelf.load(stored, key: "land", reference: english),
              case .language(let packLanguage) = try await shelf.load(stored, key: "translation", reference: english),
              case .model(let mesh) = try await shelf.load(stored, key: "mesh", reference: english)
        else { throw Violation("wrong asset types") }
        #expect(drawing.operations.count == 8)
        #expect(mesh.levels == model.levels)
        #expect(project.manifest.form == .valley)
        #expect(packLanguage.locale == "zh-Hans")

        let conflict = try AssetPack(id: "test.bundle", revision: 1, title: "Conflict", assets: [items[0]])
        try conflict.encoded.write(to: src)
        await #expect(throws: Violation("packConflict")) { try await shelf.install(src, reference: english) }
        let invalid = try AssetPack(id: "test.bundle", revision: 2, title: "Bad", assets: [
            items[0], .init(key: "x", title: "Missing", kind: .blueprint, data: Data("{}".utf8))])
        try invalid.encoded.write(to: src)
        await #expect(throws: (any Error).self) { try await shelf.install(src, reference: english) }
        #expect(try await shelf.list().items.count == 1)
        #expect(try Data(contentsOf: stored.url) == pack.encoded)

        let newer = try AssetPack(id: "test.bundle", revision: 2, title: "New", assets: [items[1]])
        try newer.encoded.write(to: src)
        _ = try await shelf.install(src, reference: english)
        #expect(try await shelf.list().items.count == 2)
        try conflict.encoded.write(to: stored.url)
        await #expect(throws: Violation("packDigest")) { try await shelf.load(stored, key: "court", reference: english) }
        try Data([0]).write(to: stored.url)
        let link = folder.appending(path: "linked.felpack")
        try fm.createSymbolicLink(at: link, withDestinationURL: src)
        let result = try await shelf.list()
        #expect(result.skipped.count == 2 && result.items.count == 1)
    }

    @Test func recoverPreferencesFieldByField() throws {
        #expect(GamePreferences.preferredChinese(["ja-JP", "zh-Hans-CN", "en-US"]))
        #expect(GamePreferences.preferredChinese(["zh-Hant-HK"]))
        #expect(!GamePreferences.preferredChinese(["en-CA", "zh"]))
        #expect(!GamePreferences.preferredChinese([]))
        let name = "preferences." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let raw = """
        {"chinese":true,"sound":true,"volume":"broken","frameLimit":60,
         "autosaveMinutes":5,"channel":"retired","scaler":"invalid","controls":[1],"radioVolume":-1}
        """
        defaults.set(Data(raw.utf8), forKey: GamePreferences.key)
        let repaired = GamePreferences.read(defaults)
        #expect(repaired.chinese && repaired.sound && repaired.frameLimit == 60 && repaired.autosaveMinutes == 5)
        #expect(repaired.controls == nil && repaired.volume == GamePreferences().volume && repaired.radioVolume == 0)
        #expect(repaired.channel == RadioChannel.quietRadio.rawValue && repaired.scaler == Upscale.temporal.rawValue)
        defaults.set(Data("[]".utf8), forKey: GamePreferences.key)
        #expect(GamePreferences.read(defaults) == GamePreferences())
    }

    @Test func preferencesAndSaveDiscovery() throws {
        let name = "test." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: name, directoryHint: .isDirectory)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        var prefs = GamePreferences()
        prefs.volume = 0.26
        prefs.frameLimit = 30
        prefs.chinese = false
        prefs.store(defaults)
        #expect(GamePreferences.read(defaults) == prefs)
        prefs.volume = 10
        prefs.frameLimit = -1
        prefs.autosaveMinutes = -1
        prefs.store(defaults)
        let repaired = GamePreferences.read(defaults)
        #expect(repaired.volume == 1 && repaired.frameLimit == 0 && repaired.autosaveMinutes == 3)
        let manual = dir.appending(path: "Sample.fel")
        let auto = dir.appending(path: "Auto.fel")
        try Data([1]).write(to: manual)
        try Data([1]).write(to: auto)
        for file in [manual, manual, auto, dir.appending(path: "missing.fel")] { SavedCity.record(file, in: defaults) }
        let paths = try #require(defaults.stringArray(forKey: SavedCity.key))
        #expect(paths.count == 3)
        #expect(Set(SavedCity.discover(paths, folder: dir).map(\.name)) == ["Auto", "Sample"])
        let trial = dir.appending(path: "Trial-0.14.0-Skyport.fel")
        #expect(SavedCity.trial(at: dir.appending(path: "Trial-0.1-Skyport.fel"), folder: dir) == .skyport)
        #expect(SavedCity.isTrialSave(dir.appending(path: "Trial-0.1.fel"), folder: dir))
        #expect(SavedCity.trial(at: trial, folder: dir) == .skyport)
        #expect(SavedCity.trial(at: trial, folder: dir.deletingLastPathComponent()) == nil)
        #expect(SavedCity.trial(at: dir.appending(path: "Trial-0.14.0-Unknown.fel"), folder: dir) == nil)
        #expect(SavedCity.trial(at: auto, folder: dir) == nil)
        #expect(SavedCity.isTrialSave(dir.appending(path: "Trial-0.14.0.fel"), folder: dir))
        #expect(!SavedCity.isTrialSave(dir.appending(path: "Trial-mine.fel"), folder: dir))
    }

    @Test @MainActor func cleanStartKeepsAlderAndTrialBackupsOutOfContinue() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let trial = folder.appending(path: "Trial-0.01-Alder.fel")
        let backup = Archive.generations(trial)[2]
        let manual = folder.appending(path: "Manual.fel")
        try Data([1]).write(to: backup)
        try Data([1]).write(to: manual)
        let paths = [trial.path, manual.path]
        s.hasSession = false
        s.presentMenu()
        s.updateSaveLists(SavedCity.discover(paths, folder: folder), folder: folder)
        #expect(s.recentSaves.map(\.name) == ["Manual"])
        #expect(s.explorationSaves.count == 1)
        #expect(s.explorationSaves.first?.primaryMissing == true)
        try fm.removeItem(at: manual)
        s.updateSaveLists(SavedCity.discover(paths, folder: folder), folder: folder)
        #expect(s.recentSaves.isEmpty && !s.explorationSaves.isEmpty)
        s.startOrResume()
        #expect(s.hasSession && s.menuPage == nil && !s.busy && !s.dirty)
        #expect(s.city.town.population == 0 && s.city.people.count == 0 && s.city.tick == 0)
        #expect(s.city.town.lots.allSatisfy { $0.kind == .cityHall || $0.kind == .financeBureau })
        #expect(s.city.town.rapid.tracks.isEmpty && s.city.town.rapid.stations.isEmpty)
        #expect(s.autosaveLeaf == "Auto.fel" && !s.shouldAutosave(at: s.autosave + 600))
        s.presentMenu(.explore)
        s.pickGenerated(.alder)
        try await waitForEdits(s)
        #expect(s.generatedExample == .alder && s.city.town.population > 0)
        #expect(!s.city.town.rapid.tracks.isEmpty && s.autosaveLeaf != "Auto.fel")
        let slot = folder.appending(path: s.autosaveLeaf)
        #expect(SavedCity.generated(at: slot, folder: folder) == .alder)
        try fm.removeItem(at: backup)
        s.updateSaveLists(SavedCity.discover(paths, folder: folder), folder: folder)
        #expect(s.recentSaves.isEmpty && s.explorationSaves.isEmpty)
        s.reset(sample: false)
        try await waitForEdits(s)
        #expect(s.generatedExample == nil && s.autosaveLeaf == "Auto.fel" && s.city.town.population == 0)
    }

    @Test @MainActor func practiceSlotsSurviveRenamingAndReopening()async throws {
        let studio=try Studio(#require(MTLCreateSystemDefaultDevice()))
        let folder=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:folder)}
        #expect(!studio.usesPlayerSettings)
        #expect(PlayableCity.tours.count==10 && PlayableCity.workshops.count==8)
        var slots=Set<String>()
        for item in PlayableCity.workshops {
            // Exercise the gallery action and its off-main world preparation.
            // Building eight cities synchronously here starves pending UI edits.
            try #require(!studio.dirty)
            studio.pickExample(item)
            try #require(studio.busy)
            try await studio.waitForEdits()
            try #require(studio.example==item)
            let slot=studio.autosaveLeaf
            #expect(slots.insert(slot).inserted)
            #expect(SavedCity.trial(at:folder.appending(path:slot),folder:folder)==item)
            #expect(studio.paused && studio.speed==1)
            #expect(studio.city.workshop==item)
            if item == .hubAirport {
                studio.runKey(.campus)
                let stands=studio.activeEstate?.flights?.stands.count
                #expect(studio.onCampus && stands==112)
            }
        }
        let original=studio.autosaveLeaf
        let manual=folder.appending(path:"My project.fel")
        try WorldFile.write(studio.city,to:manual)
        try studio.changeCity(City.start(sample:false))
        #expect(studio.autosaveLeaf=="Auto.fel")
        studio.paused=false
        studio.presentMenu()
        studio.openCity(manual)
        for _ in 0..<500 where studio.busy {try await Task.sleep(for:.milliseconds(20))}
        #expect(!studio.busy && studio.menuPage==nil)
        #expect(studio.autosaveLeaf==original && studio.example == .diamond)
        #expect(studio.paused && studio.retainsExampleViews)
        #expect(studio.words.missing.isEmpty)
    }

    @Test @MainActor func waterfrontPreviewAndUse() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = PackLibrary(folder: dir)
        let url = fixture("../Sources/Felicity/Resources/Waterfront.felpack").standardizedFileURL
        let item = try await shelf.install(url, reference: s.words.en)
        let initial = s.city.art.count
        s.presentMenu(.assets)
        for key in ["zh", "town", "courtyard", "beacon"] {
            let entry = try #require(item.manifest.entries.first { $0.key == key })
            let asset = try await shelf.load(item, key: key, reference: s.words.en)
            if case let .model(model) = asset {
                let picture = try await model.libraryPortrait(s.renderer.materials)
                #expect(picture.width == 640)
            }
            #expect(s.menuPage == .assets && s.city.art.count == initial && s.pendingMap == nil)
            try s.useAsset(asset, entry: entry)
            switch asset {
            case .preset:
                Issue.record("Unexpected editor entry in Waterfront")
            case .language:
                #expect(s.text("valley") == "海湾城")
            case .map:
                #expect(s.showMaps && s.pendingMap?.manifest.form == .valley)
                s.menuBack()
            case .blueprint:
                #expect(s.menuPage == nil && s.craft == .prefab && s.blueprint?.operations.count == 8)
                s.presentMenu(.assets)
            case .model:
                #expect(s.menuPage == nil && s.craft == .placeModel && s.canUndo)
                s.presentMenu(.assets)
                try s.useAsset(asset, entry: entry)
                #expect(s.city.art.count == initial + 1)
            }
        }
    }

    @Test @MainActor func placedWorkshopContentSurvivesUninstallAndReopen() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = PackLibrary(folder: dir.appending(path: "Workshop"))
        let item = try await shelf.install(fixture("../Sources/Felicity/Resources/Waterfront.felpack").standardizedFileURL,
                                           reference: s.words.en)
        let start = s.city.decor.sites.count
        for (key, point, count) in [("courtyard", V2(-385,-45), 8), ("beacon", V2(-310,-45), 1)] {
            let entry = try #require(item.manifest.entries.first { $0.key == key })
            let asset = try await shelf.load(item, key: key, reference: s.words.en)
            s.information = .parcelPrice
            s.sampleMap = true
            s.showInformation = true
            s.showDistrict = true
            s.rise = 42
            let before = s.city.decor.sites.count
            s.presentMenu(.assets)
            try s.useAsset(asset, entry: entry)
            #expect(!s.samplingMap && !s.showInformation && !s.showDistrict)
            s.draft = Draft(cursor: point)
            s.click()
            try await waitForEdits(s)
            try #require(s.city.decor.sites.count == before + count, "\(key) failed \(s.message)")
            if key == "beacon" {
                #expect(s.city.decor.sites.last?.height == 0)
                #expect(s.city.decor.sites.last?.kind == .customModel)
                let index = s.currentModelIndex
                let savedName = s.city.decor.names[index]
                let previous = s.embeddedModelTitle(index)
                s.switchLanguage()
                #expect(s.embeddedModelTitle(index) == s.text("sampleBeacon"))
                #expect(s.embeddedModelTitle(index) != previous && s.city.decor.names[index] == savedName)
                #expect(InstalledPack.modelLabel(name: savedName, mesh: Data()) == nil)
            }
            s.move(true)
            try await waitForEdits(s)
            #expect(s.city.decor.sites.count == before)
            s.move(false)
            try await waitForEdits(s)
            #expect(s.city.decor.sites.count == before + count)
        }
        try #require(s.city.decor.sites.count == start + 9)
        let save = dir.appending(path: "海岸生活.fel")
        try WorldFile.write(s.city, to: save)
        try await shelf.remove(item)
        let reopened = try PreparedCity(WorldFile.read(save))
        #expect(reopened.city.art == s.city.art)
        #expect(reopened.city.decor.sites == s.city.decor.sites)
        #expect(reopened.city.decor.names == s.city.decor.names)
    }

    @Test @MainActor func menuSuspendsWithoutChangingPauseOrEdits() throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.pressed = [13]
        s.speed = 3
        s.dirty = true
        let old = s.city.tick
        s.presentMenu()
        #expect(!s.simulationRunning && s.pressed.isEmpty && !s.paused)
        s.simulate(at: 1000)
        #expect(s.city.tick == old && s.dirty)
        s.presentMenu(.settings)
        s.menuBack()
        #expect(s.menuPage == .home)
        s.menuBack()
        #expect(s.simulationRunning && s.speed == 3)
        s.paused = true
        s.presentMenu(.assets)
        s.browseMaps(MapProject(SurveySheet.legacy))
        #expect(s.showMaps && s.pendingMap != nil)
        s.menuBack()
        #expect(!s.showMaps && s.pendingMap == nil && s.menuPage == .assets)
        s.leaveMenu()
        #expect(s.paused && !s.simulationRunning && s.dirty)
    }
}
