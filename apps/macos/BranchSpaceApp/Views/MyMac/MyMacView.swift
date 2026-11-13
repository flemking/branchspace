import AppKit
import SwiftUI
import DeveloperData

/// The whole Mac at a glance — how full the disk is and what fills it — and one Clean Up for everything that rebuilds by
/// itself. Rows below say what else could go, each with the screen that shows exactly what would change.
struct MyMacView: View {
    @Environment(AppModel.self) private var model
    /// The sticky Clean Up bar shows once the hero's button has scrolled away.
    @State private var showsBar = false

    var body: some View {
        let plan = model.macPlan
        let selection = model.macSelection
        ScrollView {
            VStack(alignment: .leading, spacing: BSSpacing.xxl) {
                MacHero(plan: plan, selection: selection)
                if let map = model.mac.map, !map.skipped.isEmpty, !model.mac.hasFullDiskAccess {
                    AccessBanner(skipped: map.skipped)
                }
                ForEach(MacPlanTier.allCases) { tier in
                    let items = plan.items(in: tier)
                    if !items.isEmpty {
                        TierSection(tier: tier, items: items, selection: selection)
                    }
                }
                if let map = model.mac.map {
                    SpaceMapSection(map: map)
                }
            }
            .padding(.horizontal, BSSpacing.xl)
            .padding(.top, BSSpacing.l)
            .padding(.bottom, BSSpacing.xxxl)
            .frame(maxWidth: 880)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 300 } action: { _, past in
            withAnimation(BSMotion.snappy) { showsBar = past }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsBar {
                CleanUpBar(plan: plan, selection: selection)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task { model.refreshMac() }
        .onChange(of: model.relief.isPresented) { _, isPresented in
            guard !isPresented, model.mac.pendingProjectReview else { return }
            Task { @MainActor in
                // Two sheets can't be up at once: let Free Space close first.
                try? await Task.sleep(for: .milliseconds(350))
                model.reviewIdleProjects()
            }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    model.refreshMac(force: true)
                } label: {
                    Label("Measure Again", systemImage: "arrow.clockwise")
                }
                .disabled(model.mac.isScanning)
                .help("Measure the whole disk again, with apps, Developer Data and Docker")
            }
        }
    }
}

// MARK: - Category colors

/// System colors for kinds of storage, as macOS's own Storage settings use them: each distinct, each adapting to dark
/// mode and Increase Contrast.
enum MacColor {
    static let developer = Color(nsColor: .systemPurple)
    static let rebuildable = BSColor.accent
    static let apps = Color(nsColor: .systemBlue)
    static let appData = Color(nsColor: .systemTeal)
    static let documents = Color(nsColor: .systemOrange)
    static let media = Color(nsColor: .systemPink)
    static let trash = Color(nsColor: .systemRed)
    static let tools = Color(nsColor: .systemBrown)
    static let other = Color(nsColor: .systemGray)
    static let docker = Color(nsColor: .systemIndigo)
    static let agents = Color(nsColor: .systemMint)
    static let free = Color.primary.opacity(0.08)

    static func color(_ kind: DiskBreakdown.Kind) -> Color {
        switch kind {
        case .rebuildable: rebuildable
        case .developer: developer
        case .apps: apps
        case .appData: appData
        case .documents: documents
        case .media: media
        case .trash: trash
        case .systemTools: tools
        case .other: other
        }
    }

    /// The tile color for a plan row.
    static func color(for item: MacPlanItem) -> Color {
        if item.id.hasPrefix("projects") { return rebuildable }
        if item.id.hasPrefix("docker") { return docker }
        if item.id == "trash" { return trash }
        if item.id.hasPrefix("app") { return apps }
        if item.id.hasPrefix("folder") { return documents }
        switch item.symbol {
        case "hammer": return Color(nsColor: .systemBlue)
        case "shippingbox": return tools
        case "cube": return docker
        case "wrench.and.screwdriver": return other
        case "safari": return Color(nsColor: .systemCyan)
        case "brain": return appData
        case "cpu": return agents
        case "globe": return documents
        case "chevron.left.forwardslash.chevron.right": return docker
        default: return developer
        }
    }
}

