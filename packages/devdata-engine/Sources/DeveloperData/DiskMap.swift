import Darwin
import Foundation
import SafetyEngine

/// One folder in the disk map: what it holds on disk and its largest sub-folders, a few levels deep.
public struct DiskMapNode: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    /// Allocated bytes, hard links once. APFS clones count in full here, as they do in Finder.
    public let bytes: UInt64
    /// The largest sub-folders, biggest first. Only folders above the map's minimum size, down to its depth.
    public let children: [DiskMapNode]

    public init(path: String, name: String, bytes: UInt64, children: [DiskMapNode] = []) {
        self.path = path
        self.name = name
        self.bytes = bytes
        self.children = children
    }

    public var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
    public var isHidden: Bool { name.hasPrefix(".") }

    /// The node at `path`, this one or below it.
    public func node(at path: String) -> DiskMapNode? {
        if self.path == path { return self }
        guard path.hasPrefix(self.path.hasSuffix("/") ? self.path : self.path + "/") else { return nil }
        for child in children { if let found = child.node(at: path) { return found } }
        return nil
    }
}

/// A rebuildable folder found anywhere on the walk — `node_modules`, `.next`, a Rust `target` — next to the project file
/// that makes it. This is what projects outside BranchSpace's scanned folders hold.
public struct GeneratedFolderFind: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    /// The rule it matched, lowercased (`node_modules`, `target`).
    public let ruleName: String
    public let bytes: UInt64
    /// When the folder itself last changed (an install or a build touches it).
    public let lastModified: Date?

    public init(path: String, ruleName: String, bytes: UInt64, lastModified: Date?) {
        self.path = path
        self.ruleName = ruleName
        self.bytes = bytes
        self.lastModified = lastModified
    }

    /// The project folder it belongs to.
    public var projectPath: String { (path as NSString).deletingLastPathComponent }
}

/// Everything one walk of the disk found.
public struct DiskMap: Equatable, Sendable {
    /// One node per walked root (your home folder, /Applications…), biggest first.
    public let roots: [DiskMapNode]
    /// Every rebuildable project folder found, biggest first.
    public let generated: [GeneratedFolderFind]
    /// Folders that couldn't be read (privacy settings, other users' files), so figures may be low.
    public let unreadableCount: Int
    public let fileCount: Int
    public let scannedAt: Date
    public let duration: TimeInterval
    /// Folders macOS protects for privacy that weren't walked, because reading them would ask for permission out of
    /// nowhere (Music, Photos, other apps' data). Full Disk Access lets BranchSpace measure them.
    public let skipped: [String]

    public init(roots: [DiskMapNode], generated: [GeneratedFolderFind], unreadableCount: Int, fileCount: Int, scannedAt: Date,
                duration: TimeInterval, skipped: [String] = []) {
        self.roots = roots
        self.generated = generated
        self.unreadableCount = unreadableCount
        self.fileCount = fileCount
        self.scannedAt = scannedAt
        self.duration = duration
        self.skipped = skipped
    }

    public var totalBytes: UInt64 { roots.reduce(0) { $0 + $1.bytes } }
    public var generatedBytes: UInt64 { generated.reduce(0) { $0 + $1.bytes } }

    public func node(at path: String) -> DiskMapNode? {
        for root in roots { if let found = root.node(at: path) { return found } }
        return nil
    }
}

/// How far a walk has got.
public struct DiskMapProgress: Equatable, Sendable {
    public let bytes: UInt64
    public let files: Int
    /// The top-level folder being walked ("Documents").
    public let currentFolder: String
}

/// Walks whole folders — your home, /Applications, Homebrew — once, fast, with `fts`, and builds a map of where the space
/// goes. Never follows links, never crosses into another volume (so OrbStack's mount and simulator disk images aren't
/// counted twice), and never changes anything.
public struct DiskMapScanner: Sendable {
    public let roots: [URL]
    /// Levels below each root the map keeps (home → Documents → GitHub → a project is 3).
    public let depth: Int
    /// Folders smaller than this aren't kept in the map (their bytes still count in their parent).
    public let minimumNodeBytes: UInt64
    /// Each node keeps at most this many children.
    public let maximumChildren: Int
    /// Rebuildable folders smaller than this aren't listed.
    public let minimumGeneratedBytes: UInt64
    /// Paths below which rebuildable folders aren't looked for: tool installs, caches and app bundles hold
    /// `node_modules` that belong to the tool, not to a project of yours.
    public let generatedExclusions: [String]
    /// Folders not walked at all (privacy-protected ones, without Full Disk Access).
    public let skipping: Set<String>

