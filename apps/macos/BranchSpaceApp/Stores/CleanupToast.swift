import Foundation
import BranchSpaceModels

/// A short message at the bottom of the main window after a cleanup or a Put Back, with the actions that fit it.
struct CleanupToast: Identifiable, Equatable {
    enum Action: Equatable {
        case putBack
        case showInTrash
    }

    let id = UUID()
    let title: String
    let subtitle: String?
    /// The receipts that Put Back and Show in Trash act on.
    let receipts: [CleanupReceipt]
    let actions: [Action]

    /// How long the toast stays up while the pointer isn't over it.
    static let visibleDuration: Duration = .seconds(8)
    /// At most this many problems are listed; the rest are counted.
    static let maximumProblemLines = 3

    /// After a cleanup: what moved to the Trash, with Put Back and Show in Trash. Nil when nothing moved.
    static func moved(_ receipts: [CleanupReceipt]) -> CleanupToast? {
        guard !receipts.isEmpty else { return nil }
        let bytes = receipts.reduce(UInt64(0)) { $0 + $1.estimatedBytes }
        return CleanupToast(
            title: "Moved \(branchSpaceFormatBytes(bytes)) to the Trash",
            subtitle: "The space comes back when you empty the Trash.",
            receipts: receipts,
            actions: [.putBack, .showInTrash]
        )
    }

    /// After a Put Back: the size that came back, or what couldn't be restored (with Show in Trash, so Finder's own
    /// Put Back is one click away).
    static func putBack(_ outcome: PutBackOutcome, receipts: [CleanupReceipt] = []) -> CleanupToast {
        if outcome.problems.isEmpty {
            guard outcome.attempted > 0 else {
                return CleanupToast(title: "Nothing to put back.", subtitle: outcome.historyProblem, receipts: [], actions: [])
            }
            return CleanupToast(
                title: "Put back \(branchSpaceFormatBytes(outcome.restoredBytes)).",
                subtitle: outcome.historyProblem,
                receipts: [],
                actions: []
            )
        }

        let title = outcome.restored == 0
            ? "Couldn't put the folders back."
            : "Put back \(outcome.restored) of \(outcome.attempted) folders."
        var lines = outcome.problems.prefix(maximumProblemLines).map { "\($0.name): \($0.message)" }
        let hidden = outcome.problems.count - lines.count
        if hidden > 0 { lines.append("and \(hidden) more") }
        if let historyProblem = outcome.historyProblem { lines.append(historyProblem) }
        return CleanupToast(title: title, subtitle: lines.joined(separator: "\n"), receipts: receipts, actions: [.showInTrash])
    }

    /// A plain message with no actions.
    static func message(_ title: String) -> CleanupToast {
        CleanupToast(title: title, subtitle: nil, receipts: [], actions: [])
    }

    static func == (lhs: CleanupToast, rhs: CleanupToast) -> Bool {
        lhs.id == rhs.id
    }
}