/// A rounded square with a white symbol, as System Settings draws its rows.
struct IconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.92), color], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .shadow(color: color.opacity(0.25), radius: 1.5, y: 0.5)
            .accessibilityHidden(true)
    }
}

// MARK: - Hero

private struct MacHero: View {
    @Environment(AppModel.self) private var model
    let plan: MacPlan
    let selection: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xl) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: BSSpacing.xxl) {
                    ring.frame(width: 200, height: 200)
                    summary.frame(maxWidth: 460, alignment: .leading)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: BSSpacing.xl) {
                    ring.frame(width: 170, height: 170)
                    summary
                }
            }
            if let breakdown = model.diskBreakdown {
                Legend(breakdown: breakdown, free: model.volumeStorage?.availableBytes ?? 0)
            }
        }
        .bsGlassPanel(tint: .clear, padding: BSSpacing.xl + 4)
        .bsAnimation(BSMotion.hero, value: plan.totalBytes)
    }

    private var ring: some View {
        let storage = model.volumeStorage
        let slices: [DonutSlice] = {
            guard let storage else { return [] }
            var slices: [DonutSlice] = model.diskBreakdown?.parts.map {
                DonutSlice(id: $0.kind.rawValue, label: $0.kind.label, bytes: $0.bytes, color: MacColor.color($0.kind))
            } ?? [DonutSlice(id: "used", label: "Used", bytes: storage.usedBytes, color: MacColor.other)]
            slices.append(DonutSlice(id: "free", label: "Free", bytes: storage.availableBytes, color: MacColor.free))
            return slices
        }()
        return StorageDonut(slices: slices, isIndeterminate: model.mac.map == nil, lineWidthRatio: 0.11) {
            VStack(spacing: BSSpacing.xxs) {
                if let storage {
                    Text(branchSpaceFormatBytes(storage.availableBytes))
                        .font(.title.weight(.semibold))
                        .bsRounded()
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(storage.availableBytes)))
                        .foregroundStyle(storage.usedFraction > 0.92 ? BSColor.danger : .primary)
                    Text("available").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var summary: some View {
        let selected = plan.selectedBytes(selection)
        return VStack(alignment: .leading, spacing: BSSpacing.l) {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(volumeName).font(.title3.weight(.semibold)).bsRounded()
                if let storage = model.volumeStorage {
                    Text("\(branchSpaceFormatBytes(storage.usedBytes)) of \(branchSpaceFormatBytes(storage.totalBytes)) used")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if plan.isEmpty {
                Label(model.mac.progress.map { "Measuring… \(branchSpaceFormatBytes($0.bytes)) so far" } ?? "Measuring your Mac…",
                      systemImage: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                VStack(alignment: .leading, spacing: BSSpacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: BSSpacing.s) {
                        SizeLabel(bytes: selected)
                            .bsHeroNumeral()
                            .foregroundStyle(BSColor.accent)
                        Text("ready to clean").font(.title3).foregroundStyle(.secondary)
                    }
                    Text(projection(selected))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                CleanUpButton(plan: plan, selection: selection, size: .extraLarge, hasShortcut: true)
            }

            if model.mac.isScanning, !plan.isEmpty {
                HStack(spacing: BSSpacing.xs + 2) {
                    ProgressView().controlSize(.mini)
                    Text(model.mac.progress.map { "Still measuring — \(branchSpaceFormatBytes($0.bytes)) in \($0.files.formatted()) files" } ?? "Still measuring…")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
    }

    private var volumeName: String {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
    }

    private func projection(_ selected: UInt64) -> String {
        guard let storage = model.volumeStorage, storage.totalBytes > 0 else { return "" }
        let after = storage.availableBytes + selected
        let share = Int((Double(after) / Double(storage.totalBytes) * 100).rounded())
        let more = plan.totalBytes > selected ? " Up to \(branchSpaceFormatBytes(plan.totalBytes)) more if you also go through the rest." : ""
        return "Afterwards you'll have \(branchSpaceFormatBytes(after)) free — \(share)% of your disk. Caches, builds and Docker leftovers rebuild by themselves.\(more)"
    }
}

/// The one primary action: runs everything selected.
private struct CleanUpButton: View {
    @Environment(AppModel.self) private var model
    let plan: MacPlan
    let selection: Set<String>
    var size: ControlSize = .large
    var hasShortcut = false

    var body: some View {
        let bytes = plan.selectedBytes(selection)
        let running = model.relief.phase == .running
        HStack(spacing: BSSpacing.s) {
            Button {
                model.cleanUpMac()
            } label: {
                Text(running ? "Cleaning…" : (bytes > 0 ? "Clean Up \(branchSpaceFormatBytes(bytes))" : "Clean Up"))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .padding(.horizontal, BSSpacing.s)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(size)
            .disabled(bytes == 0 || running)
            .keyboardShortcut(hasShortcut ? KeyboardShortcut(.return, modifiers: .command) : nil)
            .help("Run everything selected below, one after another (⌘↩). Folders of your projects open their review first.")
            if !model.isPro && needsPro { ProBadge() }
        }
    }

    private var needsPro: Bool {
        plan.selectedItems(selection).contains {
            if case .cleanDeveloperData = $0.action { return true }
            if case .docker = $0.action { return true }
            return false
        }
    }
}

private struct Legend: View {
    let breakdown: DiskBreakdown
    let free: UInt64

    var body: some View {
        let parts = breakdown.parts.filter { $0.bytes > 0 }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: BSSpacing.l, alignment: .leading)], alignment: .leading, spacing: BSSpacing.s) {
            ForEach(parts) { part in
                item(color: MacColor.color(part.kind), label: part.kind.label, bytes: part.bytes)
            }
            item(color: Color.primary.opacity(0.18), label: "Free", bytes: free)
        }
    }

    private func item(color: Color, label: String, bytes: UInt64) -> some View {
        HStack(spacing: BSSpacing.s) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: BSSpacing.xs)
            SizeLabel(bytes: bytes)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// The Clean Up action again, pinned to the bottom once the hero has scrolled away.
private struct CleanUpBar: View {
    @Environment(AppModel.self) private var model
    let plan: MacPlan
    let selection: Set<String>

    var body: some View {
        let count = plan.selectedItems(selection).count
        HStack(spacing: BSSpacing.m) {
            VStack(alignment: .leading, spacing: 1) {
                Text(count == 0 ? "Nothing selected" : "\(count) selected")
                    .font(.callout.weight(.semibold))
                if let storage = model.volumeStorage, count > 0 {
                    Text("\(branchSpaceFormatBytes(storage.availableBytes + plan.selectedBytes(selection))) free afterwards")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer()
            CleanUpButton(plan: plan, selection: selection)
        }
        .padding(.horizontal, BSSpacing.xl)
        .padding(.vertical, BSSpacing.m)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct AccessBanner: View {
    @Environment(AppModel.self) private var model
    let skipped: [String]

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            IconTile(symbol: "lock.fill", color: Color(nsColor: .systemGray), size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text("Some folders weren't measured").font(.callout.weight(.semibold))
                Text("macOS protects \(names). Allow Full Disk Access to include them — BranchSpace only reads sizes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: BSSpacing.m)
            Button("Allow…") { model.openFullDiskAccessSettings() }
                .controlSize(.small)
        }
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.m)
        .quietSurface()
    }

    private var names: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let top = skipped.compactMap { path -> String? in
            let relative = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
            if relative.hasPrefix("Library/") { return nil }
            return relative == ".Trash" ? "the Trash" : relative
        }
        var items = top
        if skipped.count > top.count { items.append("other apps' data") }
        return items.count > 1 ? items.dropLast().joined(separator: ", ") + " and " + items.last! : (items.first ?? "some folders")
    }
}

// MARK: - Plan

private struct TierSection: View {
    @Environment(AppModel.self) private var model
    let tier: MacPlanTier
    let items: [MacPlanItem]
    let selection: Set<String>
    @State private var showsAll = false

    private static let collapsedCount = 5

    var body: some View {
        let selectable = items.filter(\.runsInOneClick)
        let allSelected = !selectable.isEmpty && selectable.allSatisfy { selection.contains($0.id) }
        VStack(alignment: .leading, spacing: BSSpacing.s + 2) {
            HStack(alignment: .lastTextBaseline, spacing: BSSpacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tier.title).font(.title3.weight(.semibold)).bsRounded()
                    Text(tier.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: BSSpacing.m)
                if !selectable.isEmpty {
                    Button(allSelected ? "Deselect All" : "Select All") { model.toggleMacTier(tier) }
                        .buttonStyle(.link)
                        .font(.callout)
                }
                SizeLabel(bytes: items.reduce(0) { $0 + $1.bytes })
                    .font(.title3.weight(.semibold))
                    .bsRounded()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, BSSpacing.xs)

            VStack(spacing: 0) {
                let visible = showsAll ? items : Array(items.prefix(Self.collapsedCount))
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 86) }
                    PlanRow(item: item, isSelected: selection.contains(item.id))
                }
                if items.count > Self.collapsedCount {
                    Divider().padding(.leading, 86)
                    Button {
                        withAnimation(BSMotion.smooth) { showsAll.toggle() }
                    } label: {
                        HStack {
                            Text(showsAll ? "Show Less" : "Show \(items.count - Self.collapsedCount) More")
                            Image(systemName: "chevron.down").rotationEffect(.degrees(showsAll ? 180 : 0))
                        }
                        .font(.callout)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, BSSpacing.s + 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous))
            .quietSurface()
        }
    }
}

private struct PlanRow: View {
    @Environment(AppModel.self) private var model
    let item: MacPlanItem
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            Group {
                if item.runsInOneClick {
                    Toggle(isOn: Binding(get: { isSelected }, set: { _ in model.toggleMacSelection(item.id) })) { EmptyView() }
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .help(isSelected ? "Included in Clean Up" : "Not included in Clean Up")
                } else {
                    Color.clear
                }
            }
            .frame(width: 18)

            IconTile(symbol: item.symbol, color: MacColor.color(for: item))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body).lineLimit(1).truncationMode(.middle)
                Text(item.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(item.id == "projects-outside" ? 2 : 1)
                    .truncationMode(.tail)
            }
            .help(item.detail)

            Spacer(minLength: BSSpacing.m)

            VStack(alignment: .trailing, spacing: 0) {
                SizeLabel(bytes: item.bytes)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isSelected ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.secondary))
                if item.isUpperBound {
                    Text("up to").font(.caption2).foregroundStyle(.tertiary)
                }
            }

            Button {
                model.perform(item.action)
            } label: {
                if item.runsInOneClick {
                    Image(systemName: "chevron.right")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 22, height: 22)
                } else {
                    Text(item.actionTitle).font(.callout)
                }
            }
            .buttonStyle(item.runsInOneClick ? AnyPrimitiveButtonStyle(BorderlessButtonStyle()) : AnyPrimitiveButtonStyle(BorderedButtonStyle()))
            .controlSize(.small)
            .help(item.runsInOneClick ? "See exactly what this would clean" : item.actionTitle)
        }
        .padding(.leading, BSSpacing.m + 2)
        .padding(.trailing, BSSpacing.m)
        .padding(.vertical, BSSpacing.s + 2)
        .background(isHovered ? Color.primary.opacity(0.04) : .clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { if item.runsInOneClick { model.toggleMacSelection(item.id) } }
        .accessibilityElement(children: .contain)
    }
}

