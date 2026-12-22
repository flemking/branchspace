import Foundation
import BranchSpaceModels
import DeveloperData
import ProServices

/// One thing that would give disk space back, ranked with the rest in "Free space now".
struct ReliefSuggestion: Identifiable, Equatable {
    enum Kind: Equatable {
        /// A tool's own prune of a cache (`uv cache prune`).
        case prune(targetID: String)
        case dockerBuildCache
        case dockerImages(count: Int)
        /// A Developer Data target's old items (recordings, DerivedData) to the Trash, with Put Back.
        case trash(targetID: String)
        /// Simulator runtimes no simulator uses, deleted with simctl.
        case simulatorRuntimes
        /// Rebuildable folders of these worktrees, reviewed before anything moves to the Trash.
        case folders(projectIDs: [String])
        /// What BranchSpace moved to the Trash: space comes back only once it's emptied.
        case emptyTrash
        /// Shown for information: a restart gives swap back.
        case restart
        /// Something worth a look in Developer Data that BranchSpace won't do by itself.
        case openTarget(targetID: String)
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let bytes: UInt64
    /// True when `bytes` is the most it could return (a prune keeps what's in use).
    let isUpperBound: Bool
    /// True when what's removed can't be put back (a cache prune, emptying the Trash). Folders go to the Trash first.
    let isPermanent: Bool
    /// A cost worth knowing before choosing it ("The next build will be slower").
    let caution: String?

    /// Whether "Free N GB" runs it (folders are reviewed on their own; the rest is information).
    var runsInBatch: Bool {
        switch kind {
        case .prune, .dockerBuildCache, .dockerImages, .emptyTrash, .trash, .simulatorRuntimes: true
        case .folders, .restart, .openTarget: false
        }
    }

    var needsReview: Bool {
        if case .folders = kind { return true }
        return false
    }
}

/// What the planner looks at: everything BranchSpace already measured, so opening the sheet costs nothing.
struct ReliefInputs {
    var measurements: [DevDataMeasurement] = []
    var docker: DockerInventory?
    var projects: [ProjectRecord] = []
    var trashedBytes: UInt64 = 0
    var memory: SystemMemorySnapshot?
    var level: DiskLevel = .low
}

/// Builds the ranked list for "Free space now" from what BranchSpace has measured. Pure: no I/O, so what it offers is
/// tested without a disk.
enum ReliefPlanner {
    /// Smaller finds aren't worth a row.
    static let minimumBytes: UInt64 = 100_000_000
    /// An active project's build folder is only offered from this size, and only when the disk is critical.
    static let activeMinimumBytes: UInt64 = 1_000_000_000

