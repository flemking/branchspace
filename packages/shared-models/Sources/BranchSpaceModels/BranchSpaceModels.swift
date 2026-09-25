import Foundation

public enum PackageManager: String, Codable, CaseIterable, Sendable {
    case npm
    case pnpm
    case yarn
    case bun
    case unknown

    public static func infer<S: Sequence>(from filenames: S) -> PackageManager where S.Element == String {
        let names = Set(filenames.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() })
        if names.contains("pnpm-lock.yaml") { return .pnpm }
        if names.contains("yarn.lock") { return .yarn }
        if names.contains("bun.lockb") || names.contains("bun.lock") { return .bun }
        if names.contains("package-lock.json") || names.contains("npm-shrinkwrap.json") { return .npm }
        if names.contains("package.json") { return .npm }
        return .unknown
    }
}

public enum ProjectState: String, Codable, CaseIterable, Sendable {
    case active
    case recent
    case dormant
    case protected
    case locked
    case hibernated
}

public enum CleanupMode: String, Codable, CaseIterable, Sendable {
    case trash
    case hibernate
    /// A developer tool's own clean command (`uv cache prune`): permanent, the data downloads again when needed.
    case toolCommand
}

public enum CleanupStatus: String, Codable, Sendable {
    case planned
    case completed
    case partial
    case failed
    case canceled
    /// Every trashed item of the receipt was put back where it was.
    case reverted
    /// The receipt's items were deleted from the Trash, so their space is back and Put Back no longer applies.
    case emptied

    /// The status as the app shows it.
    public var displayName: String {
        switch self {
        case .planned: return "Planned"
        case .completed: return "Completed"
        case .partial: return "Partial"
        case .failed: return "Failed"
        case .canceled: return "Canceled"
        case .reverted: return "Put back"
        case .emptied: return "Emptied from the Trash"
        }
    }
}

public enum StorageUncertainty: String, Codable, CaseIterable, Sendable {
    case sharedPackageStore
    case apfsSharing
    case allocatedSizeUnavailable
}

public struct StorageEstimate: Codable, Equatable, Sendable {
    public let logicalBytes: UInt64
    public let allocatedBytes: UInt64
    public let reclaimableBytes: UInt64
    public let sharedBytes: UInt64
    public let uncertainty: [StorageUncertainty]
    public let mode: CleanupMode

    public init(
        logicalBytes: UInt64,
        allocatedBytes: UInt64,
        reclaimableBytes: UInt64,
        sharedBytes: UInt64,
        uncertainty: [StorageUncertainty] = [],
        mode: CleanupMode = .trash
    ) {
        self.logicalBytes = logicalBytes
        self.allocatedBytes = allocatedBytes
        self.reclaimableBytes = reclaimableBytes
        self.sharedBytes = sharedBytes
        self.uncertainty = uncertainty
        self.mode = mode
    }

    public var recoveryDescription: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let reclaimable = formatter.string(fromByteCount: Int64(reclaimableBytes))
        let action = mode == .trash
            ? "Move \(reclaimable) to Trash; space is reclaimed after Trash is emptied."
            : "Permanently remove \(reclaimable) of approved generated data."
        if uncertainty.contains(.sharedPackageStore) {
            return "\(action) Some bytes are shared with a package store and may remain in use."
        }
        if uncertainty.contains(.apfsSharing) {
            return "\(action) APFS sharing makes the physical recovery estimate conservative."
        }
        return action
    }
}

public struct ProjectRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let repositoryName: String
    public let branchName: String
    public let path: URL
    public let packageManager: PackageManager
    public let lastSourceActivity: Date
    public let state: ProjectState
    public let totalBytes: UInt64
    public let reclaimableBytes: UInt64
    public let generatedPaths: [URL]
    public let isGitWorktree: Bool
    public let logicalBytes: UInt64
    public let allocatedBytes: UInt64
    public let sharedBytes: UInt64
    public let storageUncertainty: [StorageUncertainty]
    public let gitState: GitWorkingState
    public let generatedItems: [GeneratedItem]

    /// The Git state of a record that was constructed or saved without one.
    public static let notInspectedGitState: GitWorkingState = .unknown(reason: "Not inspected")

    public init(
        id: String,
        repositoryName: String,
        branchName: String,
        path: URL,
        packageManager: PackageManager,
        lastSourceActivity: Date,
        state: ProjectState,
        totalBytes: UInt64,
        reclaimableBytes: UInt64,
        generatedPaths: [URL] = [],
        isGitWorktree: Bool = false,
        logicalBytes: UInt64 = 0,
        allocatedBytes: UInt64 = 0,
        sharedBytes: UInt64 = 0,
        storageUncertainty: [StorageUncertainty] = [],
        gitState: GitWorkingState = ProjectRecord.notInspectedGitState,
        generatedItems: [GeneratedItem] = []
    ) {
        self.id = id
        self.repositoryName = repositoryName
        self.branchName = branchName
        self.path = path
        self.packageManager = packageManager
        self.lastSourceActivity = lastSourceActivity
        self.state = state
        self.totalBytes = totalBytes
        self.reclaimableBytes = reclaimableBytes
        self.generatedPaths = generatedPaths
        self.isGitWorktree = isGitWorktree
        self.logicalBytes = logicalBytes
        self.allocatedBytes = allocatedBytes
        self.sharedBytes = sharedBytes
        self.storageUncertainty = storageUncertainty
        self.gitState = gitState
        self.generatedItems = generatedItems
    }

    private enum CodingKeys: String, CodingKey {
        case id, repositoryName, branchName, path, packageManager, lastSourceActivity, state
        case totalBytes, reclaimableBytes, generatedPaths, isGitWorktree
        case logicalBytes, allocatedBytes, sharedBytes, storageUncertainty
        case gitState, generatedItems
    }

    /// Decodes records saved before `gitState` and `generatedItems` existed, using the same defaults as `init`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        repositoryName = try container.decode(String.self, forKey: .repositoryName)
        branchName = try container.decode(String.self, forKey: .branchName)
        path = try container.decode(URL.self, forKey: .path)
        packageManager = try container.decode(PackageManager.self, forKey: .packageManager)
        lastSourceActivity = try container.decode(Date.self, forKey: .lastSourceActivity)
        state = try container.decode(ProjectState.self, forKey: .state)
        totalBytes = try container.decode(UInt64.self, forKey: .totalBytes)
        reclaimableBytes = try container.decode(UInt64.self, forKey: .reclaimableBytes)
        generatedPaths = try container.decode([URL].self, forKey: .generatedPaths)
        isGitWorktree = try container.decode(Bool.self, forKey: .isGitWorktree)
        logicalBytes = try container.decode(UInt64.self, forKey: .logicalBytes)
        allocatedBytes = try container.decode(UInt64.self, forKey: .allocatedBytes)
        sharedBytes = try container.decode(UInt64.self, forKey: .sharedBytes)
        storageUncertainty = try container.decode([StorageUncertainty].self, forKey: .storageUncertainty)
        gitState = try container.decodeIfPresent(GitWorkingState.self, forKey: .gitState) ?? Self.notInspectedGitState
        generatedItems = try container.decodeIfPresent([GeneratedItem].self, forKey: .generatedItems) ?? []
    }

    public var storageEstimate: StorageEstimate {
        StorageEstimate(
            logicalBytes: logicalBytes == 0 ? totalBytes : logicalBytes,
            allocatedBytes: allocatedBytes == 0 ? totalBytes : allocatedBytes,
            reclaimableBytes: reclaimableBytes,
            sharedBytes: sharedBytes,
            uncertainty: storageUncertainty,
            mode: .trash
        )
    }
}