/// Erases a primitive button style, so a row can pick one at runtime.
private struct AnyPrimitiveButtonStyle: PrimitiveButtonStyle {
    private let make: (Configuration) -> AnyView

    init<Style: PrimitiveButtonStyle>(_ style: Style) {
        make = { AnyView(style.makeBody(configuration: $0)) }
    }

    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: - Space map

/// Every big folder, by size, three levels deep — collapsed until you want it.
private struct SpaceMapSection: View {
    let map: DiskMap
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.s + 2) {
            Button {
                withAnimation(BSMotion.smooth) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .lastTextBaseline, spacing: BSSpacing.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: BSSpacing.xs + 2) {
                            Text("Every folder, by size").font(.title3.weight(.semibold)).bsRounded()
                            Image(systemName: "chevron.right")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        }
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: BSSpacing.m)
                    SizeLabel(bytes: map.totalBytes).font(.title3.weight(.semibold)).bsRounded().foregroundStyle(.secondary)
                }
                .padding(.horizontal, BSSpacing.xs)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(Array(map.roots.enumerated()), id: \.element.id) { index, root in
                        if index > 0 { Divider().padding(.leading, 52) }
                        SpaceNodeRow(node: root, parentBytes: map.totalBytes, depth: 0, expanded: index == 0)
                    }
                }
                .padding(.vertical, BSSpacing.xs)
                .clipShape(RoundedRectangle(cornerRadius: BSRadius.surface, style: .continuous))
                .quietSurface()
                .transition(.opacity)
            }
        }
    }

    private var subtitle: String {
        "\(map.fileCount.formatted()) files, measured \(map.scannedAt.formatted(.relative(presentation: .named)))."
            + (map.unreadableCount > 0 ? " \(map.unreadableCount) folders couldn't be read." : "")
    }
}

