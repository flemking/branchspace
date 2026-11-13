import Foundation
import BranchSpaceModels

/// One thing Smart Care noticed, with the one action that answers it. UI-free: Smart Care's feed and the menu bar's
/// latest insight both read it.
struct CareInsight: Identifiable, Equatable {
    enum Kind: Equatable {
        case diskFilling, readyToClean, dockerCacheGrew, developerDataGrew, idleProjects, leftovers, installers, autopilot
    }

    enum Action: Equatable {
        /// Open "Free space now".
        case freeSpace
        /// Open My Mac, where Clean Up shows what it runs.
        case myMac
        /// A plan row's own action (Developer Data, Docker, Worktrees, Apps).
        case plan(MacPlanAction)
        case activity
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String
    /// "+3.1 GB", "6.8 GB", "−4.2 GB"; nil when no size applies.
    let size: String?
    let actionTitle: String
    let action: Action
}

/// What the feed is built from — all already measured, so building it costs nothing.
struct CareInputs {
    var free: [TrendPoint] = []
    var dockerCache: [TrendPoint] = []
    /// Developer Data growth this week, by target id (`DevDataGrowth.deltas`), and the targets' names.
    var growth: [String: Int64] = [:]
    var names: [String: String] = [:]
    var plan = MacPlan()
    var readyBytes: UInt64 = 0
    var receipts: [CleanupReceipt] = []
    var now = Date()
    var calendar = Calendar.current
}

enum CareInsights {
    static let growthMinimum: Int64 = 1_000_000_000
    static let dockerGrowthMinimum = 500_000_000.0
    static let readyMinimum: UInt64 = 1_000_000_000
    /// The disk counts as filling when the forecast says full within this many days.
    static let fillingDays = 30

    /// The "Noticed" feed, most pressing first. Only what real data backs.
    static func make(_ inputs: CareInputs) -> [CareInsight] {
        var feed: [CareInsight] = []
        if let days = Forecast.daysUntilFull(inputs.free), days <= fillingDays,
           let slope = Forecast.slopePerDay(inputs.free), let free = inputs.free.last {
            feed.append(CareInsight(
                id: "disk-filling", kind: .diskFilling,
                title: days == 0 ? "Your disk is full at this pace today" : "Your disk is full in \(days) day\(days == 1 ? "" : "s") at this pace",
                detail: "Free space shrinks about \(branchSpaceFormatBytes(UInt64(-slope))) a day",
                size: "\(branchSpaceFormatBytes(UInt64(max(free.value, 0)))) left", actionTitle: "Free Space", action: .freeSpace))
        }
        if inputs.readyBytes >= readyMinimum {
            feed.append(CareInsight(
                id: "ready", kind: .readyToClean, title: "Safe to clean whenever you like",
                detail: "Caches, old builds and Docker leftovers that rebuild by themselves",
                size: branchSpaceFormatBytes(inputs.readyBytes), actionTitle: "Review", action: .myMac))
        }
        let cache = inputs.dockerCache.sorted { $0.date < $1.date }.suffix(2)
        if cache.count == 2, let last = cache.last, let previous = cache.first,
           inputs.calendar.isDate(last.date, inSameDayAs: inputs.now), last.value - previous.value >= dockerGrowthMinimum {
            feed.append(CareInsight(
                id: "docker-cache", kind: .dockerCacheGrew, title: "Docker build cache grew",
                detail: "Today, since \(previous.date.formatted(.dateTime.weekday(.wide)))",
                size: "+\(branchSpaceFormatBytes(UInt64(last.value - previous.value)))", actionTitle: "Show", action: .plan(.docker)))
        }
        for (id, grew) in inputs.growth.filter({ $0.value >= growthMinimum }).sorted(by: { $0.value > $1.value }).prefix(3) {
            feed.append(CareInsight(
                id: "grew-\(id)", kind: .developerDataGrew, title: "\(inputs.names[id] ?? id) grew this week",
                detail: "Developer Data", size: "+\(branchSpaceFormatBytes(UInt64(grew)))",
                actionTitle: "Show", action: .plan(.showDeveloperData(targetID: id))))
        }
        let rows: [(id: String, kind: CareInsight.Kind, action: String)] = [
            ("projects-idle", .idleProjects, "Review"), ("apps-leftovers", .leftovers, "Show"), ("apps-installers", .installers, "Show")
        ]
        for row in rows {
            guard let item = inputs.plan.items.first(where: { $0.id == row.id }) else { continue }
            feed.append(CareInsight(id: item.id, kind: row.kind, title: item.title, detail: item.detail,
                                    size: branchSpaceFormatBytes(item.bytes), actionTitle: row.action, action: .plan(item.action)))
        }
        if let autopilot = autopilotRun(inputs) { feed.append(autopilot) }
        return feed
    }

