import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FelicityContracts

struct AssetLibraryView: View {
    @ObservedObject var s: Studio
    @State private var listing = PackLibrary.Listing()
    @State private var failures = [(file: String, key: String)]()
    @State private var highlight: String?
    @State private var loading = true
    @State private var targeted = false
    @State private var query = ""
    @State private var refresh = 0
    private var library: PackLibrary { s.packLibrary }
    private func t(_ key: String) -> String { s.text(key) }
    private func title(_ item: InstalledPack, _ entry: AssetPack.Entry? = nil) -> String {
        item.title(entry, words: s.words, chinese: s.chinese)
    }
    private var visible: [InstalledPack] {
        listing.items.filter { item in
            query.isEmpty || item.manifest.title.localizedStandardContains(query) ||
                title(item).localizedStandardContains(query) ||
                item.manifest.id.localizedStandardContains(query) ||
                item.manifest.entries.contains {
                    $0.title.localizedStandardContains(query) || title(item, $0).localizedStandardContains(query)
                }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(action: choose) { Label(t("packImport"), systemImage: "plus") }.buttonStyle(.borderedProminent)
                Button(action: reveal) { Image(systemName: "folder") }.accessibilityLabel(t("packFolder")).help(t("packFolder"))
                Button { refresh += 1 } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(t("languageRefresh")).help(t("languageRefresh"))
                if let demo = Bundle.module.url(forResource: "CityKit", withExtension: "felpack", subdirectory: "Resources") {
                    Button { install([demo]) } label: { Label(t("kitInstall"), systemImage:"shippingbox") }
                        .disabled(s.busy || listing.items.contains{$0.manifest.id=="studio.river" && $0.manifest.revision==1})
                }
                Spacer()
                TextField(t("packSearch"), text: $query).textFieldStyle(.roundedBorder).frame(width: 195)
            }.controlSize(.large)
            if !failures.isEmpty || !listing.skipped.isEmpty {
                let notes = failures.map { $0.file.isEmpty ? t($0.key) : $0.file + " · " + t($0.key) }
                    + listing.skipped.map { $0 + " · " + t("packIgnored") }
                ScrollView {
                    Text(notes.joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled).foregroundStyle(.orange).font(.callout)
                }.frame(maxHeight: 60)
            }
            if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if visible.isEmpty {
                ContentUnavailableView(query.isEmpty ? t("packDrop") : t("packNoMatch"),
                    systemImage: query.isEmpty ? "shippingbox" : "magnifyingglass",
                    description: Text(query.isEmpty ? t("packTypes") : query))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if query.isEmpty, let demo = Bundle.module.url(forResource: "Waterfront", withExtension: "felpack",
                                                             subdirectory: "Resources") {
                    Button(t("packSample")) { install([demo]) }.controlSize(.large).frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(visible) { item in block(item) }
                    }
                }
            }
            Text(t("packTrust")).font(.callout).foregroundStyle(.secondary)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .overlay {
            if targeted { RoundedRectangle(cornerRadius: 22).strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard !s.busy, !urls.isEmpty, urls.count <= 32, urls.allSatisfy(\.isFileURL) else { return false }
            install(urls)
            return true
        } isTargeted: { targeted = $0 }
        .task(id: refresh) {
            guard !s.isValidation || library !== PackLibrary.shared else { loading = false; return }
            do {
                let result = try await library.list()
                guard !Task.isCancelled else { return }
                listing = result
            } catch {
                guard !Task.isCancelled else { return }
                failures = [("", "packFolderError")]
            }
            loading = false
        }
    }

