import Darwin
import Foundation
import BranchSpaceModels

public struct StorageMeasurement: Equatable, Sendable {
    public let logicalBytes: UInt64
    public let uniqueAllocatedBytes: UInt64
    public let hardLinkCount: Int
    public let allocatedSizeWasUnavailable: Bool
    /// Bytes per generated top-level entry that moving it away would actually free: each file's allocated size, less
    /// any blocks it shares with APFS clones elsewhere (Bun installs, `cp -c`, Finder duplicates). Keyed by lowercased
    /// name.
    public let generatedAllocatedBytes: [String: UInt64]
    /// Allocated bytes inside generated entries that are shared with clones, so removing them frees nothing.
    public let generatedCloneSharedBytes: UInt64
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
        generatedCloneSharedBytes: UInt64 = 0,
        nestedRepositoryNames: Set<String> = [],
        unreadableEntryNames: Set<String> = []
    ) {
        self.logicalBytes = logicalBytes
        self.uniqueAllocatedBytes = uniqueAllocatedBytes
        self.hardLinkCount = hardLinkCount
        self.allocatedSizeWasUnavailable = allocatedSizeWasUnavailable
        self.generatedAllocatedBytes = generatedAllocatedBytes
        self.generatedCloneSharedBytes = generatedCloneSharedBytes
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
        var generatedCloneSharedBytes: UInt64 = 0
        var nestedRepositoryNames = Set<String>()
        let skipList = ScanSkipList(scanRoot: root)

        // Each entry's temporary Foundation objects are released as the walk goes, not once the whole folder is done:
        // a Rust `target` folder holds hundreds of thousands of files, and without this the walk's memory grows with it.
        var finished = false
        while !finished {
            try autoreleasepool {
                guard let item = enumerator?.nextObject() as? URL else {
                    finished = true
                    return
                }
                if isCancelled() { throw CancellationError() }
                let values = try item.resourceValues(forKeys: keys)
                if Self.isGitMetadataName(item.lastPathComponent), let topLevelName = nestedRepositoryOwner(of: item, root: root) {
                    nestedRepositoryNames.insert(topLevelName)
                }
                if values.isDirectory == true, values.isSymbolicLink == true || skipList.shouldSkip(item) {
                    enumerator?.skipDescendants()
                    return
                }
                guard values.isDirectory != true, values.isSymbolicLink != true else { return }

                let logical = UInt64(values.fileSize ?? 0)
                logicalBytes += logical
                let allocated: UInt64
                if let value = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
                    allocated = UInt64(value)
                } else {
                    allocatedSizeWasUnavailable = true
                    allocated = logical
                }

                // Only generated folders can be cleaned, so only their files need the (one extra syscall) clone check.
                func recordGenerated() {
                    guard let generatedName = generatedDirectoryName(for: item, root: root) else { return }
                    let freed = min(allocated, Self.privateSize(of: item) ?? allocated)
                    generatedAllocatedBytes[generatedName, default: 0] += freed
                    generatedCloneSharedBytes += allocated - freed
                }

                if let identifier = values.fileResourceIdentifier {
                    let key = String(describing: identifier)
                    if seenResourceIdentifiers.contains(key) {
                        hardLinkCount += 1
                    } else {
                        seenResourceIdentifiers.insert(key)
                        uniqueAllocatedBytes += allocated
                        recordGenerated()
                    }
                } else {
                    uniqueAllocatedBytes += allocated
                    recordGenerated()
                }
            }
        }

        return StorageMeasurement(
            logicalBytes: logicalBytes,
            uniqueAllocatedBytes: uniqueAllocatedBytes,
            hardLinkCount: hardLinkCount,
            allocatedSizeWasUnavailable: allocatedSizeWasUnavailable,
            generatedAllocatedBytes: generatedAllocatedBytes,
            generatedCloneSharedBytes: generatedCloneSharedBytes,
            nestedRepositoryNames: nestedRepositoryNames,
            unreadableEntryNames: unreadable.names
        )
    }

    /// The bytes deleting `url` would free: its allocated blocks not shared with any APFS clone
    /// (`ATTR_CMNEXT_PRIVATESIZE`). Nil when the volume can't say (not APFS), so callers fall back to allocated size.
    public static func privateSize(of url: URL) -> UInt64? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        request.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE)   // common-extended attribute with FSOPT_ATTR_CMN_EXTENDED

        // Reply: u_int32_t length, attribute_set_t returned (5 × u_int32_t), off_t private size.
        var buffer = [UInt8](repeating: 0, count: 64)
        let status = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return buffer.withUnsafeMutableBytes { raw in
                getattrlist(path, &request, raw.baseAddress, raw.count, UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW))
            }
        }
        guard status == 0 else { return nil }
        return buffer.withUnsafeBytes { raw -> UInt64? in
            let returned = raw.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
            guard returned.forkattr & attrgroup_t(ATTR_CMNEXT_PRIVATESIZE) != 0 else { return nil }
            let size = raw.loadUnaligned(fromByteOffset: 4 + MemoryLayout<attribute_set_t>.size, as: Int64.self)
            return size >= 0 ? UInt64(size) : nil
        }
    }

    /// What moving `root` away would actually free: each file's allocated size less the blocks it shares with APFS
    /// clones elsewhere, hard links counted once. This is the number a cleanup review should promise — a folder of
    /// clones (Bun, pnpm on APFS, `cp -c`) can be large and still free almost nothing.
    public func freeableBytes(root: URL, isCancelled: @Sendable () -> Bool = { false }) throws -> UInt64 {
        ThreadDiagnostics.assertOffMain("StorageMeasurer.freeableBytes")
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey, .fileResourceIdentifierKey]
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: []) { _, _ in true }
        var seen = Set<String>()
        var total: UInt64 = 0
        var finished = false
        while !finished {
            // Temporary Foundation objects are released entry by entry, not when the whole folder is done: a Rust
            // `target` folder holds hundreds of thousands of files.
            try autoreleasepool {
                guard let item = enumerator?.nextObject() as? URL else {
                    finished = true
                    return
                }
                if isCancelled() { throw CancellationError() }
                guard let values = try? item.resourceValues(forKeys: keys) else { return }
                if values.isSymbolicLink == true {
                    if values.isDirectory == true { enumerator?.skipDescendants() }
                    return
                }
                guard values.isDirectory != true else { return }
                if let identifier = values.fileResourceIdentifier {
                    guard seen.insert(String(describing: identifier)).inserted else { return }
                }
                let allocated = UInt64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                total += min(allocated, Self.privateSize(of: item) ?? allocated)
            }
        }
        return total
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
