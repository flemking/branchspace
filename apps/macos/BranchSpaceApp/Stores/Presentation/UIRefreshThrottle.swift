import Foundation

/// Decides when the UI may take a new workspace snapshot. While a scan streams rows, snapshots go out at most once
/// per `interval` (a trailing publish catches the last change); when nothing is scanning they go out at once.
struct UIRefreshThrottle {
    enum Decision: Equatable {
        case publishNow
        /// Publish once `after` has passed, unless a publish is already scheduled.
        case scheduleTrailing(after: Duration)
    }

    let interval: Duration
    private(set) var lastPublish: ContinuousClock.Instant?

    init(interval: Duration = .milliseconds(500)) {
        self.interval = interval
    }

    func decide(now: ContinuousClock.Instant, isScanning: Bool) -> Decision {
        guard isScanning, let lastPublish else { return .publishNow }
        let elapsed = lastPublish.duration(to: now)
        return elapsed >= interval ? .publishNow : .scheduleTrailing(after: interval - elapsed)
    }

    mutating func didPublish(at now: ContinuousClock.Instant) {
        lastPublish = now
    }
}
