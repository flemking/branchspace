import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    /// The whole disk: where the space goes and one plan to get it back.
    case myMac
    /// The scanned project folders: what their worktrees could give back.
    case overview
    case worktrees
    /// Package caches, Xcode data, containers, toolchains and AI data outside projects.
    case developerData
    /// Docker's images, build cache, containers and volumes.
    case docker
    /// Installed apps with the data they keep, leftovers from removed apps, and installers.
    case apps
    /// History and the former Restore Center, merged into one section.
    case activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .myMac: return "My Mac"
        case .overview: return "Projects"
        case .worktrees: return "Worktrees"
        case .activity: return "Activity"
        case .developerData: return "Developer Data"
        case .docker: return "Docker"
        case .apps: return "Apps"
        }
    }

    var systemImage: String {
        switch self {
        case .myMac: return "laptopcomputer"
        case .overview: return "chart.pie"
        case .worktrees: return "arrow.triangle.branch"
        case .activity: return "clock.arrow.circlepath"
        case .developerData: return "internaldrive"
        case .docker: return "shippingbox"
        case .apps: return "square.grid.2x2"
        }
    }

    /// The sidebar's groups, in order. Worktrees stays reachable from Projects until the two pages merge.
    static let groups: [(title: String, items: [NavigationItem])] = [
        ("", [.myMac]),
        ("Clean up", [.overview, .worktrees, .developerData, .docker, .apps]),
        ("History", [.activity])
    ]
}