    private func block(_ item: InstalledPack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title(item)).font(.headline).lineLimit(1).help(item.manifest.title)
                Text("v\(item.manifest.revision)").font(.caption).foregroundStyle(accent)
                Spacer()
                Button { export(item) } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel(t("packExport")).help(t("packExport"))
                Button { remove(item) } label: { Image(systemName: "trash") }
                    .accessibilityLabel(t("packRemove")).help(t("packRemove"))
            }
            Text(item.manifest.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            ForEach(item.manifest.entries, id: \.key) { entry in
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: entry.kind.icon).frame(width: 22).foregroundStyle(accent)
                    Text(title(item, entry)).lineLimit(1).truncationMode(.middle).help(entry.title)
                    Text(t("pack" + entry.kind.rawValue)).font(.caption).opacity(0.75)
                    Spacer()
                    Text(Int64(entry.bytes), format: .byteCount(style: .file)).font(.caption).foregroundStyle(.secondary)
                    Button {
                        let id = item.digest + entry.key
                        s.previewAssetID = s.previewAssetID == id ? nil : id
                    } label: { Image(systemName: s.previewAssetID == item.digest + entry.key ? "eye.slash" : "eye") }
                        .help(t("packPreview")).accessibilityLabel(t("packPreview"))
                    Button(t(entry.kind.action(hasCity: s.hasSession))) { activate(item, entry) }
                        .disabled(s.saving)
                }.help(entry.key + " · SHA-256 " + entry.sha256)
                if s.previewAssetID == item.digest + entry.key {
                    PackPreview(s: s, item: item, entry: entry).id(refresh)
                }
            }
        }.padding(16).recess(16, selected: highlight == item.id)
    }

    private func choose() {
        let picker = NSOpenPanel()
        picker.message = t("packTrust")
        picker.allowsMultipleSelection = true
        picker.allowedContentTypes = ["felpack", "felpreset", "felbp", "felmap", "json", "png", "tiff", "gltf", "glb",
            "usd", "usda", "usdc", "usdz"].compactMap { UTType(filenameExtension: $0) }
        if picker.runModal() == .OK { install(picker.urls) }
    }

    private func reveal() {
        do {
            try FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(library.folder)
        } catch { s.toast("saveError") }
    }

    private func install(_ urls: [URL]) {
        guard !s.busy, urls.count <= 32 else { s.toast("capacity"); return }
        s.busyMessage = "assetLoading"
        s.busy = true
        failures = []
        query = ""
        Task {
            defer { s.busy = false; refresh += 1 }
            var repaired = false
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let item = try await library.install(url, reference: s.words.en)
                    highlight = item.id
                    repaired = repaired || item.recoveryCopy != nil
                } catch { failures.append((url.lastPathComponent, s.assetMessage(error))) }
            }
            if repaired { s.toast("packRepaired") }
            else if failures.isEmpty { s.toast("packInstalled") }
        }
    }

    private func activate(_ item: InstalledPack, _ entry: AssetPack.Entry) {
        guard !s.busy, !s.saving else { return }
        let library = self.library, reference = s.words.en
        s.loadContent("assetLoading") {
            try await library.load(item, key: entry.key, reference: reference)
        } apply: { asset in
            try s.useAsset(asset, entry: entry)
        } failed: { error in
            s.toast(s.assetMessage(error))
        }
    }

    private func export(_ item: InstalledPack) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.id
        panel.allowedContentTypes = [UTType(filenameExtension: "felpack") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        s.busy = true
        Task {
            defer { s.busy = false }
            do { try await library.export(item, to: url); s.toast("packExported") }
            catch { s.toast(s.local(error, "saveError")) }
        }
    }

    private func remove(_ item: InstalledPack) {
        let alert = NSAlert()
        alert.messageText = t("packRemove")
        alert.informativeText = title(item) + "\n" + t("packKeep")
        alert.addButton(withTitle: t("cancel"))
        alert.addButton(withTitle: t("packRemove"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        s.busy = true
        Task {
            defer { s.busy = false; refresh += 1 }
            do {
                try await library.remove(item)
                if s.previewAssetID?.hasPrefix(item.digest) == true { s.previewAssetID = nil }
            }
            catch { s.toast(s.local(error, "saveError")) }
        }
    }
}

private extension AssetPack.Kind {
    var icon: String {
        switch self {
        case .blueprint: "square.3.layers.3d"
        case .model: "cube"
        case .map: "mountain.2"
        case .language: "globe"
        case .preset: "slider.horizontal.3"
        }
    }
    func action(hasCity: Bool) -> String {
        switch self {
        case .language: "packActivate"
        case .map: "menuNew"
        case .model, .blueprint, .preset: hasCity ? "packUse" : "packUseNewCity"
        }
    }
}

extension Studio {
    /// A survey pin otherwise consumes the first click instead of placing
    /// the selected asset. Don't inherit a previous tool's raised pivot.
    private func startWorkshopPlacement() {
        leaveMenu()
        dismissInformation()
        showDistrict = false
        changeTool(.workshop)
        rise = 0
        rotation = 0
        detailing.layout = .detailSingle
        detailing.mirror = false
    }

    func assetMessage(_ error: Error) -> String {
        let key = local(error, "assetInvalid")
        return key == "badFile" ? "assetInvalid" : key
    }

    func useAsset(_ asset: PackAsset, entry: AssetPack.Entry) throws {
        switch asset {
        case .language(let pack):
            words.overlay = pack
            toast("languageLoaded")
            version += 1
            menuChange?()
            return
        case .map(let project):
            browseMaps(project)
            return
        case .preset(let kit):
            try useKit(kit)
        case .blueprint(let drawing):
            startWorkshopPlacement()
            blueprint = drawing
            chooseDetailTool(.prefab)
        case .model(let mesh):
            let title = entry.title
            let safe = !title.contains("/") && title != "." && title != ".."
            try installModel(name: safe ? title : entry.key, data: mesh.levels[0])
            startWorkshopPlacement()
        }
        toast("assetLoaded")
    }
}
