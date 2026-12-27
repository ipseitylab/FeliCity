import SwiftUI
import FelicityContracts

/// The map is purely presentational. Pointer placement stays in MapStudio,
/// using exactly the same frame that is visible during a drag.
struct SurveyMap: View {
    let s: Studio
    let terrain: CGImage
    let detail: CGImage?
    let frame: SurveyFrame
    let roads: SurveyRoutes?
    let spec: MapManifest
    let point: V2
    let warning: Bool
    let side: CGFloat
    var bundled = false
    var miniature = false

    private var local: Bool { frame != .region }
    private var pin: CGPoint { frame.project(point, side: side) }
    private static let asphalt = swatch(0x453932)
    private static let highway = swatch(0xFFBF42)
    private static let rail = swatch(0x503F69)

    private var image: some View {
        let full = side * CGFloat(SurveyFrame.region.span / frame.span)
        let top = frame.project(SurveyFrame.region.corner, side: side)
        return ZStack(alignment: .topLeading) {
            if local, let detail, roads?.frame == frame {
                Image(decorative: detail, scale: 1).resizable().frame(width: side, height: side)
            } else {
                Image(decorative: terrain, scale: 1).resizable().frame(width: full, height: full)
                    .offset(x: top.x, y: top.y)
            }
        }.frame(width: side, height: side, alignment: .topLeading).clipped()
    }

    /// Label a few useful landmarks on the seven bundled surveys. Coordinates
    /// are fractions of the full sheet, independent of the window and pin.
    private struct Landmark {
        let x, y: CGFloat
        let key: String
        let water: Bool
        init(_ x: CGFloat, _ y: CGFloat, _ key: String, water: Bool = false) {
            self.x = x; self.y = y; self.key = key; self.water = water
        }
    }
    private var landmarks: [Landmark] {
        guard !local && bundled else { return [] }
        switch spec.form {
        case .valley:
            return [.init(0.35, 0.38, "plain"), .init(0.235, 0.65, "lake", water: true),
                    .init(0.74, 0.55, "mountains"), .init(0.735, 0.86, "estuary")]
        case .estuary:
            return [.init(0.38, 0.24, "plain"), .init(0.84, 0.48, "hills"),
                    .init(0.55, 0.72, "delta"), .init(0.65, 0.935, "coast", water: true)]
        case .mesa:
            return [.init(0.34, 0.23, "mesa"), .init(0.72, 0.37, "drylands"),
                    .init(0.52, 0.74, "lake", water: true)]
        case .strait:
            return [.init(0.30, 0.465, "strait", water: true), .init(0.72, 0.575, "strait", water: true),
                    .init(0.59, 0.17, "hills"), .init(0.33, 0.59, "plain")]
        case .fjord:
            return [.init(0.60, 0.29, "bay", water: true), .init(0.24, 0.64, "tundra"),
                    .init(0.73, 0.74, "mountains"), .init(0.51, 0.83, "fjord", water: true)]
        case .lagoon:
            return [.init(0.54, 0.49, "lagoon", water: true), .init(0.52, 0.17, "reef", water: true),
                    .init(0.75, 0.53, "channel"), .init(0.44, 0.82, "sea", water: true)]
        case .caldera:
            return [.init(0.465, 0.51, "lake", water: true), .init(0.36, 0.33, "rim"),
                    .init(0.48, 0.71, "pass"), .init(0.76, 0.59, "plain")]
        default: return []
        }
    }

    private var placeNames: some View {
        ForEach(Array(landmarks.enumerated()), id: \.offset) { _, item in
            let p = CGPoint(x: item.x * side, y: item.y * side)
            if abs(p.x - pin.x) > 88 || abs(p.y - pin.y) > 55 {
                Text(s.text("landmark" + item.key))
                    .font(.system(size: side >= 600 ? 13 : 11, weight: .semibold, design: .rounded))
                    .tracking(0.7).fixedSize().foregroundStyle(item.water ? .white : ink)
                    .shadow(color: item.water ? .black : .white, radius: 2)
                    .shadow(color: item.water ? .black.opacity(0.7) : .white.opacity(0.9), radius: 3)
                    .position(p)
            }
        }
    }

