import AppKit
import SwiftUI

/// The HUD, menu, application icon and project page share one vector master.
struct CivicMark: View {
    @SwiftUI.Environment(\.colorSchemeContrast) private var contrast
    static let artwork: NSImage? = {
        guard let url = Bundle.module.url(forResource: "FeliCity", withExtension: "svg", subdirectory: "Resources"),
              let master = NSImage(contentsOf: url) else { return nil }
        // The largest menu mark is 62 pt. Cache one oversampled rendering of
        // the layered SVG so HUD updates never redraw the glass and foliage.
        var bounds = NSRect(x: 0, y: 0, width: 128, height: 128)
        guard let image = master.cgImage(forProposedRect: &bounds, context: nil, hints: nil) else { return master }
        return NSImage(cgImage: image, size: bounds.size)
    }()

    var body: some View {
        if BuildOrigin.current.branded, let artwork = Self.artwork {
            Image(nsImage: artwork).renderingMode(.original).resizable().interpolation(.high).scaledToFit()
                .overlay {
                    if contrast == .increased {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: proxy.size.width * 0.24, style: .continuous)
                                .strokeBorder(.white, lineWidth: 1)
                        }
                    }
                }
                .accessibilityHidden(true)
        } else {
            Image(systemName: "building.2.crop.circle").resizable().scaledToFit().foregroundStyle(.white)
                .accessibilityHidden(true)
        }
    }
}
