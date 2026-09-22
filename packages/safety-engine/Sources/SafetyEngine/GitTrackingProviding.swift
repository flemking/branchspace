import Foundation

/// The Git facts SafetyEngine needs to judge generated items, without running Git itself.
///
/// ScannerCore's `GitCLITrackingProvider` implements it with GitEngine's runner. Each requirement throws when Git cannot answer; callers must
/// treat that as unverified and exclude the affected items rather than assume they are safe.
public protocol GitTrackingProviding: Sendable {
    /// Where `directory` sits relative to a Git working tree. Throws when Git can't tell.
    func workingTreeLocation(of directory: URL) throws -> WorkingTreeLocation
    /// For each entry name directly inside `directory`, how many files Git tracks beneath it (0 when none).
    /// `directory` is a working tree's top level or a folder inside one.
    func trackedFileCounts(in directory: URL, entryNames: [String]) throws -> [String: Int]
    /// The subset of top-level entry names in `workingTree` that the repository's ignore rules exclude.
    func ignoredEntryNames(in workingTree: URL, entryNames: [String]) throws -> Set<String>
}

/// Where a folder sits relative to a Git working tree.
public enum WorkingTreeLocation: Equatable, Sendable {
    /// Git found no repository for the folder: it is truly not under Git.
    case notInRepository
    /// The folder is the top level of a working tree.
    case topLevel
    /// The folder is inside a working tree but is not its top level (a subfolder of some repository).
    case insideWorkingTree
}

extension GitTrackingProviding {
    /// True when `directory` is the top level of a Git working tree (not merely inside one).
    public func isWorkingTreeRoot(_ directory: URL) throws -> Bool {
        try workingTreeLocation(of: directory) == .topLevel
    }
}
