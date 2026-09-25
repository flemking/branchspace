import AppKit
import Charts
import SwiftUI
import BranchSpaceModels

// MARK: - Status badge

/// A project state or safety callout: symbol plus word, always on one line. Color is never the only signal.
struct StatusBadge: View {
    enum Style {
        /// A tinted capsule, for headers and the inspector.
        case capsule
        /// Tinted symbol and label with no fill, for dense table cells.
        case inline
    }

    let title: String
    let tint: Color
    let systemImage: String
    let detail: String?
    var style: Style = .capsule

    @Environment(\.colorSchemeContrast) private var contrast

    init(state: ProjectState, style: Style = .capsule) {
        title = state.displayName
        tint = state.badge.tint
        systemImage = state.badge.systemImage
        detail = nil
        self.style = style
    }

    init(safety badge: SafetyBadge, style: Style = .capsule) {
        title = badge.title
        tint = badge.tint
        systemImage = badge.systemImage
        detail = badge.detail
        self.style = style
    }

    var body: some View {
        label
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(detail ?? title)
            .help(detail ?? title)
    }

    @ViewBuilder
    private var label: some View {
        switch style {
        case .inline:
            Label {
                Text(title).foregroundStyle(.primary)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(tint)
            }
            .labelStyle(BadgeLabelStyle())
        case .capsule:
            Label(title, systemImage: systemImage)
                .labelStyle(BadgeLabelStyle())
                .font(.subheadline.weight(.medium))
                .foregroundStyle(tint)
                .padding(.horizontal, BSSpacing.s)
                .padding(.vertical, BSSpacing.xxs + 1)
                .background(tint.opacity(0.14), in: Capsule())
                .overlay {
                    if contrast == .increased { Capsule().strokeBorder(tint, lineWidth: 1) }
                }
        }
    }
}

private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: BSSpacing.xs) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - Sizes

/// A byte count in tabular digits that rolls when it changes (inside an animation transaction).
struct SizeLabel: View {
    enum Role {
        case total
        /// Accent-colored when non-zero; an em dash when there is nothing to reclaim.
        case reclaimable
    }

    let bytes: UInt64
    var role: Role = .total

    var body: some View {
        Text(bytes == 0 && role == .reclaimable ? "—" : branchSpaceFormatBytes(bytes))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(bytes)))
            .foregroundStyle(role == .reclaimable && bytes > 0 ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.primary))
            .accessibilityLabel(bytes == 0 && role == .reclaimable ? "Nothing to reclaim" : branchSpaceFormatBytes(bytes))
    }
}

// MARK: - Storage bar

/// One run of the storage bar.
struct StorageSegment: Identifiable, Equatable {
    let id: String
    let label: String
    let bytes: UInt64
    let color: Color
    /// Whether the legend entry acts (through `StorageBar.onSelect`).
    var isSelectable = true
}

/// A DaisyDisk-style segmented bar with a legend. Legend entries can act (deep links), via `onSelect`.
struct StorageBar: View {
    let segments: [StorageSegment]
    var height: CGFloat = 10
    var showsLegend = true
    var onSelect: ((StorageSegment) -> Void)?

    private var total: UInt64 { segments.reduce(0) { $0 + $1.bytes } }
    private var visible: [StorageSegment] { segments.filter { $0.bytes > 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.m) {
            GeometryReader { proxy in
                let gap: CGFloat = visible.count > 1 ? 2 : 0
                let available = max(0, proxy.size.width - gap * CGFloat(max(visible.count - 1, 0)))
                HStack(spacing: gap) {
                    if total == 0 {
                        Capsule().fill(.fill.tertiary)
                    } else {
                        ForEach(visible) { segment in
                            Rectangle()
                                .fill(segment.color)
                                .frame(width: max(2, available * CGFloat(Double(segment.bytes) / Double(total))))
                        }
                    }
                }
                .overlay {
                    // A glass sheen: light on the upper half of the pill.
                    LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), .clear], startPoint: .top, endPoint: .bottom)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                }
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1.5)
            }
            .frame(height: height)
            .accessibilityElement()
            .accessibilityLabel("Storage")
            .accessibilityValue(visible.map { "\($0.label) \(branchSpaceFormatBytes($0.bytes))" }.joined(separator: ", "))

            if showsLegend {
                legend
            }
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: BSSpacing.l) { legendItems }
            VStack(alignment: .leading, spacing: BSSpacing.xs) { legendItems }
        }
    }

    @ViewBuilder
    private var legendItems: some View {
        ForEach(visible) { segment in
            let item = HStack(spacing: BSSpacing.xs + 2) {
                Circle().fill(segment.color).frame(width: 8, height: 8)
                Text(segment.label).foregroundStyle(.secondary)
                SizeLabel(bytes: segment.bytes).foregroundStyle(.primary)
            }
            .font(.subheadline)
            .fixedSize()

            if let onSelect, segment.isSelectable {
                Button { onSelect(segment) } label: { item.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help("Show \(segment.label.lowercased()) worktrees")
            } else {
                item
            }
        }
    }
}