    /// What Autopilot pruned in the last week, from its receipts.
    private static func autopilotRun(_ inputs: CareInputs) -> CareInsight? {
        let weekAgo = inputs.now.addingTimeInterval(-7 * 86_400)
        let runs = inputs.receipts.filter { $0.isAutopilot && $0.createdAt >= weekAgo && $0.status != .reverted && $0.estimatedBytes > 0 }
        guard let latest = runs.map(\.createdAt).max() else { return nil }
        let names = Array(Set(runs.compactMap(\.repositoryName))).sorted()
        return CareInsight(
            id: "autopilot", kind: .autopilot,
            title: names.isEmpty ? "Autopilot pruned caches" : "Autopilot pruned \(names.prefix(3).joined(separator: ", "))",
            detail: latest.formatted(.relative(presentation: .named)),
            size: "−\(branchSpaceFormatBytes(ReceiptPresentation.recoveredBytes(runs)))", actionTitle: "Show", action: .activity)
    }
}

extension CleanupReceipt {
    /// Written by an automatic prune (Autopilot), not by you: its id is `devdata:auto:<target>`.
    var isAutopilot: Bool { projectID.hasPrefix("devdata:\(CareRecovery.autopilotPrefix)") }
}

/// What came back: this month, and per week split into your cleanups and Autopilot's.
enum CareRecovery {
    /// Prefixed to an automatic prune's receipt id, so its receipt reads `devdata:auto:<target>`.
    static let autopilotPrefix = "auto:"

    struct Week: Identifiable, Equatable {
        let start: Date
        let manualBytes: UInt64
        let autopilotBytes: UInt64
        var id: Date { start }
        var totalBytes: UInt64 { manualBytes + autopilotBytes }
    }

    /// Bytes recovered this calendar month and how many cleanups that was. Sums with `ReceiptPresentation.recoveredBytes`.
    static func month(_ receipts: [CleanupReceipt], now: Date, calendar: Calendar = .current) -> (bytes: UInt64, count: Int) {
        let mine = receipts.filter { calendar.isDate($0.createdAt, equalTo: now, toGranularity: .month) }
        return (ReceiptPresentation.recoveredBytes(mine), mine.filter { $0.status != .reverted && !$0.isCleanUpSummary && $0.estimatedBytes > 0 }.count)
    }

    /// The last `count` weeks, oldest first, this week last.
    static func weeks(_ receipts: [CleanupReceipt], count: Int = 8, now: Date, calendar: Calendar = .current) -> [Week] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<count).reversed().compactMap { back -> Week? in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek),
                  let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { return nil }
            let inWeek = receipts.filter { $0.createdAt >= start && $0.createdAt < end }
            return Week(start: start,
                        manualBytes: ReceiptPresentation.recoveredBytes(inWeek.filter { !$0.isAutopilot }),
                        autopilotBytes: ReceiptPresentation.recoveredBytes(inWeek.filter(\.isAutopilot)))
        }
    }
}

/// When the weekly safe clean (Autopilot, Pro) runs: at the first check on or after Sunday 03:00 that finds the Mac
/// idle. A Mac that was asleep at 03:00 catches up on the next idle check.
enum WeeklySafeClean {
    static let lastRunKey = "BranchSpace.weeklySafeClean.lastRun"
    /// Sunday (`Calendar` weekday 1) at 03:00.
    static let slot = DateComponents(hour: 3, minute: 0, weekday: 1)
    /// No keyboard or mouse for this long counts as idle.
    static let idleMinimum: TimeInterval = 10 * 60

