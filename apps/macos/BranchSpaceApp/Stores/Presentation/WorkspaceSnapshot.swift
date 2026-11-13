import Foundation
import BranchSpaceModels
import SafetyEngine

/// One worktree or local project as the UI shows it: every value a row, a table cell or the inspector header needs,
/// computed once when the snapshot is built so view bodies never search, format paths or build wake commands.
struct WorktreeRow: Identifiable, Equatable {
    let id: String
    let branchName: String
    let repositoryName: String
    /// The group the row belongs to: its repository's id, or `WorkspaceSnapshot.localGroupID`.
    let groupID: String
    let path: URL
    let compactPath: String
    let packageManager: PackageManager
    let lastActivity: Date
    let state: ProjectState
    /// Sort order for the Status column: the states that most need attention sort first.
    let stateRank: Int
    let totalBytes: UInt64
    let reclaimableBytes: UInt64
    let isGitWorktree: Bool
    let gitBadge: SafetyBadge?
    let usageBadge: SafetyBadge?
    /// The restore command for this project's package manager, or nil when there is no lockfile to restore from.
    let wakeCommand: String?
    /// Lowercased repository, branch and path, matched by search.
    let searchKey: String

    /// Every badge the row calls out besides its state, in display order.
    var badges: [SafetyBadge] { [gitBadge, usageBadge].compactMap { $0 } }

    init(project: ProjectRecord, groupID: String, usage: ProjectUsage?) {
        id = project.id
        branchName = AgentWorktrees.branchLabel(for: project)
        repositoryName = project.repositoryName
        self.groupID = groupID
        path = project.path
        compactPath = branchSpaceCompactPath(project.path)
        packageManager = project.packageManager
        lastActivity = project.lastSourceActivity
        state = project.state
        stateRank = Self.rank(of: project.state)
        totalBytes = project.totalBytes
        reclaimableBytes = project.reclaimableBytes
        isGitWorktree = project.isGitWorktree
        gitBadge = project.gitState.rowBadge(isGitWorktree: project.isGitWorktree)
        usageBadge = usage?.rowBadge
        wakeCommand = (try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path))?.displayCommand
        searchKey = [project.repositoryName, branchName, project.path.path].joined(separator: "\n").lowercased()
    }

    static func rank(of state: ProjectState) -> Int {
        switch state {
        case .dormant: return 0
        case .recent: return 1
        case .active: return 2
        case .locked: return 3
        case .protected: return 4
        case .hibernated: return 5
        }
    }
}

/// A repository (or the "Local projects" bucket) and the rows under it, in scan order.
struct RepositoryGroup: Identifiable, Equatable {
    let id: String
    let name: String
    let isLocal: Bool
    let rowIDs: [String]
    let totalBytes: UInt64
    let reclaimableBytes: UInt64
}

/// Totals across every project showing.
struct WorkspaceTotals: Equatable {
    var totalBytes: UInt64 = 0
    var reclaimableBytes: UInt64 = 0
    var projectCount = 0
    var repositoryCount = 0
    var stateCounts: [ProjectState: Int] = [:]
    /// Reclaimable bytes per state, for the storage bar under the Overview hero.
    var reclaimableByState: [ProjectState: UInt64] = [:]
    /// Dormant projects that still hold something to reclaim: the Worktrees badge and the hero's call to action.
    var dormantReclaimableCount = 0
    var dormantReclaimableBytes: UInt64 = 0

    /// Measured bytes that aren't rebuildable: source, Git data, and generated data BranchSpace won't touch.
    var keptBytes: UInt64 { totalBytes > reclaimableBytes ? totalBytes - reclaimableBytes : 0 }
    var otherReclaimableBytes: UInt64 { reclaimableBytes - min(reclaimableBytes, dormantReclaimableBytes) }
}

/// Everything the main window renders about the scanned workspace, built in one O(n) pass from the controller's
/// published state. The presenter republishes it at most a couple of times a second during a scan, so the whole UI
/// sees one consistent picture instead of recomputing filters and totals on every 100 ms progress drain.
struct WorkspaceSnapshot: Equatable {
    static let localGroupID = "branchspace.local-projects"
    /// How many rows `largestReclaimable` keeps.
    static let largestLimit = 20
    static let empty = WorkspaceSnapshot(rows: [], groups: [], totals: WorkspaceTotals(), issues: [], projectsByID: [:], usageByID: [:])

