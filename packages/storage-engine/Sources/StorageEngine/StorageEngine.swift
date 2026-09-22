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

    public init(
        logicalBytes: UInt64,
        uniqueAllocatedBytes: UInt64,
        hardLinkCount: Int,
        allocatedSizeWasUnavailable: Bool,
        generatedAllocatedBytes: [String: UInt64] = [:],
        nestedRepositoryNames: Set<String> = []
    ) {
        self.logicalBytes = logicalBytes
        self.uniqueAllocatedBytes = uniqueAllocatedBytes
        self.hardLinkCount = hardLinkCount
        self.allocatedSizeWasUnavailable = allocatedSizeWasUnavailable
        self.generatedAllocatedBytes = generatedAllocatedBytes
        self.nestedRepositoryNames = nestedRepositoryNames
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

    public func measure(root: URL) throws -> StorageMeasurement {
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey,
            .fileResourceIdentifierKey
        ]
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [])
        var logicalBytes: UInt64 = 0
        var uniqueAllocatedBytes: UInt64 = 0
        var hardLinkCount = 0
        var allocatedSizeWasUnavailable = false
        var seenResourceIdentifiers = Set<String>()
        var generatedAllocatedBytes: [String: UInt64] = [:]
        var nestedRepositoryNames = Set<String>()

        while let item = enumerator?.nextObject() as? URL {
            let values = try item.resourceValues(forKeys: keys)
            if item.lastPathComponent == ".git", let topLevelName = nestedRepositoryOwner(of: item, root: root) {
                nestedRepositoryNames.insert(topLevelName)
            }
            if values.isDirectory == true, values.isSymbolicLink == true {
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
            nestedRepositoryNames: nestedRepositoryNames
        )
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
