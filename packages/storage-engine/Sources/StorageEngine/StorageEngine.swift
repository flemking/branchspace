import Foundation
import BranchSpaceModels

public struct StorageMeasurement: Equatable, Sendable {
    public let logicalBytes: UInt64
    public let uniqueAllocatedBytes: UInt64
    public let hardLinkCount: Int
    public let allocatedSizeWasUnavailable: Bool
    public let generatedAllocatedBytes: [String: UInt64]
    /// Lowercased names of top-level entries that contain a `.git` file or folder somewhere beneath them — a nested
    /// repository or linked worktree. The measured root's own `.git` is not counted.
    public let nestedRepositoryNames: Set<String>
    /// Lowercased names of top-level entries with something beneath them the walk couldn't read (or that couldn't
    /// be read themselves). What wasn't seen can't be vouched for, including a nested repository.
    public let unreadableEntryNames: Set<String>

    public init(
        logicalBytes: UInt64,
        uniqueAllocatedBytes: UInt64,
        hardLinkCount: Int,
        allocatedSizeWasUnavailable: Bool,
        generatedAllocatedBytes: [String: UInt64] = [:],
        nestedRepositoryNames: Set<String> = [],
        unreadableEntryNames: Set<String> = []
    ) {
        self.logicalBytes = logicalBytes
        self.uniqueAllocatedBytes = uniqueAllocatedBytes
        self.hardLinkCount = hardLinkCount
        self.allocatedSizeWasUnavailable = allocatedSizeWasUnavailable
        self.generatedAllocatedBytes = generatedAllocatedBytes
        self.nestedRepositoryNames = nestedRepositoryNames
        self.unreadableEntryNames = unreadableEntryNames
    }

    public var estimate: StorageEstimate {
        StorageEstimate(
            logicalBytes: logicalBytes,
            allocatedBytes: uniqueAllocatedBytes,
            reclaimableBytes: uniqueAllocatedBytes,
            sharedBytes: 0,
            uncertainty: allocatedSizeWasUnavailable ? [.allocatedSizeUnavailable] : [],
            mode: .trash
        )
    }
}

public struct StorageMeasurer: Sendable {
    public init() {}

    /// Walks `root` and totals its storage. `isCancelled` is checked for every entry; once it returns true the walk
    /// throws `CancellationError`. System and personal folders on the `ScanSkipList` are never walked.
    public func measure(root: URL, isCancelled: @Sendable () -> Bool = { false }) throws -> StorageMeasurement {
        ThreadDiagnostics.assertOffMain("StorageMeasurer.measure")
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey,
            .fileResourceIdentifierKey
        ]
        let unreadable = UnreadableEntries()
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: []
        ) { [self] url, _ in
            // Without a handler the enumerator skips unreadable folders silently; record them and keep walking.
            if let name = topLevelEntryName(of: url, root: root) { unreadable.names.insert(name) }
            return true
        }
        var logicalBytes: UInt64 = 0
        var uniqueAllocatedBytes: UInt64 = 0
        var hardLinkCount = 0
        var allocatedSizeWasUnavailable = false
        var seenResourceIdentifiers = Set<String>()
        var generatedAllocatedBytes: [String: UInt64] = [:]
        var nestedRepositoryNames = Set<String>()
        let skipList = ScanSkipList(scanRoot: root)

        while let item = enumerator?.nextObject() as? URL {
            if isCancelled() { throw CancellationError() }
            let values = try item.resourceValues(forKeys: keys)
            if Self.isGitMetadataName(item.lastPathComponent), let topLevelName = nestedRepositoryOwner(of: item, root: root) {
                nestedRepositoryNames.insert(topLevelName)
            }
            if values.isDirectory == true, values.isSymbolicLink == true || skipList.shouldSkip(item) {
                enumerator?.skipDescendants()
                continue
            }
            guard values.isDirectory != true, values.isSymbolicLink != true else { continue }

            let logical = UInt64(values.fileSize ?? 0)
            logicalBytes += logical
            let allocated: UInt64
            if let value = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
                allocated = UInt64(value)
            } else {
                allocatedSizeWasUnavailable = true
                allocated = logical
            }

            if let identifier = values.fileResourceIdentifier {
                let key = String(describing: identifier)
                if seenResourceIdentifiers.contains(key) {
                    hardLinkCount += 1
                } else {
                    seenResourceIdentifiers.insert(key)
                    uniqueAllocatedBytes += allocated
                    if let generatedName = generatedDirectoryName(for: item, root: root) {
                        generatedAllocatedBytes[generatedName, default: 0] += allocated
                    }
                }
            } else {
                uniqueAllocatedBytes += allocated
                if let generatedName = generatedDirectoryName(for: item, root: root) {
                    generatedAllocatedBytes[generatedName, default: 0] += allocated
                }
            }
        }

        return StorageMeasurement(
            logicalBytes: logicalBytes,
            uniqueAllocatedBytes: uniqueAllocatedBytes,
            hardLinkCount: hardLinkCount,
            allocatedSizeWasUnavailable: allocatedSizeWasUnavailable,
            generatedAllocatedBytes: generatedAllocatedBytes,
            nestedRepositoryNames: nestedRepositoryNames,
            unreadableEntryNames: unreadable.names
        )
    }

    /// True for `.git` in any case: on a case-insensitive volume `.GIT` is a working repository too.
    static func isGitMetadataName(_ name: String) -> Bool {
        name.lowercased() == ".git"
    }

    /// The lowercased top-level entry of `root` that contains (or is) `url`; nil for `root` itself or outside it.
    private func topLevelEntryName(of url: URL, root: URL) -> String? {
        let rootComponents = root.standardizedFileURL.pathComponents
        let components = url.standardizedFileURL.pathComponents
        guard components.count > rootComponents.count,
              Array(components.prefix(rootComponents.count)) == rootComponents else { return nil }
        return components[rootComponents.count].lowercased()
    }

    /// The lowercased top-level entry holding `gitEntry`, when it sits at least one level below that entry
    /// (`root/<entry>/…/.git`). The root's own `root/.git` returns nil.
    private func nestedRepositoryOwner(of gitEntry: URL, root: URL) -> String? {
        let rootComponents = root.standardizedFileURL.pathComponents
        let entryComponents = gitEntry.standardizedFileURL.pathComponents
        guard entryComponents.count >= rootComponents.count + 2,
              Array(entryComponents.prefix(rootComponents.count)) == rootComponents else { return nil }
        return entryComponents[rootComponents.count].lowercased()
    }

    private func generatedDirectoryName(for file: URL, root: URL) -> String? {
        let rootComponents = root.standardizedFileURL.pathComponents
        let fileComponents = file.standardizedFileURL.pathComponents
        guard fileComponents.count > rootComponents.count,
              Array(fileComponents.prefix(rootComponents.count)) == rootComponents else { return nil }
        return fileComponents[rootComponents.count].lowercased()
    }
}

/// Top-level entries the enumerator's error handler reported. The handler runs synchronously on the walking thread
/// during `nextObject()`, so every access happens on that one thread.
private final class UnreadableEntries {
    var names = Set<String>()
}
