import SwiftUI

enum LedgerSeries: String, CaseIterable {
    case people = "deskCitizenCount", net = "deskNet", income = "deskIncome", expense = "deskExpenses"

    func value(_ record: LedgerPoint) -> Int64 {
        switch self {
        case .people: Int64(record.people)
        case .net: record.revenue - record.expenses
        case .income: record.revenue
        case .expense: record.expenses
        }
    }

    var tint: Color {
        switch self {
        case .people: StudioPalette.sky
        case .net: StudioPalette.aqua
        case .income: StudioPalette.meadow
        case .expense: StudioPalette.amber
        }
    }
}

struct LedgerSeriesData {
    let values: [Int64]
    let firstDay: Int
    let low: Int64
    let high: Int64

    init(_ town: borrowing Town, _ series: LedgerSeries, days: Int) {
        values = town.history.suffix(max(0, days)).map(series.value)
        firstDay = max(1, town.day + 2 - values.count)
        low = values.min() ?? 0
        high = values.max() ?? 0
    }

    func index(fraction: CGFloat) -> Int? {
        guard !values.isEmpty, fraction.isFinite else { return nil }
        return Int((min(1, max(0, fraction)) * CGFloat(values.count - 1)).rounded())
    }
}

struct LedgerView: View {
    @ObservedObject var s: Studio
    @ObservedObject var desk: CityDesk
    @State private var series: LedgerSeries = .net
    @State private var days = 30
    @State private var cursor: Int?
    private func t(_ key: String) -> String { s.text(key) }
    private func formatted(_ amount: Int64, _ metric: LedgerSeries) -> String {
        if metric == .people { return amount.formatted(.number.locale(s.activeLocale)) }
        return HUD(s: s).compactMoney(amount)
    }
    private func day(_ d: Int) -> String { t("dayShort") + " \(d)" }

