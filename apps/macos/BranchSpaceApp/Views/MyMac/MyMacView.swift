import AppKit
import SwiftUI
import DeveloperData
import ProServices

/// The whole Mac at a glance. Map: where the disk goes (ring + the selected kind), how free space moves, and what can
/// come back in three cards. List: the plan's rows by tier, with checkboxes, and every folder by size. One Clean Up for
/// what's selected (only the safe rows unless you change it), pinned to the bottom.
struct MyMacView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(KeepRunningCard.hiddenKey) private var hidesKeepRunning = false
    @AppStorage("BranchSpace.myMacMode") private var mode: BSViewMode = .map

    var body: some View {
        let plan = model.macPlan
        let selection = model.macSelection
        let ready = plan.selectedBytes(selection)
        let figure = MacPlan.figure(plan.selectedItems(selection))
        let running = model.relief.phase == .running
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // One request at a time: running by itself first, then the folders macOS protects.
                if !model.runsInBackground, !hidesKeepRunning {
                    KeepRunningCard(canDismiss: true)
                } else if let map = model.mac.map, !map.skipped.isEmpty, !model.mac.hasFullDiskAccess {
                    AccessBanner(skipped: map.skipped)
                }
                if mode == .map {
                    DiskCard(ready: ready)
                    if plan.isEmpty {
                        EmptyPlan()
                    } else {
                        PlanCards(plan: plan, selection: selection) { withAnimation(BSMotion.smooth) { mode = .list } }
                    }
                    FreeSpaceCard()
                } else if plan.isEmpty {
                    EmptyPlan()
                } else {
                    ForEach(MacPlanTier.allCases) { tier in
                        let items = plan.items(in: tier)
                        if !items.isEmpty {
                            TierSection(tier: tier, items: items, selection: selection)
                        }
                    }
                }
                if mode == .list, let map = model.mac.map {
                    SpaceMapSection(map: map)
                }
            }
            .padding(.horizontal, BSSpacing.xl)
            .padding(.top, BSSpacing.s)
            .padding(.bottom, BSSpacing.xxxl)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .bsPage()
        .bsActionBar(
            count: figure.map { "\($0) ready to clean" } ?? "Nothing selected",
            note: note(ready: ready, trash: plan.selectedTrashBytes(selection)),
            title: running ? "Cleaning…" : (ready > 0 ? "Clean Up \(branchSpaceFormatBytes(ready))" : "Clean Up"),
            isEnabled: !plan.selectedItems(selection).isEmpty && !running
        ) { model.cleanUpMac() }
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
            ToolbarItem { SmartCarePill() }
            ToolbarItem { BSViewModePicker(mode: $mode) }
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

private extension MyMacView {
    /// What the disk gets now, and what waits in the Trash.
    func note(ready: UInt64, trash: UInt64) -> String? {
        guard ready > 0, let storage = model.volumeStorage else { return nil }
        if trash > 0 { return "\(branchSpaceFormatBytes(ready - trash)) now, \(branchSpaceFormatBytes(trash)) once the Trash is emptied" }
        return "Afterwards \(branchSpaceFormatBytes(storage.availableBytes + ready)) free"
    }
}

/// Offers what makes BranchSpace work by itself, until it does.
struct KeepRunningCard: View {
    @Environment(AppModel.self) private var model
    var canDismiss = false
    static let hiddenKey = "BranchSpace.hidesKeepRunning"
    @AppStorage(KeepRunningCard.hiddenKey) private var isHidden = false

