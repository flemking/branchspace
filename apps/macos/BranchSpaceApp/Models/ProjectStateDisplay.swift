import SwiftUI
import BranchSpaceModels

/// A state badge's tint and SF Symbol, kept distinct across every `ProjectState` so, unlike the old
/// "every non-dormant state renders teal with a bolt" look, a locked project never reads as active.
struct ProjectStateBadge: Equatable {
    let tint: Color
    let systemImage: String
}

extension ProjectState {
    /// The state as the app shows it, replacing a bare capitalized raw value.
    var displayName: String {
        switch self {
        case .active: return "Active"
        case .recent: return "Recent"
        case .dormant: return "Dormant"
        case .protected: return "Protected"
        case .locked: return "In use"
        case .hibernated: return "Hibernated"
        }
    }

    /// This state's badge tint and symbol. Every case is visually distinct.
    var badge: ProjectStateBadge {
        switch self {
        case .active: return ProjectStateBadge(tint: BranchSpacePalette.teal, systemImage: "bolt.fill")
        case .recent: return ProjectStateBadge(tint: BranchSpacePalette.blue, systemImage: "clock")
        case .dormant: return ProjectStateBadge(tint: BranchSpacePalette.purple, systemImage: "moon.zzz.fill")
        case .protected: return ProjectStateBadge(tint: BranchSpacePalette.muted, systemImage: "lock.shield")
        case .locked: return ProjectStateBadge(tint: BranchSpacePalette.warning, systemImage: "lock.fill")
        case .hibernated: return ProjectStateBadge(tint: BranchSpacePalette.purple, systemImage: "moon.zzz")
        }
    }
}
