import Foundation

/// What BranchSpace knows about a worktree's uncommitted changes.
public enum GitWorkingState: Codable, Equatable, Sendable {
    case clean
    case dirty
    /// Git could not answer, or the worktree was not inspected; treat it as unverified, never as clean.
    case unknown(reason: String)

    public var hasUncommittedChanges: Bool {
        if case .dirty = self { return true }
        return false
    }
}

public enum GeneratedItemKind: String, Codable, CaseIterable, Sendable {
    case dependencies
    case buildOutput
    case cache
}

/// Why a generated item cannot become a cleanup candidate.
public struct GeneratedItemExclusion: Codable, Equatable, Sendable {
    public enum Code: String, Codable, Sendable {
        case trackedByGit
        case notIgnoredByGit
        case nestedRepository
        case notADirectory
        case symbolicLink
        case outsideProject
        case protectedName
        /// Git couldn't answer (unavailable, timed out or failed), so nothing about the item could be verified.
        case unverified
    }

    public let code: Code
    public let message: String

    public init(code: Code, message: String) {
        self.code = code
        self.message = message
    }
}

/// A top-level generated entry found in a project, with the reason it is excluded from cleanup, if any.
public struct GeneratedItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String { relativePath }
    public let relativePath: String
    public let kind: GeneratedItemKind
    public let bytes: UInt64
    public let isDirectory: Bool
    public let exclusion: GeneratedItemExclusion?

    public init(relativePath: String, kind: GeneratedItemKind, bytes: UInt64, isDirectory: Bool, exclusion: GeneratedItemExclusion?) {
        self.relativePath = relativePath
        self.kind = kind
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.exclusion = exclusion
    }

    public var isEligible: Bool { exclusion == nil }
}

/// What happened to one cleanup candidate when a plan was executed.
public struct CandidateResult: Codable, Equatable, Sendable {
    public enum Outcome: Codable, Equatable, Sendable {
        case trashed(trashPath: String, device: Int64?, inode: UInt64?)
        case removed
        case skipped(reason: String)
        case failed(message: String)
    }

    public let path: String
    public let outcome: Outcome

    public init(path: String, outcome: Outcome) {
        self.path = path
        self.outcome = outcome
    }
}
