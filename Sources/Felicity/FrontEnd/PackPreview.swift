import SwiftUI
import FelicityContracts

/// Keep compact preview data only. In particular, a preview never owns a
/// second city, appends model slots, changes the language or opens the editor.
struct PackPreview: View {
    @ObservedObject var s: Studio
    let item: InstalledPack
    let entry: AssetPack.Entry
    @State private var picture: CGImage?
    @State private var drawing: Drawing?
    @State private var note: String?
    @State private var warnings = [String]()
    @State private var issue: String?

    var body: some View {
        HStack(spacing: 16) {
            if let issue { Text(s.text(issue)).foregroundStyle(.orange) }
            else if let note {
                if let picture {
                    Image(decorative: picture, scale: 2).resizable().scaledToFit()
                        .frame(width: 162, height: 122).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if let drawing { plan(drawing).frame(width: 162, height: 122) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(note).font(.callout).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                        .help(note).textSelection(.enabled)
                    ForEach(warnings, id: \.self) { Text(s.text($0)).font(.callout).foregroundStyle(.orange) }
                    Text(entry.sha256).font(.caption.monospaced()).lineLimit(1)
                        .truncationMode(.middle).opacity(0.66).textSelection(.enabled)
                }
            } else { ProgressView().controlSize(.small) }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.19), in: RoundedRectangle(cornerRadius: 12))
            .task(id: [item.digest, entry.key, s.activeLocale.identifier, s.words.active(s.chinese).id]) {
                await preview()
            }
    }

    private func preview() async {
        picture = nil
        drawing = nil
        note = nil
        warnings = []
        issue = nil
        do {
            let asset = try await s.packLibrary.load(item, key: entry.key, reference: s.words.en)
            try Task.checkCancellation()
            switch asset {
            case .language(let pack):
                note = pack.locale + "  ·  " + pack.id + "\n" + s.text("languageCoverage") +
                    "  \(pack.messages.count) / \(s.words.en.messages.count)"
            case .preset(let kit):
                let data = kit.preset
                if let model = kit.model {
                    let image = try await model.libraryPortrait(s.renderer.materials)
                    try Task.checkCancellation()
                    picture = image
                    warnings = model.warnings
                }
                var headline = data.title(locale: s.activeLocale.identifier) + " · " + s.text("kit" + data.editor.rawValue)
                if let road = kit.section {
                    headline += String(format: " · %d × %.1f m", road.count, road.half * 2)
                }
                note = headline + "\n" + s.words.presetSettings(data, chinese: s.chinese)
            case .model(let model):
                let image = try await model.libraryPortrait(s.renderer.materials)
                try Task.checkCancellation()
                picture = image
                warnings = model.warnings
                let span = model.extent
                note = s.text("modelExtent") + String(format: "  %.2f × %.2f × %.2f m", span.x, span.z, span.y)
                    + "\n" + s.text("modelStats") + "  \(model.levels[0].count / 36) / \(model.meshlets[0].count)"
            case .map(let project):
                let image = try await Task.detached(priority: .utility) {
                    let land = try project.backdrop?.city.land ?? project.survey().ground()
                    return LandscapePreview.make(land, zone: project.manifest.effectiveClimate, side: 320)
                }.value
                try Task.checkCancellation()
                picture = image
                let name = project.manifest.name(s.activeLocale.identifier)
                let terrain = s.text("form_" + project.manifest.form.rawValue)
                note = name == terrain ? name : name + "\n" + terrain
            case .blueprint(let source):
                drawing = source
                let counts = Dictionary(grouping: source.operations, by: \.kind)
                note = source.displayName(s.activeLocale.identifier) + "\n" + Detail.allCases.compactMap { kind in
                    counts[kind].map { s.text(kind.rawValue) + " × \($0.count)" }
                }.joined(separator: "   ")
            }
            #if !FELICITY_PLAYER
            if s.isValidation {s.checkedPreview=item.digest+entry.key}
            #endif
        } catch { if !Task.isCancelled { issue = s.assetMessage(error) } }
    }

    private func plan(_ source: Drawing) -> some View {
        Canvas { context, size in
            let xs = source.operations.map(\.x), zs = source.operations.map(\.z)
            let left = xs.min() ?? 0, top = zs.min() ?? 0
            let dx = (xs.max() ?? 0) - left, dz = (zs.max() ?? 0) - top
            let factor = min((size.width - 24) / max(1, CGFloat(dx)), (size.height - 24) / max(1, CGFloat(dz)))
            for op in source.operations {
                let x = size.width / 2 + CGFloat(op.x - left - dx / 2) * factor
                let y = size.height / 2 + CGFloat(op.z - top - dz / 2) * factor
                let r: CGFloat = op.kind == .tree ? 7 : 4
                let color: Color = switch op.kind {
                case .tree: StudioPalette.meadow
                case .stone: .gray
                case .lamp: StudioPalette.amber
                case .customModel: StudioPalette.sky
                }
                context.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2)), with: .color(color))
            }
        }.background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
    }
}