    /// The first Sunday 03:00 after `lastRun` (the last run, or when the rule was switched on).
    static func nextRun(lastRun: Date?, now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(after: lastRun ?? now, matching: slot, matchingPolicy: .nextTime)
    }

    /// Never due before it was armed (`lastRun` nil): switching it on, or the first check, arms it.
    static func isDue(lastRun: Date?, now: Date, idleSeconds: TimeInterval, calendar: Calendar = .current) -> Bool {
        guard let lastRun, let next = nextRun(lastRun: lastRun, now: now, calendar: calendar) else { return false }
        return now >= next && idleSeconds >= idleMinimum
    }

    static func lastRun(_ defaults: UserDefaults = .standard) -> Date? {
        let seconds = defaults.double(forKey: lastRunKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }

    static func arm(_ defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set(now.timeIntervalSince1970, forKey: lastRunKey)
    }
}

/// Noticed items you dismissed stay hidden for a week, then come back if they still apply.
enum CareDismissals {
    static let key = "BranchSpace.care.dismissed"
    static let hiddenFor: TimeInterval = 7 * 86_400

    static func visible(_ feed: [CareInsight], dismissed: [String: Date], now: Date) -> [CareInsight] {
        feed.filter { insight in dismissed[insight.id].map { now.timeIntervalSince($0) >= hiddenFor } ?? true }
    }

    /// Adds one, dropping the ones that expired.
    static func dismissing(_ id: String, in dismissed: [String: Date], now: Date) -> [String: Date] {
        var kept = dismissed.filter { now.timeIntervalSince($0.value) < hiddenFor }
        kept[id] = now
        return kept
    }
}

/// The monthly report (Smart Care rule, off by default): on the first Monday of each month, from 09:00, a
/// notification on last month — what came back (and how much by Autopilot) and how free space moved.
enum MonthlyReport {
    static let lastMonthKey = "BranchSpace.monthlyReport.lastMonth"

    /// "2026-11" for any day of November 2026.
    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    static func isDue(lastMonth: String?, now: Date, calendar: Calendar = .current) -> Bool {
        guard lastMonth != monthKey(now, calendar: calendar),
              let monthStart = calendar.dateInterval(of: .month, for: now)?.start,
              let firstMonday = calendar.nextDate(after: monthStart.addingTimeInterval(-1),
                                                  matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime)
        else { return false }
        return now >= firstMonday
    }

    /// Last month's report, or nil when there's nothing to say (no cleanup and fewer than two free-space samples).
    static func make(receipts: [CleanupReceipt], free: [TrendPoint], now: Date, calendar: Calendar = .current) -> DiskAlert? {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let lastMonth = calendar.date(byAdding: .month, value: -1, to: thisMonth) else { return nil }
        let recovered = CareRecovery.month(receipts, now: lastMonth, calendar: calendar)
        let autopilot = CareRecovery.month(receipts.filter(\.isAutopilot), now: lastMonth, calendar: calendar).bytes
        let samples = free.filter { calendar.isDate($0.date, equalTo: lastMonth, toGranularity: .month) }.sorted { $0.date < $1.date }
        var lines: [String] = []
        if recovered.bytes > 0 {
            lines.append("\(branchSpaceFormatBytes(recovered.bytes)) came back over \(recovered.count) cleanup\(recovered.count == 1 ? "" : "s")"
                         + (autopilot > 0 ? ", \(branchSpaceFormatBytes(autopilot)) of it by Autopilot." : "."))
        }
        if samples.count >= 2, let first = samples.first, let last = samples.last {
            lines.append("Free space went from \(branchSpaceFormatBytes(UInt64(max(first.value, 0)))) to \(branchSpaceFormatBytes(UInt64(max(last.value, 0)))).")
        }
        guard !lines.isEmpty else { return nil }
        if recovered.bytes == 0 { lines.insert("Nothing was cleaned.", at: 0) }
        return DiskAlert(title: "\(lastMonth.formatted(.dateTime.month(.wide))) on your Mac", body: lines.joined(separator: " "), offersActions: false)
    }
}