    var body: some View {
        let town = s.city.town
        let live = LedgerPoint(people: town.population, revenue: town.revenue, expenses: town.expenses)
        let data = LedgerSeriesData(town, series, days: days)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(t("deskCurrentDay")).instrument(13, weight: .bold)
                Text(day(town.day + 1)).instrument(12).foregroundStyle(dim)
                Spacer()
                Text(t("cash")).instrument(12).foregroundStyle(dim)
                Text(HUD(s: s).compactMoney(town.balance)).instrument(14)
                Button { desk.open(.page(0), in: s) } label: {
                    Text(t("deskJumpMunicipal")).instrument(12).padding(.horizontal, 10).frame(height: 27)
                }.buttonStyle(TouchPoint())
            }
            HStack(spacing: 10) {
                ForEach(LedgerSeries.allCases, id: \.self) { metric in
                    Button { cursor = nil; series = metric } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(t(metric.rawValue)).instrument(12, weight: .medium).foregroundStyle(dim)
                            Text(formatted(metric.value(live), metric)).instrument(18, weight: .bold)
                                .foregroundStyle(metric == .net && metric.value(live) < 0 ? StudioPalette.coral : metric.tint)
                        }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 59, alignment: .leading)
                            .recess(12, selected: metric == series, color: metric.tint)
                    }.buttonStyle(TouchPoint(radius: 12, quiet: true))
                }
            }
            if data.values.isEmpty {
                VStack(spacing: 11) {
                    Image(systemName: "chart.xyaxis.line").font(.system(size: 31)).foregroundStyle(series.tint)
                    Text(t("deskEmptyLedger")).instrument(16, weight: .bold)
                    Text(t("deskLedgerHint")).font(.system(size: 13)).foregroundStyle(dim)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).recess(15)
            } else {
                plot(data)
            }
            Text(t("deskTrendNote")).font(.system(size: 12)).foregroundStyle(dim)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 22).padding(.vertical, 17)
    }

    private func plot(_ data: LedgerSeriesData) -> some View {
        let i = cursor.flatMap { data.values.indices.contains($0) ? $0 : nil } ?? data.values.count - 1
        let change = data.values.last! - data.values.first!
        return VStack(spacing: 13) {
            HStack(spacing: 10) {
                Text(t(series.rawValue)).instrument(14, weight: .bold)
                Text(day(data.firstDay + i)).instrument(12).foregroundStyle(dim)
                Text(formatted(data.values[i], series)).instrument(14, weight: .bold).foregroundStyle(series.tint)
                Spacer()
                ForEach([7, 30, 90, 365, 720], id: \.self) { period in
                    Button { cursor = nil; days = period } label: {
                        Text("\(period) " + t("deskDays")).instrument(11.5)
                            .padding(.horizontal, 9).frame(height: 26)
                    }.buttonStyle(TouchPoint(on: period == days, hue: series.tint, radius: 8))
                }
            }
            LedgerPlot(data: data, tint: series.tint, cursor: $cursor)
                .accessibilityLabel(t(series.rawValue))
                .accessibilityValue(day(data.firstDay + i) + " " + formatted(data.values[i], series))
            HStack {
                Text(day(data.firstDay))
                Spacer()
                Text(t(data.values.count == 1 ? "deskFirstReading" : "deskHintHover"))
                Spacer()
                if data.values.count > 1 { Text(day(data.firstDay + data.values.count - 1)) }
            }.instrument(11.5, weight: .medium).foregroundStyle(dim)
            Divider()
            HStack(spacing: 15) {
                reading("deskLow", formatted(data.low, series))
                reading("deskHigh", formatted(data.high, series))
                reading("deskBetween", (change > 0 ? "+" : "") + formatted(change, series))
                reading("deskRecorded", "\(data.values.count)")
            }
        }.padding(16).recess(15)
    }

    private func reading(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(t(label)).instrument(11.5, weight: .medium).foregroundStyle(dim)
            Text(value).instrument(13, weight: .bold)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LedgerPlot: View {
    let data: LedgerSeriesData
    let tint: Color
    @Binding var cursor: Int?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            Canvas { context, size in
                guard !data.values.isEmpty else { return }
                let top = Double(data.high), bottom = Double(data.low)
                let gap = max(1, (top - bottom) * 0.09)
                let span = top - bottom + gap * 2
                func y(_ value: Int64) -> CGFloat {
                    CGFloat((top + gap - Double(value)) / span) * size.height
                }
                func point(_ index: Int) -> CGPoint {
                    let fraction = data.values.count == 1 ? 0.5 : CGFloat(index) / CGFloat(data.values.count - 1)
                    return CGPoint(x: 5 + fraction * (size.width - 10), y: y(data.values[index]))
                }
                for row in 0...4 {
                    let height = size.height * CGFloat(row) / 4
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: height))
                    grid.addLine(to: CGPoint(x: size.width, y: height))
                    context.stroke(grid, with: .color(.white.opacity(0.105)), lineWidth: 0.7)
                }
                if bottom < 0 && top > 0 {
                    var zero = Path()
                    zero.move(to: CGPoint(x: 0, y: y(0)))
                    zero.addLine(to: CGPoint(x: size.width, y: y(0)))
                    context.stroke(zero, with: .color(StudioPalette.coral.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                let last = data.values.count - 1
                var line = Path()
                line.move(to: point(0))
                for index in data.values.indices.dropFirst() { line.addLine(to: point(index)) }
                var fill = line
                fill.addLine(to: CGPoint(x: point(last).x, y: size.height))
                fill.addLine(to: CGPoint(x: point(0).x, y: size.height))
                fill.closeSubpath()
                let shade = Gradient(colors: [tint.opacity(0.28), tint.opacity(0.01)])
                context.fill(fill, with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                let current = point(min(last, max(0, cursor ?? last)))
                if cursor != nil {
                    var guide = Path()
                    guide.move(to: CGPoint(x: current.x, y: 0))
                    guide.addLine(to: CGPoint(x: current.x, y: size.height))
                    context.stroke(guide, with: .color(tint.opacity(0.6)), lineWidth: 1)
                }
                let dot = CGRect(x: current.x - 4, y: current.y - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: dot), with: .color(tint))
                context.stroke(Path(ellipseIn: dot), with: .color(StudioPalette.background), lineWidth: 1.6)
            }.contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): cursor = data.index(fraction: (p.x - 5) / max(1, size.width - 10))
                case .ended: cursor = nil
                }
            }
        }
    }
}
