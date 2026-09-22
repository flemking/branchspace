import Foundation
import BranchSpaceModels
import SafetyEngine

/// What the review sheet shows after a run that didn't fully succeed: one row per project with a status badge and
/// every path that wasn't cleaned, with its plain reason.
struct CleanupResults: Equatable {
    enum Badge: Equatable {
        case completed
        case partial
        case failed

        var title: String {
            switch self {
            case .completed: return "Completed"
            case .partial: return "Partial"
            case .failed: return "Failed"
            }
        }
    }

    /// One reason under a project: a path that wasn't cleaned (`name` is its folder name) or, with no name, why the
    /// project stopped early.
    struct Line: Equatable, Hashable {
        let name: String?
        let reason: String
    }

    struct Row: Identifiable, Equatable {
        let id: String
        let project: ProjectRecord
        /// "repository / branch"
        let title: String
        let badge: Badge
        let lines: [Line]
    }

    static let expiredReason = "The review expired before BranchSpace reached it — review it again."

    let rows: [Row]
    /// Receipts that moved at least one folder to the Trash: what the completion toast, Put Back and Show in Trash
    /// act on.
    let movedReceipts: [CleanupReceipt]

    init(outcome: CleanupReviewOutcome) {
        rows = outcome.items.map(Self.row(for:))
        movedReceipts = outcome.receipts.filter { receipt in
            receipt.results.contains { if case .trashed = $0.outcome { return true } else { return false } }
        }
    }

    /// True when anything needs the user's attention: a project that didn't fully clean, or a note about one that did.
    var needsAttention: Bool {
        rows.contains { $0.badge != .completed || !$0.lines.isEmpty }
    }

    /// The projects "Review Again" re-plans: every one that didn't fully clean, expired ones included.
    var retryProjects: [ProjectRecord] {
        rows.filter { $0.badge != .completed }.map(\.project)
    }

    /// The size of everything moved to the Trash.
    var movedBytes: UInt64 {
        movedReceipts.reduce(0) { $0 + $1.estimatedBytes }
    }

    private static func row(for item: CleanupReviewOutcome.Item) -> Row {
        let project = item.item.project
        var lines: [Line] = []
        var badge = Badge.failed
        if let receipt = item.receipt {
            lines = receipt.results.compactMap { result in
                let name = URL(fileURLWithPath: result.path).lastPathComponent
                switch result.outcome {
                case .skipped(let reason): return Line(name: name, reason: reason)
                case .failed(let message): return Line(name: name, reason: message)
                case .trashed, .removed: return nil
                }
            }
            let succeeded = receipt.results.filter(CleanupTotals.succeeded).count
            if succeeded == 0 {
                badge = .failed
            } else if succeeded >= item.item.plan.candidates.count {
                badge = .completed
            } else {
                badge = .partial
            }
        }
        if let interruption = item.interruption {
            lines.append(Line(name: nil, reason: item.expired ? expiredReason : interruption))
        }
        return Row(
            id: item.item.id,
            project: project,
            title: project.repositoryName + " / " + project.branchName,
            badge: badge,
            lines: lines
        )
    }
}
