import Foundation
import BranchSpaceModels
import DeveloperData

/// The Clean Up run's summary: its receipt, its duration and the closing note, from the steps' outcomes.
enum CleanUpSummary {
    /// Summary receipts' `projectID` prefix. My Mac's free-space chart and Activity's totals look for it.
    static let projectIDPrefix = "cleanup:"

    /// Completed when every step worked, partial when some did, failed when none did.
    static func status(_ statuses: [ReliefController.Status]) -> CleanupStatus {
        let worked = statuses.filter(\.worked).count
        if worked == statuses.count { return .completed }
        return worked > 0 ? .partial : .failed
    }

    /// One step as a result line of the summary receipt; Activity lists skipped and failed ones with their reason.
    static func result(title: String, status: ReliefController.Status) -> CandidateResult {
        switch status {
        case .skipped(let reason): CandidateResult(path: title, outcome: .skipped(reason: reason))
        case .failed(let reason): CandidateResult(path: title, outcome: .failed(message: reason))
        default: CandidateResult(path: title, outcome: .removed)
        }
    }

    /// "40 s", "2 min 40 s", "1 h 5 min".
    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(Int(interval.rounded()), 0)
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 {
            let rest = seconds % 60
            return rest == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(rest) s"
        }
        let minutes = (seconds % 3600) / 60
        return minutes == 0 ? "\(seconds / 3600) h" : "\(seconds / 3600) h \(minutes) min"
    }

    /// What's true about the steps that worked, and only that. Nil when nothing did.
    static func note(_ statuses: [ReliefController.Status]) -> String? {
        let pruned = statuses.contains { if case .done = $0 { true } else { false } }
        let moved = statuses.contains(where: \.isMoved)
        guard pruned || moved else { return nil }
        var lines: [String] = []
        if pruned { lines.append("Caches and build folders come back on the next install or build.") }
        if moved { lines.append("What moved to the Trash is still there — Put Back restores it.") }
        lines.append("Nothing in your documents or source code was touched.")
        return lines.joined(separator: " ")
    }
}

extension ReliefController.Status {
    var worked: Bool {
        switch self {
        case .done, .moved: true
        default: false
        }
    }

    var isMoved: Bool { if case .moved = self { true } else { false } }
}

extension CleanupReceipt {
    /// A Clean Up run's summary: its steps keep their own receipts, so its bytes are never added to theirs.
    var isCleanUpSummary: Bool { projectID.hasPrefix(CleanUpSummary.projectIDPrefix) }
}

extension DevDataCleaningPlan {
    /// The plan as a Clean Up step: what it runs and what it covers, for the running and Done lists.
    func reliefStep(id: String, run: @escaping @MainActor () async -> ReliefStepResult) -> ReliefStep {
        let commands = commands.map(\.display)
        let items: [ReliefStep.Item] = if isTrash {
            trashItems.map { ReliefStep.Item(name: $0.name, bytes: $0.freeableBytes) }
        } else if !locations.isEmpty {
            locations.map { ReliefStep.Item(name: branchSpaceCompactPath($0)) }
        } else {
            [ReliefStep.Item(name: title, bytes: estimatedBytes > 0 ? estimatedBytes : nil)]
        }
        return ReliefStep(
            id: id, title: name,
            how: isTrash ? "In the Trash · Put Back works" : commands.joined(separator: " · "),
            items: items,
            doing: isTrash ? "Moving to the Trash…" : commands.first.map { "\($0)…" },
            category: isDocker ? .containers : DevDataCatalog.target(id: receiptID)?.category,
            run: run
        )
    }
}
