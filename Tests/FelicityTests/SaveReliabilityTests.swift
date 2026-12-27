import Foundation
import FelicityContracts
import Metal
import Testing
@testable import Felicity

@Suite(.serialized)
struct SaveReliabilityTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func previousGenerationsRemainDiscoverable() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let manual = dir.appending(path: "海岸 · Bay.fel")
        let trial = dir.appending(path: "Trial-0.1-Skyport.fel")
        let auto = dir.appending(path: "Auto.fel")
        for url in [manual, trial, auto] {
            for generation in Archive.generations(url).dropFirst() { try Data([4]).write(to: generation) }
        }
        try Data([1]).write(to: dir.appending(path: "Trial-0.1-Unknown.fel.previous"))
        try Data([2]).write(to: dir.appending(path: "orphan.fel.previous.2"))
        let entries = SavedCity.discover([manual.path, manual.path, auto.path, trial.path], folder: dir)
        #expect(entries.count == 3)
        #expect(Set(entries.map(\.url)) == Set([manual, trial, auto].map(SavedCity.slotURL)))
        #expect(SavedCity.trial(at: SavedCity.slotURL(trial), folder: dir) == .skyport)
        #expect(entries.allSatisfy { $0.primaryMissing && $0.backups.map(\.id) == [1, 2] })
        try Data([3]).write(to: manual)
        let newest = try #require(SavedCity.discover([manual.path], folder: dir).first { $0.url == SavedCity.slotURL(manual) })
        #expect(!newest.primaryMissing && newest.backups.count == 2)
    }

    @Test func openingACityLinkKeepsTheActualSlotInRecentCities() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let city = dir.appending(path: "Harbour.FEL")
        let link = dir.appending(path: "Shortcut.fel")
        try WorldFile.write(City(land: flatLab(), plan: Plan(), tick: 47), to: city)
        try fm.createSymbolicLink(at: link, withDestinationURL: city)
        #expect(try WorldFile.read(link).tick == 47)
        let opened = SavedCity.openedSlot(link)
        #expect(opened == SavedCity.slotURL(city))
        #expect(SavedCity.discover([link.path], folder: dir).map(\.url) == [opened])
        #expect(SavedCity.discover([link.path, city.path], folder: dir).map(\.url) == [opened])
        // The save destination and its generations still refer to the link itself.
        #expect(SavedCity.slotURL(link) != opened)
        #expect(throws: (any Error).self) { try WorldFile.write(City(land: flatLab(), plan: Plan()), to: link) }
        #expect(try WorldFile.read(city).tick == 47)
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == city.path)
        let trial = dir.appending(path: "Trial-0.01-Skyport.fel")
        try WorldFile.write(City(land: flatLab(), plan: Plan(), tick: 48), to: trial)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: trial)
        #expect(try WorldFile.read(opened).tick == 47)
        #expect(SavedCity.trial(at: opened, folder: dir) == nil)
        #expect(SavedCity.trial(at: SavedCity.openedSlot(link), folder: dir) == .skyport)
        #expect(SavedCity.discover([link.path], folder: dir).map(\.url) == [SavedCity.slotURL(trial)])
    }

    @Test func recentLinksCannotPromoteMissingFilesDirectoriesOrBackups() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let link = dir.appending(path: "Shortcut.fel")
        let backup = dir.appending(path: "Bay.fel.previous")
        let directory = dir.appending(path: "Folder.fel", directoryHint: .isDirectory)
        try Data([1]).write(to: backup)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        for target in [backup, directory, dir.appending(path: "Missing.fel")] {
            try fm.createSymbolicLink(at: link, withDestinationURL: target)
            #expect(SavedCity.openedSlot(link) == SavedCity.slotURL(link))
            #expect(SavedCity.discover([link.path], folder: dir).isEmpty)
            try fm.removeItem(at: link)
        }
        let other = dir.appending(path: "Other.fel")
        try Data([1]).write(to: other)
        try fm.createSymbolicLink(at: dir.appending(path: "Auto.fel"), withDestinationURL: other)
        #expect(SavedCity.discover([], folder: dir).isEmpty)
    }

    @Test func failureAfterDecodeUsesNextGenerationAndExplicitChoiceIsExact() throws {
        let url = URL(fileURLWithPath: "/city.fel")
        var attempts = [URL]()
        let result = try WorldFile.recoverGeneration(url) { candidate, recovered in
            attempts.append(candidate)
            if !recovered { throw Violation("invalidRoute") }
            return candidate
        }
        let paths = Archive.generations(url)
        #expect(attempts == Array(paths.prefix(2)) && result == paths[1])
        #expect(try WorldFile.recoverGeneration(url, backup: 2) { file, used in used && file == paths[2] })
        #expect(throws: Violation("badFile")) { try WorldFile.recoverGeneration(url, backup: -1) { _, _ in true } }
        #expect(throws: Violation("primary")) {
            try WorldFile.recoverGeneration(url) { _, recovered in throw Violation(recovered ? "other" : "primary") }
        }
    }

    @Test func unreadableSnapshotNeverDisplacesLastSave() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "City.fel")
        let base = City(land: flatLab(), plan: Plan())
        try WorldFile.write(base, to: file)
        let before = try Data(contentsOf: file)
        let changes: [(inout City) -> Void] = [
            { $0.rig.camera.focus.x = .nan },
            { $0.land.bed.removeLast() },
            { $0.land.water[4].x = .infinity },
            { $0.traffic.exactClock = .nan },
            { $0.traffic.residual = -.infinity },
            { $0.census.arrivals = Int.max; $0.census.births = Int.max },
            { $0.town.nextID = 0 },
            { $0.art = [Data([1])] },
            { $0.land.waterMeter.rounding = .nan },
        ]
        for change in changes {
            var bad = base
            change(&bad)
            #expect(throws: (any Error).self) { try WorldFile.write(bad, to: file) }
            #expect(try Data(contentsOf: file) == before)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["City.fel"])
    }

    @Test func validEnvelopeWithInvalidCityCannotEvictTheOnlyLoadableBackup() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "Bay.fel")
        let paths = Archive.generations(file)
        var city = City(land: flatLab(), plan: Plan())
        city.tick = 10
        try WorldFile.write(city, to: file)
        // The bytes and hashes are correct, but these two candidate
        // generations have an unreadable META and no world tables.
        for tick: UInt64 in [11, 12] {
            try Archive.write(to: file, header: .init(tick: tick, seed: 1, count: 2)) { i in
                i == 0 ? .init("MANF", payload: WorldFile.id) : .init("META", payload: Data([42]))
            }
        }
        #expect(try paths.map { try Archive.scan($0).tick } == [12, 11, 10])
        #expect(try WorldFile.recover(file).0.tick == 10)
        let oldest = try Data(contentsOf: paths[2])
        for tick: UInt64 in [13, 14] {
            city.tick = tick
            try WorldFile.write(city, to: file)
            #expect(try WorldFile.read(file).tick == tick)
            #expect(try Data(contentsOf: paths[2]) == oldest)
        }
        try Data([0]).write(to: paths[0])
        try Data([0]).write(to: paths[1])
        let (restored, recovered) = try WorldFile.recover(file)
        #expect(recovered && restored.tick == 10)
    }

    @Test func validEnvelopeWithIncompleteTablesIsRejected() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "City.fel")
        var city = City(land: flatLab(), plan: Plan())
        city.tick = 87
        try WorldFile.write(city, to: file)
        var records = [Archive.Part]()
        let header = try Archive.scan(file) { records.append($0) }
        func write(_ parts: [Archive.Part]) throws {
            try Archive.write(to: file, header: .init(tick: 88, seed: header.seed, count: parts.count)) { parts[$0] }
        }
        try write(records.filter { $0.tag != "FLOW" })
        #expect(try Archive.scan(file).tick == 88)
        #expect(throws: Violation.self) { try WorldFile.read(file) }
        let (restored, backup) = try WorldFile.recover(file)
        #expect(backup && restored.tick == 87)
        let legacyMeta = try #require(records.firstIndex { $0.tag == "META" })
        var meta = try #require(try PropertyListSerialization.propertyList(from: records[legacyMeta].payload, format: nil) as? [String: Any])
        meta.removeValue(forKey: "requiredPages")
        records[legacyMeta] = .init("META", payload: try PropertyListSerialization.data(fromPropertyList: meta, format: .binary, options: 0))
        try write(records)
        #expect(try WorldFile.read(file).tick == 88)
        for tag in ["POPS", "FISC", "FLOW", "PROP", "WMET", "CAMR"] {
            var duplicate = records
            let i = try #require(duplicate.firstIndex { $0.tag == tag })
            let original = duplicate[i]
            duplicate.insert(.init(tag, version: original.version, required: original.required, index: 1,
                                   payload: original.payload), at: i + 1)
            try write(duplicate)
            #expect(throws: Violation.self) { try WorldFile.read(file) }
        }
    }

    @Test @MainActor func renamedTourKeepsItsOwnAutosaveAndCustomBookmarks() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "演练副本.fel")
        let renamed = dir.appending(path: "Fire drill · 01.fel")
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.pickExample(.turnout)
        try await waitForEdits(s)
        try #require(s.example == .turnout && s.retainsExampleViews)
        let original = s.autosaveLeaf
        s.bookmark()
        s.save(file, manual: true)
        try await waitForEdits(s)
        try #require(!s.dirty && s.message == "saved")
        try FileManager.default.moveItem(at: file, to: renamed)
        try s.changeCity(City.start(sample: false))
        try #require(s.autosaveLeaf == "Auto.fel")
        s.presentMenu(.saves)
        s.openDocument([renamed])
        try await waitForEdits(s)
        #expect(s.example == .turnout && s.autosaveLeaf == original && original != "Auto.fel")
        #expect(s.retainsExampleViews && s.viewLabel(0).contains(s.text("alarmWide")))
        #expect(s.marks.count == PlayableCity.turnout.views.count + 1)
        s.clearMarks()
        for _ in PlayableCity.turnout.views { s.bookmark() }
        s.save(renamed, manual: true)
        try await waitForEdits(s)
        try #require(!s.dirty && s.message == "saved")
        s.openCity(renamed)
        try await waitForEdits(s)
        #expect(s.example == .turnout && s.autosaveLeaf == original)
        #expect(!s.retainsExampleViews && !s.viewLabel(0).contains(s.text("alarmWide")))
        s.openCity(renamed, backup: 1)
        try await waitForEdits(s)
        #expect(s.message == "restored" && s.paused && s.retainsExampleViews && s.autosaveLeaf == original)
    }

    @Test @MainActor func failedBuildPreservesSessionAndSandboxResetsPracticeState() async throws {
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.paused = true
        s.speed = 3
        s.example = .skyport
        s.resumedTrial = true
        s.retainsExampleViews = true
        s.roadID = 4
        s.groupIDs = [1, 2]
        s.completedHours = 32
        s.pressed = [13]
        let old = s.city.plan, generation = s.timeSteps.generation
        s.startCity { throw Violation("invalidSurvey") }
        #expect(s.busy && s.busyMessage == "cityBuilding")
        try await waitForEdits(s)
        #expect(s.city.plan == old && s.example == .skyport && s.paused && s.message == "invalidSurvey")
        #expect(s.timeSteps.generation == generation && s.busyMessage == "busy")
        s.makeSandbox()
        #expect(s.busy)
        try await waitForEdits(s)
        #expect(s.timeSteps.generation != generation && s.completedHours == 0)
        #expect(s.pressed.isEmpty && s.roadID == nil && s.groupIDs.isEmpty)
        #expect(!s.paused && s.speed == 1 && s.tool == .city && s.action == .inspect)
        #expect(s.example == nil && !s.resumedTrial && !s.retainsExampleViews && s.autosaveLeaf == "Auto.fel")
        #expect(!s.dirty && s.progress == s.savedProgress && !s.canUndo && !s.canRedo)
        #expect(try s.city.town.treasury.regime == .sandbox)
    }

    @Test @MainActor func simulationProgressAndConcurrentEditsAreNotLost() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        try s.changeCity(City(land: flatLab(), plan: Plan()))
        s.autosave = 1; s.autosaveMinutes = 1
        #expect(!s.shouldAutosave(at: 61))
        s.city.tick += 1
        #expect(!s.dirty && s.shouldAutosave(at: 61))
        let url = dir.appending(path: "Auto.fel")
        s.save(url, manual: false)
        #expect(s.saving && !s.shouldAutosave(at: 70))
        try await waitForEdits(s)
        #expect(try WorldFile.read(url).tick == 1)
        #expect(!s.shouldAutosave(at: s.autosave + 120))
        s.bookmark()
        s.save(url, manual: true)
        s.clearMarks()
        try await waitForEdits(s)
        #expect(s.dirty && s.message == "savedSnapshot")
        #expect(try WorldFile.read(url).rig.marks.count == 1)
        var continued = false
        s.save(url, manual: true, resume: { continued = true })
        #expect(s.saving && s.busy && !continued)
        try await waitForEdits(s)
        #expect(!s.dirty && continued && s.savedProgress == s.progress)
        s.bookmark()
        continued = false
        s.save(dir.appending(path: "absent/File.fel"), manual: true, resume: { continued = true })
        try await waitForEdits(s)
        #expect(!continued && s.dirty && s.message == "saveError")
        #expect(s.shouldAutosave(at: s.autosave + 61))
        s.autosaveMinutes = 0
        #expect(!s.shouldAutosave(at: s.autosave + 1000))
    }

    @Test @MainActor func selectingABackupDoesNotFollowARotatedSlot() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Valley.fel")
        var city = City(land: flatLab(), plan: Plan())
        for tick in 9...11 { city.tick = UInt64(tick); try WorldFile.write(city, to: url) }
        let listed = try #require(SavedCity.discover([url.path], folder: dir).first?.backups.last)
        let stamp = try #require(listed.stamp)
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        s.presentMenu(.saves)
        let revision = s.revision
        city.tick = 12
        try WorldFile.write(city, to: url)
        #expect(try Archive.scan(Archive.generations(url)[listed.id]).tick == 10)
        s.openCity(url, backup: listed.id, expected: stamp)
        try await waitForEdits(s)
        #expect(s.message == "fileChanged" && s.menuPage == .saves && s.revision == revision)
        let current = try #require(SavedCity.discover([url.path], folder: dir).first?.backups.last)
        s.openCity(url, backup: current.id, expected: current.stamp)
        try await waitForEdits(s)
        #expect(s.city.tick == 10 && s.paused && s.message == "restored")
    }

    @Test @MainActor func savingBeforeOpenCannotOverwriteThePendingCity() async throws {
        let dir = try folder()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let slot = dir.appending(path: "Valley.fel")
        let alias = dir.appending(path: "alias", directoryHint: .isDirectory)
        try fm.createSymbolicLink(at: alias, withDestinationURL: dir)
        let pending = alias.appending(path: "Valley.fel")
        let other = dir.appending(path: "Other.fel")
        #expect(SavedCity.sameSlot(slot, pending))
        #expect(!SavedCity.sameSlot(other, pending))
        var city = City(land: flatLab(), plan: Plan())
        for tick in 1...3 { city.tick = UInt64(tick); try WorldFile.write(city, to: slot) }
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        s.bookmark()
        var resumed = false
        s.save(slot, manual: true, protecting: pending) { resumed = true }
        try await waitForEdits(s)
        #expect(!resumed && s.dirty && s.message == "saveOtherSlot")
        #expect(try Archive.generations(slot).map { try Archive.scan($0).tick } == [3, 2, 1])
        s.save(other, manual: true, protecting: pending) { resumed = true }
        try await waitForEdits(s)
        #expect(resumed && !s.dirty && s.message == "saved")
        #expect(try WorldFile.read(other).rig.marks.count == 1)
    }

    @Test @MainActor func explicitBackupOpensPausedAndFailurePreservesCurrentCity() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Valley.fel")
        var city = try City.playable(sample: false)
        for tick in 9...11 { city.tick = UInt64(tick); try WorldFile.write(city, to: url) }
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.presentMenu(.saves)
        s.openCity(url, backup: 2)
        try await waitForEdits(s)
        #expect(s.city.tick == 9 && s.paused && s.message == "restored" && s.menuPage == nil)
        #expect(try WorldFile.read(url).tick == 11)
        try Data([1]).write(to: Archive.generations(url)[1], options: .atomic)
        let old = s.built.streets.mobility
        s.openCity(url, backup: 1)
        try await waitForEdits(s)
        #expect(s.message == "badFile" && s.city.tick == 9 && s.built.streets.mobility === old)
    }

    @Test @MainActor func openingOverALiveGameDisarmsEditsAndPreservesTheSavedView() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Free flight.fel")
        var city = try City.playable(sample: false)
        city.rig.camera.mode = .free
        city.tick = 22
        try WorldFile.write(city, to: url)
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.tool = .road
        s.mode = .erase
        s.action = .demolish
        s.builder = true
        s.panel = true
        s.hiddenSuggestion = true
        s.overrideCollision = true
        s.armed = true
        s.anchors = [[10, 20]]
        s.capture = dir.appending(path: "Old world.png")
        s.openDocument([dir.appending(path: "Missing.fel")])
        try await waitForEdits(s)
        #expect(s.message == "saveMissing" && s.mode == .erase && s.armed)
        #expect(s.anchors.count == 1 && s.capture != nil)
        s.openDocument([url])
        try await waitForEdits(s)
        try #require(s.message == "opened" && s.city.tick == 22)
        #expect(s.inspecting && !s.panel && !s.builder && s.mode == .straight)
        #expect(!s.armed && !s.overrideCollision && s.anchors.isEmpty && s.capture == nil)
        #expect(!s.hiddenSuggestion && s.cameraMode == .free && s.city.rig.camera == city.rig.camera)
        #expect(s.fileMessage(CocoaError(.fileNoSuchFile), writing: true) == "saveError")
        #expect(s.fileMessage(CocoaError(.fileNoSuchFile), writing: false) == "saveMissing")
    }

    @Test @MainActor func finderOpenUsesTheSameRecoveryAndExclusionRules() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "河湾 · Bay.FEL")
        let s = try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.hasSession = false
        s.presentMenu()
        s.openDocument([url, url])
        #expect(!s.busy && !s.hasSession && s.message == "openOneCity")
        s.openDocument([url.appendingPathExtension("previous")])
        #expect(!s.busy && s.message == "badFile")
        s.openDocument([try #require(URL(string: "https://example.invalid/city.fel"))])
        #expect(!s.busy && s.message == "badFile")
        s.showMaps = true
        s.openDocument([url])
        #expect(!s.busy && s.message == "closeMapEditor")
        s.showMaps = false
        var city = try City.playable(sample: false)
        city.tick = 347
        try WorldFile.write(city, to: url)
        s.openDocument([url])
        #expect(s.busy && s.busyMessage == "cityLoading")
        s.openDocument([dir.appending(path: "Elsewhere.fel")])
        #expect(s.busy && s.message == "waitForIO")
        try await waitForEdits(s)
        #expect(s.hasSession && s.menuPage == nil && s.message == "opened" && s.city.tick == 347)
        city.tick = 349
        try WorldFile.write(city, to: url)
        try Data([0]).write(to: url, options: .atomic)
        s.openDocument([url])
        try await waitForEdits(s)
        #expect(s.paused && s.city.tick == 347 && s.message == "restored")
        #expect(try Data(contentsOf: url) == Data([0]))
    }
}
