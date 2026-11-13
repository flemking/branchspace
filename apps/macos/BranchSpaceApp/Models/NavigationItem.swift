import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    /// The whole disk: where the space goes and one plan to get it back.
    case myMac
    /// The proactive side: Smart Scan, Autopilot rules, what came back, and what BranchSpace noticed.
    case smartCare
    /// The scanned project folders: what their worktrees could give back.
    case overview
    /// Not a page of its own any more: selecting it opens Projects in List mode.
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
        case .smartCare: return "Smart Care"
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
        case .smartCare: return "checkmark.shield"
        case .overview: return "chart.pie"
        case .worktrees: return "arrow.triangle.branch"
        case .activity: return "clock.arrow.circlepath"
        case .developerData: return "internaldrive"
        case .docker: return "shippingbox"
        case .apps: return "square.grid.2x2"
        }
    }

    /// The sidebar's groups, in order. Worktrees isn't listed: it is Projects' List mode (`AppModel.selection` routes it).
    static let groups: [(title: String, items: [NavigationItem])] = [
        ("", [.myMac, .smartCare]),
        ("Clean up", [.overview, .developerData, .docker, .apps]),
        ("History", [.activity])
    ]
}