    var body: some View {
        if !model.runsInBackground, !(canDismiss && isHidden) {
            HStack(spacing: BSSpacing.m) {
                IconTile(symbol: "bolt.shield", color: BSKindColor.free, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let BranchSpace work by itself").font(BSType.bodyMedium)
                    Text(model.settings.loginItemProblem
                         ?? "It opens at login and stays in the menu bar, warns you before the disk fills, and prunes caches on Sundays while your Mac is idle.")
                        .font(BSType.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: BSSpacing.m)
                Button("Keep It Running") { model.keepRunning() }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                if canDismiss {
                    Button { withAnimation(BSMotion.snappy) { isHidden = true } } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Hide. It stays available in Smart Care.")
                        .accessibilityLabel("Hide this offer")
                }
            }
            .bsCard(radius: BSRadiusV2.list, padding: 14)
        }
    }
}

// MARK: - Category colors

/// The tile color for a plan row: the kind of storage it frees.
enum MacColor {
    static func color(for item: MacPlanItem) -> Color {
        if item.id.hasPrefix("projects") { return BSKindColor.builds }
        if item.id.hasPrefix("docker") { return BSKindColor.docker }
        if item.id == "trash" { return BSKindColor.danger }
        if item.id.hasPrefix("app") { return BSKindColor.apps }
        if item.id.hasPrefix("folder") { return BSKindColor.documents }
        switch item.symbol {
        case "hammer": return BSKindColor.apps
        case "shippingbox": return BSKindColor.homebrew
        case "cube", "chevron.left.forwardslash.chevron.right": return BSKindColor.docker
        case "wrench.and.screwdriver": return BSKindColor.system
        case "safari": return Color(nsColor: .systemCyan)
        case "brain": return BSKindColor.appData
        case "cpu": return BSKindColor.ai
        case "globe": return BSKindColor.documents
        default: return BSKindColor.devTools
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

/// "12%" of the disk; "<1%" for a sliver.
private func diskShare(_ bytes: UInt64, of total: UInt64) -> String {
    guard total > 0, bytes > 0 else { return "0%" }
    let percent = Double(bytes) / Double(total) * 100
    return percent < 1 ? "<1%" : "\(Int(percent.rounded()))%"
}

// MARK: - Toolbar

/// "Smart Care on · scanned 12 min ago", or a neutral "Smart Care off". Opens Smart Care.
private struct SmartCarePill: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.selection = .smartCare
        } label: {
            if model.settings.smartScan {
                TimelineView(.everyMinute) { context in
                    StatusPill(text: text(now: context.date), color: model.runsInBackground ? BSKindColor.free : .secondary)
                }
            } else {
                StatusPill(text: "Smart Care off", color: .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.settings.smartScan ? state : "Smart Care off")
        .accessibilityHint("Opens Smart Care")
        .help(model.settings.smartScan
              ? (model.runsInBackground
                 ? "BranchSpace measures your Mac in the background every 6 hours. Click to open Smart Care."
                 : "BranchSpace watches your Mac only while it's open. Click to open Smart Care and keep it running.")
              : "Background measuring is off. Click to open Smart Care.")
    }

    /// "On" only when it also works with the window closed and after a restart.
    private var state: String { model.runsInBackground ? "Smart Care on" : "On while open" }

    private func text(now: Date) -> String {
        if model.mac.isScanning { return "\(state) · measuring…" }
        guard let last = model.mac.lastScannedAt else { return state }
        let minutes = Int(now.timeIntervalSince(last) / 60)
        let ago = minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : last.formatted(.relative(presentation: .named))
        return "\(state) · scanned \(ago)"
    }
}

// MARK: - Disk map

/// The ring of what fills the disk, chips for the same selection, and a card for the selected kind.
private struct DiskCard: View {
    @Environment(AppModel.self) private var model
    let ready: UInt64
    @State private var selected: String?

    var body: some View {
        if let breakdown = model.diskBreakdown, let storage = model.volumeStorage, storage.totalBytes > 0 {
            let parts = breakdown.parts.filter { $0.bytes > 0 }.map {
                ChartPart(id: $0.kind.rawValue, label: $0.kind.label, value: Double($0.bytes), color: BSKindColor.color(for: $0.kind))
            } + [ChartPart(id: MacMap.freeID, label: "Free", value: Double(storage.availableBytes), color: BSKindColor.free)]
            let current = parts.first { $0.id == selected } ?? parts[0]
            let selection = Binding<String?>(get: { current.id }, set: { selected = $0 })
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 18) {
                    RingChart(parts: parts, selection: selection) {
                        center(current, total: storage.totalBytes)
                    }
                    .frame(width: 260, height: 260)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                        ForEach(parts) { part in
                            BSChip(title: DiskBreakdown.Kind(rawValue: part.id)?.shortLabel ?? part.label, color: part.color,
                                   isOn: part.id == current.id) {
                                withAnimation(BSMotion.snappy) { selected = part.id }
                            }
                            .help(part.label)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .bsCard(radius: BSRadiusV2.hero, padding: 24)

                KindCard(part: current, kind: DiskBreakdown.Kind(rawValue: current.id), total: storage.totalBytes,
                         contributors: contributors(current, storage: storage), ready: ready)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .bsCard(radius: BSRadiusV2.hero, padding: 24)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: BSSpacing.m) {
                ProgressView()
                Text(model.mac.progress.map { "Measuring… \(branchSpaceFormatBytes($0.bytes)) in \($0.files.formatted()) files" } ?? "Measuring your Mac…")
                    .font(BSType.body)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 280)
            .bsCard(radius: BSRadiusV2.hero, padding: 24)
        }
    }

    private func center(_ part: ChartPart, total: UInt64) -> some View {
        let bytes = UInt64(part.value)
        return VStack(spacing: 2) {
            Text(branchSpaceFormatBytes(bytes))
                .font(BSType.hero)
                .foregroundStyle(part.color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: part.value))
            Text(part.label).font(BSType.bodyMedium).multilineTextAlignment(.center).lineLimit(2)
            Text("\(diskShare(bytes, of: total)) of disk").font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(width: 150)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func contributors(_ part: ChartPart, storage: VolumeStorage) -> [MacMap.Contributor] {
        guard let kind = DiskBreakdown.Kind(rawValue: part.id) else {
            var free = [MacMap.Contributor(name: "Available now", bytes: storage.availableBytes)]
            if ready > 0 { free.append(MacMap.Contributor(name: "After Clean Up", bytes: storage.availableBytes + ready)) }
            return free
        }
        guard let map = model.mac.map else { return [] }
        return MacMap.contributors(of: kind, map: map, measurements: model.developerData.measurements, inventory: model.mac.inventory)
    }
}

/// The selected kind: its size and share, the biggest things inside it, and one action.
private struct KindCard: View {
    @Environment(AppModel.self) private var model
    let part: ChartPart
    /// nil for Free.
    let kind: DiskBreakdown.Kind?
    let total: UInt64
    let contributors: [MacMap.Contributor]
    let ready: UInt64

    var body: some View {
        let biggest = contributors.map(\.bytes).max() ?? 1
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IconTile(symbol: kind?.symbol ?? "checkmark", color: part.color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.label).font(BSType.section)
                    Text("\(branchSpaceFormatBytes(UInt64(part.value))) · \(diskShare(UInt64(part.value), of: total))")
                        .font(BSType.meta)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)

            if contributors.isEmpty {
                Text(kind == .other
                     ? "macOS itself, other users, purgeable space and snapshots. macOS manages this space."
                     : "Nothing big measured here.")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(contributors) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: BSSpacing.s)
                                Text(branchSpaceFormatBytes(item.bytes)).fontWeight(.semibold).monospacedDigit()
                            }
                            .font(BSType.meta)
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.07))
                                    Capsule().fill(part.color)
                                        .frame(width: max(3, proxy.size.width * Double(item.bytes) / Double(max(biggest, 1))))
                                }
                            }
                            .frame(height: 6)
                            .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Spacer(minLength: 0)
            actionButton
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        let (title, prominent, run) = action
        let button = Button {
            run?()
        } label: {
            Text(title).font(BSType.title).monospacedDigit().frame(maxWidth: .infinity)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(run == nil)
        if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private static let hasHomebrew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }

    /// Cleanable kinds open the page that cleans them (or run Clean Up, for Free); the others show where they are.
    private var action: (String, Bool, (() -> Void)?) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let kind else {
            let running = model.relief.phase == .running
            return (ready > 0 ? "Clean Up \(branchSpaceFormatBytes(ready))" : "Clean Up", true,
                    ready > 0 && !running ? { model.cleanUpMac() } : nil)
        }
        switch kind {
        case .rebuildable: return ("Review project builds", true, { model.perform(.worktrees) })
        case .developer: return ("Open Developer Data", true, { model.selection = .developerData })
        case .apps: return ("Review unused apps", false, { model.perform(.apps(.unused)) })
        case .appData: return ("Review leftovers", false, { model.perform(.apps(.leftovers)) })
        case .trash: return ("Open Trash", false, { model.perform(.openTrash) })
        case .systemTools where Self.hasHomebrew:
            // The Homebrew target's own prune, reviewed first like any Developer Data cleanup.
            return ("Run brew cleanup", false, { model.perform(.cleanDeveloperData(targetID: "homebrew")) })
        case .documents, .media, .systemTools:
            let url = contributors.first?.url ?? home
            return ("Show in Finder", false, { model.perform(.reveal(url)) })
        case .other: return ("Managed by macOS", false, nil)
        }
    }
}

