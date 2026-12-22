import AppKit
import SwiftUI
import ProServices

/// The menu bar's figures, from what's already measured. UI-free so it can be tested.
enum MenuBarSummary {
    /// Below this, "ready" stays out of the label (same floor as the Dock badge).
    static let readyMinimum: UInt64 = 1_000_000_000

    /// "26 GB · 71 GB ready", or just "26 GB" when less than 1 GB is ready.
    static func label(freeBytes: UInt64, readyBytes: UInt64) -> String {
        let free = branchSpaceFormatBytes(freeBytes)
        return readyBytes >= readyMinimum ? "\(free) · \(branchSpaceFormatBytes(readyBytes)) ready" : free
    }

    /// Free space over the last 7 days (today included), oldest first.
    static func lastWeek(_ points: [TrendPoint], now: Date, calendar: Calendar = .current) -> [TrendPoint] {
        guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) else { return [] }
        return points.filter { $0.date >= start && $0.date <= now }.sorted { $0.date < $1.date }
    }

    /// What Autopilot will do next, or nil when it's off.
    static func autopilot(isPro: Bool, weeklySafeClean: Bool, autoPrunes: Bool, watchesDisk: Bool,
                          lastRun: Date?, pausedUntil: Date? = nil, now: Date) -> String? {
        guard isPro, weeklySafeClean || (autoPrunes && watchesDisk) else { return nil }
        if let pausedUntil, pausedUntil > now {
            return "Autopilot · paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"
        }
        if weeklySafeClean, let next = WeeklySafeClean.nextRun(lastRun: lastRun, now: now) {
            if next <= now { return "Autopilot · cleans once the Mac is idle" }
            return "Autopilot · next clean \(next.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
        }
        if autoPrunes && watchesDisk { return "Autopilot · prunes caches when space is low" }
        return nil
    }
}

/// The menu bar item's label: the disk icon, and — once the disk is low (or when pinned) — how much is left and how
/// much is ready to clean.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater: Updater?

    var body: some View {
        let watcher = model.diskWatcher
        if let storage = watcher.storage, watcher.level != .ok || model.settings.pinsFreeSpaceInMenuBar {
            let ready = model.readyToCleanBytes
            HStack(spacing: 3) {
                Image(systemName: symbol(for: watcher.level))
                Text(MenuBarSummary.label(freeBytes: storage.availableBytes, readyBytes: ready)).monospacedDigit()
            }
            .accessibilityLabel("\(branchSpaceFormatBytes(storage.availableBytes)) free on your disk"
                                + (ready >= MenuBarSummary.readyMinimum ? ", \(branchSpaceFormatBytes(ready)) ready to clean" : ""))
        } else if let waiting = updater?.waiting {
            // A disk warning matters more, so this only takes the plain icon's place.
            Image(systemName: "arrow.down.circle").accessibilityLabel(waiting.title)
        } else {
            Image(systemName: "externaldrive.badge.timemachine")
        }
    }

    private func symbol(for level: DiskLevel) -> String {
        switch level {
        case .ok: "externaldrive"
        case .low: "externaldrive.badge.exclamationmark"
        case .critical, .emergency: "externaldrive.badge.xmark"
        }
    }
}

