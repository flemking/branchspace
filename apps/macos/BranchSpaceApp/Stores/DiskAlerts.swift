import Foundation
import Observation
import OSLog
import ProServices
import UserNotifications

private let log = Logger(subsystem: "com.webxify.branchspace", category: "disk")

/// A notification about the disk, ready to post.
struct DiskAlert: Equatable {
    let title: String
    let body: String
    /// The disk warnings offer "Free Space…" and "Snooze"; a plain report doesn't.
    let offersActions: Bool
    /// A "ready to clean" reminder: it offers Clean Up…, and a click opens My Mac.
    var isCleanupReminder = false
}

/// Where notifications go. The real one is the system's; tests use a recorder.
@MainActor
protocol DiskNotifying: AnyObject {
    /// Whether notifications are allowed, denied, or not asked yet.
    func authorization() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
    func post(_ alert: DiskAlert) async
}

/// Decides when the disk deserves a notification and what it says. Warnings are free; what they offer (free the space
/// now) is Pro. The permission prompt appears the first time a warning is due, never at launch.
@MainActor
@Observable
final class DiskAlerts {
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    /// Called when a notification's "Free Space…" is tapped.
    var onFreeSpace: (() -> Void)?

    private let notifier: any DiskNotifying
    private let now: () -> Date
    private var throttle = AlertThrottle()
    /// Says which project or cache grew, when something knows ("meetily/target grew 4 GB today").
    var growthSummary: () -> String? = { nil }

    init(notifier: any DiskNotifying, now: @escaping () -> Date = Date.init) {
        self.notifier = notifier
        self.now = now
    }

    func refreshAuthorization() async {
        authorization = await notifier.authorization()
    }

    /// Looks at a reading and posts a warning if one is due.
    func handle(_ reading: DiskWatcher.Reading) async {
        guard throttle.shouldAlert(level: reading.level, now: now()) else { return }
        await refreshAuthorization()
        if authorization == .notDetermined {
            let granted = await notifier.requestAuthorization()
            log.notice("asked for notification permission: \(granted ? "granted" : "not granted", privacy: .public)")
            await refreshAuthorization()
        }
        guard authorization == .authorized || authorization == .provisional else {
            log.notice("warning due at level \(reading.level.rawValue) but notifications are not allowed (status \(self.authorization.rawValue))")
            return
        }
        log.notice("posting a disk warning at level \(reading.level.rawValue)")
        await notifier.post(Self.alert(for: reading, growth: growthSummary()))
    }

    /// Posts a "ready to clean" reminder or the monthly report, asking for notification permission the first time.
    func remindToClean(_ alert: DiskAlert) async {
        await refreshAuthorization()
        if authorization == .notDetermined {
            _ = await notifier.requestAuthorization()
            await refreshAuthorization()
        }
        guard authorization == .authorized || authorization == .provisional else { return }
        await notifier.post(alert)
    }

    /// "Snooze": no more warnings for `interval`.
    func snooze(for interval: TimeInterval = 2 * 3600) {
        throttle.snooze(until: now().addingTimeInterval(interval))
    }

    /// Tells the user what an automatic prune did.
    func reportAutoPrune(freedBytes: UInt64, names: [String], remainingLevel: DiskLevel, availableBytes: UInt64) async {
        await refreshAuthorization()
        guard authorization == .authorized || authorization == .provisional else { return }
        await notifier.post(Self.autoPruneAlert(freedBytes: freedBytes, names: names, remainingLevel: remainingLevel, availableBytes: availableBytes))
    }

    // MARK: - Words

    static func alert(for reading: DiskWatcher.Reading, growth: String?) -> DiskAlert {
        let left = branchSpaceFormatBytes(reading.storage.availableBytes)
        let title: String
        switch reading.level {
        case .ok, .low: title = "Your disk is getting full: \(left) left"
        case .critical: title = "Your disk is almost full: \(left) left"
        case .emergency: title = "Your disk is nearly out of space: \(left) left"
        }
        var body: [String] = []
        if let eta = reading.burnRate?.timeUntilFull {
            body.append("At this rate it's full in \(Self.duration(eta)).")
        }
        if let growth { body.append(growth) }
        body.append("BranchSpace can find space to free.")
        return DiskAlert(title: title, body: body.joined(separator: " "), offersActions: true)
    }

    static func autoPruneAlert(freedBytes: UInt64, names: [String], remainingLevel: DiskLevel, availableBytes: UInt64) -> DiskAlert {
        let freed = freedBytes > 0 ? "BranchSpace freed \(branchSpaceFormatBytes(freedBytes))" : "BranchSpace checked your caches"
        let what = names.isEmpty ? "" : " (\(names.joined(separator: ", ")))"
        let left = branchSpaceFormatBytes(availableBytes)
        let after = remainingLevel >= .critical
            ? "Still only \(left) left — open BranchSpace to free more."
            : "\(left) free now."
        return DiskAlert(title: "\(freed) automatically", body: "Only safe cache prunes ran\(what). \(after)", offersActions: remainingLevel >= .critical)
    }

    /// "40 minutes", "2 hours".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        if minutes < 90 { return "~\(minutes) min" }
        let hours = Double(minutes) / 60
        return "~\(String(format: "%.0f", hours.rounded())) hours"
    }
}

/// The system's notification center, with the two actions the disk warnings offer.
@MainActor
final class SystemNotifier: NSObject, DiskNotifying, UNUserNotificationCenterDelegate {
    enum Action: String {
        case freeSpace = "branchspace.free"
        case snooze = "branchspace.snooze"
        case cleanUp = "branchspace.cleanup"
    }

    static let warningCategory = "branchspace.disk-warning"
    static let reportCategory = "branchspace.disk-report"
    nonisolated static let cleanupCategory = "branchspace.cleanup-ready"

    var onAction: ((Action?) -> Void)?
    private let center: UNUserNotificationCenter

    override init() {
        center = UNUserNotificationCenter.current()
        super.init()
        center.delegate = self
        let free = UNNotificationAction(identifier: Action.freeSpace.rawValue, title: "Free Space…", options: [.foreground])
        let snooze = UNNotificationAction(identifier: Action.snooze.rawValue, title: "Snooze 2 h", options: [])
        let cleanUp = UNNotificationAction(identifier: Action.cleanUp.rawValue, title: "Clean Up…", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.cleanupCategory, actions: [cleanUp], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.warningCategory, actions: [free, snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.reportCategory, actions: [], intentIdentifiers: [])
        ])
    }

    func authorization() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func post(_ alert: DiskAlert) async {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.categoryIdentifier = alert.isCleanupReminder ? Self.cleanupCategory : (alert.offersActions ? Self.warningCategory : Self.reportCategory)
        content.interruptionLevel = alert.offersActions && !alert.isCleanupReminder ? .timeSensitive : .active
        content.threadIdentifier = "branchspace.disk"
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // Shown even while BranchSpace is in front: a full disk shouldn't wait for the window to be closed.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        var action = Action(rawValue: response.actionIdentifier)
        // A click on a cleanup reminder itself opens My Mac, like its button.
        if action == nil, response.notification.request.content.categoryIdentifier == Self.cleanupCategory { action = .cleanUp }
        let chosen = action
        await MainActor.run { onAction?(chosen) }
    }
}
