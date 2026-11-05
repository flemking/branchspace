import Foundation
import Observation

/// Where Smart Scan is: the start screen, scanning, the results, cleaning, or done. The work itself lives on AppModel
/// (`runSmartScan`, `smartClean`), which owns everything it scans and cleans.
@MainActor
@Observable
final class SmartScanState {
    enum Phase: Equatable {
        case idle
        case scanning
        case results
        case cleaning
        case done
    }

    struct Step: Identifiable, Equatable {
        let id: String
        let title: String
        var status: ReliefController.Status
    }

    var phase: Phase = .idle
    /// True while a scan runs in the background (at launch, or the daily check) without taking over the screen.
    var isQuietScanning = false
    private(set) var lastFinishedAt: Date?
    /// What the last scan found, for the sidebar badge. Set when a scan finishes or a clean ends, never mid-scan.
    var foundBytes: UInt64 = 0
    /// The tiles the user switched on or off; the rest follow `SmartScanPlan.isCheckedByDefault`.
    private var choices: [SmartScanGroup.Kind: Bool] = [:]
    /// The cleaning run on screen.
    var steps: [Step] = []
    /// What came back: freed for good, or moved to the Trash.
    var cleanedBytes: UInt64 = 0
    /// Set while the projects review is up, so its outcome finishes the run.
    var isAwaitingProjectReview = false

    @ObservationIgnored var scanTask: Task<Void, Never>?

    func isChecked(_ kind: SmartScanGroup.Kind) -> Bool {
        choices[kind] ?? SmartScanPlan.isCheckedByDefault(kind)
    }

    func setChecked(_ kind: SmartScanGroup.Kind, _ checked: Bool) {
        choices[kind] = checked
    }

    func scanFinished(at date: Date = Date()) {
        lastFinishedAt = date
    }

    /// Whether the last scan is recent enough to show its results again without scanning.
    func hasFreshResults(now: Date = Date(), within interval: TimeInterval = 30 * 60) -> Bool {
        guard let lastFinishedAt else { return false }
        return now.timeIntervalSince(lastFinishedAt) < interval
    }

    func beginCleaning(_ titles: [(id: String, title: String)]) {
        steps = titles.map { Step(id: $0.id, title: $0.title, status: .waiting) }
        cleanedBytes = 0
        phase = .cleaning
    }

    func update(_ id: String, _ status: ReliefController.Status) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].status = status
        if case .done(let bytes) = status { cleanedBytes += bytes }
    }
}
