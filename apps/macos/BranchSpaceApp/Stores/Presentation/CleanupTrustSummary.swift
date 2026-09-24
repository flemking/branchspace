import Foundation
import BranchSpaceModels
import SafetyEngine

/// A cleanup review restated as the four questions every BranchSpace action answers: what will change, why it's
/// considered safe, what stays untouched, and how to restore it. Built once per review so the sheet only lays it out.
struct CleanupTrustSummary: Equatable {
    /// One project's share of the review.
    struct ChangeGroup: Identifiable, Equatable {
        let id: String
        /// "repository · branch".
        let title: String
        let items: [ChangeItem]

        var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
    }

    /// One folder that will move to the Trash.
    struct ChangeItem: Identifiable, Equatable {
        let id: String
        let name: String
        let path: URL
        let reason: String
        let bytes: UInt64
    }

    /// A protected path the plan left out, and why.
    struct ProtectedPath: Identifiable, Equatable {
        let id: String
        let projectTitle: String
        let name: String
        let reason: String
    }

    /// One way back.
    struct RestoreStep: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        /// A command to copy, when the step is one.
        let command: String?
    }

    let bytes: UInt64
    let candidateCount: Int
    let projectCount: Int
    let whatChanges: [ChangeGroup]
    let whySafe: [SafetyEvidence]
    let untouched: [String]
    let protectedPaths: [ProtectedPath]
    let restore: [RestoreStep]
    /// When the oldest plan in the review stops being executable.
    let expiresAt: Date?

    var isEmpty: Bool { candidateCount == 0 }

    static let alwaysUntouched = [
        "Source code and project configuration",
        "Git history, branches and worktree metadata",
        "Lockfiles and environment files (.env*)",
        "Anything outside the chosen folder, and symbolic links"
    ]

    init(review: CleanupReview, usage: [String: ProjectUsage]) {
        let items = review.items
        bytes = review.estimatedBytes
        candidateCount = review.candidateCount
        projectCount = items.count

        whatChanges = items.compactMap { item in
            guard !item.plan.candidates.isEmpty else { return nil }
            return ChangeGroup(
                id: item.id,
                title: Self.title(for: item.project),
                items: item.plan.candidates.map { candidate in
                    ChangeItem(
                        id: "\(item.id):\(candidate.id)",
                        name: Self.relativeName(of: candidate.path, in: item.project.path),
                        path: candidate.path,
                        reason: candidate.reason,
                        bytes: candidate.estimatedBytes
                    )
                }
            )
        }

        var evidence = [SafetyEvidence(kind: .good, text: "Every folder is generated data your package manager can rebuild")]
        let gitWorktrees = items.filter { $0.project.isGitWorktree }
        let dirty = gitWorktrees.filter { $0.project.gitState.hasUncommittedChanges }
        let unreadable = gitWorktrees.filter { if case .unknown = $0.project.gitState { true } else { false } }
        if !dirty.isEmpty {
            evidence.append(SafetyEvidence(kind: .warning, text: dirty.count == 1
                ? "Uncommitted changes in \(Self.title(for: dirty[0].project)) stay untouched"
                : "Uncommitted changes in \(dirty.count) worktrees stay untouched"))
        } else if !unreadable.isEmpty {
            evidence.append(SafetyEvidence(kind: .unknown, text: unreadable.count == 1
                ? "Couldn't read Git status for \(Self.title(for: unreadable[0].project))"
                : "Couldn't read Git status for \(unreadable.count) worktrees"))
        } else if !gitWorktrees.isEmpty {
            evidence.append(SafetyEvidence(kind: .good, text: "No uncommitted changes"))
        }
        let busy = items.compactMap { item -> [ProcessUsage]? in
            if case .inUse(let processes) = usage[item.project.id] { processes } else { nil }
        }
        if let processes = busy.first, busy.count == 1 {
            evidence.append(SafetyEvidence(kind: .warning, text: ProcessUsageDisplay.summary(of: processes) + " — checked again before anything moves"))
        } else if busy.count > 1 {
            evidence.append(SafetyEvidence(kind: .warning, text: "\(busy.count) worktrees are in use — checked again before anything moves"))
        } else {
            evidence.append(SafetyEvidence(kind: .good, text: "Running processes are checked again right before anything moves"))
        }
        evidence.append(SafetyEvidence(kind: .neutral, text: "Folders that changed since this review are skipped, never moved"))
        whySafe = evidence

        untouched = Self.alwaysUntouched
        protectedPaths = items.flatMap { item in
            item.plan.protectedReasons.map { reason in
                ProtectedPath(
                    id: "\(item.id):\(reason.path.path)",
                    projectTitle: Self.title(for: item.project),
                    name: reason.path.lastPathComponent,
                    reason: reason.reason
                )
            }
        }

        var steps = [
            RestoreStep(
                id: "put-back",
                title: "Put Back",
                detail: "Right after the cleanup, or any time later from Activity, as long as the folders are still in the Trash.",
                command: nil
            ),
            RestoreStep(
                id: "finder",
                title: "Finder",
                detail: "Everything goes to the Trash, not deleted: Finder's Put Back works too. Disk space returns when the Trash is emptied.",
                command: nil
            )
        ]
        var seenCommands = Set<String>()
        for item in items {
            guard let plan = try? WakeCommandBuilder().make(for: item.project.packageManager, workingDirectory: item.project.path),
                  seenCommands.insert(plan.displayCommand).inserted else { continue }
            steps.append(RestoreStep(
                id: "wake-\(item.project.packageManager.rawValue)",
                title: "Reinstall dependencies",
                detail: "Or rebuild them from the lockfile. Scripts stay disabled until you review them.",
                command: plan.displayCommand
            ))
        }
        restore = steps

        expiresAt = items.map(\.plan.createdAt).min()?.addingTimeInterval(CleanupPlan.maximumAge)
    }

    static func title(for project: ProjectRecord) -> String {
        "\(project.repositoryName) · \(AgentWorktrees.branchLabel(for: project))"
    }

    /// The candidate's path relative to its project ("node_modules", "apps/web/.next"), or its last component when
    /// it isn't under the project.
    static func relativeName(of path: URL, in projectRoot: URL) -> String {
        let root = projectRoot.standardizedFileURL.path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        let standard = path.standardizedFileURL.path
        return standard.hasPrefix(prefix) ? String(standard.dropFirst(prefix.count)) : path.lastPathComponent
    }
}