// MARK: - Free space

/// Free space by day for the last 30 days, the forecast to full, past cleanups and the low-space warning level.
private struct FreeSpaceCard: View {
    @Environment(AppModel.self) private var model
    @State private var hoverLabel: String?

    var body: some View {
        let history = model.trends.free.sorted { $0.date < $1.date }
        let points = history.filter { $0.date >= Date().addingTimeInterval(-30 * 86_400) }
        let forecast = Forecast.line(history)
        let daysUntilFull = Forecast.daysUntilFull(history)
        let markers = MacMap.cleanupMarkers(model.receipts, free: points)
        let threshold = model.volumeStorage.map {
            Double(DiskThresholds(lowGB: model.settings.lowThresholdGB, criticalGB: model.settings.criticalThresholdGB,
                                  totalBytes: $0.totalBytes).low)
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Free space").font(BSType.title)
                Spacer(minLength: BSSpacing.s)
                Text(hoverLabel ?? "Last 30 days").font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
                if !model.trends.hasWeekOfFreeSpace { BSTag(text: "Collecting history") }
            }
            if points.isEmpty {
                Text("Collecting history… BranchSpace notes your free space once a day, so this fills in over the next days.")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                TrendChart(points: points, forecast: forecast, markers: markers, threshold: threshold, hoverLabel: $hoverLabel)
            }
            HStack(spacing: 16) {
                legend("━", "Free", BSKindColor.free)
                if let daysUntilFull { legend("┅", "Forecast · full in \(daysUntilFull) days", BSKindColor.warning) }
                if !markers.isEmpty { legend("●", "Clean Up", BSColor.accent) }
                if threshold != nil { legend("┅", "Warning level", BSKindColor.danger) }
            }
            .font(BSType.meta)
            .foregroundStyle(.secondary)
        }
        .bsCard(radius: BSRadiusV2.hero, padding: 22)
    }

    private func legend(_ glyph: String, _ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Text(glyph).foregroundStyle(color).accessibilityHidden(true)
            Text(title).monospacedDigit()
        }
    }
}

