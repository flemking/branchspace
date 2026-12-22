import AppKit
import SwiftUI
import DeveloperData

/// Everything developer tools keep outside your projects, measured honestly. A map sized by disk use (or a list): pick
/// what to clean, then Clean. "Your data" is shown, never offered.
struct DeveloperDataView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var data = model.developerData
        // What an open app is using can't be cleaned now, so it isn't in the figure either.
        let selection = data.cleanSelection.subtracting(model.mac.inUse.keys)
        Group {
            switch data.viewMode {
            case .map: DevDataMapPage(selection: selection)
            case .list: DevDataListPage(selection: selection)
            }
        }
        .bsPage()
        .modifier(DevDataCleanBar(selection: selection))
        .inspector(isPresented: model.inspectorBinding(hasSelection: data.selectedMeasurement != nil)) {
            Group {
                if let measurement = data.selectedMeasurement {
                    DevDataInspector(measurement: measurement)
                } else {
                    ContentUnavailableView("No Selection", systemImage: "internaldrive", description: Text("Select an item to see what it is, why it's safe and how to clean it."))
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .toolbar {
            ToolbarItem {
                BSViewModePicker(mode: $data.viewMode)
            }
            ToolbarItem {
                Button {
                    data.refresh()
                } label: {
                    Label("Measure Again", systemImage: "arrow.clockwise")
                }
                .disabled(data.isScanning)
                .help("Measure developer data again")
            }
        }
        .task { data.refreshIfStale() }
    }
}

// MARK: - Pages

/// Map: the stat strip, the treemap and its legend.
private struct DevDataMapPage: View {
    @Environment(AppModel.self) private var model
    let selection: Set<String>

    var body: some View {
        let data = model.developerData
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DevDataStats()
                DevDataAccessBanner()
                if data.measurements.isEmpty {
                    DevDataEmpty()
                } else {
                    DevDataMap(selection: selection)
                        .frame(height: 440)
                    DevDataLegend()
                }
                DevDataNotes()
            }
            .padding(24)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

/// List: the same targets by category, each with a checkbox bound to the map's selection. Clicking a row shows it in
/// the inspector.
private struct DevDataListPage: View {
    @Environment(AppModel.self) private var model
    let selection: Set<String>

    var body: some View {
        @Bindable var data = model.developerData
        List(selection: $data.selection) {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    DevDataStats()
                    DevDataAccessBanner()
                    DevDataNotes()
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: BSSpacing.l, leading: BSSpacing.l, bottom: BSSpacing.s, trailing: BSSpacing.l))
                if data.measurements.isEmpty {
                    DevDataEmpty()
                        .listRowSeparator(.hidden)
                }
            }

            ForEach(data.sections, id: \.category) { section in
                Section {
                    ForEach(section.items) { measurement in
                        DevDataRow(measurement: measurement, isSelected: selection.contains(measurement.id))
                            .tag(measurement.id)
                    }
                } header: {
                    Label(section.category.displayName, systemImage: section.category.symbol)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}

/// The sticky "N selected · Clean X" bar, once there's something measured.
private struct DevDataCleanBar: ViewModifier {
    @Environment(AppModel.self) private var model
    let selection: Set<String>

    func body(content: Content) -> some View {
        let data = model.developerData
        if data.measurements.isEmpty {
            content
        } else {
            let bytes = DevDataSelection.bytes(selection, in: data.measurements)
            let hint = data.viewMode == .map ? "Click a block to add or remove it" : "Tick a row to add or remove it"
            content.bsActionBar(
                count: "\(selection.count) selected",
                note: model.isPro ? hint : hint + " · Cleaning is part of Pro",
                title: selection.isEmpty ? "Clean" : "Clean \(DevDataSelection.isUpperBound(selection, in: data.measurements) ? "up to " : "")\(branchSpaceFormatBytes(bytes))",
                isEnabled: !selection.isEmpty && !data.isScanning && model.relief.phase != .running
            ) {
                model.cleanDeveloperData(ids: selection)
            }
        }
    }
}

// MARK: - Stats and states

private struct DevDataStats: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.developerData
        HStack(spacing: 12) {
            StatTile(label: "On disk", value: branchSpaceFormatBytes(data.totalOnDiskBytes),
                     footnote: data.isScanning ? "Measuring…" : "Outside your projects")
            StatTile(label: "Can be cleaned", value: branchSpaceFormatBytes(data.cleanableBytes),
                     footnote: "At most — each tool keeps what's in use", color: BSColor.accent)
            // Hidden until there's a scan from a few days ago to compare with.
            if let growth = DevDataSelection.weeklyGrowth(data.growth) {
                StatTile(label: growth < 0 ? "Shrank this week" : "Grew this week",
                         value: (growth < 0 ? "−" : "+") + branchSpaceFormatBytes(growth.magnitude),
                         footnote: "Against a week ago",
                         color: growth > 0 ? BSKindColor.warning : .secondary)
            }
        }
    }
}

/// Measuring, or nothing found.
private struct DevDataEmpty: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.developerData
        if data.isScanning || data.lastScannedAt == nil {
            VStack(spacing: BSSpacing.s) {
                ProgressView()
                Text("Measuring developer data…").font(BSType.meta).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 280)
            .bsCard()
        } else {
            BSEmptyState(title: "No developer data found", systemImage: "internaldrive",
                         detail: "No package caches, Xcode data, containers, toolchains or AI tool data are taking space outside your projects.",
                         actionTitle: "Measure Again") { data.refresh() }
                .frame(minHeight: 280)
        }
    }
}

