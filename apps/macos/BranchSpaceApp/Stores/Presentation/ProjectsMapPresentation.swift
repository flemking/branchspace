import Foundation
import BranchSpaceModels
import DeveloperData

/// The figures and words of the Projects map: the summary strip, which bubbles start selected, the bubble positions
/// and the note under the selection. Pure, so it can be tested without a view.
enum ProjectsMapPresentation {
    /// The scanner calls a project dormant ("idle") after 30 days without a source change (`ScannerCore`); the shaded
    /// zone and every "Idle" label follow that rule rather than the mockup's 45 days.
    static let idleDays = 30
    /// Bubbles are clamped here so a project with no dated source file doesn't squash the rest of the plot.
    static let maxDays = 365.0

    struct Summary: Equatable {
        var idleCount = 0
        var idleBytes: UInt64 = 0
        /// Active and recent projects: changed in the last `idleDays` days.
        var workingCount = 0
        var workingBytes: UInt64 = 0
    }

    static func summary(_ totals: WorkspaceTotals) -> Summary {
        Summary(
            idleCount: totals.stateCounts[.dormant, default: 0],
            idleBytes: totals.reclaimableByState[.dormant, default: 0],
            workingCount: totals.stateCounts[.active, default: 0] + totals.stateCounts[.recent, default: 0],
            workingBytes: totals.reclaimableByState[.active, default: 0] + totals.reclaimableByState[.recent, default: 0]
        )
    }

    /// What starts selected: only idle projects that hold something to clean. In-use, protected and recent ones never.
    static func defaultSelection(_ rows: [WorktreeRow]) -> Set<String> {
        Set(rows.filter { $0.state == .dormant && $0.reclaimableBytes > 0 }.map(\.id))
    }

    /// The selection as shown: the user's picks (or the idle default) limited to the rows on screen, so a clean can
    /// never include a project the user can't see.
    static func effectiveSelection(picked: Set<String>?, shown rows: [WorktreeRow]) -> Set<String> {
        (picked ?? defaultSelection(rows)).intersection(rows.map(\.id))
    }

    /// Days since the last source change, for the x axis: 0 at most, `maxDays` at most.
    static func daysSince(_ date: Date, now: Date) -> Double {
        guard date != .distantPast else { return maxDays }
        return min(max(now.timeIntervalSince(date) / 86_400, 0), maxDays)
    }

    /// The generated folders a clean removes, largest first: "node_modules, .next".
    static func whatGoes(_ project: ProjectRecord?, limit: Int = 3) -> String {
        let names = (project?.generatedItems ?? [])
            .filter(\.isEligible)
            .sorted { $0.bytes > $1.bytes }
            .map(\.relativePath)
        guard !names.isEmpty else { return "Build output and dependencies" }
        let shown = names.prefix(limit).joined(separator: ", ")
        return names.count > limit ? "\(shown) +\(names.count - limit)" : shown
    }

    /// The line under "N selected": a warning when the selection holds projects changed in the last month.
    static func note(for selected: [WorktreeRow]) -> String {
        let working = selected.filter { $0.state == .active || $0.state == .recent }.count
        guard working > 0 else { return "Build output and dependencies only. Source code and Git history stay." }
        let subject = working == 1 ? "1 changed" : "\(working) changed"
        return "\(subject) in the last \(idleDays) days — their folders come back with the next install or build"
    }

    /// The listed-but-unscanned folders' size, read from My Mac's disk walk (no extra walk). A folder inside another
    /// listed one counts once. `unmeasured` are the ones the walk didn't reach (protected, too deep, another disk).
    static func unscannedSize(_ folders: [URL], map: DiskMap?) -> (bytes: UInt64, measured: Int, unmeasured: Int)? {
        guard let map, !folders.isEmpty else { return nil }
        let paths = Set(folders.map(\.standardizedFileURL.path))
        let outer = paths.filter { path in !paths.contains { path != $0 && path.hasPrefix($0 + "/") } }
        let sizes = outer.map { map.node(at: $0)?.bytes }
        let measured = sizes.compactMap { $0 }
        return (measured.reduce(0, +), measured.count, sizes.count - measured.count)
    }

    static func projectCount(_ count: Int) -> String {
        count == 1 ? "1 project" : "\(count) projects"
    }
}
