import Foundation
import Observation

/// Turns the scan controller's fast-changing state into what the window renders, at a pace the window can take.
///
/// `ScanController` publishes rows and progress every 100 ms while a scan runs. Views that read it directly re-render
/// the whole shell ten times a second, which reloaded the sidebar mid-click and churned every list. The presenter
/// splits that stream by cadence:
///
/// - `scanStatus` follows every progress drain; only the toolbar scan control (and the menu bar window, while open)
///   reads it.
/// - `snapshot` (rows, groups, totals) is rebuilt at most once per `UIRefreshThrottle.interval` while scanning, with a
///   trailing publish for the last change, and at once otherwise.
/// - `sidebarBadge` changes only at scan boundaries: finished, cancelled, failed, a new root, cached results.
///
/// Every write goes through an equality check, since assigning an equal value to an `@Observable` property still
/// invalidates the views that read it.
@MainActor
@Observable
final class WorkspacePresenter {
    private(set) var snapshot: WorkspaceSnapshot = .empty
    private(set) var scanStatus: LiveScanStatus?
    /// Dormant worktrees that still hold reclaimable space, as of the last scan boundary.
    private(set) var sidebarBadge = 0

    /// How many times each published value actually changed. Tests read these to guard the cadence.
    @ObservationIgnored private(set) var snapshotChanges = 0
    @ObservationIgnored private(set) var statusChanges = 0
    @ObservationIgnored private(set) var badgeChanges = 0

    @ObservationIgnored private let scanner: ScanController
    @ObservationIgnored private var throttle: UIRefreshThrottle
    @ObservationIgnored private var trailingPublish: Task<Void, Never>?
    @ObservationIgnored private let clock = ContinuousClock()

    init(scanner: ScanController, throttle: UIRefreshThrottle = UIRefreshThrottle()) {
        self.scanner = scanner
        self.throttle = throttle
    }

    /// Applies one scan event. `detail` is the status sentence `AppModel` derived for it.
    func ingest(_ event: ScanController.Event, detail: String) {
        switch event {
        case .started:
            // The rows may have just been cleared for a new root: show that at once, not after the throttle.
            setStatus(LiveScanStatus(phase: .discovering(found: 0), detail: detail, issueCount: 0))
            publishNow()
        case .broadRoot:
            setStatus(LiveScanStatus(phase: .discovering(found: 0), detail: detail, issueCount: 0))
        case .progressed(let progress):
            setStatus(LiveScanStatus(progress: progress, detail: detail))
            requestSnapshot()
        case .completed, .cancelled, .failed:
            setStatus(nil)
            publishBoundary()
        case .rootSelected:
            setBadge(0)
        case .usageRefreshed:
            requestSnapshot()
        case .rootAccessNotSaved, .blockedByCleanup, .locationAlreadyIncluded:
            break
        }
    }

    /// Publishes everything now, as at a scan boundary: after cached results load, or after a cleanup settles.
    func publishBoundary() {
        publishNow()
        if !scanner.isScanning {
            setBadge(snapshot.totals.dormantReclaimableCount)
        }
    }

    private func publishNow() {
        trailingPublish?.cancel()
        trailingPublish = nil
        publishSnapshot()
    }

    private func requestSnapshot() {
        switch throttle.decide(now: clock.now, isScanning: scanner.isScanning) {
        case .publishNow:
            publishNow()
        case .scheduleTrailing(let delay):
            guard trailingPublish == nil else { return }
            trailingPublish = Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                self.trailingPublish = nil
                self.publishSnapshot()
            }
        }
    }

    private func publishSnapshot() {
        throttle.didPublish(at: clock.now)
        var fresh = WorkspaceSnapshot.make(
            projects: scanner.projects,
            repositories: scanner.repositories,
            usage: scanner.projectUsage,
            issues: scanner.scanIssues
        )
        guard fresh != snapshot else { return }
        fresh.version = snapshot.version &+ 1
        snapshot = fresh
        snapshotChanges += 1
    }

    private func setStatus(_ status: LiveScanStatus?) {
        guard status != scanStatus else { return }
        scanStatus = status
        statusChanges += 1
    }

    private func setBadge(_ value: Int) {
        guard value != sidebarBadge else { return }
        sidebarBadge = value
        badgeChanges += 1
    }
}
