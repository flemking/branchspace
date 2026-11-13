import Charts
import SwiftUI

// Redesign v2 charts. Swift Charts wherever it fits (accessible, audio graphs for free); the treemap and the
// proportion bar are plain layout.

/// One part of a ring, proportion bar or treemap.
struct ChartPart: Identifiable, Equatable {
    let id: String
    let label: String
    let value: Double
    let color: Color
}

// MARK: - Ring

/// The interactive ring: click a slice (or its chip elsewhere) to select it; the selected slice stands out and the
/// others dim. The centre is the caller's.
struct RingChart<Center: View>: View {
    let parts: [ChartPart]
    @Binding var selection: String?
    var thickness: CGFloat = 0.2
    @ViewBuilder var center: () -> Center
    @State private var rawAngle: Double?

    var body: some View {
        ZStack {
            Chart(parts) { part in
                let isSelected = selection == nil || selection == part.id
                SectorMark(
                    angle: .value("Size", max(part.value, 0)),
                    innerRadius: .ratio(1 - thickness - 0.06),
                    outerRadius: .ratio(selection == part.id ? 1 : 0.94),
                    angularInset: 1.2)
                .cornerRadius(3)
                .foregroundStyle(part.color)
                .opacity(isSelected ? 1 : 0.5)
                .accessibilityLabel(part.label)
                .accessibilityValue(branchSpaceFormatBytes(UInt64(max(part.value, 0))))
            }
            .chartLegend(.hidden)
            .chartAngleSelection(value: $rawAngle)
            .onChange(of: rawAngle) { _, angle in
                guard let angle, let id = part(at: angle) else { return }
                withAnimation(BSMotion.snappy) { selection = id }
            }
            center()
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func part(at value: Double) -> String? {
        var running = 0.0
        for part in parts {
            running += max(part.value, 0)
            if value <= running { return part.id }
        }
        return parts.last?.id
    }
}

// MARK: - Proportion bar

/// One bar split into parts. With a selection binding, each part is a button (keyboard + VoiceOver reachable).
struct ProportionBar: View {
    let parts: [ChartPart]
    var height: CGFloat = 6
    var selection: Binding<String?>?

    var body: some View {
        let total = max(parts.reduce(0) { $0 + max($1.value, 0) }, 1)
        GeometryReader { proxy in
            let gaps = CGFloat(max(parts.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(parts) { part in
                    let width = max((proxy.size.width - gaps) * part.value / total, part.value > 0 ? 2 : 0)
                    segment(part, width: width)
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: height / 2, style: .continuous))
        .accessibilityElement(children: selection == nil ? .combine : .contain)
    }

    @ViewBuilder
    private func segment(_ part: ChartPart, width: CGFloat) -> some View {
        let dimmed = selection?.wrappedValue.map { $0 != part.id } ?? false
        let shape = Rectangle().fill(part.color).opacity(dimmed ? 0.4 : 1).frame(width: width)
        if let selection {
            Button {
                withAnimation(BSMotion.snappy) { selection.wrappedValue = selection.wrappedValue == part.id ? nil : part.id }
            } label: { shape }
                .buttonStyle(.plain)
                .accessibilityLabel("\(part.label), \(branchSpaceFormatBytes(UInt64(part.value)))")
                .accessibilityAddTraits(selection.wrappedValue == part.id ? .isSelected : [])
                .help(part.label)
        } else {
            shape.accessibilityLabel("\(part.label), \(branchSpaceFormatBytes(UInt64(part.value)))")
        }
    }
}

// MARK: - Trend chart

struct TrendPoint: Identifiable, Equatable {
    var id: Date { date }
    let date: Date
    let value: Double
}

struct TrendMarker: Identifiable, Equatable {
    var id: Date { date }
    let date: Date
    let value: Double
    let label: String
}

/// Free space, Docker build cache, recovered space: a filled line by day, an optional dashed forecast, dots for
/// events (cleanups) and a dashed warning level. Hovering shows the day's value in `hoverLabel`.
struct TrendChart: View {
    let points: [TrendPoint]
    var forecast: [TrendPoint] = []
    var markers: [TrendMarker] = []
    var threshold: Double?
    var color: Color = BSKindColor.free
    var height: CGFloat = 190
    var format: (Double) -> String = { branchSpaceFormatBytes(UInt64(max($0, 0))) }
    /// Off when the caller labels the span itself ("2 weeks ago … Today").
    var showsDates = true
    @Binding var hoverLabel: String?
    @State private var hovered: Date?

    var body: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Day", point.date, unit: .day), y: .value("Value", point.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", point.date, unit: .day), y: .value("Value", point.value), series: .value("Series", "actual"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(forecast) { point in
                LineMark(x: .value("Day", point.date, unit: .day), y: .value("Value", point.value), series: .value("Series", "forecast"))
                    .foregroundStyle(BSKindColor.warning)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            if let threshold {
                RuleMark(y: .value("Warning level", threshold))
                    .foregroundStyle(BSKindColor.danger.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            ForEach(markers) { marker in
                PointMark(x: .value("Day", marker.date, unit: .day), y: .value("Value", marker.value))
                    .foregroundStyle(BSColor.accent)
                    .symbolSize(90)
                    .accessibilityLabel(marker.label)
            }
            if let hovered {
                RuleMark(x: .value("Day", hovered, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.25))
            }
        }
        .chartXSelection(value: $hovered)
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                AxisValueLabel { if let v = value.as(Double.self) { Text(format(v)).font(BSType.caption) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(BSType.caption)
            }
        }
        .chartXAxis(showsDates ? .automatic : .hidden)
        .frame(height: height)
        .onChange(of: hovered) { _, day in
            guard let day else { hoverLabel = nil; return }
            let match = (points + forecast).min { abs($0.date.timeIntervalSince(day)) < abs($1.date.timeIntervalSince(day)) }
            hoverLabel = match.map { "\($0.date.formatted(.dateTime.month().day())) · \(format($0.value))" }
        }
    }
}

/// A small line with no axes, for the menu bar and summary cards. With a selection, hovering marks the day.
struct Sparkline: View {
    let points: [TrendPoint]
    var color: Color = BSKindColor.free
    var height: CGFloat = 36
    var selection: Binding<Date?>?

    var body: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Day", point.date), y: .value("Value", point.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", point.date), y: .value("Value", point.value))
                    .foregroundStyle(color)
                    .interpolationMethod(.monotone)
            }
            if let day = selection?.wrappedValue {
                RuleMark(x: .value("Day", day)).foregroundStyle(Color.primary.opacity(0.25))
            }
        }
        .chartXSelection(value: selection ?? .constant(nil))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: height)
    }
}