public struct RepositoryRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let repositoryName: String
    public let root: URL
    public let worktrees: [WorktreeRecord]

    public init(id: String, repositoryName: String, root: URL, worktrees: [WorktreeRecord]) {
        self.id = id
        self.repositoryName = repositoryName
        self.root = root
        self.worktrees = worktrees
    }
}

public struct WorktreeRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let path: URL
    public let branchName: String
    public let isMainWorktree: Bool
    public let gitState: GitWorkingState

    public var isDirty: Bool { gitState.hasUncommittedChanges }

    public init(id: String, path: URL, branchName: String, isMainWorktree: Bool, gitState: GitWorkingState) {
        self.id = id
        self.path = path
        self.branchName = branchName
        self.isMainWorktree = isMainWorktree
        self.gitState = gitState
    }

    private enum CodingKeys: String, CodingKey {
        case id, path, branchName, isMainWorktree, gitState
        /// Written by versions before `gitState` existed; read only.
        case isDirty
    }

    /// Decodes records saved before `gitState` existed, mapping their `isDirty` flag to `.dirty` or `.clean`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        path = try container.decode(URL.self, forKey: .path)
        branchName = try container.decode(String.self, forKey: .branchName)
        isMainWorktree = try container.decode(Bool.self, forKey: .isMainWorktree)
        if let gitState = try container.decodeIfPresent(GitWorkingState.self, forKey: .gitState) {
            self.gitState = gitState
        } else {
            gitState = try container.decode(Bool.self, forKey: .isDirty) ? .dirty : .clean
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(path, forKey: .path)
        try container.encode(branchName, forKey: .branchName)
        try container.encode(isMainWorktree, forKey: .isMainWorktree)
        try container.encode(gitState, forKey: .gitState)
    }
}

public struct CleanupReceipt: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let projectID: String
    public let mode: CleanupMode
    public let createdAt: Date
    public let paths: [String]
    public let estimatedBytes: UInt64
    public let status: CleanupStatus
    public let wakeCommand: String?
    public let repositoryName: String?
    public let branchName: String?
    public let results: [CandidateResult]
    /// For a tool-command cleanup, the exact command that ran.
    public let command: String?

    public init(
        id: String,
        projectID: String,
        mode: CleanupMode,
        createdAt: Date,
        paths: [String],
        estimatedBytes: UInt64,
        status: CleanupStatus,
        wakeCommand: String?,
        repositoryName: String? = nil,
        branchName: String? = nil,
        results: [CandidateResult] = [],
        command: String? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.mode = mode
        self.createdAt = createdAt
        self.paths = paths
        self.estimatedBytes = estimatedBytes
        self.status = status
        self.wakeCommand = wakeCommand
        self.repositoryName = repositoryName
        self.branchName = branchName
        self.results = results
        self.command = command
    }

    private enum CodingKeys: String, CodingKey {
        case id, projectID, mode, createdAt, paths, estimatedBytes, status, wakeCommand
        case repositoryName, branchName, results, command
    }

    /// Decodes receipts saved before names and per-candidate results existed.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        projectID = try container.decode(String.self, forKey: .projectID)
        mode = try container.decode(CleanupMode.self, forKey: .mode)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        paths = try container.decode([String].self, forKey: .paths)
        estimatedBytes = try container.decode(UInt64.self, forKey: .estimatedBytes)
        status = try container.decode(CleanupStatus.self, forKey: .status)
        wakeCommand = try container.decodeIfPresent(String.self, forKey: .wakeCommand)
        repositoryName = try container.decodeIfPresent(String.self, forKey: .repositoryName)
        branchName = try container.decodeIfPresent(String.self, forKey: .branchName)
        results = try container.decodeIfPresent([CandidateResult].self, forKey: .results) ?? []
        command = try container.decodeIfPresent(String.self, forKey: .command)
    }
}
