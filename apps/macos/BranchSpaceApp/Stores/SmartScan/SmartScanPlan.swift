import Foundation

/// One tile on the Smart Scan results: a kind of junk, how much of it there is, and what cleaning it runs.
struct SmartScanGroup: Identifiable, Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        /// Rebuildable folders in projects you haven't touched lately.
        case projects
        /// Package caches and Xcode DerivedData.
        case caches
        /// Docker's unused images and build cache.
        case docker
        /// What earlier cleanups put in the Trash.
        case trash

        var id: String { rawValue }

        var title: String {
            switch self {
            case .projects: "Project junk"
            case .caches: "Developer caches"
            case .docker: "Docker"
            case .trash: "Trash"
            }
        }

        var symbol: String {
            switch self {
            case .projects: "shippingbox.fill"
            case .caches: "hammer.fill"
            case .docker: "cube.fill"
            case .trash: "trash.fill"
            }
        }

        /// A few words under the title.
        var caption: String {
            switch self {
            case .projects: "Dependencies and build output in idle projects"
            case .caches: "Package caches and Xcode build data"
            case .docker: "Unused images and build cache"
            case .trash: "Earlier cleanups waiting in the Trash"
            }
        }
    }

    let kind: Kind
    let bytes: UInt64
    /// True when part of `bytes` is the most it could return (a prune keeps what's in use).
    let isUpperBound: Bool
    /// The "Free space now" suggestions this tile runs.
    let suggestionIDs: [String]
    /// The worktrees whose rebuildable folders the projects tile reviews.
    let projectIDs: [String]
    /// The names behind the figure ("npm cache", "Xcode DerivedData"), largest first.
    let parts: [String]

    var id: String { kind.rawValue }
}

/// Turns everything BranchSpace measured into the Smart Scan tiles. Pure, so what it shows is tested without a disk.
enum SmartScanPlan {
    static func groups(from suggestions: [ReliefSuggestion]) -> [SmartScanGroup] {
        var buckets: [SmartScanGroup.Kind: [ReliefSuggestion]] = [:]
        for suggestion in suggestions {
            guard let kind = kind(of: suggestion) else { continue }
            buckets[kind, default: []].append(suggestion)
        }
        return SmartScanGroup.Kind.allCases.compactMap { kind in
            guard let items = buckets[kind], !items.isEmpty else { return nil }
            let sorted = items.sorted { $0.bytes > $1.bytes }
            let projectIDs: [String] = sorted.flatMap { item -> [String] in
                if case .folders(let ids) = item.kind { return ids }
                return []
            }
            return SmartScanGroup(
                kind: kind,
                bytes: sorted.reduce(0) { $0 + $1.bytes },
                isUpperBound: sorted.contains(where: \.isUpperBound),
                suggestionIDs: sorted.map(\.id),
                projectIDs: projectIDs,
                parts: sorted.map(\.title)
            )
        }
    }

    /// The tile a suggestion belongs to, or nil for what Smart Scan doesn't run (information, active projects).
    static func kind(of suggestion: ReliefSuggestion) -> SmartScanGroup.Kind? {
        switch suggestion.kind {
        case .prune, .trashTarget: .caches
        case .dockerBuildCache, .dockerImages: .docker
        case .folders: suggestion.id == "folders-idle" ? .projects : nil
        case .emptyTrash: .trash
        case .restart, .openTarget: nil
        }
    }

    /// Whether a tile starts checked: everything that keeps Put Back possible. Emptying the Trash is opt-in.
    static func isCheckedByDefault(_ kind: SmartScanGroup.Kind) -> Bool {
        kind != .trash
    }
}
