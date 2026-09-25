import Foundation
import ScannerCore

/// The status line for a scan's progress. These are the exact sentences the app has always shown; they live here
/// so `AppModel.statusMessage` and the toolbar scan control share one source.
enum ScanStatusText {
    static let broadRoot = "Scanning a very broad folder can take a long time — choose your projects folder for faster, focused results."

    /// The message for `progress`, or nil in the completed phase (the caller keeps whatever it last showed).
    static func message(for progress: ScanProgress, rootName: String, isBroadRoot: Bool) -> String? {
        switch progress.phase {
        case .discovering:
            if isBroadRoot { return broadRoot }
            return "Looking for Git repositories in \(rootName)…"
        case .measuring:
            if progress.totalRepositories == 0 {
                return "Checking for project folders…"
            }
            if progress.measuredProjects == 0 {
                return "Found \(progress.discoveredRepositories) repositories. Measuring storage…"
            }
            let issueSuffix = progress.issueCount == 0 ? "" : " · \(progress.issueCount) skipped"
            return "Found \(progress.discoveredRepositories) repositories · Measuring \(progress.measuredProjects) of \(progress.totalProjects)\(issueSuffix)…"
        case .completed:
            return nil
        }
    }
}

/// A running scan as the toolbar scan control draws it: a phase with counts, the fraction done when it is known,
/// and the full sentence for the tooltip and VoiceOver.
struct LiveScanStatus: Equatable {
    enum Phase: Equatable {
        /// Walking the folder for repositories; `found` so far.
        case discovering(found: Int)
        /// Measuring projects: `done` of `total`.
        case measuring(done: Int, total: Int)
        /// Every project is measured; recommendations and bookkeeping are finishing.
        case finishing
    }

    let phase: Phase
    let detail: String
    let issueCount: Int

    init(phase: Phase, detail: String, issueCount: Int) {
        self.phase = phase
        self.detail = detail
        self.issueCount = issueCount
    }

    init(progress: ScanProgress, detail: String) {
        switch progress.phase {
        case .discovering:
            phase = .discovering(found: progress.discoveredRepositories)
        case .measuring where progress.totalProjects > 0 && progress.measuredProjects >= progress.totalProjects,
             .completed:
            phase = .finishing
        case .measuring:
            phase = .measuring(done: progress.measuredProjects, total: progress.totalProjects)
        }
        self.detail = detail
        issueCount = progress.issueCount
    }

    /// 0...1 while measuring, 1 while finishing, nil while the total isn't known yet.
    var fraction: Double? {
        switch phase {
        case .discovering: return nil
        case .measuring(let done, let total): return total > 0 ? min(1, Double(done) / Double(total)) : nil
        case .finishing: return 1
        }
    }

    /// The short label beside the progress ring.
    var shortLabel: String {
        switch phase {
        case .discovering(let found): return found == 0 ? "Finding repositories" : "Found \(found) repositories"
        case .measuring(let done, let total): return total == 0 ? "Measuring" : "Measuring \(done) of \(total)"
        case .finishing: return "Finishing up"
        }
    }
}
