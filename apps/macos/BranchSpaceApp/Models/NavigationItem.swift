import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    case overview
    case worktrees
    /// History and the former Restore Center, merged into one section.
    case activity
    /// Package caches, Xcode data, containers, toolchains and AI data outside projects.
    case developerData

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .worktrees: return "Worktrees"
        case .activity: return "Activity"
        case .developerData: return "Developer Data"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "chart.pie"
        case .worktrees: return "arrow.triangle.branch"
        case .activity: return "clock.arrow.circlepath"
        case .developerData: return "internaldrive"
        }
    }
}
