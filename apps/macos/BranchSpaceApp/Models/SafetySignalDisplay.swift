import SwiftUI
import BranchSpaceModels
import SafetyEngine

/// A compact evidence badge's tint, SF Symbol and detail sentence — rendered as a capsule in Worktrees and
/// Overview rows, with `detail` doubling as the badge's accessibility label and `.help` tooltip.
struct SafetyBadge: Equatable {
    let title: String
    let tint: Color
    let systemImage: String
    let detail: String
}

extension GitWorkingState {
    /// The compact row badge for this Git state, or nil when there is nothing to call out.
    ///
    /// `isGitWorktree` mirrors `SafetyEvidence.git(isGitWorktree:state:)`: a standalone, non-Git project is
    /// always scanned with a placeholder `.unknown` state (see `ScannerCore.notAGitWorkingTree`), not a real
    /// failed read, so it must never surface a "Git status unknown" badge — BranchSpace never tried and failed,
    /// the folder just isn't a Git repository.
    func rowBadge(isGitWorktree: Bool) -> SafetyBadge? {
        guard isGitWorktree else { return nil }
        switch self {
        case .clean:
            return nil
        case .dirty:
            return SafetyBadge(
                title: "Uncommitted changes",
                tint: BranchSpacePalette.warning,
                systemImage: "pencil.circle",
                detail: "Uncommitted changes — cleaning generated folders won't touch them."
            )
        case .unknown(let reason):
            return SafetyBadge(
                title: "Git status unknown",
                tint: BranchSpacePalette.muted,
                systemImage: "questionmark.circle",
                detail: "Couldn't read Git status: \(reason)"
            )
        }
    }
}

extension ProjectUsage {
    /// The compact row badge for this usage. `.free` needs no callout; `.unknown` is surfaced only in the
    /// project detail's Safety section, never as a row badge.
    var rowBadge: SafetyBadge? {
        switch self {
        case .free, .unknown:
            return nil
        case .inUse(let processes):
            return SafetyBadge(
                title: "In use",
                tint: BranchSpacePalette.warning,
                systemImage: "bolt.horizontal.circle",
                detail: ProcessUsageDisplay.summary(of: processes)
            )
        }
    }
}

/// Shared formatting for the processes BranchSpace found running inside a project.
enum ProcessUsageDisplay {
    /// "In use by node (pid 812), zsh (pid 700)" — up to every process, joined with a trailing "and".
    static func summary(of processes: [ProcessUsage]) -> String {
        let names = processes.sorted { $0.pid < $1.pid }.map { "\($0.name) (pid \($0.pid))" }
        return "In use by \(joinedWithAnd(names))"
    }

    private static func joinedWithAnd(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }
}

extension GeneratedItemKind {
    /// "Dependencies" / "Build output" / "Cache" — the label shown in "What BranchSpace found".
    var displayName: String {
        switch self {
        case .dependencies: return "Dependencies"
        case .buildOutput: return "Build output"
        case .cache: return "Cache"
        }
    }
}

/// One evidence line for the project detail's Safety section: an icon kind and the sentence beside it.
struct SafetyEvidence: Equatable {
    enum Kind {
        case good
        case warning
        case unknown
        /// Informational, neither good nor bad — e.g. a project that isn't a Git worktree at all.
        case neutral

        var systemImage: String {
            switch self {
            case .good: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .unknown: return "questionmark.circle"
            case .neutral: return "circle.dashed"
            }
        }

        var tint: Color {
            switch self {
            case .good: return BranchSpacePalette.teal
            case .warning: return BranchSpacePalette.warning
            case .unknown, .neutral: return BranchSpacePalette.muted
            }
        }
    }

    let kind: Kind
    let text: String

    /// The Git evidence line. A project that isn't a Git worktree always reads "Not a Git worktree", whatever
    /// its `state` happens to hold (scanned local projects carry a placeholder `.unknown` state, not a real one).
    static func git(isGitWorktree: Bool, state: GitWorkingState) -> SafetyEvidence {
        guard isGitWorktree else { return SafetyEvidence(kind: .neutral, text: "Not a Git worktree") }
        switch state {
        case .clean:
            return SafetyEvidence(kind: .good, text: "No uncommitted changes")
        case .dirty:
            return SafetyEvidence(kind: .warning, text: "Uncommitted changes — cleaning generated folders won't touch them")
        case .unknown(let reason):
            return SafetyEvidence(kind: .unknown, text: "Couldn't read Git status: \(reason)")
        }
    }

    /// The running-processes evidence line. `usage` is nil until BranchSpace has swept this project at least once.
    static func processes(_ usage: ProjectUsage?) -> SafetyEvidence {
        switch usage {
        case nil:
            return SafetyEvidence(kind: .unknown, text: Self.notYetCheckedReason)
        case .free:
            return SafetyEvidence(kind: .good, text: "No running processes in this folder")
        case .inUse(let processes):
            return SafetyEvidence(kind: .warning, text: ProcessUsageDisplay.summary(of: processes))
        case .unknown(let reason):
            return SafetyEvidence(kind: .unknown, text: reason)
        }
    }

    static let notYetCheckedReason = "BranchSpace hasn't checked this project for running processes yet."
}
