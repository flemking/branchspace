import Charts
import SwiftUI
import ProServices

/// The proactive side of BranchSpace: whether it's watching, what came back (this month and per week, yours and
/// Autopilot's), the Autopilot rules you switch on, and what it noticed — each with one action.
struct SmartCareView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                KeepRunningCard()
                NotificationsOffCard()
                HStack(alignment: .top, spacing: 14) {
                    WatchCard()
                        .frame(minWidth: 280)
                    MonthTile()
                    DiskTile()
                }
                .fixedSize(horizontal: false, vertical: true)
                WeeksCard()
                HStack(alignment: .top, spacing: 14) {
                    AutopilotCard()
                    NoticedCard()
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
        .task {
            model.refreshMac()
            await model.diskAlerts?.refreshAuthorization()
        }
    }
}

/// Warnings and reminders are on, but macOS won't show them: say so instead of staying silent.
private struct NotificationsOffCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.diskAlerts?.authorization == .denied {
            HStack(spacing: BSSpacing.m) {
                IconTile(symbol: "bell.slash", color: BSKindColor.warning, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notifications are off for BranchSpace").font(BSType.bodyMedium)
                    Text("It can't warn you before the disk fills or tell you what's ready to clean.")
                        .font(BSType.meta).foregroundStyle(.secondary)
                }
                Spacer(minLength: BSSpacing.m)
                Button("Open Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                }
            }
            .bsCard(radius: BSRadiusV2.list, padding: 14)
        }
    }
}

// MARK: - Status

/// "Watching your Mac · Next Smart Scan in 3 h 40 min", with a ring for the time since the last one, or Turn On.
private struct WatchCard: View {
    @Environment(AppModel.self) private var model
    private static let interval: TimeInterval = 6 * 3600

    var body: some View {
        HStack(spacing: 16) {
            if model.settings.smartScan {
                TimelineView(.everyMinute) { context in
                    let remaining = model.mac.nextSmartScanAt.map { max($0.timeIntervalSince(context.date), 0) } ?? Self.interval
                    ZStack {
                        Circle().stroke(BSKindColor.free.opacity(0.18), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: 1 - remaining / Self.interval)
                            .stroke(BSKindColor.free, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "checkmark.shield.fill").font(.system(size: 26)).foregroundStyle(BSKindColor.free)
                    }
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Watching your Mac").font(BSType.section)
                    Group {
                        if model.mac.isScanning {
                            Text("Smart Scan is measuring now…")
                        } else if let next = model.mac.nextSmartScanAt, next > Date() {
                            Text("Next Smart Scan in \(Text(next, style: .relative))")
                        } else {
                            Text("Smart Scan every 6 hours")
                        }
                    }
                    .font(BSType.meta)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            } else {
                Image(systemName: "shield.slash")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Smart Care is off").font(BSType.section)
                    Text("Nothing is measured in the background.").font(BSType.meta).foregroundStyle(.secondary)
                    Button("Turn On") { model.settings.smartScan = true }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .bsCard(radius: BSRadiusV2.hero, accented: model.settings.smartScan)
        .accessibilityElement(children: .contain)
    }
}

private struct MonthTile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let month = CareRecovery.month(model.receipts, now: Date())
        StatTile(
            label: "Recovered this month",
            value: branchSpaceFormatBytes(month.bytes),
            footnote: month.count == 0 ? "No cleanups yet" : "\(month.count) cleanup\(month.count == 1 ? "" : "s")",
            color: month.bytes > 0 ? BSKindColor.free : .primary)
        .frame(maxHeight: .infinity)
    }
}

private struct DiskTile: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let storage = model.volumeStorage, storage.totalBytes > 0 {
            StatTile(
                label: "Disk",
                value: "\(Int((storage.usedFraction * 100).rounded()))%",
                footnote: forecast,
                color: storage.usedFraction > 0.9 ? BSKindColor.danger : .primary)
            .frame(maxHeight: .infinity)
        } else {
            StatTile(label: "Disk", value: "—", footnote: "Reading the disk…").frame(maxHeight: .infinity)
        }
    }

    private var forecast: String {
        if let days = Forecast.daysUntilFull(model.trends.free) { return days == 0 ? "Full today at this pace" : "Full in \(days) day\(days == 1 ? "" : "s")" }
        return model.trends.free.count < 3 ? "Collecting history…" : "Not filling up"
    }
}

