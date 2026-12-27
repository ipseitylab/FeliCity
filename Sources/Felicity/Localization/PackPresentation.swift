import Foundation
import FelicityContracts

extension InstalledPack {
    private struct SampleNames: Sendable {
        var packs = [String: [String: String]]()
        var models = [String: (data: Data, key: String)]()
    }

    /// Use curated labels only for the actual bundled samples. A creator
    /// choosing the same package ID retains their own title and entry names.
    private static let samples: SampleNames = {
        let labels = [
            "Waterfront": ["": "sampleWaterfrontTitle", "beacon": "sampleBeacon",
                           "courtyard": "sampleCourtyard", "town": "sampleValley", "zh": "sampleCommunity"],
            "CityKit": ["": "sampleCityKitTitle", "facade": "sampleLantern"]
        ]
        var result = SampleNames()
        for (name, titles) in labels {
            guard let url = Bundle.module.url(forResource: name, withExtension: "felpack", subdirectory: "Resources"),
                  let pack = try? AssetPack(validating: FileSnapshot.read(url, limit: AssetPack.limit)) else { continue }
            result.packs[pack.contentDigest] = titles
            for entry in pack.manifest.entries where entry.kind == .model {
                guard let key = titles[entry.key],
                      let model = try? CommunityModel.unpack(pack.payload(for: entry.key)),
                      let mesh = model.levels.first else { continue }
                result.models[entry.title] = (mesh, key)
                // A building preset embeds its facade under the preset ID.
                for item in pack.manifest.entries where item.kind == .preset {
                    guard let preset = try? EditorPreset.load(pack.payload(for: item.key)),
                          preset.modelKey == entry.key else { continue }
                    result.models[preset.id] = (mesh, key)
                }
            }
        }
        return result
    }()

    static func sampleLabels(for digest: String) -> [String: String]? { samples.packs[digest] }

    static func modelLabel(name: String, mesh: Data) -> String? {
        guard let sample = samples.models[name], sample.data == mesh else { return nil }
        return sample.key
    }

    func title(_ entry: AssetPack.Entry? = nil, words: Words, chinese: Bool) -> String {
        if let key = sampleLabels?[entry?.key ?? ""] {
            return words.text(key, chinese)
        }
        if let entry, let names = presetNames[entry.key] {
            let locale = words.active(chinese).locale
            if locale.hasPrefix("zh") { return names.chinese }
            if locale.hasPrefix("en") { return names.english }
        }
        return entry?.title ?? manifest.title
    }
}

extension Studio {
    /// Keep the name in the file stable across language changes, undo and
    /// re-export. A custom mesh with the same name keeps the artist's title.
    func embeddedModelTitle(_ index: Int) -> String {
        guard city.decor.names.indices.contains(index), city.art.indices.contains(index) else {
            return text("customModel")
        }
        let name = city.decor.names[index]
        guard let key = InstalledPack.modelLabel(name: name, mesh: city.art[index]) else { return name }
        return text(key)
    }
}

extension Words {
    /// Preset settings share identifiers with unrelated tools. For example,
    /// "walk" can name a pavement or a first-person camera.
    func presetValue(editor: EditorPreset.Surface, field: String, value: String, chinese: Bool) -> String {
        if let on = Bool(value) { return text(on ? "kitOn" : "kitOff", chinese) }
        if let number = Int(value) {
            switch field {
            case "paint": return String(format: "#%06X", number)
            case "pitch", "yaw", "fov", "bearing": return "\(number)°"
            case "radius", "diameter", "elevation", "range", "rise": return "\(number) m"
            case "flagFall", "perKm": return String(format: "%.2f", Double(number) / 100)
            default: return value
            }
        }
        let key: String
        switch field {
        case "layer":
            guard let layer = ServiceLayer.allCases.first(where: { String(describing: $0) == value }) else { return value }
            key = layer.stage?.title ?? layer.title
        case "vehicle": key = "vehicle_" + value
        case "mode" where editor == .transit: key = "lineType" + value
        case "mode" where editor == .camera && value == "walk": key = "keyFirstPerson"
        case "finish": key = "presetFinish" + value
        case "edition": key = "presetEdition" + value
        default: key = value
        }
        return text(key, chinese)
    }

    func presetSettings(_ preset: EditorPreset, chinese: Bool) -> String {
        preset.settings.keys.sorted().compactMap { key in
            guard let raw = preset.settings[key] else { return nil }
            let label = preset.editor == .transit && key == "level" ? "presetRailLevel" : "presetField" + key
            let value = presetValue(editor: preset.editor, field: key, value: raw, chinese: chinese)
            return text(label, chinese) + "  " + value
        }.joined(separator: "   ·   ")
    }
}