/// The menu bar window: a live ring of the disk, what's ready and what's left after, free space over the week,
/// Clean Up, three quick actions (Open, Measure Again, Pause 1 h), the latest thing Smart Care noticed and what Autopilot does next.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: BSSpacing.s) {
                BranchSpaceMark(size: 22)
                Text("BranchSpace").font(BSType.title)
                Spacer()
                if let status = model.presenter.scanStatus {
                    ScanProgressRing(fraction: status.fraction, size: 14, lineWidth: 2)
                        .help(status.detail)
                }
            }

            UpdateNotice()
            hero
            WeekSparkline(points: MenuBarSummary.lastWeek(model.trends.free, now: Date()))
            primaryButtons
            quickActions
            if let insight = model.careInsights.first(where: { $0.kind != .readyToClean }) {
                insightRow(insight)
            }
            autopilotLine
            if model.root != nil {
                companionLine
            }

            Divider()
            HStack {
                Button("Settings…") {
                    NSApp.activate()
                    openSettings()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(BSType.meta)
        }
        .padding(16)
        .frame(width: 360)
        .tint(BSColor.accent)
    }

    // MARK: Ring + figures

    @ViewBuilder
    private var hero: some View {
        if let storage = model.diskWatcher.storage ?? model.volumeStorage, storage.totalBytes > 0 {
            let ready = model.readyToCleanBytes
            HStack(spacing: 14) {
                FreeRing(storage: storage, readyBytes: ready, color: levelColor)
                VStack(spacing: 6) {
                    if isMeasured || ready > 0 {
                        figure("Ready", branchSpaceFormatBytes(ready), color: BSColor.accent)
                        if ready > 0 {
                            figure("After", branchSpaceFormatBytes(storage.availableBytes + ready), color: BSKindColor.free)
                        }
                    } else {
                        figure("Ready", model.mac.isScanning ? "Measuring…" : "Not measured", color: .secondary)
                    }
                    if let eta = model.diskWatcher.burnRate?.timeUntilFull {
                        // The live warning while the disk fills fast (minutes or hours away).
                        figure("Full in", DiskAlerts.duration(eta), color: BSKindColor.danger)
                    } else if let days = Forecast.daysUntilFull(model.trends.free) {
                        figure("Full in", days == 0 ? "today" : "\(days) day\(days == 1 ? "" : "s")", color: BSKindColor.warning)
                    }
                }
            }
        } else {
            Text("Checking your disk…").font(BSType.meta).foregroundStyle(.secondary)
        }
    }

    private func figure(_ label: String, _ value: String, color: Color) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.bold).foregroundStyle(color).monospacedDigit()
        }
        .font(BSType.body)
        .accessibilityElement(children: .combine)
    }

    private var isMeasured: Bool { model.mac.lastScannedAt != nil }

    private var levelColor: Color {
        switch model.diskWatcher.level {
        case .ok: BSKindColor.free
        case .low: BSKindColor.warning
        case .critical, .emergency: BSKindColor.danger
        }
    }

    // MARK: Clean Up

    @ViewBuilder
    private var primaryButtons: some View {
        let low = model.diskWatcher.level != .ok
        let ready = model.readyToCleanBytes
        VStack(spacing: BSSpacing.s) {
            if ready > 0 {
                Button {
                    model.openMyMac()
                    model.cleanUpMac()
                } label: {
                    Text("Clean Up \(branchSpaceFormatBytes(ready))").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(low ? BSColor.danger : BSColor.accent)
                .help("Clean everything that rebuilds by itself — caches, old builds, Docker leftovers")
                if low {
                    Button { model.openRelief() } label: { Text(freeSpaceTitle).frame(maxWidth: .infinity) }
                }
            } else if !isMeasured {
                Button {
                    model.refreshMac(force: true)
                } label: {
                    Text(model.mac.isScanning ? "Measuring your Mac…" : "Measure My Mac").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.mac.isScanning)
            } else {
                Button { model.openRelief() } label: { Text(freeSpaceTitle).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .tint(low ? BSColor.danger : BSColor.accent)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
    }

    private var freeSpaceTitle: String {
        let batch = model.reliefSuggestions.filter(\.runsInBatch)
        let bytes = ReliefPlanner.selectedBytes(batch, selection: ReliefPlanner.defaultSelection(batch))
        return bytes > 0 ? "Free up to \(branchSpaceFormatBytes(bytes))…" : "Free Space Now…"
    }

    // MARK: Quick actions

    private var quickActions: some View {
        HStack(spacing: 8) {
            QuickAction(title: "Open", symbol: "macwindow", help: "Open BranchSpace") { openMainWindow() }
            QuickAction(title: model.mac.isScanning ? "Measuring…" : "Measure Again", symbol: "arrow.clockwise",
                        help: "Measure the whole disk again, with apps, Developer Data and Docker") {
                model.refreshMac(force: true)
            }
            .disabled(model.mac.isScanning)
            if model.isAutopilotPaused() {
                QuickAction(title: "Resume", symbol: "play", help: "Let Autopilot and reminders run again") { model.resumeAutopilot() }
            } else {
                QuickAction(title: "Pause 1 h", symbol: "pause", help: "Hold Autopilot and cleanup reminders for an hour. Disk warnings still show.") {
                    model.pauseAutopilot()
                }
            }
        }
    }

    // MARK: Insight + Autopilot

    private func insightRow(_ insight: CareInsight) -> some View {
        HStack(spacing: 10) {
            Circle().fill(insight.kind.color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(insight.title).font(BSType.meta).lineLimit(2)
                if let size = insight.size {
                    Text(size).font(BSType.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer(minLength: 6)
            Button("See") {
                openMainWindow()
                model.perform(insight.action)
            }
            .buttonStyle(.borderless)
            .font(BSType.meta.weight(.semibold))
            .accessibilityLabel("See: \(insight.title)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(insight.kind.color.opacity(0.12)))
    }

    @ViewBuilder
    private var autopilotLine: some View {
        let settings = model.settings
        let line = MenuBarSummary.autopilot(
            isPro: model.isPro, weeklySafeClean: settings.weeklySafeClean,
            autoPrunes: settings.autoPrunes, watchesDisk: settings.watchesDisk,
            lastRun: WeeklySafeClean.lastRun(), pausedUntil: model.autopilotPausedUntil, now: Date())
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Circle().fill(line == nil ? Color.secondary : BSKindColor.free).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(line ?? "Autopilot off").lineLimit(1)
                Spacer(minLength: 6)
                Button(line == nil ? "Set Up" : "Open") { open(.smartCare) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(line == nil ? "Set up Autopilot in Smart Care" : "Open Smart Care")
            }
            if let last = model.lastAutoPrune, last.outcome.freedBytes > 0 {
                Text("Last prune freed \(branchSpaceFormatBytes(last.outcome.freedBytes)) \(last.at.formatted(.relative(presentation: .named)))")
                    .font(BSType.caption)
                    .padding(.leading, 15)
            }
        }
        .font(BSType.meta)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    // MARK: Pro companion

    /// Pro's companion (menu bar item turned on): what the projects scan found, and Scan Now.
    @ViewBuilder
    private var companionLine: some View {
        HStack(spacing: 8) {
            if model.root == nil {
                Text("Open BranchSpace to check your Mac.")
            } else {
                Text("\(branchSpaceFormatBytes(model.presenter.snapshot.totals.reclaimableBytes)) in worktrees · \(lastScanLine)")
                    .lineLimit(1)
                Spacer(minLength: 6)
                Button(model.isScanning ? "Scanning…" : "Scan Now") { model.scan() }
                    .buttonStyle(.borderless)
                    .disabled(model.isScanning)
            }
        }
        .font(BSType.meta)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private var lastScanLine: String {
        if model.isScanning { return "scanning…" }
        guard let scannedAt = model.lastScannedAt else { return "not scanned yet" }
        return "scanned \(scannedAt.formatted(.relative(presentation: .named)))"
    }

    // MARK: Window

    private func open(_ item: NavigationItem) {
        openMainWindow()
        model.selection = item
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// Used vs free, with what's ready to clean marked inside the used part, and the free figure in the centre.
private struct FreeRing: View {
    let storage: VolumeStorage
    let readyBytes: UInt64
    let color: Color

    var body: some View {
        let total = Double(storage.totalBytes)
        let used = storage.usedFraction
        let ready = min(Double(readyBytes) / total, used)
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
            arc(from: 0, to: used - ready, Color.primary.opacity(0.28))
            arc(from: used - ready, to: used, BSColor.accent)
            arc(from: used, to: 1, color)
            VStack(spacing: 0) {
                Text(branchSpaceFormatBytes(storage.availableBytes))
                    .font(BSType.lexend(17, .bold, relativeTo: .title3))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                Text("free").font(BSType.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
        }
        .frame(width: 92, height: 92)
        .accessibilityElement()
        .accessibilityLabel("Disk")
        .accessibilityValue("\(branchSpaceFormatBytes(storage.availableBytes)) free of \(branchSpaceFormatBytes(storage.totalBytes)), \(Int((used * 100).rounded())) percent used")
    }

    @ViewBuilder
    private func arc(from start: Double, to end: Double, _ color: Color) -> some View {
        if end > start {
            Circle()
                .trim(from: start, to: end)
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .butt))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// "Free · 7 days": a sparkline with the hovered (or latest) day's value.
private struct WeekSparkline: View {
    let points: [TrendPoint]
    @State private var hovered: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Free · 7 days").foregroundStyle(.secondary)
                Spacer()
                if let shown {
                    Text("\(day(shown.date)) · \(branchSpaceFormatBytes(UInt64(max(shown.value, 0))))").monospacedDigit()
                }
            }
            .font(BSType.meta)
            if points.count >= 2 {
                Sparkline(points: points, height: 44, selection: $hovered)
                    .accessibilityElement()
                    .accessibilityLabel("Free space over the last 7 days")
                    .accessibilityValue(summary)
            } else {
                Text("Collecting history…")
                    .font(BSType.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private var shown: TrendPoint? {
        guard let hovered else { return points.last }
        return points.min { abs($0.date.timeIntervalSince(hovered)) < abs($1.date.timeIntervalSince(hovered)) }
    }

    private func day(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.abbreviated))
    }

    private var summary: String {
        guard let first = points.first, let last = points.last else { return "" }
        return "From \(branchSpaceFormatBytes(UInt64(max(first.value, 0)))) to \(branchSpaceFormatBytes(UInt64(max(last.value, 0))))"
    }
}

/// One of the three quick actions: an icon over its label.
private struct QuickAction: View {
    let title: String
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                Text(title).font(BSType.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
