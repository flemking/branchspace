import AppKit
import SwiftUI
import DeveloperData

/// Everything developer tools keep outside your projects, measured honestly: what it is, what could come back, and how.
struct DeveloperDataView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var data = model.developerData
        @Bindable var model = model
        List(selection: $data.selection) {
            Section {
                DevDataHero()
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: BSSpacing.l, leading: BSSpacing.l, bottom: BSSpacing.s, trailing: BSSpacing.l))
                if let memory = data.memory, memory.onDiskBytes >= 1_000_000_000 {
                    MemoryOnDiskCard(memory: memory)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: BSSpacing.s, leading: BSSpacing.l, bottom: BSSpacing.s, trailing: BSSpacing.l))
                }
                if model.trashedBytes > 0 {
                    BranchSpaceTrashCard()
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: BSSpacing.s, leading: BSSpacing.l, bottom: BSSpacing.s, trailing: BSSpacing.l))
                }
            }

            if data.measurements.isEmpty {
                Section {
                    PlaceholderRows(count: 6)
                        .listRowSeparator(.hidden)
                }
            }

            ForEach(data.sections, id: \.category) { section in
                Section {
                    ForEach(section.items) { measurement in
                        DevDataRow(measurement: measurement)
                            .tag(measurement.id)
                    }
                } header: {
                    Label(section.category.displayName, systemImage: section.category.symbol)
                }
            }
        }
        .listStyle(.inset)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .inspector(isPresented: $model.isInspectorPresented) {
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

// MARK: - Hero

/// The headline: what could come back, how much developer data there is, and where it sits.
private struct DevDataHero: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let data = model.developerData
        VStack(alignment: .leading, spacing: BSSpacing.l) {
            HStack(alignment: .firstTextBaseline, spacing: BSSpacing.m) {
                VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                    Text("Up to")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    SizeLabel(bytes: data.cleanableBytes)
                        .bsHeroNumeral()
                        .foregroundStyle(BSColor.accent)
                    Text(data.isScanning ? "in caches, models and tool data found so far" : "in caches, models and tool data you could clean")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if data.isScanning {
                    ProgressView().controlSize(.small)
                }
            }
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: BSSpacing.s) {
                Button {
                    model.cleanAllDeveloperData()
                } label: {
                    Text(keepInUse > 0 ? "Clean All \(branchSpaceFormatBytes(keepInUse))" : "Clean All")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .padding(.horizontal, BSSpacing.s)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(keepInUse == 0 || data.isScanning || model.relief.phase == .running)
                .help("Clean every item below that can be cleaned, keeping what's in use, one after another.")
                if !model.isPro { ProBadge() }
                Text("Or use Clean… on a row to choose what goes.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            StorageBar(segments: segments, height: 10) { segment in
                model.developerData.selection = model.developerData.sections
                    .first { $0.category.rawValue == segment.id }?.items.first?.id
            }
        }
        .bsGlassPanel()
        .bsAnimation(BSMotion.hero, value: data.cleanableBytes)
    }

    /// What Clean All gives back: each target keeping what's in use.
    private var keepInUse: UInt64 {
        model.developerData.measurements.filter { $0.target.cleaning != .informational }.reduce(0) { $0 + $1.keepInUseBytes }
    }

    private var summary: String {
        let data = model.developerData
        var parts = ["\(branchSpaceFormatBytes(data.totalOnDiskBytes)) of developer data outside your projects"]
        if let storage = model.volumeStorage { parts.append("\(branchSpaceFormatBytes(storage.availableBytes)) free on this disk") }
        return parts.joined(separator: " · ") + ". Cleaning keeps what's in use — your default versions, the newest browsers, recent sessions — so what comes back is usually less. Your settings and history are never touched."
    }

    private var segments: [StorageSegment] {
        let palette: [Color] = [BSColor.accent, BSColor.recent, BSColor.active, BSColor.warning, BSColor.hibernated, BSColor.protected, BSColor.kept, BSColor.danger]
        return model.developerData.bytesByCategory.enumerated().map { index, entry in
            StorageSegment(id: entry.category.rawValue, label: entry.category.displayName, bytes: entry.bytes, color: palette[index % palette.count], isSelectable: true)
        }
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

    var body: some View {
        HStack(spacing: BSSpacing.m) {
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
                    Button("Clean…") { model.cleanDeveloperData(measurement, level: .keepInUse) }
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
