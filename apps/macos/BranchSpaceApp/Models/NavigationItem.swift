import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    case overview
    case worktrees
    case restore
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .worktrees: return "Worktrees"
        case .restore: return "Restore Center"
        case .history: return "History"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "sparkles"
        case .worktrees: return "arrow.triangle.branch"
        case .restore: return "arrow.clockwise"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}