// MARK: - Recovered per week

/// Stacked bars for the last eight weeks: what you cleaned, and what Autopilot pruned.
private struct WeeksCard: View {
    private static let halfWeek: TimeInterval = 302_400
    @Environment(AppModel.self) private var model
    @State private var selected: Date?

    var body: some View {
        let weeks = CareRecovery.weeks(model.receipts, now: Date())
        let shown = weeks.last { week in selected.map { Calendar.current.isDate($0, equalTo: week.start, toGranularity: .weekOfYear) } ?? false } ?? weeks.last
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recovered per week").font(BSType.section)
                Spacer()
                if let shown {
                    Text("Week of \(shown.start.formatted(.dateTime.month(.abbreviated).day())) · \(branchSpaceFormatBytes(shown.totalBytes))"
                         + (shown.autopilotBytes > 0 ? " (\(branchSpaceFormatBytes(shown.autopilotBytes)) by Autopilot)" : ""))
                        .font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if weeks.allSatisfy({ $0.totalBytes == 0 }) {
                Text("Nothing recovered in the last 8 weeks. Each cleanup — yours or Autopilot's — shows up here.")
                    .font(BSType.meta).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(weeks) { week in
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Recovered", gigabytes(week.manualBytes)))
                        .foregroundStyle(by: .value("By", "You cleaned"))
                        .accessibilityLabel("Week of \(week.start.formatted(.dateTime.month().day())), you cleaned")
                        .accessibilityValue(branchSpaceFormatBytes(week.manualBytes))
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Recovered", gigabytes(week.autopilotBytes)))
                        .foregroundStyle(by: .value("By", "Autopilot"))
                        .accessibilityLabel("Week of \(week.start.formatted(.dateTime.month().day())), Autopilot")
                        .accessibilityValue(branchSpaceFormatBytes(week.autopilotBytes))
                }
                .chartForegroundStyleScale(["You cleaned": BSColor.accent, "Autopilot": BSKindColor.free])
                .chartLegend(position: .bottom, alignment: .leading)
                .chartXSelection(value: $selected)
                .chartXAxis {
                    // Marks sit mid-week, labelled with the week's start; `centered: true` dropped the last week's label.
                    AxisMarks(values: weeks.map { $0.start.addingTimeInterval(Self.halfWeek) }) { value in
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                            if let date = value.as(Date.self) {
                                Text(date.addingTimeInterval(-Self.halfWeek), format: .dateTime.month(.abbreviated).day()).font(BSType.caption)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                        AxisValueLabel { if let v = value.as(Double.self) { Text("\(v, format: .number.precision(.fractionLength(0...1))) GB").font(BSType.caption) } }
                    }
                }
                .frame(height: 170)
            }
        }
        .bsCard()
    }

    private func gigabytes(_ bytes: UInt64) -> Double { Double(bytes) / 1_000_000_000 }
}

// MARK: - Autopilot

private struct AutopilotCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: 10) {
            Text("Autopilot").font(BSType.section)
            BSList {
                Rule(symbol: "magnifyingglass", color: BSKindColor.builds, title: "Smart Scan",
                     detail: "Every 6 hours · reads sizes only", isOn: $settings.smartScan)
                Rule(symbol: "clock", color: BSColor.accent, title: "Clean safe items weekly", detail: weeklyDetail,
                     isOn: $settings.weeklySafeClean, isPro: true, isEnabled: model.isPro)
                Rule(symbol: "externaldrive.badge.exclamationmark", color: BSKindColor.warning, title: "Prune caches when space is low",
                     detail: "Below \(Int(settings.criticalThresholdGB)) GB free · each tool's own prune",
                     isOn: $settings.autoPrunes, isPro: true, isEnabled: model.isPro && settings.watchesDisk)
                Rule(symbol: "bell", color: BSKindColor.apps, title: "Tell me when 5 GB is ready",
                     detail: "At most every 3 days, never while BranchSpace is open", isOn: $settings.cleanupReminders,
                     isEnabled: settings.smartScan)
                Rule(symbol: "chart.bar", color: BSKindColor.ai, title: "Monthly report",
                     detail: "First Monday · what came back, how free space moved", isOn: $settings.monthlyReport)
                Rule(symbol: "app.badge", color: BSKindColor.ai, title: "Dock badge",
                     detail: "Shows what's safe to clean on the Dock icon", isOn: $settings.showsCleanupBadge)
            }
            if let until = model.autopilotPausedUntil, model.isAutopilotPaused() {
                HStack {
                    Label("Paused until \(until.formatted(date: .omitted, time: .shortened))", systemImage: "pause.circle")
                        .font(BSType.meta)
                    Spacer()
                    Button("Resume") { model.resumeAutopilot() }.buttonStyle(.link).font(BSType.meta)
                }
            }
            Text("Autopilot runs only the tools' own cache prunes, and keeps what's in use. Never project folders, apps or Docker volumes.")
                .font(BSType.caption).foregroundStyle(.secondary)
        }
        .bsCard()
    }

    private var weeklyDetail: String {
        let rule = "Sundays at 03:00 · only when the Mac is idle"
        guard model.settings.weeklySafeClean, let next = WeeklySafeClean.nextRun(lastRun: WeeklySafeClean.lastRun(), now: Date()) else { return rule }
        return next <= Date() ? "Due · waits until the Mac is idle" : "Next \(next.formatted(.dateTime.weekday(.wide).hour().minute())) · only when idle"
    }
}

