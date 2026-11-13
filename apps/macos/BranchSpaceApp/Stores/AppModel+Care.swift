import CoreGraphics
import Foundation

/// Smart Care: what BranchSpace noticed, from what's already measured.
extension AppModel {
    /// The "Noticed" feed (Smart Care, the sidebar badge, the menu bar's latest insight).
    var careInsights: [CareInsight] {
        let plan = macPlan
        let feed = CareInsights.make(CareInputs(
            free: trends.free,
            dockerCache: trends.dockerCache,
            growth: developerData.growth,
            names: Dictionary(developerData.measurements.map { ($0.id, $0.target.name) }, uniquingKeysWith: { first, _ in first }),
            plan: plan,
            readyBytes: plan.selectedBytes(plan.defaultSelection),
            receipts: receipts
        ))
        return CareDismissals.visible(feed, dismissed: dismissedInsights, now: Date())
    }

    /// Hides a Noticed item for a week.
    func dismiss(_ insight: CareInsight) {
        dismissedInsights = CareDismissals.dismissing(insight.id, in: dismissedInsights, now: Date())
    }

    // MARK: Autopilot schedule

    func isAutopilotPaused(_ now: Date = Date()) -> Bool { (autopilotPausedUntil ?? .distantPast) > now }

    func pauseAutopilot(for interval: TimeInterval = 3600) { autopilotPausedUntil = Date().addingTimeInterval(interval) }

    func resumeAutopilot() { autopilotPausedUntil = nil }

    /// Seconds since the last keyboard, mouse or trackpad input.
    static func idleSeconds() -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    func startAutopilotClock() {
        autopilotClock?.cancel()
        autopilotClock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(600))
                self?.weeklySafeCleanIfDue()
                await self?.monthlyReportIfDue()
            }
        }
    }

    /// Posts last month's report once, from the first Monday of the month.
    func monthlyReportIfDue(now: Date = Date()) async {
        let defaults = UserDefaults.standard
        guard settings.monthlyReport, let alerts = diskAlerts,
              MonthlyReport.isDue(lastMonth: defaults.string(forKey: MonthlyReport.lastMonthKey), now: now) else { return }
        defaults.set(MonthlyReport.monthKey(now), forKey: MonthlyReport.lastMonthKey)
        guard let report = MonthlyReport.make(receipts: receipts, free: trends.free, now: now) else { return }
        await alerts.remindToClean(report)
    }

    /// Runs an insight's one action.
    func perform(_ action: CareInsight.Action) {
        switch action {
        case .freeSpace: openRelief()
        case .myMac: selection = .myMac
        case .plan(let action): perform(action)
        case .activity: selection = .activity
        }
    }
}
