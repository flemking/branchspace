import Foundation

/// A kind of developer data outside project folders, for grouping the map.
public enum DevDataCategory: String, CaseIterable, Codable, Sendable, Comparable {
    case packageCaches
    case xcode
    case containers
    case toolchains
    case testBrowsers
    case mlModels
    case agentData
    case editors
    case appCaches

    public var displayName: String {
        switch self {
        case .packageCaches: "Package caches"
        case .xcode: "Xcode"
        case .containers: "Containers"
        case .toolchains: "Toolchains"
        case .testBrowsers: "Test browsers"
        case .mlModels: "AI models"
        case .agentData: "AI agent data"
        case .editors: "Editors"
        case .appCaches: "Browser & app caches"
        }
    }

    public var symbol: String {
        switch self {
        case .packageCaches: "shippingbox"
        case .xcode: "hammer"
        case .containers: "cube"
        case .toolchains: "wrench.and.screwdriver"
        case .testBrowsers: "safari"
        case .mlModels: "brain"
        case .agentData: "cpu"
        case .editors: "chevron.left.forwardslash.chevron.right"
        case .appCaches: "globe"
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// A command a tool provides to clean its own data. Shown exactly as it will run.
public struct ToolCommand: Equatable, Codable, Sendable {
    public let executable: String
    public let arguments: [String]

    public init(_ executable: String, _ arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    public var display: String { ([executable] + arguments).joined(separator: " ") }
}

/// How a target's space can come back.
public enum DevDataCleaning: Equatable, Codable, Sendable {
    /// The tool's own commands, run in order. Permanent, but everything downloads again when it's needed. `prune`
    /// keeps what's in use; `full` empties it. Either can be empty when the tool doesn't offer it.
    case toolCommands(prune: [ToolCommand], full: [ToolCommand])
    /// Folders inside it can go to the Trash, with Put Back; the rule says which.
    case trash(DevDataTrashRule)
    /// Shown for information only: it holds your data (history, settings), so BranchSpace never cleans it.
    case informational

    /// One command for each level, the common case.
    public static func toolCommand(prune: ToolCommand?, full: ToolCommand?) -> DevDataCleaning {
        .toolCommands(prune: prune.map { [$0] } ?? [], full: full.map { [$0] } ?? [])
    }

    /// The command to show first: the prune when there is one.
    public var suggestedCommand: ToolCommand? {
        if case .toolCommands(let prune, let full) = self { return prune.first ?? full.first }
        return nil
    }

    /// The commands a level runs, or nil when the target doesn't clean with commands.
    public func commands(for level: DevDataCleanLevel) -> [ToolCommand]? {
        guard case .toolCommands(let prune, let full) = self else { return nil }
        let commands = level == .keepInUse ? prune : full
        return commands.isEmpty ? nil : commands
    }

    public var isPermanent: Bool {
        if case .toolCommands = self { return true }
        return false
    }
}

/// How far a cleanup goes.
public enum DevDataCleanLevel: String, Codable, Sendable, CaseIterable {
    /// Keep what projects still use (the default).
    case keepInUse
    /// Empty it; everything downloads again when needed.
    case everything

    public var title: String { self == .keepInUse ? "Keep what's in use" : "Clean everything" }
}

/// Where a target's "could come back" figure comes from, when measuring its folders would mislead.
public enum DevDataProbe: String, Equatable, Codable, Sendable {
    /// Ask Docker (`docker system df`): its data lives inside a virtual disk, and only Docker knows what's reclaimable.
    case docker
    /// Ask `simctl`: runtimes live in /Library/Developer/CoreSimulator as disk images only it manages.
    case simulatorRuntimes
}

/// What a tool's own prune gives back, when that can be told before running it.
public enum DevDataPruneEstimate: Equatable, Codable, Sendable {
    /// Only the tool knows what it still needs, so the cache's size is an "up to".
    case unknown
    /// It empties exactly these folders (relative to home) and leaves the target's others.
    case empties([String])
    /// It removes the simulators whose runtime is gone; `simctl` says how big they are.
    case unavailableSimulators
}

/// Which things inside a Trash target go. Only items at exactly `depth` below a location move; files above that depth
/// and hidden entries never do.
public struct DevDataTrashRule: Equatable, Codable, Sendable {
    /// 1 = a location's entries; 3 = `sessions/yyyy/mm/dd`.
    public var depth: Int
    /// Keeping what's in use, an item goes only when its newest file is at least this many days old. 0 = any age.
    public var olderThanDays: Int
    /// Keeping what's in use, the newest N items of each location stay — per name with the version suffix removed
    /// (`chromium-1140` → `chromium`) when `newestPerName` is set.
    public var keepNewest: Int
    public var newestPerName: Bool
    /// Whether "Clean everything" (every item, any age) is offered.
    public var allowsEverything: Bool

    public init(depth: Int = 1, olderThanDays: Int = 0, keepNewest: Int = 0, newestPerName: Bool = false, allowsEverything: Bool = false) {
        self.depth = max(1, depth)
        self.olderThanDays = olderThanDays
        self.keepNewest = keepNewest
        self.newestPerName = newestPerName
        self.allowsEverything = allowsEverything
    }

    /// The same items, each with why it stays when keeping what's in use (nil = it goes).
    public func marked(_ items: [DevDataItem], now: Date) -> [DevDataItem] {
        var result = items
        if keepNewest > 0 {
            let groups = Dictionary(grouping: items.indices) { group(of: items[$0]) }
            for indices in groups.values {
                let newest = indices.sorted { (items[$0].lastModified ?? .distantPast) > (items[$1].lastModified ?? .distantPast) }
                for index in newest.prefix(keepNewest) { result[index].keepReason = "The newest one is kept" }
            }
        }
        if olderThanDays > 0 {
            let cutoff = now.addingTimeInterval(-Double(olderThanDays) * 86_400)
            for index in result.indices where result[index].keepReason == nil && (result[index].lastModified ?? .distantPast) > cutoff {
                result[index].keepReason = "Changed in the last \(olderThanDays) days"
            }
        }
        return result
    }

    /// The location an item sits in, plus its name without a version suffix when `newestPerName` is set.
    private func group(of item: DevDataItem) -> String {
        var location = item.url ?? URL(fileURLWithPath: "/")
        for _ in 0..<depth { location.deleteLastPathComponent() }
        guard newestPerName else { return location.path }
        return location.path + "/" + item.name.replacing(/-[0-9]+$/, with: "")
    }
}

/// One thing that can go: a folder or file moved to the Trash, or a simulator runtime.
public struct DevDataItem: Identifiable, Equatable, Sendable {
    /// Its path, or a runtime's identifier.
    public let id: String
    public let name: String
    /// Nil for a simulator runtime.
    public let url: URL?
    public let freeableBytes: UInt64
    /// The newest file inside, or when a runtime was last used.
    public let lastModified: Date?
    /// Why it stays when keeping what's in use; nil when it goes.
    public var keepReason: String?

    public init(id: String, name: String, url: URL?, freeableBytes: UInt64, lastModified: Date?, keepReason: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.freeableBytes = freeableBytes
        self.lastModified = lastModified
        self.keepReason = keepReason
    }
}

/// One place developer tools keep data, described declaratively.
public struct DevDataTarget: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let category: DevDataCategory
    /// Folders relative to the home folder; the ones that exist are measured together.
    public let paths: [String]
    /// An environment variable that moves the data elsewhere (e.g. `UV_CACHE_DIR`), used instead of `paths` when set.
    public let environmentOverride: String?
    /// What it is, in one sentence.
    public let summary: String
    public let cleaning: DevDataCleaning
    /// Why cleaning it is safe, or why BranchSpace leaves it alone.
    public let whySafe: String
    /// What happens afterwards, and how to get it back.
    public let restore: String
    /// Apps or tools that must not be running while it's cleaned (matched by executable or app name).
    public let inUseProcesses: [String]
    /// Measure "could come back" by asking the tool instead of walking folders.
    public let probe: DevDataProbe?
    /// Whether BranchSpace Pro may run this target's prune by itself when the disk is critically low. Only prunes that
    /// keep what's in use and download again on demand qualify; never a full clean, models, logs or toolchains.
    public let automatable: Bool
    /// What its prune gives back, when that's known beforehand.
    public let pruneEstimate: DevDataPruneEstimate

    public init(
        id: String, name: String, category: DevDataCategory, paths: [String], environmentOverride: String? = nil,
        summary: String, cleaning: DevDataCleaning, whySafe: String, restore: String,
        inUseProcesses: [String] = [], probe: DevDataProbe? = nil, automatable: Bool = false,
        pruneEstimate: DevDataPruneEstimate = .unknown
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.paths = paths
        self.environmentOverride = environmentOverride
        self.summary = summary
        self.cleaning = cleaning
        self.whySafe = whySafe
        self.restore = restore
        self.inUseProcesses = inUseProcesses
        self.probe = probe
        self.automatable = automatable
        self.pruneEstimate = pruneEstimate
    }

    /// The folders that exist for this target in `home`, honoring the environment override.
    public func existingLocations(home: URL, environment: [String: String]) -> [URL] {
        if let variable = environmentOverride, let value = environment[variable], !value.isEmpty {
            let url = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
            return Self.isDirectory(url) ? [url] : []
        }
        return paths
            .map { home.appendingPathComponent($0, isDirectory: true) }
            .filter(Self.isDirectory)
    }

    static func isDirectory(_ url: URL) -> Bool {
        var info = stat()
        // lstat: a symlinked cache is reported where it points only if it's a real folder here.
        return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
    }
}

/// Everything BranchSpace knows about. Conservative by design: caches clean with the tool's own command, anything else
/// goes to the Trash, and folders holding your data are informational.
public enum DevDataCatalog {
    private static let redownload = "Everything in it downloads again the next time a project needs it."

    /// Docker: build cache and images only — never containers (they can hold changes) or volumes (databases, uploads).
    public static let dockerCleaning = DevDataCleaning.toolCommands(
        prune: [ToolCommand("docker", ["builder", "prune", "-f"]), ToolCommand("docker", ["image", "prune", "-f"])],
        full: [ToolCommand("docker", ["builder", "prune", "-a", "-f"]), ToolCommand("docker", ["image", "prune", "-a", "-f"])]
    )

    public static let targets: [DevDataTarget] = [
        // MARK: Package caches
        DevDataTarget(
            id: "uv", name: "uv cache", category: .packageCaches, paths: [".cache/uv"], environmentOverride: "UV_CACHE_DIR",
            summary: "Python packages and wheels downloaded by uv.",
            cleaning: .toolCommand(prune: ToolCommand("uv", ["cache", "prune"]), full: ToolCommand("uv", ["cache", "clean"])),
            whySafe: "It's a download cache. Pruning keeps what your environments still use.", restore: redownload,
            inUseProcesses: ["uv", "uvx"], automatable: true),
        DevDataTarget(
            id: "npm", name: "npm cache", category: .packageCaches, paths: [".npm/_cacache"], environmentOverride: nil,
            summary: "Packages npm downloaded for installs.",
            cleaning: .toolCommand(prune: ToolCommand("npm", ["cache", "verify"]), full: ToolCommand("npm", ["cache", "clean", "--force"])),
            whySafe: "It's a download cache; `npm cache verify` removes what nothing needs.", restore: redownload,
            inUseProcesses: ["npm", "npx"], automatable: true),
        DevDataTarget(
            id: "npx", name: "npx packages", category: .packageCaches, paths: [".npm/_npx"],
            summary: "Tools npx downloaded to run once — create-* starters, MCP servers, CLIs.",
            cleaning: .trash(DevDataTrashRule(olderThanDays: 30, allowsEverything: true)),
            whySafe: "Only packages npx downloaded more than 30 days ago are suggested; npx downloads them again the next time they're run.", restore: "Run the tool again with npx; it downloads what it needs."),
        DevDataTarget(
            id: "pnpm", name: "pnpm store", category: .packageCaches, paths: ["Library/pnpm/store"], environmentOverride: nil,
            summary: "The content-addressed store pnpm links or clones into node_modules.",
            cleaning: .toolCommand(prune: ToolCommand("pnpm", ["store", "prune"]), full: nil),
            whySafe: "Pruning removes only packages no project references.", restore: redownload,
            inUseProcesses: ["pnpm"], automatable: true),
        DevDataTarget(
            id: "yarn", name: "Yarn cache", category: .packageCaches, paths: ["Library/Caches/Yarn", ".yarn/berry/cache"],
            summary: "Package archives Yarn downloaded.",
            cleaning: .toolCommand(prune: nil, full: ToolCommand("yarn", ["cache", "clean"])),
            whySafe: "It's a download cache.", restore: redownload,
            inUseProcesses: ["yarn"]),
        DevDataTarget(
            id: "bun", name: "Bun cache", category: .packageCaches, paths: [".bun/install/cache"], environmentOverride: "BUN_INSTALL_CACHE_DIR",
            summary: "Packages Bun installs from (often cloned into node_modules).",
            cleaning: .toolCommand(prune: nil, full: ToolCommand("bun", ["pm", "cache", "rm"])),
            whySafe: "It's a download cache.", restore: redownload,
            inUseProcesses: ["bun"]),
        DevDataTarget(
            id: "pip", name: "pip cache", category: .packageCaches, paths: ["Library/Caches/pip"], environmentOverride: "PIP_CACHE_DIR",
            summary: "Wheels and downloads cached by pip.",
            cleaning: .toolCommand(prune: nil, full: ToolCommand("python3", ["-m", "pip", "cache", "purge"])),
            whySafe: "It's a download cache.", restore: redownload,
            inUseProcesses: ["pip", "pip3"]),
        DevDataTarget(
            id: "homebrew", name: "Homebrew downloads", category: .packageCaches, paths: ["Library/Caches/Homebrew"],
            summary: "Bottles and source archives Homebrew downloaded.",
            cleaning: .toolCommand(prune: ToolCommand("brew", ["cleanup"]), full: ToolCommand("brew", ["cleanup", "--prune=all"])),
            whySafe: "Cleanup removes old downloads and outdated versions of installed formulae.", restore: "Homebrew downloads again if it needs something.",
            inUseProcesses: ["brew"], automatable: true),
        DevDataTarget(
            id: "go", name: "Go caches", category: .packageCaches, paths: ["go/pkg/mod", "Library/Caches/go-build"], environmentOverride: nil,
            summary: "Go's module cache and build cache.",
            cleaning: .toolCommand(prune: ToolCommand("go", ["clean", "-cache"]), full: ToolCommand("go", ["clean", "-modcache"])),
            whySafe: "Both are caches Go rebuilds or re-downloads.", restore: redownload,
            inUseProcesses: ["go", "gopls"], automatable: true, pruneEstimate: .empties(["Library/Caches/go-build"])),
        DevDataTarget(
            id: "cargo", name: "Cargo registry", category: .packageCaches, paths: [".cargo/registry", ".cargo/git"], environmentOverride: nil,
            summary: "Crates Cargo downloaded and unpacked.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Cargo re-downloads crates when a build needs them.", restore: redownload,
            inUseProcesses: ["cargo", "rustc", "rust-analyzer"]),
        DevDataTarget(
            id: "gradle", name: "Gradle caches", category: .packageCaches, paths: [".gradle/caches", ".gradle/wrapper/dists"], environmentOverride: "GRADLE_USER_HOME",
            summary: "Dependencies and Gradle distributions.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Gradle re-downloads what a build needs.", restore: redownload,
            inUseProcesses: ["gradle"]),
        DevDataTarget(
            id: "maven", name: "Maven repository", category: .packageCaches, paths: [".m2/repository"],
            summary: "Artifacts Maven downloaded.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Maven re-downloads what a build needs.", restore: redownload,
            inUseProcesses: ["mvn"]),
        DevDataTarget(
            id: "cocoapods", name: "CocoaPods cache", category: .packageCaches, paths: ["Library/Caches/CocoaPods"],
            summary: "Pod sources CocoaPods downloaded.",
            cleaning: .toolCommand(prune: nil, full: ToolCommand("pod", ["cache", "clean", "--all"])),
            whySafe: "It's a download cache.", restore: redownload,
            inUseProcesses: ["pod"]),
        DevDataTarget(
            id: "swiftpm", name: "Swift Package Manager cache", category: .packageCaches, paths: ["Library/Caches/org.swift.swiftpm"],
            summary: "Package checkouts and artifacts SwiftPM shares between projects.",
            cleaning: .toolCommand(prune: nil, full: ToolCommand("swift", ["package", "purge-cache"])),
            whySafe: "It's a cache; packages resolve again on the next build.", restore: redownload,
            inUseProcesses: ["swift-build", "swift-package", "Xcode"]),

        // MARK: Xcode
        DevDataTarget(
            id: "xcode-deriveddata", name: "Xcode DerivedData", category: .xcode, paths: ["Library/Developer/Xcode/DerivedData"],
            summary: "Build products and indexes for every project Xcode opened.",
            cleaning: .trash(DevDataTrashRule(olderThanDays: 14, allowsEverything: true)),
            whySafe: "Xcode rebuilds it. Keeping what's in use keeps projects built in the last 14 days; quit Xcode first.", restore: "Xcode rebuilds on the next build.",
            inUseProcesses: ["Xcode", "xcodebuild"]),
        DevDataTarget(
            id: "xcode-archives", name: "Xcode archives", category: .xcode, paths: ["Library/Developer/Xcode/Archives"],
            summary: "App archives from Product → Archive, with their debug symbols.",
            cleaning: .trash(DevDataTrashRule(depth: 2, olderThanDays: 180, keepNewest: 1)),
            whySafe: "Only archives older than 180 days are suggested, and the newest always stays. Keep the ones you need to symbolicate crash reports.", restore: "Put Back from the Trash.",
            inUseProcesses: ["Xcode"]),
        DevDataTarget(
            id: "xcode-devicesupport", name: "Device support files", category: .xcode,
            paths: ["Library/Developer/Xcode/iOS DeviceSupport", "Library/Developer/Xcode/watchOS DeviceSupport", "Library/Developer/Xcode/tvOS DeviceSupport", "Library/Developer/Xcode/visionOS DeviceSupport"],
            summary: "Symbols Xcode copied from each OS version of devices you connected.",
            cleaning: .trash(DevDataTrashRule(keepNewest: 1, allowsEverything: true)),
            whySafe: "Xcode copies them again when that device connects. The newest version for each kind of device is kept.", restore: "Connect the device; Xcode prepares it again.",
            inUseProcesses: ["Xcode"]),
        DevDataTarget(
            id: "xcode-simulators", name: "Simulators", category: .xcode, paths: ["Library/Developer/CoreSimulator/Devices", "Library/Developer/CoreSimulator/Caches"],
            summary: "Simulator devices and their caches.",
            cleaning: .toolCommand(prune: ToolCommand("xcrun", ["simctl", "delete", "unavailable"]), full: nil),
            whySafe: "Only simulators for runtimes that are no longer installed are removed.", restore: "Create simulators again in Xcode.",
            inUseProcesses: ["Simulator"], pruneEstimate: .unavailableSimulators),
        DevDataTarget(
            id: "simulator-runtimes", name: "Simulator runtimes", category: .xcode,
            // Only checked to exist: runtimes live in /Library/Developer/CoreSimulator/Volumes, and simctl measures them.
            paths: ["Library/Developer/CoreSimulator"],
            summary: "The iOS, watchOS, tvOS and visionOS systems simulators run on, each several gigabytes.",
            cleaning: .toolCommands(prune: [], full: []),
            whySafe: "Keeping what's in use keeps the newest runtime of each platform and any runtime a simulator uses.",
            restore: "Xcode → Settings → Components downloads a runtime again.",
            inUseProcesses: ["Simulator"], probe: .simulatorRuntimes),

        // MARK: Containers
        DevDataTarget(
            id: "orbstack", name: "OrbStack", category: .containers,
            // Only checked to exist, never read: its contents are another app's data, and ~/OrbStack is a network mount.
            paths: ["Library/Group Containers/HUAQ24HBR6.dev.orbstack"],
            summary: "The disk of OrbStack's Docker engine and Linux machines.",
            cleaning: DevDataCatalog.dockerCleaning,
            whySafe: "Only build cache and images no container uses. Containers, volumes and Linux machines are never touched.",
            restore: "Images pull again, and builds rebuild their cache, when they're needed.", probe: .docker, automatable: true),
        DevDataTarget(
            id: "docker-desktop", name: "Docker Desktop", category: .containers, paths: ["Library/Containers/com.docker.docker"],
            summary: "The disk of Docker Desktop's engine.",
            cleaning: DevDataCatalog.dockerCleaning,
            whySafe: "Only build cache and images no container uses. Containers and volumes are never touched.",
            restore: "Images pull again, and builds rebuild their cache, when they're needed.", probe: .docker, automatable: true),

        // MARK: Toolchains
        DevDataTarget(
            id: "nvm", name: "Node versions (nvm)", category: .toolchains, paths: [".nvm/versions/node"], environmentOverride: nil,
            summary: "Node.js versions installed with nvm.",
            cleaning: .informational,
            whySafe: "Removing a version your shell or a project uses would break it, so BranchSpace only shows its size. Use `nvm uninstall <version>`.", restore: "—"),
        DevDataTarget(
            id: "volta", name: "Node versions (Volta)", category: .toolchains, paths: [".volta/tools/image/node"],
            summary: "Node.js versions installed with Volta.",
            cleaning: .informational,
            whySafe: "Removing a version a project pins would break it, so BranchSpace only shows its size. Use `volta uninstall`.", restore: "—"),
        DevDataTarget(
            id: "pyenv", name: "Python versions (pyenv)", category: .toolchains, paths: [".pyenv/versions"],
            summary: "Python versions installed with pyenv.",
            cleaning: .informational,
            whySafe: "Removing a version your shell or a project uses would break it, so BranchSpace only shows its size. Use `pyenv uninstall <version>`.", restore: "—"),
        DevDataTarget(
            id: "rustup", name: "Rust toolchains", category: .toolchains, paths: [".rustup/toolchains"], environmentOverride: "RUSTUP_HOME",
            summary: "Rust toolchains installed with rustup.",
            cleaning: .informational,
            whySafe: "Removing a toolchain a project pins would break it, so BranchSpace only shows its size. Use `rustup toolchain uninstall <name>`.", restore: "—"),

        // MARK: Test browsers
        DevDataTarget(
            id: "playwright", name: "Playwright browsers", category: .testBrowsers, paths: ["Library/Caches/ms-playwright"],
            summary: "Browser builds Playwright downloaded, one folder per revision.",
            cleaning: .trash(DevDataTrashRule(keepNewest: 1, newestPerName: true, allowsEverything: true)),
            whySafe: "The newest revision of each browser is kept; older ones are left over from upgrades.", restore: "`npx playwright install` downloads the revision your project needs."),
        DevDataTarget(
            id: "puppeteer", name: "Puppeteer browsers", category: .testBrowsers, paths: [".cache/puppeteer"],
            summary: "Chrome builds Puppeteer downloaded.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Puppeteer downloads the build it needs again.", restore: redownload),

        // MARK: AI models
        DevDataTarget(
            id: "huggingface", name: "Hugging Face models", category: .mlModels, paths: [".cache/huggingface"], environmentOverride: "HF_HOME",
            summary: "Models and datasets downloaded from the Hugging Face Hub.",
            cleaning: .trash(DevDataTrashRule(depth: 2, olderThanDays: 30, allowsEverything: true)),
            whySafe: "Only models downloaded more than 30 days ago are suggested; each one downloads again when needed.", restore: "Put Back, or the library downloads it again."),
        DevDataTarget(
            id: "whisper", name: "Whisper models", category: .mlModels, paths: [".cache/whisper"],
            summary: "Speech-recognition models downloaded by Whisper.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Whisper downloads a model again when it's used.", restore: redownload),
        DevDataTarget(
            id: "torch", name: "PyTorch hub", category: .mlModels, paths: [".cache/torch"],
            summary: "Model checkpoints downloaded by PyTorch.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "PyTorch downloads checkpoints again when needed.", restore: redownload),
        DevDataTarget(
            id: "ollama", name: "Ollama models", category: .mlModels, paths: [".ollama/models"], environmentOverride: "OLLAMA_MODELS",
            summary: "Local LLMs pulled with Ollama.",
            cleaning: .informational,
            whySafe: "Models share files, so BranchSpace can't remove one safely and only shows the size. Use `ollama rm <model>`.", restore: "—",
            inUseProcesses: ["ollama"]),

        // MARK: AI agent data
        DevDataTarget(
            id: "codex-sessions", name: "Codex sessions", category: .agentData, paths: [".codex/sessions"],
            summary: "Transcripts of past Codex sessions.",
            cleaning: .trash(DevDataTrashRule(depth: 3, olderThanDays: 30)),
            whySafe: "Only sessions older than 30 days are suggested; they're history, not settings.", restore: "Put Back from the Trash."),
        DevDataTarget(
            id: "claude-projects", name: "Claude Code transcripts", category: .agentData, paths: [".claude/projects"],
            summary: "Conversation logs Claude Code keeps per project.",
            cleaning: .informational,
            whySafe: "Claude Code deletes transcripts older than its cleanupPeriodDays setting (30 days by default) itself, and each folder also holds its memory, so BranchSpace only shows the size.", restore: "—"),
        DevDataTarget(
            id: "antigravity-recordings", name: "Antigravity browser recordings", category: .agentData,
            paths: [".gemini/antigravity-ide/browser_recordings"],
            summary: "Screenshots Antigravity's browser agent saved, one folder per conversation.",
            cleaning: .trash(DevDataTrashRule(olderThanDays: 14, allowsEverything: true)),
            whySafe: "Only recordings of conversations not touched in 14 days are suggested. They're screenshots of past browser sessions, not code or settings.",
            restore: "Put Back from the Trash.",
            inUseProcesses: ["Antigravity"]),
        DevDataTarget(
            id: "gemini", name: "Gemini & Antigravity", category: .agentData, paths: [".gemini"],
            summary: "Gemini CLI and Antigravity data: settings, history and browser profiles.",
            cleaning: .informational,
            whySafe: "It holds your settings and history, so BranchSpace only shows its size.", restore: "—"),
        DevDataTarget(
            id: "hermes", name: "Hermes", category: .agentData, paths: [".hermes"],
            summary: "Hermes agent profiles and state.",
            cleaning: .informational,
            whySafe: "It holds your agent profiles and state, so BranchSpace only shows its size.", restore: "—"),

        DevDataTarget(
            id: "claude-desktop-vm", name: "Claude desktop app VM", category: .agentData, paths: ["Library/Application Support/Claude/vm_bundles"],
            summary: "The virtual machine disk the Claude desktop app runs its agent features in.",
            cleaning: .informational,
            whySafe: "The Claude app owns and manages it, so BranchSpace only shows its size.", restore: "—"),
        DevDataTarget(
            id: "claude-agent-sessions", name: "Claude desktop agent sessions", category: .agentData,
            paths: ["Library/Application Support/Claude/local-agent-mode-sessions"],
            summary: "Files the Claude desktop app keeps for its agent sessions.",
            cleaning: .informational,
            whySafe: "The Claude app manages them, so BranchSpace only shows their size.", restore: "—"),
        DevDataTarget(
            id: "codex-runtimes", name: "Codex runtimes", category: .agentData, paths: [".cache/codex-runtimes"],
            summary: "The runtime and plugins the Codex app runs agents with.",
            cleaning: .informational,
            whySafe: "Codex uses it to run agents, so BranchSpace only shows its size.", restore: "—"),

        // MARK: Editors
        DevDataTarget(
            id: "vscode-cache", name: "VS Code caches", category: .editors,
            paths: ["Library/Application Support/Code/CachedData", "Library/Application Support/Code/Cache", "Library/Application Support/Code/CachedExtensionVSIXs"],
            summary: "Compiled code and extension downloads VS Code rebuilds.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "VS Code rebuilds its caches. Quit it first.", restore: "VS Code recreates them on launch.",
            inUseProcesses: ["Code"]),
        DevDataTarget(
            id: "cursor-cache", name: "Cursor caches", category: .editors,
            paths: ["Library/Application Support/Cursor/CachedData", "Library/Application Support/Cursor/Cache", "Library/Application Support/Cursor/CachedExtensionVSIXs"],
            summary: "Compiled code and extension downloads Cursor rebuilds.",
            cleaning: .trash(DevDataTrashRule()),
            whySafe: "Cursor rebuilds its caches. Quit it first.", restore: "Cursor recreates them on launch.",
            inUseProcesses: ["Cursor"]),

        // MARK: More package caches and toolchains
        DevDataTarget(
            id: "node-gyp", name: "node-gyp headers", category: .packageCaches, paths: ["Library/Caches/node-gyp"],
            summary: "Node.js headers node-gyp downloaded to build native modules, one folder per Node version.",
            cleaning: .trash(DevDataTrashRule(keepNewest: 1, allowsEverything: true)),
            whySafe: "The newest version's headers are kept; node-gyp downloads the others again when a native module builds.",
            restore: redownload),
        DevDataTarget(
            id: "uv-python", name: "Python versions (uv)", category: .toolchains, paths: [".local/share/uv/python"],
            summary: "Python interpreters uv downloaded for your environments.",
            cleaning: .informational,
            whySafe: "Removing an interpreter an environment uses would break it, so BranchSpace only shows its size. Use `uv python uninstall <version>`.", restore: "—"),
        DevDataTarget(
            id: "uv-tools", name: "uv tools", category: .toolchains, paths: [".local/share/uv/tools"],
            summary: "Command-line tools installed with `uv tool install`, each in its own environment.",
            cleaning: .informational,
            whySafe: "They're tools you installed, so BranchSpace only shows their size. Use `uv tool uninstall <name>`.", restore: "—"),
        DevDataTarget(
            id: "android-sdk", name: "Android SDK", category: .toolchains, paths: ["Library/Android/sdk"], environmentOverride: "ANDROID_HOME",
            summary: "Android platforms, build tools, emulator system images and NDKs.",
            cleaning: .informational,
            whySafe: "Builds need the parts they target, so BranchSpace only shows its size. Remove old system images and NDKs in Android Studio → SDK Manager.", restore: "—",
            inUseProcesses: ["studio", "emulator", "adb"]),
        DevDataTarget(
            id: "android-avd", name: "Android emulators", category: .toolchains, paths: [".android/avd"],
            summary: "The disks of the Android emulators you created.",
            cleaning: .informational,
            whySafe: "Each emulator's disk holds the apps and data installed on it, so BranchSpace only shows the size. Delete unused ones in Android Studio → Device Manager.", restore: "—",
            inUseProcesses: ["emulator", "qemu-system-aarch64"]),

        // MARK: More AI models
        DevDataTarget(
            id: "u2net", name: "rembg models", category: .mlModels, paths: [".u2net"],
            summary: "Background-removal models rembg downloaded.",
            cleaning: .trash(DevDataTrashRule(allowsEverything: true)),
            whySafe: "rembg downloads a model again the next time it's used.", restore: redownload),
        DevDataTarget(
            id: "bark", name: "Bark voice models", category: .mlModels, paths: [".cache/bark"],
            summary: "Text-to-speech models Bark downloaded.",
            cleaning: .trash(DevDataTrashRule(allowsEverything: true)),
            whySafe: "Bark downloads its models again the next time it runs.", restore: redownload),
        DevDataTarget(
            id: "unsloth", name: "Unsloth", category: .mlModels, paths: [".unsloth"],
            summary: "Unsloth's models, fine-tuning runs and settings.",
            cleaning: .informational,
            whySafe: "It can hold models you trained, so BranchSpace only shows its size.", restore: "—"),

        // MARK: More AI agent data
        DevDataTarget(
            id: "codex-generated-images", name: "Codex generated images", category: .agentData, paths: [".codex/generated_images"],
            summary: "Images Codex generated in past sessions.",
            cleaning: .informational,
            whySafe: "They're things you made, so BranchSpace only shows their size. Keep the ones you want, then delete the folder in Finder.", restore: "—"),
        DevDataTarget(
            id: "superpowers-worktrees", name: "Superpowers worktrees", category: .agentData, paths: [".config/superpowers/worktrees"],
            summary: "Git worktrees Superpowers created for Claude Code branches, with their dependencies.",
            cleaning: .informational,
            whySafe: "Worktrees can hold work that isn't committed, so they're cleaned from Worktrees after a Git check, never from here. Add this folder in Worktrees to see each one.", restore: "—"),
        DevDataTarget(
            id: "opencode", name: "opencode", category: .agentData, paths: [".local/share/opencode"],
            summary: "opencode's sessions, snapshots and logs.",
            cleaning: .informational,
            whySafe: "It holds your session history, so BranchSpace only shows its size.", restore: "—"),

        // MARK: Browser & app caches
        DevDataTarget(
            id: "chrome-cache", name: "Chrome cache", category: .appCaches, paths: ["Library/Caches/Google/Chrome"],
            summary: "Web pages, images and scripts Chrome cached. Not your history, passwords or tabs.",
            cleaning: .trash(DevDataTrashRule(allowsEverything: true)),
            whySafe: "It's a cache: Chrome downloads what a page needs again. Quit Chrome first.", restore: "Chrome rebuilds it as you browse.",
            inUseProcesses: ["Google Chrome"]),
        DevDataTarget(
            id: "claude-desktop-cache", name: "Claude desktop app caches", category: .appCaches,
            paths: ["Library/Application Support/Claude/Cache", "Library/Application Support/Claude/Code Cache", "Library/Application Support/Claude/GPUCache"],
            summary: "Web content and compiled code the Claude desktop app caches.",
            cleaning: .trash(DevDataTrashRule(allowsEverything: true)),
            whySafe: "Caches the app rebuilds; your chats live online. Quit Claude first.", restore: "The app recreates them on launch.",
            inUseProcesses: ["Claude"]),
        DevDataTarget(
            id: "slack-cache", name: "Slack caches", category: .appCaches,
            paths: ["Library/Application Support/Slack/Cache", "Library/Application Support/Slack/Code Cache", "Library/Application Support/Slack/Service Worker/CacheStorage"],
            summary: "Images, files and code Slack cached.",
            cleaning: .trash(DevDataTrashRule(allowsEverything: true)),
            whySafe: "Caches Slack downloads again; messages live in Slack. Quit Slack first.", restore: "Slack recreates them on launch.",
            inUseProcesses: ["Slack"]),
    ]

    public static func target(id: String) -> DevDataTarget? { targets.first { $0.id == id } }
}