    public init(
        roots: [URL] = DiskMapScanner.defaultRoots(),
        depth: Int = 3,
        minimumNodeBytes: UInt64 = 50_000_000,
        maximumChildren: Int = 40,
        minimumGeneratedBytes: UInt64 = 20_000_000,
        generatedExclusions: [String] = DiskMapScanner.defaultGeneratedExclusions(),
        skipping: Set<String> = DiskMapScanner.privacyProtectedPaths()
    ) {
        self.roots = roots
        self.depth = max(1, depth)
        self.minimumNodeBytes = minimumNodeBytes
        self.maximumChildren = max(1, maximumChildren)
        self.minimumGeneratedBytes = minimumGeneratedBytes
        self.generatedExclusions = generatedExclusions.map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        self.skipping = Set(skipping.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
    }

    /// Whether BranchSpace has Full Disk Access: macOS's privacy database opens only with it, and trying never asks.
    public static func hasFullDiskAccess(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let probe = home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path
        let descriptor = open(probe, O_RDONLY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }

    /// Folders whose reading makes macOS ask for permission (or block and notify) unless BranchSpace has Full Disk
    /// Access: media libraries, other apps' containers, personal data, and Desktop/Documents/Downloads — except those
    /// that hold a folder you chose to scan, which you already allowed.
    public static func privacyProtectedPaths(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        allowed: [URL] = [],
        hasFullDiskAccess: Bool = DiskMapScanner.hasFullDiskAccess()
    ) -> Set<String> {
        guard !hasFullDiskAccess else { return [] }
        let allowedPaths = allowed.map { $0.standardizedFileURL.path }
        let projectHolders = ["Desktop", "Documents", "Downloads"].map { home.appendingPathComponent($0).standardizedFileURL.path }
        let relative = [
            "Music", "Pictures", "Movies", "Desktop", "Documents", "Downloads", "Public",
            "Library/Containers", "Library/Group Containers", "Library/Daemon Containers", "Library/Mail", "Library/Messages",
            "Library/Safari", "Library/Calendars", "Library/Reminders", "Library/Suggestions", "Library/Cookies", "Library/HomeKit",
            "Library/IdentityServices", "Library/Metadata", "Library/PersonalizationPortrait", "Library/Biome",
            "Library/DuetExpertCenter", "Library/Accounts", "Library/Mobile Documents", "Library/CloudStorage", "Library/Autosave Information",
            "Library/Trial", "Library/Sharing", "Library/Application Support/AddressBook", "Library/Application Support/CallHistoryDB",
            "Library/Application Support/CallHistoryTransactions", "Library/Application Support/com.apple.TCC",
            "Library/Application Support/Knowledge", "Library/Application Support/FileProvider", "Library/Application Support/MobileSync",
            "Library/Application Support/CloudDocs", "Library/Application Support/com.apple.sharedfilelist", ".Trash"
        ]
        return Set(relative.map { home.appendingPathComponent($0).standardizedFileURL.path }.filter { path in
            // A folder you chose to scan, or one inside it, was allowed already. Choosing the whole home folder allows
            // the three places people keep projects in, which the project scan reads too.
            !allowedPaths.contains { $0 == path || $0.hasPrefix(path + "/") }
                && !(allowedPaths.contains(home.standardizedFileURL.path) && projectHolders.contains(path))
        })
    }

    /// Your home folder, the Applications folder, and where Homebrew and system-wide app data live, when they exist.
    public static func defaultRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [home.path, "/Applications", "/opt/homebrew", "/usr/local", "/Library"]
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    public static func defaultGeneratedExclusions(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        let inHome = ["Library", ".Trash", ".nvm", ".npm", ".cache", ".local", ".cargo", ".rustup", ".bun", ".volta", ".pyenv",
                      ".gradle", ".m2", ".vscode", ".cursor", ".windsurf", "go/pkg", ".codex/plugins", ".hermes/hermes-agent",
                      ".hermes/node", ".claude/plugins", ".oh-my-zsh"]
        return inHome.map { home.appendingPathComponent($0).path } + ["/Applications", "/opt/homebrew", "/usr/local", "/Library"]
    }

    /// Rule names worth looking for anywhere: the dependency and framework-cache names that are always generated, plus
    /// build folders whose project file must sit beside them. Ambiguous names (`build`, `dist`, `out`) are left to the
    /// project scan, which asks Git.
    static let generatedRules: [String: GeneratedDataRule] = {
        var rules: [String: GeneratedDataRule] = [:]
        for rule in GeneratedDataRules.builtIn where rule.tier == .dependenciesAndFrameworkCaches || !rule.requiredMarkers.isEmpty {
            rules[rule.name] = rule
        }
        return rules
    }()

    /// Markers that say a folder holding `node_modules` or a framework cache is a JavaScript project.
    static let javaScriptMarkers: Set<String> = ["package.json"]

    /// Walks every root. Calls `progress` a few times a second. Throws `CancellationError` when the task is cancelled.
    public func scan(progress: @escaping @Sendable (DiskMapProgress) -> Void = { _ in }) async throws -> DiskMap {
        let started = Date()
        var walker = Walker(scanner: self, progress: progress)
        var nodes: [DiskMapNode] = []
        for root in roots {
            try Task.checkCancellation()
            if let node = try walker.walk(root) { nodes.append(node) }
        }
        return DiskMap(
            roots: nodes.sorted { $0.bytes > $1.bytes },
            generated: walker.generated.sorted { $0.bytes > $1.bytes },
            unreadableCount: walker.unreadable,
            fileCount: walker.files,
            scannedAt: Date(),
            duration: Date().timeIntervalSince(started),
            skipped: walker.skipped.sorted()
        )
    }

    /// The allocated bytes of one folder or file, hard links once, without following links or leaving its volume.
    public static func allocatedBytes(of url: URL) -> UInt64 {
        var walker = Walker(scanner: DiskMapScanner(roots: [], depth: 1, minimumNodeBytes: .max, generatedExclusions: ["/"], skipping: []), progress: { _ in })
        return ((try? walker.walk(url)) ?? nil)?.bytes ?? 0
    }

    // MARK: - Walking

    private struct Frame {
        let path: String
        let level: Int
        var bytes: UInt64 = 0
        var children: [DiskMapNode] = []
        /// The rule this folder matched, when it's a rebuildable project folder.
        var generatedRule: String?
        var modified: Date?
        /// True inside a rebuildable folder (or an excluded one): nothing below it is looked at for rules.
        var skipsRules: Bool
    }

    private struct Walker {
        let scanner: DiskMapScanner
        let progress: @Sendable (DiskMapProgress) -> Void
        var generated: [GeneratedFolderFind] = []
        var unreadable = 0
        var files = 0
        var totalBytes: UInt64 = 0
        var seenLinks = Set<UInt64>()
        var lastReport = Date.distantPast
        var siblingCache: [String: Set<String>] = [:]
        var skipped: [String] = []

        init(scanner: DiskMapScanner, progress: @escaping @Sendable (DiskMapProgress) -> Void) {
            self.scanner = scanner
            self.progress = progress
        }

        mutating func walk(_ root: URL) throws -> DiskMapNode? {
            let rootPath = root.standardizedFileURL.path
            guard let cPath = strdup(rootPath) else { return nil }
            defer { free(cPath) }
            var arguments: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
            guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return nil }
            defer { fts_close(stream) }

            var stack: [Frame] = []
            var result: DiskMapNode?
            var currentTop = (rootPath as NSString).lastPathComponent
            var counter = 0

            while let entry = fts_read(stream) {
                counter += 1
                if counter & 0xFFF == 0 {
                    try Task.checkCancellation()
                    report(currentTop)
                }
                let info = Int32(entry.pointee.fts_info)
                let level = Int(entry.pointee.fts_level)
                switch info {
                case FTS_D:
                    let path = String(cString: entry.pointee.fts_path)
                    if level > 0, scanner.skipping.contains(path) {
                        // Not entered at all: no postorder visit follows.
                        fts_set(stream, entry, FTS_SKIP)
                        skipped.append(path)
                        continue
                    }
                    if level == 1 { currentTop = (path as NSString).lastPathComponent }
                    let parentSkips = stack.last?.skipsRules ?? false
                    var frame = Frame(path: path, level: level, skipsRules: parentSkips || isExcluded(path))
                    if !frame.skipsRules, level > 0, let rule = matchRule(path: path) {
                        frame.generatedRule = rule
                        frame.skipsRules = true
                        let stat = entry.pointee.fts_statp.pointee
                        frame.modified = Date(timeIntervalSince1970: TimeInterval(stat.st_mtimespec.tv_sec))
                    }
                    stack.append(frame)
                case FTS_DP, FTS_DNR:
                    if info == FTS_DNR { unreadable += 1 }
                    guard let frame = stack.last, frame.level == level else { continue }
                    stack.removeLast()
                    let node = finish(frame)
                    if stack.isEmpty {
                        result = node
                    } else {
                        stack[stack.count - 1].bytes += frame.bytes
                        if let node { stack[stack.count - 1].children.append(node) }
                    }
                case FTS_ERR, FTS_NS:
                    unreadable += 1
                default:
                    // Files, links (counted as themselves, never followed), and anything else.
                    let stat = entry.pointee.fts_statp.pointee
                    if stat.st_nlink > 1 && (stat.st_mode & S_IFMT) != S_IFDIR {
                        let key = (UInt64(UInt32(bitPattern: stat.st_dev)) << 40) ^ UInt64(stat.st_ino)
                        guard seenLinks.insert(key).inserted else { continue }
                    }
                    let bytes = UInt64(max(stat.st_blocks, 0)) * 512
                    files += 1
                    totalBytes += bytes
                    if stack.isEmpty {
                        // The root itself is a file.
                        result = DiskMapNode(path: rootPath, name: (rootPath as NSString).lastPathComponent, bytes: bytes)
                    } else {
                        stack[stack.count - 1].bytes += bytes
                    }
                }
            }
            report(currentTop)
            return result
        }

        /// Closes a folder: lists it as a rebuildable find, and returns its map node when it's kept.
        private mutating func finish(_ frame: Frame) -> DiskMapNode? {
            if let rule = frame.generatedRule, frame.bytes >= scanner.minimumGeneratedBytes {
                generated.append(GeneratedFolderFind(path: frame.path, ruleName: rule, bytes: frame.bytes, lastModified: frame.modified))
            }
            guard frame.level == 0 || (frame.level <= scanner.depth && frame.bytes >= scanner.minimumNodeBytes) else { return nil }
            let children = frame.children.sorted { $0.bytes > $1.bytes }.prefix(scanner.maximumChildren)
            return DiskMapNode(path: frame.path, name: (frame.path as NSString).lastPathComponent, bytes: frame.bytes, children: Array(children))
        }

        private func isExcluded(_ path: String) -> Bool {
            let probe = path + "/"
            return path.contains(".app/") || path.hasSuffix(".app")
                || scanner.generatedExclusions.contains { probe.hasPrefix($0) }
        }

        /// The rule a folder matches, checked against the files beside it.
        private mutating func matchRule(path: String) -> String? {
            let name = (path as NSString).lastPathComponent.lowercased()
            guard let rule = DiskMapScanner.generatedRules[name] else { return nil }
            let parent = (path as NSString).deletingLastPathComponent
            let siblings: Set<String>
            if let cached = siblingCache[parent] {
                siblings = cached
            } else {
                siblings = Set(((try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []).map { $0.lowercased() })
                if siblingCache.count > 2_000 { siblingCache.removeAll(keepingCapacity: true) }
                siblingCache[parent] = siblings
            }
            if rule.requiredMarkers.isEmpty {
                // Dependency and cache folders only count inside a project: a package.json, or any project file a rule knows.
                let projectFiles = DiskMapScanner.javaScriptMarkers.union(["pyproject.toml", "requirements.txt", "cargo.toml", "package.swift",
                                                                            "pom.xml", "build.gradle", "build.gradle.kts", "settings.gradle",
                                                                            "mix.exs", "main.tf", "podfile", "composer.json"])
                return siblings.isDisjoint(with: projectFiles) ? nil : rule.name
            }
            return rule.requiredMarkers.isDisjoint(with: siblings) ? nil : rule.name
        }

        private mutating func report(_ folder: String) {
            let now = Date()
            guard now.timeIntervalSince(lastReport) > 0.25 else { return }
            lastReport = now
            progress(DiskMapProgress(bytes: totalBytes, files: files, currentFolder: folder))
        }
    }
}
