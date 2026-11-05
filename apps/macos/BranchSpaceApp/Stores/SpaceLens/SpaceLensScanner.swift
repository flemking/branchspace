import Foundation
import BranchSpaceModels

/// What a Space Lens bubble is: it sets the bubble's color and what Space Lens lets you do with it.
enum LensKind: String, Sendable {
    case folder
    case file
    /// Build output, dependencies and caches that rebuild themselves (`node_modules`, `DerivedData`).
    case rebuildable
    /// A folder holding a Git repository.
    case repository
    case app
    /// Many small items folded into one bubble.
    case grouped
}

/// One file or folder in the Space Lens map, with its size and (for shallow folders) what's inside.
struct LensNode: Identifiable, Sendable {
    let url: URL
    let name: String
    let bytes: UInt64
    let isDirectory: Bool
    let kind: LensKind
    /// Largest first. Empty for files, and for folders whose contents weren't kept (`isTruncated`).
    let children: [LensNode]
    /// Measured, but its contents weren't kept: opening it scans it again.
    let isTruncated: Bool
    /// For a grouped node: how many items it stands for.
    let groupedCount: Int
    /// Inside a Git working tree (the repository folder itself is not).
    let isInsideRepository: Bool
    /// It is, or holds, a Git repository somewhere inside.
    let containsRepository: Bool

    var id: String { kind == .grouped ? url.path + "#grouped" : url.path }

    /// This folder with `old` replaced by `new` (or removed when `new` is nil), its size adjusted to match.
    func replacingChild(_ oldID: String, with new: LensNode?) -> LensNode {
        guard let old = children.first(where: { $0.id == oldID }) else { return self }
        var next = children.filter { $0.id != oldID }
        if let new { next.append(new) }
        next.sort { $0.bytes > $1.bytes }
        let size = bytes - min(bytes, old.bytes) + (new?.bytes ?? 0)
        return LensNode(
            url: url, name: name, bytes: size, isDirectory: isDirectory, kind: kind, children: next,
            isTruncated: isTruncated, groupedCount: groupedCount, isInsideRepository: isInsideRepository,
            containsRepository: containsRepository
        )
    }

    /// The same node under another name (the scan root shows as "Home").
    func renamed(_ newName: String) -> LensNode {
        LensNode(
            url: url, name: newName, bytes: bytes, isDirectory: isDirectory, kind: kind, children: children,
            isTruncated: isTruncated, groupedCount: groupedCount, isInsideRepository: isInsideRepository,
            containsRepository: containsRepository
        )
    }
}

/// Counts what a running scan has seen, for the live figure on screen. Written from the scan, read from the main actor.
final class LensProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var items = 0
    private var bytes: UInt64 = 0

    func add(_ size: UInt64) {
        lock.lock()
        items += 1
        bytes += size
        lock.unlock()
    }

    var snapshot: (items: Int, bytes: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        return (items, bytes)
    }
}

/// Walks a folder and sizes everything inside, keeping the tree only a few levels deep (deeper folders are totals;
/// opening one scans it again). Symbolic links are never followed and system folders are skipped.
struct SpaceLensScanner: Sendable {
    /// How many levels below the scanned folder keep their contents.
    var keptDepth = 4
    /// Children kept per folder; the rest fold into one "smaller items" bubble.
    var maxChildren = 60
    var homeDirectory = FileManager.default.homeDirectoryForCurrentUser

