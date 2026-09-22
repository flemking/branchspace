import Foundation

/// The Git facts SafetyEngine needs to judge generated items, without running Git itself.
///
/// ScannerCore's `GitCLITrackingProvider` implements it with GitEngine's runner. Each requirement throws when Git cannot answer; callers must
/// treat that as unverified and exclude the affected items rather than assume they are safe.
public protocol GitTrackingProviding: Sendable {
    /// True when `directory` is the top level of a Git working tree (not merely inside one).
    func isWorkingTreeRoot(_ directory: URL) throws -> Bool
    /// For each top-level entry name in `workingTree`, how many files Git tracks beneath it (0 when none).
    func trackedFileCounts(in workingTree: URL, entryNames: [String]) throws -> [String: Int]
    /// The subset of top-level entry names in `workingTree` that the repository's ignore rules exclude.
    func ignoredEntryNames(in workingTree: URL, entryNames: [String]) throws -> Set<String>
}