private struct SpaceNodeRow: View {
    let node: DiskMapNode
    let parentBytes: UInt64
    let depth: Int
    @State var expanded: Bool
    @State private var isHovered = false

    init(node: DiskMapNode, parentBytes: UInt64, depth: Int, expanded: Bool = false) {
        self.node = node
        self.parentBytes = parentBytes
        self.depth = depth
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BSSpacing.s + 2) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .opacity(node.children.isEmpty ? 0 : 1)
                    .frame(width: 10)
                if depth == 0 {
                    IconTile(symbol: node.path == "/Applications" ? "square.grid.2x2.fill" : "internaldrive.fill", color: MacColor.other, size: 22)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.path)).resizable().frame(width: 20, height: 20)
                }
                Text(depth == 0 ? branchSpaceCompactPath(node.url) : node.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: BSSpacing.m)
                ShareBar(fraction: parentBytes == 0 ? 0 : Double(node.bytes) / Double(parentBytes))
                    .frame(width: 110, height: 5)
                SizeLabel(bytes: node.bytes)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 70, alignment: .trailing)
            }
            .padding(.leading, BSSpacing.m + CGFloat(depth) * (BSSpacing.l + 2))
            .padding(.trailing, BSSpacing.m)
            .padding(.vertical, 6)
            .background(isHovered ? Color.primary.opacity(0.04) : .clear)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .onTapGesture {
                guard !node.children.isEmpty else { return }
                withAnimation(BSMotion.snappy) { expanded.toggle() }
            }
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(node.path, forType: .string)
                }
            }
            .help(node.path)

            if expanded {
                ForEach(node.children) { child in
                    SpaceNodeRow(node: child, parentBytes: node.bytes, depth: depth + 1)
                }
            }
        }
    }
}

private struct ShareBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(BSColor.accent.opacity(0.75)).frame(width: max(2, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .accessibilityHidden(true)
    }
}
