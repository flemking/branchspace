import AppKit
import SwiftUI
import DeveloperData

/// Installed apps with everything they keep in your Library, folders left by apps you removed, and installers in
/// Downloads. What you choose moves to the Trash, where Finder's Put Back restores it.
struct AppsView: View {
    @Environment(AppModel.self) private var model
    @State private var appOrder = [KeyPathComparator(\InstalledApp.totalBytes, order: .reverse)]
    @State private var confirming = false

    private var section: AppsSection {
        switch model.mac.appsFilter {
        case .leftovers: .leftovers
        case .installers: .installers
        case .unused: .unused
        case .all, .app: .all
        }
    }

    var body: some View {
        @Bindable var mac = model.mac
        @Bindable var model = model
        VStack(spacing: 0) {
            Picker("Show", selection: Binding(get: { section }, set: { mac.appsFilter = $0.filter; mac.appSelection = [] })) {
                ForEach(AppsSection.allCases) { section in
                    Text(title(for: section)).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, BSSpacing.l)
            .padding(.vertical, BSSpacing.m)

            Group {
                if mac.inventory == nil {
                    VStack { ProgressView("Reading your apps…") }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch section {
                    case .all, .unused: appsTable
                    case .leftovers: leftoversTable
                    case .installers: installersTable
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .bsBottomBar { bottomBar }
        .inspector(isPresented: $model.isInspectorPresented) {
            Group {
                if section == .all || section == .unused, let app = selectedApps.first, selectedApps.count == 1 {
                    AppInspector(app: app, isRunning: mac.isRunning(app))
                } else {
                    ContentUnavailableView("No Selection", systemImage: "square.grid.2x2",
                                           description: Text("Select an app to see where it keeps data and how big each part is."))
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { moveSelection() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .task { mac.inventory == nil ? mac.refreshApps() : mac.refreshRunningApps() }
        .toolbar {
            ToolbarItem {
                Button { mac.refreshApps() } label: { Label("Read Again", systemImage: "arrow.clockwise") }
                    .disabled(mac.isReadingApps)
                    .help("Read installed apps and their data again")
            }
        }
    }

    // MARK: Tables

    private var shownApps: [InstalledApp] {
        model.mac.apps(for: section == .unused ? .unused : .all).sorted(using: appOrder)
    }

    private var appsTable: some View {
        @Bindable var mac = model.mac
        return Table(shownApps, selection: $mac.appSelection, sortOrder: $appOrder) {
            TableColumn("App", value: \.name) { app in
                HStack(spacing: BSSpacing.s) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                        .resizable()
                        .frame(width: 20, height: 20)
                    Text(app.name).lineLimit(1)
                    if mac.isRunning(app) {
                        Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(BSColor.active).help("Open now")
                    }
                    if app.isApple { Text("Apple").font(.caption).foregroundStyle(.tertiary) }
                }
            }
            .width(min: 180, ideal: 240)
            TableColumn("Last Used", value: \.lastUsedSortKey) { app in
                Text(lastUsed(app)).foregroundStyle(.secondary).monospacedDigit()
                    .help(app.lastUsedIsEstimate ? "macOS didn't record when it was opened; this is when its data last changed." : "When macOS last saw it opened.")
            }
            .width(min: 90, ideal: 120)
            TableColumn("App", value: \.bundleBytes) { app in SizeLabel(bytes: app.bundleBytes) }
                .width(min: 70, ideal: 80)
            TableColumn("Its Data", value: \.dataBytes) { app in SizeLabel(bytes: app.dataBytes).foregroundStyle(.secondary) }
                .width(min: 70, ideal: 80)
            TableColumn("Total", value: \.totalBytes) { app in SizeLabel(bytes: app.totalBytes).fontWeight(.semibold) }
                .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(ids.map { URL(fileURLWithPath: $0) }) }
            Button("Move to Trash…") { mac.appSelection = ids; confirming = true }
        }
    }

    private var leftoversTable: some View {
        @Bindable var mac = model.mac
        return Table(mac.inventory?.leftovers ?? [], selection: $mac.appSelection) {
            TableColumn("Folder") { item in
                Label(item.name, systemImage: "questionmark.folder").lineLimit(1).help(item.url.path)
            }
            .width(min: 200, ideal: 280)
            TableColumn("Where") { item in Text(item.kind).foregroundStyle(.secondary) }
                .width(min: 110, ideal: 140)
            TableColumn("Changed") { item in
                Text(item.lastModified.map { branchSpaceActivity($0) } ?? "—").foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Size") { item in SizeLabel(bytes: item.bytes).fontWeight(.semibold) }
                .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(ids.map { URL(fileURLWithPath: $0) }) }
        }
        .overlay {
            if (mac.inventory?.leftovers ?? []).isEmpty {
                BSEmptyState(title: "No leftovers", systemImage: "checkmark.circle",
                             detail: "Every big folder in your Library belongs to an app that's installed.")
            }
        }
    }

    private var installersTable: some View {
        @Bindable var mac = model.mac
        return Table(mac.inventory?.installers ?? [], selection: $mac.appSelection) {
            TableColumn("Installer") { item in
                Label(item.url.lastPathComponent, systemImage: "opticaldiscdrive").lineLimit(1).help(item.url.path)
            }
            .width(min: 220, ideal: 320)
            TableColumn("Downloaded") { item in
                Text(item.downloadedAt.map { branchSpaceActivity($0) } ?? "—").foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Size") { item in SizeLabel(bytes: item.bytes).fontWeight(.semibold) }
                .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(ids.map { URL(fileURLWithPath: $0) }) }
        }
        .overlay {
            if (mac.inventory?.installers ?? []).isEmpty {
                BSEmptyState(title: "No installers", systemImage: "checkmark.circle",
                             detail: "There are no .dmg or .pkg files in Downloads, or BranchSpace can't read Downloads.")
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: BSSpacing.m) {
            Text(selectionSummary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Button("Move to Trash…") { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(selectedBytes == 0 || runningSelected)
                .help(runningSelected ? "Quit the selected apps first." : "Move what's selected to the Trash. Finder's Put Back restores it.")
        }
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.s + 2)
    }

    private var selectedApps: [InstalledApp] {
        let ids = model.mac.appSelection
        return (model.mac.inventory?.apps ?? []).filter { ids.contains($0.id) }
    }
    private var selectedLeftovers: [AppLeftover] {
        let ids = model.mac.appSelection
        return section == .leftovers ? (model.mac.inventory?.leftovers ?? []).filter { ids.contains($0.id) } : []
    }
    private var selectedInstallers: [DownloadedInstaller] {
        let ids = model.mac.appSelection
        return section == .installers ? (model.mac.inventory?.installers ?? []).filter { ids.contains($0.id) } : []
    }
    private var appsInScope: [InstalledApp] { section == .all || section == .unused ? selectedApps : [] }
    private var runningSelected: Bool { appsInScope.contains { model.mac.isRunning($0) } }

    private var selectedBytes: UInt64 {
        appsInScope.reduce(0) { $0 + $1.totalBytes } + selectedLeftovers.reduce(0) { $0 + $1.bytes } + selectedInstallers.reduce(0) { $0 + $1.bytes }
    }
    private var selectedCount: Int { appsInScope.count + selectedLeftovers.count + selectedInstallers.count }

    private var selectionSummary: String {
        guard selectedCount > 0 else {
            switch section {
            case .all, .unused: return "Select apps to remove them with the data they keep."
            case .leftovers: return "Folders no installed app claims. Check each one before it goes."
            case .installers: return "Installers you've already used can go."
            }
        }
        return "\(selectedCount) selected · \(branchSpaceFormatBytes(selectedBytes))"
    }

    private var confirmTitle: String { "Move \(selectedCount) item\(selectedCount == 1 ? "" : "s") (\(branchSpaceFormatBytes(selectedBytes))) to the Trash?" }

    private var confirmMessage: String {
        var lines: [String] = []
        if !appsInScope.isEmpty {
            lines.append("Apps: \(appsInScope.map(\.name).joined(separator: ", ")), with the data they keep in your Library (settings, caches, containers).")
        }
        if !selectedLeftovers.isEmpty { lines.append("Folders: \(selectedLeftovers.map(\.name).joined(separator: ", ")).") }
        if !selectedInstallers.isEmpty { lines.append("Installers: \(selectedInstallers.map { $0.url.lastPathComponent }.joined(separator: ", ")).") }
        lines.append("Everything goes to the Trash, so Put Back in Finder restores it. The space comes back when you empty the Trash.")
        return lines.joined(separator: "\n\n")
    }

    private func moveSelection() {
        model.moveToTrash(apps: appsInScope, leftovers: selectedLeftovers, installers: selectedInstallers)
    }

    // MARK: Helpers

    private func title(for section: AppsSection) -> String {
        guard let inventory = model.mac.inventory else { return section.title }
        switch section {
        case .all: return "All Apps (\(inventory.apps.count))"
        case .unused: return "Not Used Lately (\(model.mac.apps(for: .unused).count))"
        case .leftovers: return "Leftovers (\(branchSpaceFormatBytes(inventory.leftoverBytes)))"
        case .installers: return "Installers (\(branchSpaceFormatBytes(inventory.installerBytes)))"
        }
    }

    private func lastUsed(_ app: InstalledApp) -> String {
        guard let date = app.lastUsed else { return "Unknown" }
        return branchSpaceActivity(date) + (app.lastUsedIsEstimate ? "*" : "")
    }
}

private enum AppsSection: String, CaseIterable, Identifiable {
    case all, unused, leftovers, installers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All Apps"
        case .unused: "Not Used Lately"
        case .leftovers: "Leftovers"
        case .installers: "Installers"
        }
    }
    var filter: AppsFilter {
        switch self {
        case .all: .all
        case .unused: .unused
        case .leftovers: .leftovers
        case .installers: .installers
        }
    }
}

extension InstalledApp {
    /// Unknown sorts as the oldest.
    var lastUsedSortKey: Date { lastUsed ?? .distantPast }
}

/// One app: what it is, where it keeps data and how big each part is.
private struct AppInspector: View {
    let app: InstalledApp
    let isRunning: Bool

    var body: some View {
        Form {
            Section {
                HStack(spacing: BSSpacing.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text(app.name).font(.title3.weight(.semibold)).bsRounded()
                        Text([app.version.map { "Version \($0)" }, app.isAppStore ? "App Store" : nil, app.isApple ? "Apple" : nil, isRunning ? "Open now" : nil]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Total") { SizeLabel(bytes: app.totalBytes).fontWeight(.semibold) }
                LabeledContent("Last used") {
                    Text(app.lastUsed.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "Unknown")
                }
                if app.lastUsedIsEstimate {
                    Text("macOS didn't record when this app was opened, so this is when its data last changed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Where it lives") {
                LocationRow(url: app.url, kind: "The app", bytes: app.bundleBytes)
                ForEach(app.dataLocations) { location in
                    LocationRow(url: location.url, kind: location.kind, bytes: location.bytes)
                }
            }
            Section {
                Text(isRunning
                     ? "Quit \(app.name) before moving it to the Trash."
                     : "Moving it to the Trash takes the app and every folder above. Put Back in Finder restores them.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct LocationRow: View {
    let url: URL
    let kind: String
    let bytes: UInt64

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                Text(kind)
                Text(branchSpaceCompactPath(url)).bsPath().foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            SizeLabel(bytes: bytes).foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Show in Finder")
        }
    }
}