/// Without Full Disk Access some folders can't be read, so their figures are low (or missing).
private struct DevDataAccessBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.developerData
        // A note means a tool didn't answer (Docker, simctl), which Full Disk Access doesn't fix.
        let unreadable = data.measurements.contains { $0.isPartial && $0.note == nil }
        let foundNothing = !data.isScanning && data.lastScannedAt != nil && data.measurements.isEmpty
        if !model.mac.hasFullDiskAccess, unreadable || foundNothing {
            HStack(spacing: BSSpacing.m) {
                IconTile(symbol: "lock.fill", color: BSKindColor.system, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Some folders couldn't be read").font(BSType.bodyMedium)
                    Text("macOS protects some of the folders developer tools use. Allow Full Disk Access to measure them — BranchSpace only reads sizes.")
                        .font(BSType.meta)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: BSSpacing.m)
                Button("Allow…") { model.openFullDiskAccessSettings() }
                    .controlSize(.small)
            }
            .bsCard(radius: BSRadiusV2.list, padding: 14)
        }
    }
}

/// Memory on disk and BranchSpace's own items in the Trash, when there's something to say.
private struct DevDataNotes: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let memory = model.developerData.memory, memory.onDiskBytes >= 1_000_000_000 {
            MemoryOnDiskCard(memory: memory)
        }
        if model.trashedBytes > 0 {
            BranchSpaceTrashCard()
        }
    }
}

// MARK: - Map

/// Every target as a block sized by what it takes on disk. Blocks that can be cleaned toggle in and out of the
/// selection; "your data" is striped and only shown.
private struct DevDataMap: View {
    @Environment(AppModel.self) private var model
    let selection: Set<String>

