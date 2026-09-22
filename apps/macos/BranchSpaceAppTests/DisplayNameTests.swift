import Testing
import BranchSpaceModels
import SafetyEngine
@testable import BranchSpaceApp

@Suite("Display names, state badges, and the Worktrees empty-state decision")
struct DisplayNameTests {
    @Test("ProjectState.displayName matches the brief's copy for every state")
    func projectStateDisplayNames() {
        #expect(ProjectState.active.displayName == "Active")
        #expect(ProjectState.recent.displayName == "Recent")
        #expect(ProjectState.dormant.displayName == "Dormant")
        #expect(ProjectState.protected.displayName == "Protected")
        #expect(ProjectState.locked.displayName == "In use")
        #expect(ProjectState.hibernated.displayName == "Hibernated")
    }

    @Test("CleanupStatus.displayName matches the brief's copy for every status")
    func cleanupStatusDisplayNames() {
        #expect(CleanupStatus.planned.displayName == "Planned")
        #expect(CleanupStatus.completed.displayName == "Completed")
        #expect(CleanupStatus.partial.displayName == "Partial")
        #expect(CleanupStatus.failed.displayName == "Failed")
        #expect(CleanupStatus.canceled.displayName == "Canceled")
        #expect(CleanupStatus.reverted.displayName == "Put back")
    }