// MARK: - Treemap

/// Squarified treemap layout (Bruls, Huizing, van Wijk). Returns one rect per value, in input order; zero values get
/// an empty rect.
enum TreemapLayout {
    static func rects(for values: [Double], in rect: CGRect) -> [CGRect] {
        var result = Array(repeating: CGRect.zero, count: values.count)
        let total = values.reduce(0) { $0 + max($1, 0) }
        guard total > 0, rect.width > 0, rect.height > 0 else { return result }
        let scale = Double(rect.width * rect.height) / total
        var order = values.indices.filter { values[$0] > 0 }.sorted { values[$0] > values[$1] }
        var remaining = rect
        var row: [Int] = []

        func worst(_ row: [Int], side: Double) -> Double {
            let areas = row.map { values[$0] * scale }
            let sum = areas.reduce(0, +)
            guard sum > 0, let largest = areas.max(), let smallest = areas.min(), smallest > 0 else { return .infinity }
            return max(side * side * largest / (sum * sum), (sum * sum) / (side * side * smallest))
        }

        func place(_ row: [Int]) {
            let areas = row.map { values[$0] * scale }
            let sum = areas.reduce(0, +)
            if remaining.width >= remaining.height {
                let width = sum / Double(remaining.height)
                var y = Double(remaining.minY)
                for (index, item) in row.enumerated() {
                    let height = areas[index] / width
                    result[item] = CGRect(x: Double(remaining.minX), y: y, width: width, height: height)
                    y += height
                }
                remaining = CGRect(x: remaining.minX + width, y: remaining.minY, width: max(0, remaining.width - width), height: remaining.height)
            } else {
                let height = sum / Double(remaining.width)
                var x = Double(remaining.minX)
                for (index, item) in row.enumerated() {
                    let width = areas[index] / height
                    result[item] = CGRect(x: x, y: Double(remaining.minY), width: width, height: height)
                    x += width
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + height, width: remaining.width, height: max(0, remaining.height - height))
            }
        }

        while let next = order.first {
            let side = Double(min(remaining.width, remaining.height))
            if row.isEmpty || worst(row + [next], side: side) <= worst(row, side: side) {
                row.append(next)
                order.removeFirst()
            } else {
                place(row)
                row = []
            }
        }
        if !row.isEmpty { place(row) }
        return result
    }
}

