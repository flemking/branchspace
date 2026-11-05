import Foundation

enum NavigationItem: String, CaseIterable, Identifiable {
    /// The home screen: one button finds everything worth cleaning, one more cleans it.
    case smartScan
    /// The bubble map of what fills a folder.
    case spaceLens
    case worktrees
    /// Package caches, Xcode data, containers, toolchains and AI data outside projects.
    case developerData
    /// Docker's images, build cache, containers and volumes.
    case docker
    /// History and the former Restore Center, merged into one section.
    case activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartScan: return "Smart Scan"
        case .spaceLens: return "Space Lens"
        case .worktrees: return "Projects"
        case .developerData: return "Developer Data"
        case .docker: return "Docker"
        case .activity: return "History"
        }
    }

    var systemImage: String {
        switch self {
        case .smartScan: return "sparkles"
        case .spaceLens: return "circle.hexagongrid"
        case .worktrees: return "arrow.triangle.branch"
        case .developerData: return "internaldrive"
        case .docker: return "shippingbox"
        case .activity: return "clock.arrow.circlepath"
        }
    }

    /// The full-bleed screens: big hero, no window title, no inspector.
    var isHeroScreen: Bool { self == .smartScan || self == .spaceLens }

    /// The sidebar's groups, in order.
    static let sidebarGroups: [(title: String?, items: [NavigationItem])] = [
        (nil, [.smartScan, .spaceLens]),
        ("Clean Up", [.worktrees, .developerData, .docker]),
        (nil, [.activity])
    ]
}