private struct Rule: View {
    @Environment(AppModel.self) private var model
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var isPro = false
    var isEnabled = true

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, color: color, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(BSType.bodyMedium)
                    if isPro && !model.isPro {
                        Button { model.paywall = .freeSpace } label: { ProBadge() }
                            .buttonStyle(.plain)
                            .help("Part of BranchSpace Pro")
                            .accessibilityLabel("Pro feature — learn more")
                    }
                }
                Text(detail).font(BSType.meta).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .tint(BSKindColor.free)
                .labelsHidden()
                .disabled(!isEnabled)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Noticed

private struct NoticedCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let insights = model.careInsights
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Noticed").font(BSType.section)
                if !insights.isEmpty {
                    Text("· \(insights.count)").font(BSType.section).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if insights.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 26)).foregroundStyle(BSKindColor.free)
                    Text(isLooking ? "Looking around your Mac…" : "All caught up").font(BSType.bodyMedium)
                    Text("What grows, idles or piles up shows up here.").font(BSType.meta).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .accessibilityElement(children: .combine)
            } else {
                BSList {
                    ForEach(insights) { insight in
                        InsightRow(insight: insight)
                    }
                }
            }
        }
        .bsCard()
    }

    private var isLooking: Bool { model.mac.isScanning || model.developerData.isScanning }
}

private struct InsightRow: View {
    @Environment(AppModel.self) private var model
    let insight: CareInsight

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title).font(BSType.bodyMedium).lineLimit(2)
                Text(insight.detail).font(BSType.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let size = insight.size {
                Text(size).font(BSType.bodyMedium).monospacedDigit()
            }
            if isPrimary {
                Button(insight.actionTitle) { model.perform(insight.action) }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            } else {
                Button(insight.actionTitle) { model.perform(insight.action) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            Button { withAnimation(BSMotion.snappy) { model.dismiss(insight) } } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Hide for a week")
                .accessibilityLabel("Dismiss: \(insight.title)")
        }
        .padding(.vertical, 10)
    }

    private var isPrimary: Bool { insight.kind == .diskFilling || insight.kind == .readyToClean }

    private var color: Color { insight.kind.color }
}

extension CareInsight.Kind {
    /// The insight's dot (Smart Care's feed, the menu bar's latest insight).
    var color: Color {
        switch self {
        case .diskFilling: BSKindColor.danger
        case .readyToClean, .idleProjects: BSKindColor.builds
        case .dockerCacheGrew: BSKindColor.docker
        case .developerDataGrew: BSKindColor.warning
        case .leftovers, .installers: BSKindColor.apps
        case .autopilot: BSKindColor.free
        }
    }
}