    private var transport: some View {
        Canvas { context, _ in
            let weight: CGFloat = miniature ? 0.54 : 1
            func path(_ lines: [[V2]]) -> Path {
                var path = Path()
                for line in lines {
                    path.addLines(line.map { frame.project($0, side: side) })
                }
                return path
            }
            func stroke(_ path: Path, _ color: Color, _ width: CGFloat, _ dash: [CGFloat] = []) {
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * weight, lineCap: .round,
                                                                            lineJoin: .round, dash: dash))
            }
            let lines = roads?.lines ?? [:]
            let street = path((lines[.street] ?? []) + (lines[.avenue] ?? []))
            stroke(street, ink.opacity(0.48), local ? 4 : 1.6)
            stroke(street, .white, local ? 2.6 : 0.8)
            if let rail = lines[.rail] {
                let tracks = path(rail)
                stroke(tracks, Self.rail, local ? 4 : 3)
                stroke(tracks, .white, local ? 1.9 : 1.3, [3, 6])
            }
            let ramps = path(lines[.slip] ?? [])
            let motorway = path(lines[.freeway] ?? [])
            stroke(motorway, Self.asphalt, local ? 7.5 : 4.8)
            stroke(ramps, Self.asphalt, local ? 4.8 : 1.8)
            stroke(ramps, Self.highway, local ? 3 : 1)
            stroke(motorway, Self.highway, local ? 5.3 : 2.9)
            if local { stroke(motorway, .white.opacity(0.78), 0.9) }
            for link in spec.routes {
                let track = path([link.points])
                switch link.mode {
                case .seaLane:
                    stroke(track, ink.opacity(0.35), 3, [6, 6])
                    stroke(track, .white, 1.7, [6, 6])
                case .airCorridor, .powerTie, .pipeTie:
                    stroke(track, ink.opacity(0.45), 1.6, [1, 4])
                    guard !miniature else { continue }
                    let icon = link.mode == .airCorridor ? "airplane" : (link.mode == .powerTie ? "bolt.fill" : "drop.fill")
                    let a = link.points[0], b = link.points[1]
                    let mark = frame.project(a + (b - a) * 0.18, side: side)
                    let badge = Path(ellipseIn: CGRect(x: mark.x - 10, y: mark.y - 10, width: 20, height: 20))
                    context.fill(badge, with: .color(ink.opacity(0.82)))
                    context.draw(Text(Image(systemName: icon)).font(.system(size: 11)).foregroundColor(.white), at: mark)
                default: break
                }
            }
        }
    }

    // Move the label off the feeder road. At regional scale put it on
    // the side facing away from the interchange, which is only a few px away.
    private var labelPosition: CGPoint {
        var offset = CGPoint(x: 0, y: -30)
        if let hub = roads?.hub {
            let toward = unit(hub - point)
            let dir = local ? perp(toward) : -toward
            if abs(dir.x) > 0.49 {
                offset = CGPoint(x: dir.x < 0 ? -63 : 63, y: CGFloat(dir.y) * 33)
            } else {
                offset.y = dir.y < 0 ? -30 : 30
            }
        }
        if pin.x + offset.x < 55 || pin.x + offset.x > side - 55 { offset.x *= -1 }
        if pin.y + offset.y < 20 || pin.y + offset.y > side - 20 { offset.y *= -1 }
        return CGPoint(x: clamp(pin.x + offset.x, 55, side - 55), y: clamp(pin.y + offset.y, 20, side - 20))
    }

    private var startMarker: some View {
        let color = warning ? StudioPalette.coral : accent
        let label = s.text(warning ? "mapCheckStart" : (spec.layout.blocks > 0 ? "mapCentre" : "mapOrigin"))
        return ZStack(alignment: .topLeading) {
            if !miniature {
                Path { path in path.move(to: pin); path.addLine(to: labelPosition) }
                    .stroke(ink, lineWidth: 2)
            }
            Circle().fill(ink).strokeBorder(.white, lineWidth: 2)
                .frame(width: 18, height: 18).overlay { Circle().fill(color).padding(4) }
                .scaleEffect(miniature ? 0.7 : 1).position(pin)
            if !miniature {
                Label(label, systemImage: warning ? "exclamationmark.triangle.fill" : "mappin")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(color)
                    .padding(.horizontal, 11).frame(height: 27)
                    .background(ink, in: Capsule()).overlay { Capsule().strokeBorder(.white.opacity(0.52), lineWidth: 1) }
                    .fixedSize().position(labelPosition)
            }
        }.shadow(color: .black.opacity(0.36), radius: 3, y: 1)
    }

    private var ruler: some View {
        let metres = frame.span < 4000 ? 500 : frame.span < 10000 ? 1000 : frame.span < 20000 ? 2000 : 5000
        let length = side * CGFloat(metres) / CGFloat(frame.span)
        return VStack(spacing: 2) {
            Text(verbatim: metres < 1000 ? "\(metres) m" : "\(metres / 1000) km").instrument(10)
            HStack(alignment: .bottom, spacing: 0) {
                Rectangle().frame(width: 1.5, height: 5)
                Rectangle().frame(height: 1.5)
                Rectangle().frame(width: 1.5, height: 5)
            }.frame(width: length)
        }.foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 6)
            .background(ink.opacity(0.76), in: RoundedRectangle(cornerRadius: 8))
    }

    var body: some View {
        ZStack {
            image
            transport
            placeNames
            if !miniature {
                VStack {
                    HStack {
                        Spacer()
                        VStack(spacing: 2) {
                            Text(verbatim: "N").instrument(10, weight: .bold)
                            Image(systemName: "location.north.fill").font(.system(size: 13))
                        }.foregroundStyle(.white).frame(width: 32, height: 42).background(ink.opacity(0.76), in: Capsule())
                    }
                    Spacer()
                    HStack { ruler; Spacer() }
                }.padding(14)
            }
            startMarker
        }.frame(width: side, height: side).allowsHitTesting(false)
    }

    @ViewBuilder static func legend(_ s: Studio, roads: SurveyRoutes?, spec: MapManifest) -> some View {
        HStack(spacing: 15) {
            if roads?.lines[.freeway] != nil {
                HStack(spacing: 5) {
                    Capsule().fill(highway).frame(width: 19, height: 4)
                    Text(s.text("freeway"))
                }
            }
            if roads?.lines[.street] != nil || roads?.lines[.avenue] != nil {
                HStack(spacing: 5) {
                    Capsule().fill(.white).frame(width: 19, height: 2)
                    Text(s.text("street"))
                }
            }
            if roads?.lines[.rail] != nil {
                HStack(spacing: 5) {
                    HStack(spacing: 3) { ForEach(0..<3) { _ in Rectangle().fill(.white).frame(width: 3, height: 2) } }
                        .padding(2).background(Self.rail)
                    Text(s.text("rail"))
                }
            }
            if spec.routes.contains(where: { $0.mode == .seaLane }) {
                HStack(spacing: 5) {
                    HStack(spacing: 3) { ForEach(0..<2) { _ in Rectangle().fill(.white).frame(width: 7, height: 1.5) } }
                        .padding(3).background(swatch(0x248ECA))
                    Text(s.text("seaLane"))
                }
            }
        }.font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
    }
}
