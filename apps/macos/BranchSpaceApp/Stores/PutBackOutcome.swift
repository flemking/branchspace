import Foundation
import BranchSpaceModels
import SafetyEngine

/// What a Put Back did across one or more receipts: how many trashed folders came back, which receipts are now fully
/// reverted, and why anything couldn't be restored.
struct PutBackOutcome: Sendable {
    struct Problem: Equatable, Sendable {
        /// The folder's original path.
        let path: String
        /// The path relative to its project (the full path when the project isn't known), so same-named folders stay
        /// distinct.
        let name: String
        let message: String
    }

    /// Trashed folders BranchSpace tried to put back.
    let attempted: Int
    /// Folders that are back where they were.
    let restored: Int
    /// The size of the receipts whose every trashed folder came back.
    let restoredBytes: UInt64
    /// Receipts whose every trashed folder came back and whose status is now `.reverted`.
    private(set) var revertedReceiptIDs: [String]
    let problems: [Problem]
    /// Why History couldn't record a receipt as put back, when that happened.
    private(set) var historyProblem: String?

    /// `results` maps each receipt id to what `TrashRestorer` did with that receipt's trashed results; `projectRoots`
    /// maps project ids to their folders, for naming problems relative to the project.
    init(receipts: [CleanupReceipt], results: [String: [TrashRestorer.Result]], projectRoots: [String: URL] = [:]) {
        var attempted = 0
        var restored = 0
        var restoredBytes: UInt64 = 0
        var reverted: [String] = []
        var problems: [Problem] = []
        for receipt in receipts {
            let outcomes = results[receipt.id] ?? []
            attempted += outcomes.count
            for result in outcomes {
                if let message = result.outcome.message {
                    problems.append(Problem(
                        path: result.path,
                        name: CleanupResults.displayName(of: result.path, projectRoot: projectRoots[receipt.projectID]),
                        message: message
                    ))
                } else {
                    restored += 1
                }
            }
            if !outcomes.isEmpty, outcomes.allSatisfy({ $0.outcome == .restored }) {
                reverted.append(receipt.id)
                restoredBytes += receipt.estimatedBytes
            }
        }
        self.attempted = attempted
        self.restored = restored
        self.restoredBytes = restoredBytes
        self.revertedReceiptIDs = reverted
        self.problems = problems
        self.historyProblem = nil
    }

    /// The same outcome, noting that `receiptID` couldn't be recorded as put back: its folders are back, but History
    /// still shows its old status.
    func recordingFailed(receiptID: String, reason: String) -> PutBackOutcome {
        var copy = self
        copy.revertedReceiptIDs.removeAll { $0 == receiptID }
        copy.historyProblem = "History couldn't be updated: " + reason
        return copy
    }

    /// The Trash locations of the receipts' trashed results, in order. Show in Trash selects the ones that still exist.
    static func trashURLs(in receipts: [CleanupReceipt]) -> [URL] {
        receipts.flatMap { receipt in
            receipt.results.compactMap { result -> URL? in
                guard case .trashed(let trashPath, _, _) = result.outcome else { return nil }
                return URL(fileURLWithPath: trashPath)
            }
        }
    }

    /// Restores every trashed result of `receipts` off the main actor and summarizes what happened.
    static func perform(
        on receipts: [CleanupReceipt],
        projectRoots: [String: URL] = [:],
        restorer: TrashRestorer = TrashRestorer()
    ) async -> PutBackOutcome {
        let results = await Task.detached(priority: .userInitiated) { () -> [String: [TrashRestorer.Result]] in
            var results: [String: [TrashRestorer.Result]] = [:]
            for receipt in receipts {
                results[receipt.id] = restorer.restore(receipt.results)
            }
            return results
        }.value
        return PutBackOutcome(receipts: receipts, results: results, projectRoots: projectRoots)
    }
}