    static let rebuildableNames: Set<String> = [
        "node_modules", "DerivedData", ".build", ".next", ".nuxt", ".svelte-kit", ".turbo", ".parcel-cache",
        ".gradle", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".venv", "venv", ".expo", ".angular",
        ".dart_tool", "Pods"
    ]

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey
    ]

    /// Scans `root`. Throws `CancellationError` when the task running it is cancelled.
    func scan(_ root: URL, progress: LensProgress) throws -> LensNode {
        let skip = ScanSkipList(scanRoot: root, homeDirectory: homeDirectory)
        var node = try walk(root, depth: 0, insideRepository: false, skip: skip, progress: progress)
        // Scanning the home folder skips ~/Library (it is mostly other apps' data), but its developer data and caches
        // are often the biggest thing on the disk: show those two.
        if Self.samePath(root, homeDirectory) {
            let library = homeDirectory.appendingPathComponent("Library", isDirectory: true)
            var parts: [LensNode] = []
            for name in ["Developer", "Caches"] {
                let url = library.appendingPathComponent(name, isDirectory: true)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                parts.append(try walk(url, depth: 2, insideRepository: false, skip: ScanSkipList(scanRoot: url, homeDirectory: homeDirectory), progress: progress))
            }
            if !parts.isEmpty {
                let total = parts.reduce(UInt64(0)) { $0 + $1.bytes }
                let libraryNode = LensNode(
                    url: library, name: "Library", bytes: total, isDirectory: true, kind: .folder,
                    children: parts.sorted { $0.bytes > $1.bytes }, isTruncated: false, groupedCount: 0,
                    isInsideRepository: false, containsRepository: parts.contains(where: \.containsRepository)
                )
                var children = node.children + [libraryNode]
                children.sort { $0.bytes > $1.bytes }
                node = LensNode(
                    url: node.url, name: node.name, bytes: node.bytes + total, isDirectory: true, kind: node.kind,
                    children: children, isTruncated: false, groupedCount: 0, isInsideRepository: false,
                    containsRepository: node.containsRepository || libraryNode.containsRepository
                )
            }
        }
        return node
    }

    private func walk(
        _ url: URL, depth: Int, insideRepository: Bool, skip: ScanSkipList, progress: LensProgress
    ) throws -> LensNode {
        try Task.checkCancellation()
        let name = url.lastPathComponent
        let entries = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(Self.keys), options: [])) ?? []
        let isRepository = entries.contains { $0.lastPathComponent == ".git" }
        let childrenInsideRepository = insideRepository || isRepository
        let keepsChildren = depth < keptDepth

        var total: UInt64 = 0
        var kept: [LensNode] = []
        var containsRepository = isRepository

        for entry in entries {
            try autoreleasepool {
                guard let values = try? entry.resourceValues(forKeys: Self.keys) else { return }
                if values.isSymbolicLink == true { return }
                if values.isDirectory == true {
                    if skip.shouldSkip(entry) { return }
                    let child = try walk(
                        entry, depth: depth + 1, insideRepository: childrenInsideRepository, skip: skip, progress: progress
                    )
                    total += child.bytes
                    if child.containsRepository { containsRepository = true }
                    if keepsChildren { kept.append(child) }
                } else {
                    let size = UInt64(max(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0, 0))
                    total += size
                    progress.add(size)
                    if keepsChildren {
                        kept.append(LensNode(
                            url: entry, name: entry.lastPathComponent, bytes: size, isDirectory: false,
                            kind: entry.pathExtension == "app" ? .app : .file, children: [], isTruncated: false,
                            groupedCount: 0, isInsideRepository: childrenInsideRepository, containsRepository: false
                        ))
                    }
                }
            }
        }

        kept.sort { $0.bytes > $1.bytes }
        if kept.count > maxChildren {
            let rest = kept[(maxChildren - 1)...]
            let restBytes = rest.reduce(UInt64(0)) { $0 + $1.bytes }
            kept = Array(kept.prefix(maxChildren - 1))
            kept.append(LensNode(
                url: url, name: "\(rest.count) smaller items", bytes: restBytes, isDirectory: false, kind: .grouped,
                children: [], isTruncated: false, groupedCount: rest.count, isInsideRepository: childrenInsideRepository,
                containsRepository: false
            ))
        }

        let kind: LensKind
        if isRepository {
            kind = .repository
        } else if url.pathExtension == "app" {
            kind = .app
        } else if Self.rebuildableNames.contains(name) || (name == "target" && insideRepository) {
            kind = .rebuildable
        } else {
            kind = .folder
        }

        return LensNode(
            url: url, name: name, bytes: total, isDirectory: true, kind: kind, children: kept,
            isTruncated: !keepsChildren && !entries.isEmpty, groupedCount: 0,
            isInsideRepository: insideRepository, containsRepository: containsRepository
        )
    }

    static func samePath(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path == b.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// Whether Space Lens may move an item to the Trash. It keeps BranchSpace's promise: source code, Git history,
/// system folders and other apps' data never move — only things you'd delete in Finder yourself, and build folders.
enum SpaceLensSafety {
    enum Verdict: Equatable {
        case allowed
        case blocked(String)

        var isAllowed: Bool { self == .allowed }
        var reason: String? { if case .blocked(let reason) = self { return reason } else { return nil } }
    }

    static let standardHomeFolders: Set<String> = [
        "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", "Applications",
        ".Trash", "Sites", "Developer"
    ]

    /// Folders under ~/Library whose contents are safe to remove: they rebuild themselves.
    static let libraryAllowList = [
        "Library/Caches", "Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/iOS DeviceSupport",
        "Library/Developer/Xcode/macOS DeviceSupport", "Library/Developer/Xcode/watchOS DeviceSupport",
        "Library/Developer/CoreSimulator/Caches"
    ]

    static func verdict(for node: LensNode, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Verdict {
        if node.kind == .grouped { return .blocked("Open the folder to choose from these items.") }
        let path = node.url.standardizedFileURL.path
        let homePath = home.standardizedFileURL.path
        guard path.hasPrefix(homePath + "/") else { return .blocked("Outside your home folder — BranchSpace leaves it alone.") }
        let relative = String(path.dropFirst(homePath.count + 1))
        let components = relative.split(separator: "/").map(String.init)
        if components.count == 1, standardHomeFolders.contains(components[0]) {
            return .blocked("A standard macOS folder.")
        }
        if components.first == "Library" {
            let allowed = libraryAllowList.contains { relative.hasPrefix($0 + "/") }
            return allowed ? .allowed : .blocked("Apps keep their data here. Clean it from Developer Data instead.")
        }
        if components.contains(".git") { return .blocked("Git history is never moved.") }
        if ["photoslibrary", "photolibrary", "musiclibrary", "tvlibrary"].contains(node.url.pathExtension.lowercased()) {
            return .blocked("Managed by its own app. Remove items from inside that app.")
        }
        // Build folders and dependencies rebuild themselves, even when a package manager cloned Git repositories into them.
        if node.kind == .rebuildable { return .allowed }
        if node.kind == .repository || node.containsRepository {
            return .blocked("Holds a Git repository. Clean its build folders from Projects instead.")
        }
        if node.isInsideRepository, node.kind != .rebuildable {
            return .blocked("Part of a project's source. Only build folders can go.")
        }
        return .allowed
    }
}