// MARK: - Donut

/// One slice of the storage donut.
struct DonutSlice: Identifiable, Equatable {
    let id: String
    let label: String
    let bytes: UInt64
    let color: Color
}

/// The Overview's storage ring: measured storage split into what can be recovered and what is kept. While a scan is
/// still discovering, an indeterminate arc sweeps the track instead.
struct StorageDonut<Center: View>: View {
    let slices: [DonutSlice]
    var isIndeterminate = false
    var lineWidthRatio: CGFloat = 0.14
    @ViewBuilder var center: () -> Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var total: UInt64 { slices.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let lineWidth = side * lineWidthRatio
            ZStack {
                Circle()
                    .stroke(.fill.tertiary, lineWidth: lineWidth)
                    .padding(lineWidth / 2)

                if total > 0 {
                    Chart(slices) { slice in
                        SectorMark(
                            angle: .value("Bytes", Double(slice.bytes)),
                            innerRadius: .ratio(1 - lineWidthRatio * 2),
                            angularInset: slices.filter { $0.bytes > 0 }.count > 1 ? 1.2 : 0
                        )
                        .cornerRadius(lineWidth / 4)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [slice.color, slice.color.opacity(0.72)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    .chartLegend(.hidden)
                    .opacity(isIndeterminate ? 0.35 : 1)
                    // Depth: the ring sits slightly above the surface.
                    .shadow(color: BSColor.accent.opacity(0.28), radius: lineWidth * 0.8, y: lineWidth * 0.4)
                }

                if isIndeterminate {
                    IndeterminateArc(lineWidth: lineWidth, animated: !reduceMotion)
                        .padding(lineWidth / 2)
                }

                center()
                    .frame(width: side * (1 - lineWidthRatio * 2) * 0.82)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .combine)
        .accessibilityChartDescriptor(DonutDescriptor(slices: slices))
    }
}

private struct IndeterminateArc: View {
    let lineWidth: CGFloat
    let animated: Bool

    var body: some View {
        if animated {
            TimelineView(.animation) { timeline in
                arc(rotation: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360)
            }
        } else {
            arc(rotation: -90)
        }
    }

    private func arc(rotation: Double) -> some View {
        Circle()
            .trim(from: 0, to: 0.22)
            .stroke(BSColor.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(rotation))
    }
}

private struct DonutDescriptor: AXChartDescriptorRepresentable {
    let slices: [DonutSlice]

    func makeChartDescriptor() -> AXChartDescriptor {
        let axis = AXCategoricalDataAxisDescriptor(title: "Storage", categoryOrder: slices.map(\.label))
        let values = AXNumericDataAxisDescriptor(
            title: "Size",
            range: 0...Double(max(slices.map(\.bytes).max() ?? 1, 1)),
            gridlinePositions: []
        ) { branchSpaceFormatBytes(UInt64($0)) }
        let series = AXDataSeriesDescriptor(
            name: "Storage",
            isContinuous: false,
            dataPoints: slices.map { AXDataPoint(x: $0.label, y: Double($0.bytes)) }
        )
        return AXChartDescriptor(title: "Storage breakdown", summary: nil, xAxis: axis, yAxis: values, additionalAxes: [], series: [series])
    }
}

// MARK: - Scan progress ring

/// The small ring in the toolbar scan control: determinate while measuring, sweeping while the total is unknown.
struct ScanProgressRing: View {
    let fraction: Double?
    var size: CGFloat = 16
    var lineWidth: CGFloat = 2.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.fill.secondary, lineWidth: lineWidth)
            if let fraction {
                Circle()
                    .trim(from: 0, to: max(0.02, fraction))
                    .stroke(BSColor.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .bsAnimation(BSMotion.smooth, value: fraction)
            } else {
                IndeterminateArc(lineWidth: lineWidth, animated: !reduceMotion)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Scan progress")
        .accessibilityValue(fraction.map { "\(Int($0 * 100)) percent" } ?? "In progress")
    }
}

// MARK: - Metrics

/// A figure with its label, laid out in a `MetricStrip`. No card: strips separate tiles with hairlines.
struct MetricTile: View {
    let label: String
    let value: String
    var numericValue: Double?
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .bsRounded()
                .monospacedDigit()
                .contentTransition(.numericText(value: numericValue ?? 0))
            if let footnote {
                Text(footnote)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Tiles side by side, each on its own glass card that tilts toward the pointer.
struct MetricStrip<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GlassEffectContainer(spacing: BSSpacing.m) {
            HStack(alignment: .top, spacing: BSSpacing.m) {
                Group(subviews: content()) { subviews in
                    ForEach(subviews) { subview in
                        subview
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .bsGlassPanel(cornerRadius: BSRadius.surface + 2, padding: BSSpacing.l)
                            .bsTilt(maxAngle: 4, cornerRadius: BSRadius.surface + 2)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Section header

/// A plain section title with an optional trailing accessory. No eyebrows, no icons.
struct SectionHeader<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: BSSpacing.m) {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(title).font(.headline).bsRounded()
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: BSSpacing.m)
            accessory()
        }
    }
}

extension SectionHeader where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

// MARK: - Empty and loading states

/// `ContentUnavailableView` with an optional action, the one empty-state shape in the app.
struct BSEmptyState: View {
    let title: String
    let systemImage: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let detail { Text(detail) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
    }
}

/// Placeholder rows shaped like real ones, shown until the first rows of a scan arrive. The toolbar ring carries the
/// progress; these only hold the layout still.
struct PlaceholderRows: View {
    var count = 5

    var body: some View {
        VStack(spacing: BSSpacing.m) {
            ForEach(0..<count, id: \.self) { index in
                HStack(spacing: BSSpacing.m) {
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text(index.isMultiple(of: 2) ? "feature/placeholder-branch" : "main")
                        Text("repository-name").font(.subheadline)
                    }
                    Spacer()
                    Text("Dormant")
                    Text("00 days ago").frame(width: 96, alignment: .leading)
                    Text("000 MB").frame(width: 72, alignment: .trailing)
                }
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

// MARK: - Trust questions

/// The four questions every BranchSpace action answers, in the order they are always asked.
enum TrustQuestion: CaseIterable {
    case whatChanges
    case whySafe
    case untouched
    case restore

    var title: String {
        switch self {
        case .whatChanges: return "What changes"
        case .whySafe: return "Why it's safe"
        case .untouched: return "What stays untouched"
        case .restore: return "How to restore"
        }
    }

    var systemImage: String {
        switch self {
        case .whatChanges: return "trash"
        case .whySafe: return "checkmark.shield"
        case .untouched: return "lock"
        case .restore: return "arrow.uturn.backward"
        }
    }
}

/// A `Form` section headed by one trust question.
struct TrustSection<Content: View>: View {
    let question: TrustQuestion
    @ViewBuilder var content: () -> Content

    var body: some View {
        Section {
            content()
        } header: {
            Label(question.title, systemImage: question.systemImage)
                .font(.headline)
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Evidence

/// One line of safety evidence: a status symbol and its sentence.
struct EvidenceRow: View {
    let evidence: SafetyEvidence

    var body: some View {
        Label {
            Text(evidence.text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: evidence.kind.systemImage).foregroundStyle(evidence.kind.tint)
        }
    }
}

// MARK: - Brand mark

/// The app icon at a small size, with a drawn fallback when the bundle has no icon (unit tests, previews).
struct BranchSpaceMark: View {
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let iconImage = Self.iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(BSColor.accent.gradient)
                    .overlay {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: size * 0.46, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let iconImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "BranchSpaceIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()
}
