import Testing
import BranchSpaceModels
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
}