    @Test("every project state's badge (tint + symbol) is distinct from every other state's")
    func badgeMapIsDistinctAcrossAllSixStates() {
        let badges = ProjectState.allCases.map { ($0, $0.badge) }
        for i in badges.indices {
            for j in badges.indices where j > i {
                let (lhsState, lhsBadge) = badges[i]
                let (rhsState, rhsBadge) = badges[j]
                #expect(
                    lhsBadge != rhsBadge,
                    "\(lhsState) and \(rhsState) share the same badge tint and symbol"
                )
            }
        }
    }

    @Test("the empty state is 'search' whenever the query isn't empty, regardless of filter")
    func searchEmptyWinsOverFilter() {
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: false, filter: .all) == .searchEmpty)
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: false, filter: .active) == .searchEmpty)
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: false, filter: .recent) == .searchEmpty)
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: false, filter: .dormant) == .searchEmpty)
    }

    @Test("with an empty query, the 'all' filter is truly empty and any other filter is a filtered-empty state")
    func filteredEmptyOnlyWhenFilterIsNarrower() {
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: true, filter: .all) == .trulyEmpty)
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: true, filter: .active) == .filteredEmpty(.active))
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: true, filter: .recent) == .filteredEmpty(.recent))
        #expect(WorktreesEmptyState.resolve(queryIsEmpty: true, filter: .dormant) == .filteredEmpty(.dormant))
    }

    @Test("GeneratedItemKind.displayName matches the brief's copy for every kind")
    func generatedItemKindDisplayNames() {
        #expect(GeneratedItemKind.dependencies.displayName == "Dependencies")
        #expect(GeneratedItemKind.buildOutput.displayName == "Build output")
        #expect(GeneratedItemKind.cache.displayName == "Cache")
    }

    @Test("GitWorkingState.rowBadge is nil when clean, and carries the brief's tint/symbol/detail otherwise")
    func gitWorkingStateRowBadge() throws {
        #expect(GitWorkingState.clean.rowBadge(isGitWorktree: true) == nil)

        let dirty = try #require(GitWorkingState.dirty.rowBadge(isGitWorktree: true))
        #expect(dirty.title == "Uncommitted changes")
        #expect(dirty.systemImage == "pencil.circle")

        let unknown = try #require(GitWorkingState.unknown(reason: "git timed out").rowBadge(isGitWorktree: true))
        #expect(unknown.title == "Git status unknown")
        #expect(unknown.systemImage == "questionmark.circle")
        #expect(unknown.detail == "Couldn't read Git status: git timed out")
    }

    @Test("a standalone, non-Git project never shows a 'Git status unknown' row badge")
    func gitWorkingStateRowBadgeIsNilForNonGitProjects() {
        // The exact sentinel ScannerCore gives every non-Git "standalone" project (see
        // ScannerCore.notAGitWorkingTree): BranchSpace never tried and failed to read Git status here, the
        // folder just isn't a Git repository, so it must show no badge at all — not "Git status unknown".
        let sentinel = GitWorkingState.unknown(reason: "Not a Git working tree")
        #expect(sentinel.rowBadge(isGitWorktree: false) == nil)

        // Even a state that would otherwise badge (dirty, or a genuine unreadable-status reason) must still
        // show nothing once `isGitWorktree` is false — the row badge exists to report Git state, and a
        // non-Git project has none to report.
        #expect(GitWorkingState.dirty.rowBadge(isGitWorktree: false) == nil)
        #expect(GitWorkingState.clean.rowBadge(isGitWorktree: false) == nil)
    }

    @Test("ProjectUsage.rowBadge shows nothing for .free or .unknown, and 'In use' for .inUse")
    func projectUsageRowBadge() throws {
        #expect(ProjectUsage.free.rowBadge == nil)
        #expect(ProjectUsage.unknown(reason: "couldn't list processes").rowBadge == nil)

        let process = ProcessUsage(pid: 812, name: "node", workingDirectory: "/tmp/project")
        let badge = try #require(ProjectUsage.inUse([process]).rowBadge)
        #expect(badge.title == "In use")
        #expect(badge.systemImage == "bolt.horizontal.circle")
        #expect(badge.detail == "In use by node (pid 812)")
    }

    @Test("ProcessUsageDisplay.summary joins two or more processes, sorted by ascending pid, with a trailing 'and'")
    func processUsageDisplaySummary() {
        let node = ProcessUsage(pid: 812, name: "node", workingDirectory: "/tmp/project")
        let zsh = ProcessUsage(pid: 700, name: "zsh", workingDirectory: "/tmp/project")
        #expect(ProcessUsageDisplay.summary(of: [node]) == "In use by node (pid 812)")
        #expect(ProcessUsageDisplay.summary(of: [node, zsh]) == "In use by zsh (pid 700) and node (pid 812)")
        // Sorted by pid regardless of input order.
        #expect(ProcessUsageDisplay.summary(of: [zsh, node]) == "In use by zsh (pid 700) and node (pid 812)")
    }

    @Test("SafetyEvidence.git reads 'Not a Git worktree' for a non-Git project, whatever its state holds")
    func safetyEvidenceGitNonGitWorktree() {
        let evidence = SafetyEvidence.git(isGitWorktree: false, state: .unknown(reason: "Not a Git working tree"))
        #expect(evidence.kind == .neutral)
        #expect(evidence.text == "Not a Git worktree")
    }

    @Test("SafetyEvidence.git matches the brief's copy for clean, dirty, and unknown Git worktrees")
    func safetyEvidenceGitWorktreeStates() {
        let clean = SafetyEvidence.git(isGitWorktree: true, state: .clean)
        #expect(clean.kind == .good)
        #expect(clean.text == "No uncommitted changes")

        let dirty = SafetyEvidence.git(isGitWorktree: true, state: .dirty)
        #expect(dirty.kind == .warning)
        #expect(dirty.text == "Uncommitted changes — cleaning generated folders won't touch them")

        let unknown = SafetyEvidence.git(isGitWorktree: true, state: .unknown(reason: "git timed out"))
        #expect(unknown.kind == .unknown)
        #expect(unknown.text == "Couldn't read Git status: git timed out")
    }

    @Test("SafetyEvidence.processes matches the brief's copy for every usage state, including not-yet-checked")
    func safetyEvidenceProcessesStates() {
        #expect(SafetyEvidence.processes(nil).kind == .unknown)

        let free = SafetyEvidence.processes(.free)
        #expect(free.kind == .good)
        #expect(free.text == "No running processes in this folder")

        let node = ProcessUsage(pid: 812, name: "node", workingDirectory: "/tmp/project")
        let zsh = ProcessUsage(pid: 700, name: "zsh", workingDirectory: "/tmp/project")
        let inUse = SafetyEvidence.processes(.inUse([node, zsh]))
        #expect(inUse.kind == .warning)
        #expect(inUse.text == "In use by zsh (pid 700) and node (pid 812)")

        let unknown = SafetyEvidence.processes(.unknown(reason: "couldn't inspect 2 running processes"))
        #expect(unknown.kind == .unknown)
        #expect(unknown.text == "couldn't inspect 2 running processes")
    }
}
