import Foundation
import Observation
import DeveloperData

/// Runs the safe cache prunes by itself when the disk is critically low (Pro), and remembers when it last did, so a
/// cache is never pruned more than once in six hours and a failing tool isn't retried every few seconds.
///
/// What it may run is fixed by the catalog: only targets marked `automatable` — prunes that keep what's in use and
/// download again on demand. Never a full clean, models, logs, toolchains, Docker volumes or containers.
@MainActor
@Observable
final class AutoPruner {
    struct Outcome: Equatable {
        var freedBytes: UInt64 = 0
        var pruned: [String] = []
        /// Targets left alone, with why ("uv is running").
        var skipped: [String: String] = [:]
        var failed: [String: String] = [:]

        var didAnything: Bool { !pruned.isEmpty || !skipped.isEmpty || !failed.isEmpty }
    }

    /// A target isn't pruned again within this long.
    static let targetGap: TimeInterval = 6 * 3600
    /// Nor is a whole attempt repeated within this long, whatever happened.
    static let attemptGap: TimeInterval = 30 * 60
    /// Below this a prune isn't worth running.
    static let minimumBytes: UInt64 = 200_000_000

    private let defaults: UserDefaults
    private let now: () -> Date
    private(set) var isRunning = false

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
    }

    private static let attemptKey = "BranchSpace.autoPrune.lastAttempt"
    private static func targetKey(_ id: String) -> String { "BranchSpace.autoPrune.\(id)" }

    /// Whether an attempt may start now.
    var mayAttempt: Bool {
        guard !isRunning else { return false }
        let last = defaults.double(forKey: Self.attemptKey)
        return last == 0 || now().timeIntervalSince1970 - last >= Self.attemptGap
    }

    /// The prunes that may run now: automatable, big enough, and not run in the last six hours.
    func eligible(_ candidates: [ReliefCandidate]) -> [ReliefCandidate] {
        candidates.filter { candidate in
            guard candidate.isAutomatable, candidate.freeableBytes >= Self.minimumBytes else { return false }
            let last = defaults.double(forKey: Self.targetKey(candidate.id))
            return last == 0 || now().timeIntervalSince1970 - last >= Self.targetGap
        }
    }

    /// Runs each eligible prune in turn. `step` builds how to run one (it can refuse, by returning nil).
    func run(_ candidates: [ReliefCandidate], step: (ReliefCandidate) -> ReliefStep?) async -> Outcome {
        guard mayAttempt else { return Outcome() }
        isRunning = true
        defer { isRunning = false }
        defaults.set(now().timeIntervalSince1970, forKey: Self.attemptKey)

        var outcome = Outcome()
        for candidate in eligible(candidates) {
            guard let step = step(candidate) else { continue }
            switch await step.run() {
            case .freed(let bytes), .partly(let bytes, _, _):
                outcome.freedBytes += bytes
                outcome.pruned.append(candidate.name)
                defaults.set(now().timeIntervalSince1970, forKey: Self.targetKey(candidate.id))
            case .moved:
                // Automatic prunes only run tool commands; nothing they do goes to the Trash.
                outcome.pruned.append(candidate.name)
                defaults.set(now().timeIntervalSince1970, forKey: Self.targetKey(candidate.id))
            case .skipped(let reason):
                // Left for the next attempt: nothing ran, so nothing counts as pruned.
                outcome.skipped[candidate.name] = reason
            case .failed(let reason):
                outcome.failed[candidate.name] = reason
            }
        }
        return outcome
    }
}

/// What the auto-pruner needs to know about a target.
struct ReliefCandidate: Equatable {
    let id: String
    let name: String
    let freeableBytes: UInt64
    let isAutomatable: Bool
}

extension ReliefCandidate {
    /// What the prune that keeps what's in use frees: for Docker only dangling images and build cache, not every unused
    /// image the "up to" figure counts.
    init(_ measurement: DevDataMeasurement) {
        self.init(id: measurement.id, name: measurement.target.name, freeableBytes: measurement.keepInUseBytes,
                  isAutomatable: measurement.target.automatable)
    }
}