    var body: some View {
        let items = model.developerData.measurements.filter { $0.onDiskBytes > 0 }.sorted { $0.onDiskBytes > $1.onDiskBytes }
        TreemapView(items: items, value: { Double($0.onDiskBytes) }) { measurement, size in
            DevDataBlock(measurement: measurement, size: size, isSelected: selection.contains(measurement.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Developer data map")
    }
}

private struct DevDataBlock: View {
    @Environment(AppModel.self) private var model
    let measurement: DevDataMeasurement
    let size: CGSize
    let isSelected: Bool

    private var inUse: TargetInUse? { model.mac.inUse[measurement.id] }
    private var isCleanable: Bool { inUse == nil && DevDataSelection.isCleanable(measurement) }
    private var isYourData: Bool { measurement.target.cleaning == .informational }
    private var sizeText: String { branchSpaceFormatBytes(measurement.onDiskBytes) }

    var body: some View {
        Group {
            if isCleanable {
                Button { model.developerData.toggleClean(measurement.id) } label: { face }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityHint("Adds it to, or removes it from, what Clean runs")
            } else {
                face.accessibilityElement(children: .ignore)
            }
        }
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: "Show Details", showDetails)
        .overlay(alignment: .topTrailing) {
            // Clicking the block picks it; this is how you read what it is.
            if DevDataSelection.blockText(for: size) != .none, size.width > 90 {
                Button(action: showDetails) {
                    Image(systemName: "info.circle").padding(8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isCleanable ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                .help("What this is and why it's safe")
                .accessibilityHidden(true)
            }
        }
        .help(helpText)
        .contextMenu {
            Button("Show Details", action: showDetails)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(measurement.locations) }
        }
    }

    private var face: some View {
        let color = BSKindColor.color(for: measurement.target.category)
        let shape = RoundedRectangle(cornerRadius: min(12, min(size.width, size.height) / 4), style: .continuous)
        let text = DevDataSelection.blockText(for: size)
        return ZStack(alignment: .topLeading) {
            if isYourData {
                shape.fill(color.opacity(0.16))
                Stripes().fill(color.opacity(0.3)).clipShape(shape)
            } else {
                // Nothing to clean right now (all of it in use): quiet, like your data, but not striped.
                shape.fill(color.opacity(isCleanable ? (isSelected ? 1 : 0.7) : 0.28))
            }
            if text != .none {
                labels(text)
                    .foregroundStyle(isCleanable ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            }
        }
        .overlay { shape.strokeBorder(.white, lineWidth: isSelected ? 2 : 0) }
        .contentShape(shape)
    }

    private func labels(_ text: DevDataSelection.BlockText) -> some View {
        let (name, figure): (Font, Font) = switch text {
        case .large: (BSType.section, BSType.lexend(30, .bold, relativeTo: .largeTitle))
        case .medium: (BSType.lexend(13, .semibold), BSType.lexend(17, .bold, relativeTo: .title3))
        case .small, .none: (BSType.captionBold, BSType.captionBold)
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(measurement.target.name).font(name).lineLimit(2).padding(.trailing, size.width > 90 ? 18 : 0)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text(sizeText).font(figure).monospacedDigit()
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark").font(.caption.weight(.bold))
                } else if isYourData {
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .minimumScaleFactor(0.7)
        .padding(text == .small ? 6 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var accessibilityText: String {
        if isCleanable { return "\(measurement.target.name), \(sizeText) on disk, cleaning frees \(measurement.oneClickIsUpperBound ? "up to" : "about") \(branchSpaceFormatBytes(measurement.oneClickBytes))" }
        if isYourData { return "\(measurement.target.name), \(sizeText), your data, shown only" }
        if let inUse { return "\(measurement.target.name), \(sizeText), \(inUse.reason)" }
        return "\(measurement.target.name), \(sizeText), nothing to clean right now"
    }

    private var helpText: String {
        let head = "\(measurement.target.name) · \(sizeText)"
        if isCleanable {
            return "\(head) · frees \(measurement.oneClickIsUpperBound ? "up to" : "about") \(branchSpaceFormatBytes(measurement.oneClickBytes)) — " + (isSelected ? "selected, click to leave it" : "click to include")
        }
        if isYourData { return "\(head) — Your data — shown only" }
        if let inUse { return "\(head) — \(inUse.reason), so it can't be cleaned now" }
        return "\(head) — \(measurement.note ?? "Nothing to clean while keeping what's in use")"
    }

    private func showDetails() {
        model.developerData.selection = measurement.id
        model.isInspectorPresented = true
    }
}

/// Diagonal stripes for "your data" blocks.
private struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 12
        }
        return path.strokedPath(StrokeStyle(lineWidth: 5))
    }
}

private struct DevDataLegend: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.developerData
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(data.sections, id: \.category) { section in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(BSKindColor.color(for: section.category)).frame(width: 10, height: 10)
                    Text(section.category.displayName)
                }
            }
            if data.measurements.contains(where: { $0.target.cleaning == .informational }) {
                Label("Striped = your data, shown only", systemImage: "lock.fill")
            }
        }
        .font(BSType.meta)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Memory on disk

/// Swap and the sleep image, explained plainly. Nothing to clean: a restart gives the swap back.
private struct MemoryOnDiskCard: View {
    let memory: SystemMemorySnapshot

    var body: some View {
        HStack(alignment: .top, spacing: BSSpacing.m) {
            Image(systemName: "memorychip")
                .font(.title2)
                .foregroundStyle(memory.pressure == .normal ? BSColor.recent : BSColor.warning)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: BSSpacing.xs) {
                Text("\(branchSpaceFormatBytes(memory.onDiskBytes)) of memory is on your disk")
                    .font(.headline)
                Text("When apps need more than your \(ByteCountFormatter.string(fromByteCount: Int64(memory.physicalMemoryBytes), countStyle: .memory)) of memory, macOS writes the overflow to \(memory.swapFileCount) swap file\(memory.swapFileCount == 1 ? "" : "s"). They rarely shrink on their own — restarting your Mac gives back about \(branchSpaceFormatBytes(memory.reclaimableByRestartBytes)).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !memory.topApps.isEmpty {
                    Text("Using the most memory: " + memory.topApps.prefix(4).map { "\($0.name) \(branchSpaceFormatBytes($0.residentBytes))" }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(BSSpacing.l)
        .quietSurface()
    }
}

// MARK: - BranchSpace's items in the Trash

/// Cleanups go to the Trash; this frees their space without emptying the rest of the Trash.
private struct BranchSpaceTrashCard: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false

    var body: some View {
        HStack(alignment: .center, spacing: BSSpacing.m) {
            Image(systemName: "trash")
                .font(.title2)
                .foregroundStyle(BSColor.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text("\(branchSpaceFormatBytes(model.trashedBytes)) from BranchSpace cleanups is still in the Trash")
                    .font(.headline)
                Text("The space comes back once it's deleted. Only BranchSpace's own folders are removed — the rest of your Trash stays.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(model.isEmptyingTrash ? "Deleting…" : "Delete from Trash…") { isConfirming = true }
                .disabled(model.isEmptyingTrash)
        }
        .padding(BSSpacing.l)
        .quietSurface()
        .confirmationDialog("Delete BranchSpace's folders from the Trash?", isPresented: $isConfirming) {
            Button("Delete \(branchSpaceFormatBytes(model.trashedBytes))", role: .destructive) { model.emptyBranchSpaceTrash() }
        } message: {
            Text("This frees the space now. Put Back won't be possible for these cleanups afterwards; dependencies can still be reinstalled from each receipt's command.")
        }
    }
}

// MARK: - Rows

private struct DevDataRow: View {
    @Environment(AppModel.self) private var model
    let measurement: DevDataMeasurement
    let isSelected: Bool

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            Group {
                if DevDataSelection.isCleanable(measurement), model.mac.inUse[measurement.id] == nil {
                    Toggle(isOn: Binding(get: { isSelected }, set: { _ in model.developerData.toggleClean(measurement.id) })) {
                        Text("Clean \(measurement.target.name)")
                    }
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(isSelected ? "Selected — untick to leave it" : "Tick to include it in Clean")
                } else {
                    Color.clear
                }
            }
            .frame(width: 18)
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(measurement.target.name)
                    .font(.body.weight(.medium))
                Text(measurement.target.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: BSSpacing.m)
            VStack(alignment: .trailing, spacing: BSSpacing.xxs) {
                SizeLabel(bytes: measurement.freeableBytes)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(measurement.target.cleaning == .informational ? AnyShapeStyle(.secondary) : AnyShapeStyle(BSColor.accent))
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Group {
                if measurement.target.cleaning == .informational {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting(measurement.locations)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .help("Show in Finder")
                } else {
                    Button("Clean…") { model.cleanDeveloperData(measurement, level: measurement.oneClickLevel) }
                        .disabled(measurement.keepInUseBytes == 0 && measurement.freeableBytes == 0)
                        .help("Review exactly what this cleans, then run it")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(width: 70, alignment: .trailing)
        }
        .padding(.vertical, BSSpacing.xxs)
    }

    private var caption: String {
        if let user = model.mac.inUse[measurement.id] { return user.canQuit ? "\(user.name) is open" : "\(user.name) is running" }
        if let note = measurement.note, measurement.freeableBytes == 0 { return note }
        if let grew = model.developerData.growth[measurement.id], grew >= 500_000_000 {
            return "+\(branchSpaceFormatBytes(UInt64(grew))) this week"
        }
        if measurement.target.probe == .simulatorRuntimes { return "Unused ones deleted with simctl" }
        return switch measurement.target.cleaning {
        case .toolCommands: "Its own clean command"
        case .trash: "To the Trash, with Put Back"
        case .informational: "Your data · shown only"
        }
    }
}

// MARK: - Inspector

/// One cleaning level in the inspector: its commands, and Run (Pro) or copy (Free).
private struct DevDataLevelRow: View {
    @Environment(AppModel.self) private var model
    let measurement: DevDataMeasurement
    let level: DevDataCleanLevel
    let commands: [ToolCommand]

    var body: some View {
        VStack(alignment: .leading, spacing: BSSpacing.xs) {
            HStack {
                Text(commands.count == 1 && measurement.target.cleaning.commands(for: .keepInUse) == nil ? "Clean" : level.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                // The badge sits beside the button: inside a small button's label it was clipped.
                if !model.isPro { ProBadge() }
                Button("Run…") {
                    model.cleanDeveloperData(measurement, level: level)
                }
                .controlSize(.small)
                .disabled(model.developerData.isScanning && measurement.freeableBytes == 0)
            }
            CommandField(command: commands.map(\.display).joined(separator: "\n"))
        }
    }
}

/// One level of an item-by-item cleanup (to the Trash, or simulator runtimes): what would go, and Run (Pro).
private struct DevDataItemsLevelRow: View {
    @Environment(AppModel.self) private var model
    let measurement: DevDataMeasurement
    let level: DevDataCleanLevel
    let items: [DevDataItem]

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(measurement.items(for: .everything) == nil ? "Clean" : level.title)
                    .font(.subheadline.weight(.medium))
                Text("\(items.count) \(items.count == 1 ? "item" : "items") · \(branchSpaceFormatBytes(items.reduce(0) { $0 + $1.freeableBytes }))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if !model.isPro { ProBadge() }
            Button("Run…") {
                model.cleanDeveloperData(measurement, level: level)
            }
            .controlSize(.small)
            .disabled(model.developerData.isScanning)
        }
    }
}

/// Every item of a target, largest first, with why it stays when keeping what's in use.
private struct DevDataItemsList: View {
    let items: [DevDataItem]
    /// Item lists can run into the thousands (Codex days); the largest ones are what matter.
    private let shown = 50

    var body: some View {
        DisclosureGroup("What's inside (\(items.count))") {
            ForEach(items.prefix(shown)) { item in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Text(item.keepReason.map { "Kept · \($0)" } ?? "Goes")
                            .font(.caption)
                            .foregroundStyle(item.keepReason == nil ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.secondary))
                    }
                    Spacer()
                    Text(branchSpaceFormatBytes(item.freeableBytes)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if items.count > shown {
                Text("and \(items.count - shown) smaller ones").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct DevDataInspector: View {
    let measurement: DevDataMeasurement

    var body: some View {
        let target = measurement.target
        Form {
            Section {
                VStack(alignment: .leading, spacing: BSSpacing.s) {
                    Label(target.category.displayName, systemImage: target.category.symbol)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(target.name)
                        .font(.title3.weight(.semibold))
                        .bsRounded()
                    Text(target.summary)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LabeledContent("Could come back", value: branchSpaceFormatBytes(measurement.freeableBytes))
                    .monospacedDigit()
                // Docker reports what's inside its virtual disk; its folder is never measured.
                LabeledContent(measurement.target.probe == .docker ? "Inside Docker's disk" : "On disk",
                               value: branchSpaceFormatBytes(measurement.onDiskBytes))
                    .monospacedDigit()
                if measurement.target.probe != .docker, measurement.onDiskBytes > measurement.freeableBytes + 50_000_000 {
                    Text("Some of it shares disk blocks with copies elsewhere (APFS clones), so removing it frees less than its size.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let note = measurement.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if measurement.isPartial {
                    Text("Some folders inside couldn't be read, so these figures may be low.")
                        .font(.caption)
                        .foregroundStyle(BSColor.warning)
                }
            }

            Section("Why it's safe") {
                Text(target.whySafe).fixedSize(horizontal: false, vertical: true)
            }

            switch target.cleaning {
            case .toolCommands where target.probe == .simulatorRuntimes:
                itemsSection(footer: "Permanent. Xcode downloads a runtime again when you need it.")
            case .trash:
                itemsSection(footer: "Items go to the Trash, with Put Back. The space comes back once they're deleted from the Trash.")
            case .toolCommands:
                Section {
                    ForEach(DevDataCleanLevel.allCases, id: \.self) { level in
                        if let commands = target.cleaning.commands(for: level) {
                            DevDataLevelRow(measurement: measurement, level: level, commands: commands)
                        }
                    }
                } header: {
                    Text("How to clean")
                } footer: {
                    Text("Permanent — it downloads again when needed. You can also copy the commands and run them in Terminal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .informational:
                Section("Why BranchSpace doesn't clean it") {
                    Text("It holds your data or another app manages it. Clean it with the tool or app that owns it.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Afterwards") {
                Text(target.restore).fixedSize(horizontal: false, vertical: true)
            }

            Section("Location") {
                ForEach(measurement.locations, id: \.self) { location in
                    HStack {
                        Text(branchSpaceCompactPath(location))
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([location])
                        } label: {
                            Image(systemName: "arrow.right.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Reveal in Finder")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private extension DevDataInspector {
    @ViewBuilder
    func itemsSection(footer: String) -> some View {
        Section {
            let levels = DevDataCleanLevel.allCases.compactMap { level in measurement.items(for: level).map { (level, $0) } }
            if levels.isEmpty {
                Text("Nothing needs to go right now.").foregroundStyle(.secondary)
            }
            ForEach(levels, id: \.0) { level, items in
                DevDataItemsLevelRow(measurement: measurement, level: level, items: items)
            }
            if !measurement.items.isEmpty {
                DevDataItemsList(items: measurement.items)
            }
        } header: {
            Text("How to clean")
        } footer: {
            Text(footer).font(.caption).foregroundStyle(.secondary)
        }
    }
}
