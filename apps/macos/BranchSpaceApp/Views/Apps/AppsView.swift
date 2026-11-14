import AppKit
import SwiftUI
import DeveloperData

/// Installed apps by when you last used them, with everything they keep in your Library, folders left by apps you
/// removed, and installers in Downloads. Nothing is pre-selected; what you choose moves to the Trash, where Finder's
/// Put Back restores it.
struct AppsView: View {
    @Environment(AppModel.self) private var model
    /// Opens on "Not used 30+ days", as in the v2 board; "All N apps" clears it.
    @State private var segment: AppsSegment? = .idle
    @State private var focusedID: String?
    @State private var confirming = false

    var body: some View {
        @Bindable var model = model
        content
            .bsPage()
            .bsActionBar(count: selectedCount == 1 ? "1 selected" : "\(selectedCount) selected",
                         note: "Apps go to the Trash with their Library data. Put Back in Finder restores both.",
                         title: "Move to Trash · \(branchSpaceFormatBytes(selectedBytes))",
                         isEnabled: selectedCount > 0 && !runningSelected) { confirming = true }
            .inspector(isPresented: $model.isInspectorPresented) {
                Group {
                    if let app = focusedApp {
                        AppInspector(app: app, isRunning: model.mac.isRunning(app),
                                     weeks: AppsPage.weeklyDays(model.trends.appUseDays[app.url.path] ?? [], now: Date()),
                                     hasHistory: AppsPage.hasHistory(since: model.trends.free.map(\.date).min(), now: Date()))
                    } else {
                        ContentUnavailableView("No Selection", systemImage: "square.grid.2x2",
                                               description: Text("Select an app to see how often you open it and where it keeps data."))
                    }
                }
                .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
            }
            .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
                Button("Move to Trash", role: .destructive) {
                    model.moveToTrash(apps: selectedApps, leftovers: selectedLeftovers, installers: selectedInstallers)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(confirmMessage)
            }
            .task { model.mac.inventory == nil ? model.mac.refreshApps() : model.mac.refreshRunningApps() }
            .onChange(of: model.mac.appsFilter, initial: true) { _, filter in open(filter) }
            .toolbar {
                if let count = model.mac.inventory?.apps.count {
                    ToolbarItem {
                        Button("All \(count) as a list") { withAnimation(BSMotion.snappy) { segment = nil } }
                            .disabled(segment == nil)
                            .help("Every app, largest first")
                    }
                }
                ToolbarItem {
                    Button { model.mac.refreshApps() } label: { Label("Read Again", systemImage: "arrow.clockwise") }
                        .disabled(model.mac.isReadingApps)
                        .help("Read installed apps and their data again")
                }
            }
    }

    /// A link from My Mac ("Review") opens a part of the page, then the filter goes back to `.all` so the next link
    /// works too. Linked apps are focused, never ticked.
    private func open(_ filter: AppsFilter) {
        guard filter != .all else { return }
        if case .app(let id) = filter {
            segment = nil
            focusedID = id
        } else {
            segment = AppsSegment(filter: filter)
        }
        model.mac.appsFilter = .all
    }

