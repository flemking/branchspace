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

/// When the weekly safe clean (Autopilot, Pro) runs: on the first Smart Scan at least a week after the last one.
enum WeeklySafeClean {
    static let interval: TimeInterval = 7 * 86_400
    static let lastRunKey = "BranchSpace.weeklySafeClean.lastRun"

    static func isDue(lastRun: Date?, now: Date) -> Bool {
        guard let lastRun else { return true }
        return now.timeIntervalSince(lastRun) >= interval
    }

    /// The earliest it may run again; nil when it's due now (it runs with the next Smart Scan).
    static func nextRun(lastRun: Date?, now: Date) -> Date? {
        isDue(lastRun: lastRun, now: now) ? nil : lastRun?.addingTimeInterval(interval)
    }

    static func lastRun(_ defaults: UserDefaults = .standard) -> Date? {
        let seconds = defaults.double(forKey: lastRunKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }
}
