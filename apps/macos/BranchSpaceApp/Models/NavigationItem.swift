import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    case overview
    case worktrees
    case restore
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .worktrees: return "Worktrees"
        case .restore: return "Restore Center"
        case .history: return "History"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "sparkles"
        case .worktrees: return "arrow.triangle.branch"
        case .restore: return "arrow.clockwise"
        case .history: return "clock.arrow.circlepath"
        }
    }
}