    @ViewBuilder
    private var content: some View {
        if let inventory = model.mac.inventory {
            if inventory.apps.isEmpty && inventory.leftovers.isEmpty && inventory.installers.isEmpty {
                BSEmptyState(title: "No apps found", systemImage: "square.grid.2x2",
                             detail: "BranchSpace found no apps in Applications, no leftover Library folders and no installers in Downloads.",
                             actionTitle: "Read Again") { model.mac.refreshApps() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: BSSpacing.l) {
                        if !model.mac.hasFullDiskAccess { accessCard }
                        recencyCard(inventory)
                        if showsApps { appsCard }
                        if segment == .leftovers || (showsApps && !inventory.leftovers.isEmpty) { leftoversCard(inventory.leftovers) }
                        if segment == .installers || (showsApps && !inventory.installers.isEmpty) { installersCard(inventory.installers) }
                    }
                    .frame(maxWidth: 980)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
        } else {
            ProgressView("Reading your apps…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Cards

    private var accessCard: some View {
        HStack(spacing: BSSpacing.m) {
            IconTile(symbol: "lock.shield", color: BSKindColor.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Some Library folders can't be measured").font(BSType.bodyMedium)
                Text("Without Full Disk Access, other apps' containers and Downloads read as empty, so data sizes may be low and installers may be missing.")
                    .font(BSType.meta).foregroundStyle(.secondary)
            }
            Spacer(minLength: BSSpacing.m)
            Button("Open Settings") { model.openFullDiskAccessSettings() }
        }
        .bsCard(padding: 14)
    }

    private func recencyCard(_ inventory: AppInventory) -> some View {
        let parts = AppsPage.parts(inventory, now: Date())
        let total = parts.reduce(0) { $0 + $1.value }
        // "Other apps" is locked, as on the board: "All N as a list" shows them.
        let selection = Binding<String?>(get: { segment?.rawValue }, set: { id in
            let picked = id.flatMap(AppsSegment.init(rawValue:))
            if picked != .other { segment = picked }
        })
        return VStack(alignment: .leading, spacing: BSSpacing.m) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { recencyTitle(total); Spacer(); recencyHint }
                VStack(alignment: .leading, spacing: 4) { recencyTitle(total); recencyHint }
            }
            ProportionBar(parts: parts.filter { $0.value > 0 }, height: 26, selection: selection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: BSSpacing.s, alignment: .leading)], alignment: .leading, spacing: BSSpacing.s) {
                ForEach(parts) { part in
                    BSChip(title: "\(part.label)  \(branchSpaceFormatBytes(UInt64(part.value)))", color: part.color, isOn: selection.wrappedValue == part.id) {
                        withAnimation(BSMotion.snappy) { selection.wrappedValue = selection.wrappedValue == part.id ? nil : part.id }
                    }
                    .disabled(part.id == AppsSegment.other.rawValue)
                    .help(part.id == AppsSegment.other.rawValue
                          ? "Apps that come with macOS and apps under \(branchSpaceFormatBytes(MacCleanupPlanner.appMinimumBytes)). \"All as a list\" shows them." : "")
                    .monospacedDigit()
                }
            }
        }
        .bsCard()
    }

    private func recencyTitle(_ total: Double) -> some View {
        Text("\(branchSpaceFormatBytes(UInt64(total))), by when you last used it").font(BSType.section).monospacedDigit()
    }

    private var recencyHint: some View {
        Text("Click a part to see what is in it").font(BSType.meta).foregroundStyle(.secondary)
    }

    private var showsApps: Bool { segment.map { !$0.isSection } ?? true }

    private var shownApps: [InstalledApp] {
        let now = Date()
        return (model.mac.inventory?.apps ?? [])
            .filter { app in segment.map { AppsSegment.of(app, now: now) == $0 } ?? true }
            .sorted { $0.totalBytes > $1.totalBytes }
    }

