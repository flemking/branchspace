import Foundation

/// A Pro feature someone just reached for, so the paywall can lead with it. Safety is never behind one of these:
/// reviewing, Trash-first cleanup, Put Back and receipts are the same in Free and Pro.
enum ProGate: String, Identifiable, CaseIterable {
    case oneClickCleanUp
    case locations
    case wake
    case menuBar
    /// Cleaning Developer Data (caches, Docker, Xcode…) from BranchSpace.
    case devData
    /// Freeing space from a low-disk warning or "Free space now" in one click, and automatic safe prunes.
    case freeSpace
    /// No specific feature: "Enter License Key…" or "Buy BranchSpace Pro…" from the menu.
    case upgrade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneClickCleanUp: "Clean up everything in one click"
        case .locations: "Scan all your project folders"
        case .wake: "Wake worktrees in one click"
        case .menuBar: "Keep an eye on your disk from the menu bar"
        case .devData: "Clean developer data in one click"
        case .freeSpace: "Free your disk space in one click"
        case .upgrade: "Unlock BranchSpace Pro"
        }
    }

    var message: String {
        switch self {
        case .oneClickCleanUp: "You've used your free one-click Clean Up. With Pro, every dormant worktree goes into one review with a single click — or keep choosing worktrees yourself, free."
        case .locations: "Free scans one folder. Pro scans every folder where your projects and agent worktrees live, together."
        case .wake: "Pro reinstalls a worktree's dependencies from its lockfile for you, with the log in view. Free gives you the command to copy."
        case .menuBar: "Pro keeps the recoverable total and Scan Now in the menu bar, even with the window closed."
        case .devData: "Pro runs each tool's own clean command for you — uv, npm, pnpm, Docker and more — moves old DerivedData, recordings and downloads to the Trash with Put Back, and removes unused simulator runtimes. Free shows what's there and the commands to copy."
        case .freeSpace: "Pro clears safe caches, unused Docker images and BranchSpace's Trash for you — and can run the safe prunes by itself when the disk is almost full. Free still warns you and shows every command to copy."
        case .upgrade: "One payment of \(LicenseConfiguration.price) unlocks everything below on your Macs, with every 1.x update."
        }
    }

    var symbol: String {
        switch self {
        case .oneClickCleanUp: "sparkles"
        case .locations: "folder.badge.plus"
        case .wake: "sunrise"
        case .menuBar: "menubar.rectangle"
        case .devData: "internaldrive"
        case .freeSpace: "bolt.horizontal.circle"
        case .upgrade: "key.fill"
        }
    }

    /// Everything Pro includes today, in the order the paywall lists it.
    static let included: [(symbol: String, title: String)] = [
        ("sparkles", "One-click Clean Up of every dormant worktree"),
        ("folder.badge.plus", "Unlimited folders, scanned together"),
        ("sunrise", "One-click Wake, with the install log in view"),
        ("menubar.rectangle", "Menu bar extra with the recoverable total"),
        ("internaldrive", "One-click cleaning of caches, Docker and Xcode data"),
        ("bolt.horizontal.circle", "\"Free space now\" from a low-disk warning, with safe prunes that run by themselves when the disk is almost full"),
        ("arrow.triangle.2.circlepath", "Every 1.x update, including the ones still coming")
    ]
}