// MARK: - What you can get back

/// The plan in three cards: the safe tier leads to Clean Up, the other two to where you decide.
private struct PlanCards: View {
    @Environment(AppModel.self) private var model
    let plan: MacPlan
    let selection: Set<String>
    let showList: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(MacPlanTier.allCases) { tier in
                let items = plan.items(in: tier)
                if !items.isEmpty { card(tier, items: items) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ tier: MacPlanTier, items: [MacPlanItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tier.title).font(BSType.meta).foregroundStyle(.secondary)
            let figure = tier == .safe ? plan.selectedBytes(selection) : plan.bytes(in: tier)
            Text(tier == .safe ? MacPlan.figure(plan.selectedItems(selection)) ?? branchSpaceFormatBytes(0) : branchSpaceFormatBytes(figure))
                .font(BSType.figure)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(figure)))
            ProportionBar(parts: items.filter { tier != .safe || $0.countsInTotal }.map {
                ChartPart(id: $0.id, label: $0.title, value: Double($0.bytes), color: MacColor.color(for: $0))
            })
            // What the figure leaves out, and why: Clean Up never promises more than it gives back.
            if tier == .safe {
                ForEach(plan.notCounted, id: \.self) { line in
                    Text(line).font(BSType.meta).foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            footer(tier, count: items.count)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .bsCard(accented: tier == .safe)
    }

    @ViewBuilder
    private func footer(_ tier: MacPlanTier, count: Int) -> some View {
        let items = "\(count) item\(count == 1 ? "" : "s")"
        switch tier {
        case .safe:
            HStack(spacing: BSSpacing.s) {
                Button {
                    model.cleanUpMac()
                } label: {
                    Text("Clean Up").font(BSType.bodyMedium).padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(plan.selectedItems(selection).isEmpty || model.relief.phase == .running)
                .help("Runs what's selected (⌘↩). Only what rebuilds by itself is selected unless you change it in the list.")
                if !model.isPro && needsPro { ProBadge() }
            }
        case .review:
            Button("\(items) · Review →", action: showList)
                .buttonStyle(.link)
                .font(BSType.meta)
                .help("Show these rows in the list")
        case .apps:
            Button("\(items) · Review →") {
                let hasApps = plan.items(in: .apps).contains { if case .apps(.app) = $0.action { true } else { false } }
                model.perform(.apps(hasApps ? .unused : .all))
            }
            .buttonStyle(.link)
            .font(BSType.meta)
            .help("Open Apps")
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

private struct EmptyPlan: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let measuring = model.mac.isScanning || model.developerData.isScanning
        HStack(spacing: BSSpacing.m) {
            if measuring {
                ProgressView().controlSize(.small)
            } else {
                IconTile(symbol: "checkmark", color: BSKindColor.free, size: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(measuring ? "Still measuring…" : "Nothing to clean right now").font(BSType.bodyMedium)
                Text(measuring ? "What can be cleaned shows here once everything is measured."
                               : "Caches, builds and leftovers are all small. BranchSpace keeps an eye on them.")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
            }
        }
        .bsCard()
    }
}

private struct AccessBanner: View {
    @Environment(AppModel.self) private var model
    let skipped: [String]

    var body: some View {
        HStack(spacing: BSSpacing.m) {
            IconTile(symbol: "lock.fill", color: Color(nsColor: .systemGray), size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text("Some folders weren't measured").font(BSType.bodyMedium)
                Text("macOS protects \(names). Allow Full Disk Access to include them — BranchSpace only reads sizes.")
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: BSSpacing.m)
            Button("Allow…") { model.openFullDiskAccessSettings() }
                .controlSize(.small)
        }
        .padding(.horizontal, BSSpacing.l)
        .padding(.vertical, BSSpacing.m)
        .bsCard(radius: BSRadiusV2.list, padding: 0)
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
                    Text(tier.title).font(BSType.section)
                    Text(tier.subtitle).font(BSType.meta).foregroundStyle(.secondary)
                }
                Spacer(minLength: BSSpacing.m)
                if !selectable.isEmpty {
                    Button(allSelected ? "Deselect All" : "Select All") { model.toggleMacTier(tier) }
                        .buttonStyle(.link)
                        .font(BSType.meta)
                }
                Text((tier == .safe ? MacPlan.figure(items) : nil)
                    ?? branchSpaceFormatBytes(items.filter { !$0.isUpperBound && (tier != .safe || $0.countsInTotal) }.reduce(0) { $0 + $1.bytes }))
                    .font(BSType.section).monospacedDigit()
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
            .clipShape(RoundedRectangle(cornerRadius: BSRadiusV2.list, style: .continuous))
            .bsCard(radius: BSRadiusV2.list, padding: 0)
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
                Text(item.title).font(BSType.body).lineLimit(1).truncationMode(.middle)
                Text(item.blocked.map { "\($0.reason), so Clean Up leaves it alone" } ?? item.detail)
                    .font(BSType.meta)
                    .foregroundStyle(item.blocked == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(BSKindColor.warning))
                    .lineLimit(item.id == "projects-outside" ? 2 : 1)
                    .truncationMode(.tail)
            }
            .help(item.detail)

            Spacer(minLength: BSSpacing.m)

            VStack(alignment: .trailing, spacing: 0) {
                SizeLabel(bytes: item.bytes)
                    .font(BSType.bodyMedium)
                    .foregroundStyle(isSelected ? AnyShapeStyle(BSColor.accent) : AnyShapeStyle(.secondary))
                if item.isUpperBound {
                    Text("up to").font(BSType.caption).foregroundStyle(.tertiary)
                }
            }

            Button {
                if case .cleanDeveloperData(let id) = item.action, item.blocked?.canQuit == true {
                    Task { await model.quitApp(using: id) }
                } else {
                    model.perform(item.action)
                }
            } label: {
                if let user = item.blocked, user.canQuit {
                    Text("Quit \(user.name)").font(.callout)
                } else if item.runsInOneClick {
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
            .help(item.blocked?.canQuit == true ? "Asks it to quit, then adds this to Clean Up"
                  : item.runsInOneClick ? "See exactly what this would clean" : item.actionTitle)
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
                            Text("Every folder, by size").font(BSType.section)
                            Image(systemName: "chevron.right")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        }
                        Text(subtitle).font(BSType.meta).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: BSSpacing.m)
                    SizeLabel(bytes: map.totalBytes).font(BSType.section).foregroundStyle(.secondary)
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
                .clipShape(RoundedRectangle(cornerRadius: BSRadiusV2.list, style: .continuous))
                .bsCard(radius: BSRadiusV2.list, padding: 0)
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
                    IconTile(symbol: node.path == "/Applications" ? "square.grid.2x2.fill" : "internaldrive.fill", color: BSKindColor.system, size: 22)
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