    private var appsCard: some View {
        let apps = shownApps
        let largest = apps.map(\.totalBytes).max() ?? 1
        return VStack(alignment: .leading, spacing: BSSpacing.m) {
            HStack {
                Text(segment?.label ?? "All apps").font(BSType.title)
                Spacer()
                legendDot("App", BSKindColor.apps)
                legendDot("Its data", BSKindColor.appData)
            }
            if apps.isEmpty {
                Text("No apps here.").font(BSType.meta).foregroundStyle(.secondary)
            } else {
                BSList {
                    ForEach(apps) { app in appRow(app, largest: largest) }
                }
            }
        }
        .bsCard()
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(title).font(BSType.caption).foregroundStyle(.secondary)
        }
    }

    private func appRow(_ app: InstalledApp, largest: UInt64) -> some View {
        let running = model.mac.isRunning(app)
        let offered = AppsPage.isOffered(app)
        let detail = running ? "Open now — quit it first" : offered ? AppsPage.lastUsedText(app, now: Date()) : "Part of macOS — not offered"
        return HStack(spacing: BSSpacing.m) {
            Toggle("Select \(app.name)", isOn: checked(app.id))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(running || !offered)
                .help(running ? "Quit \(app.name) first." : offered ? "" : "Apps that come with macOS aren't offered.")
            Button { focusedID = app.id } label: {
                HStack(spacing: BSSpacing.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(BSType.bodyMedium).lineLimit(1)
                        Text(detail).font(BSType.meta).monospacedDigit()
                            .foregroundStyle(!running && AppsSegment.of(app, now: Date()) == .idle ? BSKindColor.warning : .secondary)
                    }
                    Spacer(minLength: BSSpacing.m)
                    SplitBar(app: app.bundleBytes, data: app.dataBytes, largest: largest)
                    Text(branchSpaceFormatBytes(app.totalBytes)).font(BSType.bodyMedium).monospacedDigit().frame(minWidth: 64, alignment: .trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(app.name), \(detail), \(branchSpaceFormatBytes(app.totalBytes))")
            .accessibilityHint("Shows it in the inspector")
            .accessibilityAddTraits(focusedApp?.id == app.id ? .isSelected : [])
        }
        .padding(.vertical, 8)
        .background(focusedApp?.id == app.id ? Color.primary.opacity(0.06) : .clear)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
        }
    }

    private func leftoversCard(_ leftovers: [AppLeftover]) -> some View {
        let largest = leftovers.map(\.bytes).max() ?? 1
        return VStack(alignment: .leading, spacing: BSSpacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Leftovers").font(BSType.title)
                Text("Library folders no installed app claims. They go to the Trash, with Put Back.").font(BSType.meta).foregroundStyle(.secondary)
            }
            if leftovers.isEmpty {
                if model.mac.hasFullDiskAccess {
                    Text("Every big folder in your Library belongs to an app that's installed.").font(BSType.meta).foregroundStyle(.secondary)
                } else {
                    needsAccess("None found, but without Full Disk Access BranchSpace can't see most of your Library.")
                }
            } else {
                BSList {
                    ForEach(leftovers) { item in
                        fileRow(id: item.id, url: item.url, name: item.name, symbol: "questionmark.folder",
                                detail: [item.kind, item.lastModified.map { "changed " + branchSpaceActivity($0) }].compactMap { $0 }.joined(separator: " · "),
                                bytes: item.bytes, largest: largest)
                    }
                }
            }
        }
        .bsCard()
    }

    private func installersCard(_ installers: [DownloadedInstaller]) -> some View {
        let largest = installers.map(\.bytes).max() ?? 1
        let ids = Set(installers.map(\.id))
        let allPicked = !ids.isEmpty && ids.isSubset(of: model.mac.appSelection)
        return VStack(alignment: .leading, spacing: BSSpacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Installers").font(BSType.title)
                    Text(installers.isEmpty
                         ? "No disk images or packages in Downloads."
                         : "\(installers.count) disk image\(installers.count == 1 ? "" : "s") and package\(installers.count == 1 ? "" : "s") in Downloads. Once an app is installed, its installer only takes space.")
                        .font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if !installers.isEmpty {
                    Button(allPicked ? "Deselect All" : "Select All") {
                        if allPicked { model.mac.appSelection.subtract(ids) } else { model.mac.appSelection.formUnion(ids) }
                    }
                    .buttonBorderShape(.capsule)
                }
            }
            if installers.isEmpty && !model.mac.hasFullDiskAccess {
                needsAccess("None found, but without Full Disk Access BranchSpace can't read Downloads.")
            }
            if !installers.isEmpty {
                BSList {
                    ForEach(installers) { item in
                        fileRow(id: item.id, url: item.url, name: item.url.lastPathComponent, symbol: "opticaldiscdrive",
                                detail: item.downloadedAt.map { "Downloaded " + branchSpaceActivity($0) } ?? "In Downloads",
                                bytes: item.bytes, largest: largest)
                    }
                }
            }
        }
        .bsCard()
    }

    private func needsAccess(_ text: String) -> some View {
        HStack(spacing: BSSpacing.m) {
            Image(systemName: "lock.shield").foregroundStyle(BSKindColor.warning)
            Text(text).font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: BSSpacing.s)
            Button("Open Settings") { model.openFullDiskAccessSettings() }
        }
    }

    private func fileRow(id: String, url: URL, name: String, symbol: String, detail: String, bytes: UInt64, largest: UInt64) -> some View {
        HStack(spacing: BSSpacing.m) {
            Toggle("Select \(name)", isOn: checked(id)).toggleStyle(.checkbox).labelsHidden()
            IconTile(symbol: symbol, color: BSKindColor.system, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(BSType.bodyMedium).lineLimit(1).truncationMode(.middle)
                Text(detail).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            .help(url.path)
            Spacer(minLength: BSSpacing.m)
            SplitBar(app: bytes, data: 0, largest: largest, color: BSKindColor.system)
            Text(branchSpaceFormatBytes(bytes)).font(BSType.bodyMedium).monospacedDigit().frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    private func checked(_ id: String) -> Binding<Bool> {
        Binding(get: { model.mac.appSelection.contains(id) },
                set: { if $0 { model.mac.appSelection.insert(id) } else { model.mac.appSelection.remove(id) } })
    }

    // MARK: Selection

    private var focusedApp: InstalledApp? {
        let apps = model.mac.inventory?.apps ?? []
        return apps.first { $0.id == focusedID } ?? (showsApps ? shownApps.first : nil)
    }

    private var selectedApps: [InstalledApp] {
        let ids = model.mac.appSelection
        return (model.mac.inventory?.apps ?? []).filter { ids.contains($0.id) && AppsPage.isOffered($0) }
    }
    private var selectedLeftovers: [AppLeftover] {
        let ids = model.mac.appSelection
        return (model.mac.inventory?.leftovers ?? []).filter { ids.contains($0.id) }
    }
    private var selectedInstallers: [DownloadedInstaller] {
        let ids = model.mac.appSelection
        return (model.mac.inventory?.installers ?? []).filter { ids.contains($0.id) }
    }
    private var runningSelected: Bool { selectedApps.contains { model.mac.isRunning($0) } }
    private var selectedCount: Int { selectedApps.count + selectedLeftovers.count + selectedInstallers.count }
    private var selectedBytes: UInt64 {
        selectedApps.reduce(0) { $0 + $1.totalBytes } + selectedLeftovers.reduce(0) { $0 + $1.bytes } + selectedInstallers.reduce(0) { $0 + $1.bytes }
    }

    private var confirmTitle: String { "Move \(selectedCount) item\(selectedCount == 1 ? "" : "s") (\(branchSpaceFormatBytes(selectedBytes))) to the Trash?" }

    private var confirmMessage: String {
        var lines: [String] = []
        if !selectedApps.isEmpty {
            lines.append("Apps: \(selectedApps.map(\.name).joined(separator: ", ")), with the data they keep in your Library (settings, caches, containers).")
        }
        if !selectedLeftovers.isEmpty { lines.append("Folders: \(selectedLeftovers.map(\.name).joined(separator: ", ")).") }
        if !selectedInstallers.isEmpty { lines.append("Installers: \(selectedInstallers.map { $0.url.lastPathComponent }.joined(separator: ", ")).") }
        lines.append("Everything goes to the Trash, so Put Back in Finder restores it. The space comes back when you empty the Trash.")
        return lines.joined(separator: "\n\n")
    }
}

// MARK: - Presentation

/// The parts of the recency bar: apps by when they were last used, then leftovers and installers.
enum AppsSegment: String, CaseIterable, Identifiable {
    case week, month, idle, leftovers, installers, other

    var id: String { rawValue }
    var isSection: Bool { self == .leftovers || self == .installers }

    var label: String {
        switch self {
        case .week: "Used this week"
        case .month: "Used this month"
        case .idle: "Not used 30+ days"
        case .leftovers: "Leftovers"
        case .other: "Other apps"
        case .installers: "Installers"
        }
    }

    var color: Color {
        switch self {
        case .week: BSKindColor.free
        case .month: BSKindColor.apps
        case .idle: BSKindColor.warning
        case .leftovers: BSKindColor.devTools
        case .installers: BSKindColor.homebrew
        case .other: BSKindColor.system
        }
    }

    /// "Not used 30+ days" starts where My Mac's "Apps you may not need" does (`MacCleanupPlanner.idleDays`).
    static func of(_ app: InstalledApp, now: Date) -> AppsSegment {
        // As on the board and My Mac's suggestions: Apple's own apps and small ones aren't in the recency segments.
        guard AppsPage.isOffered(app), app.totalBytes >= MacCleanupPlanner.appMinimumBytes else { return .other }
        // Never seen in use counts as not used, as in `MacCleanupPlanner.unusedApps`.
        guard let days = app.idleDays(now: now) else { return .idle }
        switch days {
        case ..<7: return .week
        case ..<MacCleanupPlanner.idleDays: return .month
        default: return .idle
        }
    }

    /// Where a link from My Mac lands.
    init?(filter: AppsFilter) {
        switch filter {
        case .unused: self = .idle
        case .leftovers: self = .leftovers
        case .installers: self = .installers
        case .all, .app: return nil
        }
    }
}

enum AppsPage {
    /// Bytes per segment, in bar order, without empty app segments.
    static func parts(_ inventory: AppInventory, now: Date) -> [ChartPart] {
        var bytes: [AppsSegment: UInt64] = [.leftovers: inventory.leftoverBytes, .installers: inventory.installerBytes]
        var others = 0
        for app in inventory.apps {
            let segment = AppsSegment.of(app, now: now)
            bytes[segment, default: 0] += app.totalBytes
            if segment == .other { others += 1 }
        }
        return AppsSegment.allCases.compactMap { segment in
            // Leftovers and Installers stay, as on the board, even empty: their cards say why.
            guard let value = bytes[segment], value > 0 || segment.isSection else { return nil }
            let label = segment == .other ? "\(others) other app\(others == 1 ? "" : "s")" : segment.label
            return ChartPart(id: segment.rawValue, label: label, value: Double(value), color: segment.color)
        }
    }

    /// Apps that come with macOS (Apple's, not from the App Store) are never offered; Apple's App Store apps
    /// (iMovie, GarageBand…) can be downloaded again, so they are.
    static func isOffered(_ app: InstalledApp) -> Bool { !app.isApple || app.isAppStore }

    static func lastUsedText(_ app: InstalledApp, now: Date) -> String {
        guard let days = app.idleDays(now: now) else { return "Never seen in use" }
        let when = days == 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
        return "Last used " + (app.lastUsedIsEstimate ? "about " : "") + when
    }

    /// Days seen in use per week over the last 12 weeks, oldest first; the last entry is the past 7 days.
    static func weeklyDays(_ days: Set<Date>, now: Date, calendar: Calendar = .current) -> [Int] {
        let today = calendar.startOfDay(for: now)
        var weeks = Array(repeating: 0, count: 12)
        for day in days {
            guard let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: today).day, ago >= 0, ago < 84 else { continue }
            weeks[11 - ago / 7] += 1
        }
        return weeks
    }

    /// The usage chart needs two weeks of BranchSpace's own history (its daily samples started then).
    static func hasHistory(since start: Date?, now: Date) -> Bool {
        guard let start else { return false }
        return now.timeIntervalSince(start) >= 14 * 86_400
    }
}

/// App vs its data, scaled to the biggest row so rows compare.
private struct SplitBar: View {
    let app: UInt64
    let data: UInt64
    let largest: UInt64
    var color: Color = BSKindColor.apps
    private let width: CGFloat = 120

    var body: some View {
        let scale = width / CGFloat(max(largest, 1))
        HStack(spacing: 1) {
            Rectangle().fill(color).frame(width: max(CGFloat(app) * scale, app > 0 ? 2 : 0))
            if data > 0 { Rectangle().fill(BSKindColor.appData).frame(width: max(CGFloat(data) * scale, 2)) }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: 6)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - Inspector

/// One app: how often it's opened, how big each part is, and where it keeps data.
private struct AppInspector: View {
    let app: InstalledApp
    let isRunning: Bool
    /// Days seen in use per week, oldest first.
    let weeks: [Int]
    let hasHistory: Bool

    private var daysTotal: Int { weeks.reduce(0, +) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: BSSpacing.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: BSSpacing.xxs) {
                        Text(app.name).font(BSType.section)
                        Text(AppsPage.lastUsedText(app, now: Date())).font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                if app.lastUsedIsEstimate {
                    Text("macOS didn't record when this app was opened, so this is when its data last changed.")
                        .font(BSType.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                if hasHistory {
                    usageChart
                } else {
                    Text("Collecting history — BranchSpace notes the last-used day each time it reads your apps.")
                        .font(BSType.meta).foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text("Days opened · last 12 weeks")
                    Spacer()
                    if hasHistory { Text(daysTotal == 1 ? "1 day" : "\(daysTotal) days").monospacedDigit() }
                }
            }
            Section("Size") {
                LabeledContent("The app") { SizeLabel(bytes: app.bundleBytes) }
                ForEach(AppInspector.groups(app.dataLocations), id: \.title) { group in
                    LabeledContent(group.title) { SizeLabel(bytes: group.bytes) }
                }
                LabeledContent("Total") { SizeLabel(bytes: app.totalBytes).fontWeight(.semibold) }
            }
            Section("Where it lives") {
                LocationRow(url: app.url, kind: "The app", bytes: app.bundleBytes)
                ForEach(app.dataLocations) { location in
                    LocationRow(url: location.url, kind: location.kind, bytes: location.bytes)
                }
            }
            Section {
                Text(note).font(BSType.meta).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var usageChart: some View {
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { index, days in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(days > 0 ? BSColor.accent : Color.primary.opacity(0.1))
                        .frame(height: max(3, CGFloat(days) / 7 * 56))
                        .frame(maxWidth: .infinity)
                        .help("\(11 - index == 0 ? "This week" : "\(11 - index) week\(11 - index == 1 ? "" : "s") ago"): \(days) of 7 days")
                }
            }
            .frame(height: 56, alignment: .bottom)
            HStack {
                Text("12 weeks ago")
                Spacer()
                Text("This week")
            }
            .font(BSType.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Opened on \(daysTotal) day\(daysTotal == 1 ? "" : "s") in the last 12 weeks")
    }

    private var note: String {
        if isRunning { return "\(app.name) is open now. Quit it before moving it to the Trash." }
        if !AppsPage.isOffered(app) { return "\(app.name) comes with macOS, so BranchSpace doesn't offer to remove it." }
        if hasHistory && daysTotal <= 2 {
            return "Opened on \(daysTotal == 0 ? "no day" : daysTotal == 1 ? "1 day" : "\(daysTotal) days") in 12 weeks. Moving it to the Trash takes the app and its data; Put Back restores both."
        }
        return "Moving it to the Trash takes the app and every folder below. Put Back in Finder restores them."
    }

    /// Data sizes by kind: Application Support & caches, containers, preferences, the rest.
    static func groups(_ locations: [AppDataLocation]) -> [(title: String, bytes: UInt64)] {
        func title(_ kind: String) -> String {
            switch kind {
            case "Application Support", "Caches": "Application Support & caches"
            case "Container", "Group Container": "Containers"
            case "Preferences": "Preferences"
            default: "Logs & other"
            }
        }
        let order = ["Application Support & caches", "Containers", "Preferences", "Logs & other"]
        let sums = Dictionary(locations.map { (title($0.kind), $0.bytes) }, uniquingKeysWith: +)
        return order.compactMap { name in sums[name].map { (name, $0) } }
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
                .accessibilityLabel("Show \(kind) in Finder")
        }
    }
}