    static func plan(_ inputs: ReliefInputs) -> [ReliefSuggestion] {
        var actionable: [ReliefSuggestion] = []
        var information: [ReliefSuggestion] = []

        // Cache prunes that keep what's in use. Docker has its own rows, from Docker itself.
        for measurement in inputs.measurements
        where measurement.target.automatable && measurement.target.probe == nil && measurement.oneClickBytes >= minimumBytes {
            actionable.append(ReliefSuggestion(
                id: "prune-\(measurement.target.id)", kind: .prune(targetID: measurement.target.id),
                title: "Prune the \(measurement.target.name)", detail: measurement.target.whySafe,
                bytes: measurement.oneClickBytes, isUpperBound: measurement.oneClickIsUpperBound, isPermanent: true, caution: nil
            ))
        }

        // Docker: unused build cache and unused images, never containers or volumes, and never by name.
        if let docker = inputs.docker {
            if docker.buildCache.reclaimableBytes >= minimumBytes {
                actionable.append(ReliefSuggestion(
                    id: "docker-build-cache", kind: .dockerBuildCache,
                    title: "Docker build cache", detail: "Only cache no build uses. The next build recreates what it needs.",
                    bytes: docker.buildCache.reclaimableBytes, isUpperBound: false, isPermanent: true, caution: nil
                ))
            }
            let unused = docker.unusedImages
            if docker.unusedImageBytes >= minimumBytes, !unused.isEmpty {
                let count = Set(unused.map(\.imageID)).count
                actionable.append(ReliefSuggestion(
                    id: "docker-images", kind: .dockerImages(count: count),
                    title: "\(count) unused Docker image\(count == 1 ? "" : "s")",
                    detail: "No container uses them. Pull or rebuild one when you need it again. Containers and volumes are never touched.",
                    bytes: docker.unusedImageBytes, isUpperBound: false, isPermanent: true, caution: nil
                ))
            }
        }

        // Old items of Trash targets, keeping what's recent or newest. They free space once the Trash is emptied.
        for measurement in inputs.measurements where measurement.keepInUseBytes >= minimumBytes {
            guard case .trash = measurement.target.cleaning else { continue }
            actionable.append(ReliefSuggestion(
                id: "trash-\(measurement.target.id)", kind: .trash(targetID: measurement.target.id),
                title: "Old \(measurement.target.name)", detail: measurement.target.whySafe,
                bytes: measurement.keepInUseBytes, isUpperBound: false, isPermanent: false, caution: nil
            ))
        }
        if let runtimes = inputs.measurements.first(where: { $0.target.probe == .simulatorRuntimes }), runtimes.keepInUseBytes >= minimumBytes {
            let names = runtimes.items.filter { $0.keepReason == nil }.map(\.name)
            actionable.append(ReliefSuggestion(
                id: "simulator-runtimes", kind: .simulatorRuntimes,
                title: "Unused simulator runtimes (\(names.joined(separator: ", ")))", detail: runtimes.target.whySafe,
                bytes: runtimes.keepInUseBytes, isUpperBound: false, isPermanent: true,
                caution: "Xcode downloads a runtime again if you need it."
            ))
        }

        // Rebuildable folders of idle worktrees: the usual, safest source.
        let idle = inputs.projects.filter { ($0.state == .dormant || $0.state == .recent) && $0.reclaimableBytes > 0 }
        let idleBytes = idle.reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
        if idleBytes >= minimumBytes {
            actionable.append(ReliefSuggestion(
                id: "folders-idle", kind: .folders(projectIDs: idle.map(\.id)),
                title: "Rebuildable folders in \(idle.count) idle project\(idle.count == 1 ? "" : "s")",
                detail: "Dependencies, build output and caches move to the Trash after you review them, with Put Back. Source and Git history never move.",
                bytes: idleBytes, isUpperBound: false, isPermanent: false, caution: nil
            ))
        }

        // When the disk is critical, the build folders of projects you're working on are next: big, and they come back
        // with the next build.
        if inputs.level >= .critical {
            for project in inputs.projects where project.state == .active && project.reclaimableBytes >= activeMinimumBytes {
                actionable.append(ReliefSuggestion(
                    id: "folders-active-\(project.id)", kind: .folders(projectIDs: [project.id]),
                    title: "Build folders in \(project.repositoryName)",
                    detail: "You've worked on it in the last week. They move to the Trash after a review, with Put Back.",
                    bytes: project.reclaimableBytes, isUpperBound: false, isPermanent: false,
                    caution: "The next build or install will be slower."
                ))
            }
        }

        let movesToTrash = actionable.contains { if case .trash = $0.kind { true } else { false } }
        if inputs.trashedBytes >= minimumBytes || movesToTrash {
            actionable.append(ReliefSuggestion(
                id: "empty-trash", kind: .emptyTrash,
                title: "Empty BranchSpace's items in the Trash",
                detail: "Space from cleanups, including what this run moves to the Trash, only comes back once the Trash is emptied. Only folders BranchSpace moved are deleted, each only if it is still the same item.",
                bytes: inputs.trashedBytes, isUpperBound: false, isPermanent: true,
                caution: "Put Back won't be possible afterwards."
            ))
        }

        // Worth a look, but BranchSpace won't do them by itself.
        let manual = inputs.measurements
            .filter { measurement in
                if case .trash = measurement.target.cleaning { return false }
                return !measurement.target.automatable && measurement.target.probe == nil && measurement.target.cleaning != .informational
                    && measurement.freeableBytes >= 1_000_000_000
            }
            .sorted { $0.freeableBytes > $1.freeableBytes }
            .prefix(3)
        for measurement in manual {
            information.append(ReliefSuggestion(
                id: "look-\(measurement.target.id)", kind: .openTarget(targetID: measurement.target.id),
                title: measurement.target.name, detail: "Review it in Developer Data — it keeps what you might still use.",
                bytes: measurement.freeableBytes, isUpperBound: true, isPermanent: false, caution: nil
            ))
        }
        // Big folders that hold your own data, or that another app manages: not BranchSpace's to clean, but worth knowing.
        let owned = inputs.measurements
            .filter { $0.target.cleaning == .informational && $0.freeableBytes >= 5_000_000_000 }
            .sorted { $0.freeableBytes > $1.freeableBytes }
        for measurement in owned {
            information.append(ReliefSuggestion(
                id: "look-\(measurement.target.id)", kind: .openTarget(targetID: measurement.target.id),
                title: measurement.target.name,
                detail: "It holds your data or is managed by its own app, so BranchSpace won't clean it. Show where it lives.",
                bytes: measurement.freeableBytes, isUpperBound: false, isPermanent: false, caution: nil
            ))
        }
        if let memory = inputs.memory, memory.swapFileBytes >= 1_000_000_000 {
            information.append(ReliefSuggestion(
                id: "restart", kind: .restart,
                title: "Restart your Mac", detail: "Memory that spilled onto the disk is released when the Mac restarts.",
                bytes: memory.swapFileBytes, isUpperBound: true, isPermanent: false, caution: nil
            ))
        }

        actionable.sort { $0.bytes > $1.bytes }
        information.sort { $0.bytes > $1.bytes }
        return actionable + information
    }

    /// The suggestions "Free N GB" runs by default: the tools' own prunes and Docker. Anything that removes Put Back,
    /// moves your files or deletes a runtime is chosen by you.
    static func defaultSelection(_ suggestions: [ReliefSuggestion]) -> Set<String> {
        Set(suggestions.filter { suggestion in
            switch suggestion.kind {
            case .prune, .dockerBuildCache, .dockerImages: true
            default: false
            }
        }.map(\.id))
    }

    /// What the selected suggestions are sure to return: a prune's "up to" isn't counted. What moves to the Trash only counts when the Trash is emptied too.
    static func selectedBytes(_ suggestions: [ReliefSuggestion], selection: Set<String>) -> UInt64 {
        let empties = suggestions.contains { $0.kind == .emptyTrash && selection.contains($0.id) }
        return suggestions.filter { suggestion in
            guard selection.contains(suggestion.id), suggestion.runsInBatch, !suggestion.isUpperBound else { return false }
            if case .trash = suggestion.kind { return empties }
            return true
        }.reduce(0) { $0 + $1.bytes }
    }
}
