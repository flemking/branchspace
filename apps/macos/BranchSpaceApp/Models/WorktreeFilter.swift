import BranchSpaceModels

/// The Worktrees state filter. `WorktreesEmptyState` carries one as an associated value, and both are exercised
/// directly by `BranchSpaceAppTests`.
enum WorktreeFilter: String, CaseIterable, Identifiable {
    case all
    case active
    case recent
    case dormant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All worktrees"
        case .active: return "Active"
        case .recent: return "Recent"
        case .dormant: return "Dormant"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .active: return "bolt.fill"
        case .recent: return "clock"
        case .dormant: return "moon.zzz.fill"
        }
    }

    /// Whether a project in `state` passes this filter.
    func includes(_ state: ProjectState) -> Bool {
        switch self {
        case .all: return true
        case .active: return state == .active
        case .recent: return state == .recent
        case .dormant: return state == .dormant
        }
    }
}

/// Which empty state Worktrees shows when nothing is visible. A pure decision, kept separate from the view so
/// it can be tested directly: search explains itself and always wins; otherwise the `all` filter means there is
/// truly nothing to show, and any other filter means the filter itself is hiding every project.
enum WorktreesEmptyState: Equatable {
    case trulyEmpty
    case searchEmpty
    case filteredEmpty(WorktreeFilter)

    static func resolve(queryIsEmpty: Bool, filter: WorktreeFilter) -> Self {
        guard queryIsEmpty else { return .searchEmpty }
        return filter == .all ? .trulyEmpty : .filteredEmpty(filter)
    }
}
