import Foundation

/// How the Worktrees table groups its rows.
enum WorktreeGrouping: String, CaseIterable, Identifiable {
    case repository
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .repository: return "Group by Repository"
        case .none: return "No Grouping"
        }
    }
}

/// What the Worktrees table is asked to show.
struct WorktreeQuery: Equatable {
    var text = ""
    var filter: WorktreeFilter = .all

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A titled run of rows in the Worktrees table: a repository, the local projects, or everything when ungrouped.
struct WorktreeSection: Identifiable, Equatable {
    let id: String
    let title: String
    let isLocal: Bool
    let rows: [WorktreeRow]

    var reclaimableBytes: UInt64 { rows.reduce(0) { $0 + $1.reclaimableBytes } }
}

/// Pure search, filter, sort and grouping over a snapshot, so the table recomputes only when its inputs change.
enum WorktreeListPresentation {
    /// The rows matching `query`, sorted by `sortOrder` (display order when it is empty).
    static func rows(
        in snapshot: WorkspaceSnapshot,
        query: WorktreeQuery,
        sortOrder: [KeyPathComparator<WorktreeRow>]
    ) -> [WorktreeRow] {
        let needle = query.trimmedText.lowercased()
        let matching = snapshot.rows.filter { row in
            query.filter.includes(row.state) && (needle.isEmpty || row.searchKey.contains(needle))
        }
        return sortOrder.isEmpty ? matching : matching.sorted(using: sortOrder)
    }

    /// The matching rows split into sections. Grouped, each repository keeps its place and sorts within itself;
    /// ungrouped, everything is one section.
    static func sections(
        in snapshot: WorkspaceSnapshot,
        query: WorktreeQuery,
        sortOrder: [KeyPathComparator<WorktreeRow>],
        grouping: WorktreeGrouping
    ) -> [WorktreeSection] {
        let matching = rows(in: snapshot, query: query, sortOrder: sortOrder)
        switch grouping {
        case .none:
            return matching.isEmpty ? [] : [WorktreeSection(id: "all", title: "All worktrees", isLocal: false, rows: matching)]
        case .repository:
            let byGroup = Dictionary(grouping: matching, by: \.groupID)
            return snapshot.groups.compactMap { group in
                guard let rows = byGroup[group.id], !rows.isEmpty else { return nil }
                return WorktreeSection(id: group.id, title: group.name, isLocal: group.isLocal, rows: rows)
            }
        }
    }
}
