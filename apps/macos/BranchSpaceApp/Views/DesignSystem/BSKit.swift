import SwiftUI

// Redesign v2 building blocks: cards, stat tiles, chips, the Map/List switch, the sticky action bar, icon tiles,
// status pills and expandable receipt rows. Charts are in BSCharts.swift.

enum BSRadiusV2 {
    static let hero: CGFloat = 24
    static let card: CGFloat = 20
    static let list: CGFloat = 14
    static let tile: CGFloat = 9
}

// MARK: - Card

extension View {
    /// A v2 card: a quiet fill with a hairline border. `accented` is the one card per page that leads to the primary
    /// action (accent gradient). Never nest cards.
    func bsCard(radius: CGFloat = BSRadiusV2.card, padding: CGFloat = 18, accented: Bool = false) -> some View {
        modifier(BSCardModifier(radius: radius, padding: padding, accented: accented))
    }
}

private struct BSCardModifier: ViewModifier {
    let radius: CGFloat
    let padding: CGFloat
    let accented: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                if accented {
                    shape.fill(LinearGradient(colors: [BSColor.accent.opacity(0.32), BSColor.accent.opacity(0.12)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    shape.fill(.fill.quaternary)
                }
            }
            .overlay { shape.strokeBorder(accented ? BSColor.accent.opacity(0.35) : Color.primary.opacity(0.07)) }
    }
}

// MARK: - Stat tile

/// A label over a big figure, with an optional footnote. Used in summary strips.
struct StatTile: View {
    let label: String
    let value: String
    var footnote: String?
    var color: Color = .primary
    var dot: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(label).font(BSType.meta).foregroundStyle(.secondary)
            }
            Text(value)
                .font(BSType.stat)
                .foregroundStyle(color)
                .monospacedDigit()
                .contentTransition(.numericText())
            if let footnote {
                Text(footnote).font(BSType.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bsCard(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Chip

/// A capsule toggle with a color dot. Selected chips read as selected to VoiceOver.
struct BSChip: View {
    let title: String
    var color: Color?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 8, height: 8) }
                Text(title).font(BSType.meta)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(isOn ? Color.primary.opacity(0.16) : Color.primary.opacity(0.05)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Map / List

enum BSViewMode: String, CaseIterable, Identifiable {
    case map, list
    var id: String { rawValue }
    var title: String { self == .map ? "Map" : "List" }
    var symbol: String { self == .map ? "square.grid.3x3.square" : "list.bullet" }
}

/// The Map/List segmented control used in page toolbars. Native segmented picker.
struct BSViewModePicker: View {
    @Binding var mode: BSViewMode

    var body: some View {
        Picker("View", selection: $mode) {
            ForEach(BSViewMode.allCases) { mode in
                Label(mode.title, systemImage: mode.symbol).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.titleOnly)
        .fixedSize()
        .help("Switch between the map and the list")
    }
}

// MARK: - Sticky action bar

extension View {
    /// The v2 bottom bar: "N selected · note" on the left, one primary button on the right. Pinned under the content.
    func bsActionBar(count: String, note: String? = nil, title: String, isEnabled: Bool = true,
                     shortcut: KeyboardShortcut? = .init(.return, modifiers: .command), action: @escaping () -> Void) -> some View {
        bsBottomBar {
            HStack(spacing: BSSpacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(count).font(BSType.bodyMedium).monospacedDigit()
                    if let note { Text(note).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: BSSpacing.m)
                Button(action: action) {
                    Text(title).font(BSType.bodyMedium).monospacedDigit().padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(!isEnabled)
                .keyboardShortcut(shortcut)
            }
            .padding(.horizontal, BSSpacing.xl)
            .padding(.vertical, BSSpacing.m)
        }
    }
}

// MARK: - Icon tile and pill

// `IconTile` (white symbol on a colored rounded square) lives in MyMacView.swift and is shared.

/// A small tinted capsule with a dot: "Smart Care on · scanned 12 min ago".
struct StatusPill: View {
    let text: String
    var color: Color = BSKindColor.free

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(BSType.meta.weight(.medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(color.opacity(0.14)))
        .accessibilityElement(children: .combine)
    }
}

/// "Sample history" etc.: a quiet tag next to a chart title.
struct BSTag: View {
    let text: String
    var body: some View {
        Text(text)
            .font(BSType.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
    }
}

// MARK: - Expandable receipt row

/// ExpandableRow: a row that expands to show what it covered: the Done screen's per-category receipt, Activity entries.
struct ExpandableRow<Detail: View>: View {
    let title: String
    var subtitle: String?
    let value: String
    var color: Color = BSColor.accent
    var symbol: String = "checkmark"
    @ViewBuilder var detail: () -> Detail
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(BSMotion.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: BSSpacing.m) {
                    IconTile(symbol: symbol, color: color, size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(BSType.bodyMedium)
                        if let subtitle { Text(subtitle).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: BSSpacing.s)
                    Text(value).font(BSType.bodyMedium).monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides the details" : "Shows what this covered")
            if isExpanded {
                detail()
                    .font(BSType.meta)
                    .padding(.leading, 38)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
    }
}

/// Rows separated by hairlines inside one list surface (System Settings style).
struct BSList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                    if index > 0 { Divider().opacity(0.6) }
                    subview.padding(.horizontal, 14)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: BSRadiusV2.list, style: .continuous).fill(.fill.quaternary))
    }
}