/// Lays out cells sized by value. The cell view decides what a block looks like and whether it's a button.
struct TreemapView<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let value: (Item) -> Double
    var spacing: CGFloat = 4
    @ViewBuilder let cell: (Item, CGSize) -> Cell

    var body: some View {
        GeometryReader { proxy in
            let rects = TreemapLayout.rects(for: items.map(value), in: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let rect = rects[index].insetBy(dx: spacing / 2, dy: spacing / 2)
                    if rect.width > 1, rect.height > 1 {
                        cell(item, rect.size)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
            }
        }
    }
}

// MARK: - Bubble plot

struct BubblePoint: Identifiable, Equatable {
    let id: String
    /// Days since the last change.
    let x: Double
    /// Size in bytes (y) — also drives the bubble area.
    let y: Double
    let color: Color
    let isSelected: Bool
    let label: String
    /// Lines shown in a tooltip while the pointer is over the bubble (first line bold).
    var detail: [String] = []
}

/// Size against last activity on a square-root day axis. Points right of `zoneStart` sit in the shaded zone ("idle
/// 30+ days"). Click a bubble to toggle it; hovering reports the nearest one and shows its `detail`.
struct BubblePlot: View {
    let points: [BubblePoint]
    var zoneStart: Double?
    var zoneLabel: String = ""
    var height: CGFloat = 320
    let onToggle: (String) -> Void
    @Binding var hovered: String?

    var body: some View {
        let maxX = max(points.map(\.x).max() ?? 0, (zoneStart ?? 0) * 1.6, 60)
        let maxY = max(points.map(\.y).max() ?? 1, 1)
        Chart {
            if let zoneStart {
                RectangleMark(xStart: .value("From", zoneStart), xEnd: .value("To", maxX * 1.05))
                    .foregroundStyle(BSColor.accent.opacity(0.08))
                    .annotation(position: .overlay, alignment: .topLeading) {
                        Text(zoneLabel).font(BSType.caption).foregroundStyle(.secondary).padding(6)
                    }
            }
            ForEach(points) { point in
                PointMark(x: .value("Days since last change", point.x), y: .value("Size", point.y))
                    .foregroundStyle(point.color.opacity(point.isSelected ? 0.9 : 0.45))
                    .symbol {
                        // A custom symbol ignores .symbolSize, so the circle needs its own frame (area 60…1660 pt²).
                        let diameter = (60 + 1600 * point.y / maxY).squareRoot()
                        Circle()
                            .fill(point.color.opacity(point.isSelected ? 0.9 : 0.4))
                            .overlay { Circle().strokeBorder(.white, lineWidth: point.isSelected ? 2 : 0) }
                            .frame(width: diameter, height: diameter)
                    }
                    .accessibilityLabel(point.label)
                    .annotation(position: .top, spacing: 8, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        if hovered == point.id, !point.detail.isEmpty { tooltip(point.detail) }
                    }
            }
        }
        .chartXScale(domain: 0...(maxX * 1.05), type: .squareRoot)
        .chartXAxis {
            AxisMarks(values: Self.dayTicks.map(\.days).filter { $0 <= maxX * 1.05 }) { value in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                AxisValueLabel {
                    if let d = value.as(Double.self), let tick = Self.dayTicks.first(where: { $0.days == d }) {
                        Text(tick.label).font(BSType.caption)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                AxisValueLabel { if let v = value.as(Double.self) { Text(branchSpaceFormatBytes(UInt64(max(v, 0)))).font(BSType.caption) } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let location) = phase { hovered = nearest(to: location, proxy: proxy, geometry: geometry) } else { hovered = nil }
                    }
                    .onTapGesture { location in
                        if let id = nearest(to: location, proxy: proxy, geometry: geometry) { onToggle(id) }
                    }
            }
        }
        .frame(height: height)
    }

    private static let dayTicks: [(days: Double, label: String)] = [
        (1, "1 day"), (7, "1 week"), (30, "1 month"), (90, "3 months"), (180, "6 months"), (365, "1 year+")
    ]

    private func tooltip(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(index == 0 ? BSType.meta.weight(.semibold) : BSType.meta)
                    .foregroundStyle(index == 0 ? .primary : .secondary)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12)) }
        .fixedSize()
    }

    private func nearest(to location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> String? {
        guard let frame = proxy.plotFrame.map({ geometry[$0] }) else { return nil }
        let local = CGPoint(x: location.x - frame.minX, y: location.y - frame.minY)
        var best: (String, CGFloat)?
        for point in points {
            guard let px = proxy.position(forX: point.x), let py = proxy.position(forY: point.y) else { continue }
            let distance = hypot(px - local.x, py - local.y)
            if distance < (best?.1 ?? 40) { best = (point.id, distance) }
        }
        return best?.0
    }
}