    /// Bumped by the presenter on every publish, so views can key animations to "the data changed".
    var version = 0
    /// Rows in display order: each repository's worktrees in scan order, then local projects.
    let rows: [WorktreeRow]
    let groups: [RepositoryGroup]
    let totals: WorkspaceTotals
    let issues: [ScanIssue]
    /// The records behind the rows. Actions (review, open, terminal) still take a `ProjectRecord`.
    let projectsByID: [String: ProjectRecord]
    /// The last process sweep per project, published with the rows so the inspector and review agree with the badges.
    let usageByID: [String: ProjectUsage]
    let rowsByID: [String: WorktreeRow]
    /// The biggest reclaimable rows, largest first: the Projects map's bubbles and its short list.
    let largestReclaimable: [WorktreeRow]

    init(
        rows: [WorktreeRow],
        groups: [RepositoryGroup],
        totals: WorkspaceTotals,
        issues: [ScanIssue],
        projectsByID: [String: ProjectRecord],
        usageByID: [String: ProjectUsage]
    ) {
        self.rows = rows
        self.usageByID = usageByID
        self.groups = groups
        self.totals = totals
        self.issues = issues
        self.projectsByID = projectsByID
        rowsByID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        largestReclaimable = Array(
            rows.filter { $0.reclaimableBytes > 0 }
                .sorted { $0.reclaimableBytes > $1.reclaimableBytes }
                .prefix(Self.largestLimit)
        )
    }

    var isEmpty: Bool { rows.isEmpty }

    /// Builds the snapshot. Worktrees are matched to projects through a standardized-path dictionary, so this is
    /// linear in the number of projects rather than a search per worktree.
    static func make(
        projects: [ProjectRecord],
        repositories: [RepositoryRecord],
        usage: [String: ProjectUsage],
        issues: [ScanIssue]
    ) -> WorkspaceSnapshot {
        var projectsByPath: [String: ProjectRecord] = [:]
        var projectsByID: [String: ProjectRecord] = [:]
        for project in projects {
            projectsByPath[project.path.standardizedFileURL.path] = projectsByPath[project.path.standardizedFileURL.path] ?? project
            projectsByID[project.id] = projectsByID[project.id] ?? project
        }

        var rows: [WorktreeRow] = []
        var groups: [RepositoryGroup] = []
        var placed = Set<String>()
        var totals = WorkspaceTotals()

        func place(_ project: ProjectRecord, in groupID: String) -> WorktreeRow? {
            guard placed.insert(project.id).inserted else { return nil }
            let row = WorktreeRow(project: project, groupID: groupID, usage: usage[project.id])
            rows.append(row)
            totals.totalBytes += row.totalBytes
            totals.reclaimableBytes += row.reclaimableBytes
            totals.stateCounts[row.state, default: 0] += 1
            totals.reclaimableByState[row.state, default: 0] += row.reclaimableBytes
            if row.state == .dormant, row.reclaimableBytes > 0 {
                totals.dormantReclaimableCount += 1
                totals.dormantReclaimableBytes += row.reclaimableBytes
            }
            return row
        }

        for repository in repositories {
            let groupRows = repository.worktrees.compactMap { worktree -> WorktreeRow? in
                guard let project = projectsByPath[worktree.path.standardizedFileURL.path] else { return nil }
                return place(project, in: repository.id)
            }
            guard !groupRows.isEmpty else { continue }
            groups.append(RepositoryGroup(
                id: repository.id,
                name: repository.repositoryName,
                isLocal: false,
                rowIDs: groupRows.map(\.id),
                totalBytes: groupRows.reduce(0) { $0 + $1.totalBytes },
                reclaimableBytes: groupRows.reduce(0) { $0 + $1.reclaimableBytes }
            ))
        }

        let localRows = projects.compactMap { place($0, in: localGroupID) }
        if !localRows.isEmpty {
            groups.append(RepositoryGroup(
                id: localGroupID,
                name: "Local projects",
                isLocal: true,
                rowIDs: localRows.map(\.id),
                totalBytes: localRows.reduce(0) { $0 + $1.totalBytes },
                reclaimableBytes: localRows.reduce(0) { $0 + $1.reclaimableBytes }
            ))
        }

        totals.projectCount = rows.count
        totals.repositoryCount = repositories.count
        return WorkspaceSnapshot(rows: rows, groups: groups, totals: totals, issues: issues, projectsByID: projectsByID, usageByID: usage)
    }

    static func == (lhs: WorkspaceSnapshot, rhs: WorkspaceSnapshot) -> Bool {
        lhs.rows == rhs.rows && lhs.groups == rhs.groups && lhs.totals == rhs.totals && lhs.issues == rhs.issues
            && lhs.usageByID == rhs.usageByID
    }
}
