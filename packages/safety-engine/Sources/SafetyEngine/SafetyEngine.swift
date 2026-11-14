import CryptoKit
import Foundation
import BranchSpaceModels
import StorageEngine

public enum SafetyEngineError: Error, LocalizedError, Sendable, Equatable {
    case pathOutsideProject(URL)
    case confirmationRequired
    case proAuthorizationRequired
    case stalePlan
    case protectedPath(URL, String)
    case noWakeCommand(PackageManager)
    /// The review is older than `CleanupPlan.maximumAge`; it must be prepared again.
    case planExpired
    /// Something is running in the project, so nothing was changed.
    case projectInUse([ProcessUsage])
    /// BranchSpace couldn't confirm the project is idle, so nothing was changed. Holds the reason.
    case usageUnknown(String)
    /// The plan has no candidates.
    case nothingToClean
    /// The planned receipt couldn't be written, so execution stopped before any file changed. Holds the reason.
    case receiptNotStarted(String)
    /// A result couldn't be written to the receipt, so execution stopped. Holds the reason and the result that
    /// wasn't recorded — which may describe a folder that was already moved to the Trash or removed.
    case receiptNotRecorded(reason: String, unrecorded: CandidateResult?)

    public var errorDescription: String? {
        switch self {
        case .pathOutsideProject(let url): return "The path is outside the selected project: \(url.path)"
        case .confirmationRequired: return "An explicit confirmation is required before changing files."
        case .proAuthorizationRequired: return "Permanent hibernation requires a verified BranchSpace Pro entitlement."
        case .stalePlan: return "Files changed since review. Review it again."
        case .protectedPath(let url, let reason): return "Protected path \(url.path): \(reason)"
        case .noWakeCommand(let manager): return "No lockfile-compatible wake command is available for \(manager.rawValue)."
        case .planExpired: return "This review is more than 10 minutes old. Review it again."
        case .projectInUse(let processes):
            let names = processes.map { "\($0.name) (pid \($0.pid))" }.joined(separator: ", ")
            return "In use by \(names)."
        case .usageUnknown(let reason): return reason
        case .nothingToClean: return "There's nothing to clean in this project."
        case .receiptNotStarted: return "Couldn't record a receipt, so nothing was changed."
        case .receiptNotRecorded(let reason, let unrecorded):
            let reason = Self.trimmed(reason)
            if let unrecorded {
                let folder = URL(fileURLWithPath: unrecorded.path).lastPathComponent
                switch unrecorded.outcome {
                case .trashed(let trashPath, _, _):
                    return "BranchSpace moved \(folder) to the Trash (\(trashPath)) but couldn't record it: \(reason). It stopped before changing anything else."
                case .removed:
                    return "BranchSpace permanently removed \(folder) but couldn't record it: \(reason). It stopped before changing anything else."
                case .skipped, .failed:
                    break
                }
            }
            return "Couldn't record the cleanup receipt (\(reason)), so BranchSpace stopped before changing anything else."
        }
    }

    private static func trimmed(_ reason: String) -> String {
        var reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        while reason.last == "." { reason.removeLast() }
        return reason.isEmpty ? "unknown error" : reason
    }
}

public struct CleanupCandidate: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let path: URL
    public let reason: String
    public let estimatedBytes: UInt64

    public init(path: URL, reason: String, estimatedBytes: UInt64) {
        self.id = path.standardizedFileURL.path
        self.path = path.standardizedFileURL
        self.reason = reason
        self.estimatedBytes = estimatedBytes
    }
}

public struct ProtectedPathReason: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let path: URL
    public let reason: String

    public init(path: URL, reason: String) {
        self.id = path.standardizedFileURL.path
        self.path = path.standardizedFileURL
        self.reason = reason
    }
}

public struct CleanupPlan: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let projectID: String
    public let mode: CleanupMode
    public let candidates: [CleanupCandidate]
    public let protectedReasons: [ProtectedPathReason]
    public let fingerprint: String
    /// When the plan was made. Execution refuses a plan older than `maximumAge`.
    public let createdAt: Date

    /// How long a reviewed plan stays executable: 10 minutes.
    public static let maximumAge: TimeInterval = 600

    public init(
        projectID: String,
        mode: CleanupMode,
        candidates: [CleanupCandidate],
        protectedReasons: [ProtectedPathReason],
        fingerprint: String,
        createdAt: Date = Date()
    ) {
        self.id = "\(projectID):\(fingerprint)"
        self.projectID = projectID
        self.mode = mode
        self.candidates = candidates
        self.protectedReasons = protectedReasons
        self.fingerprint = fingerprint
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, projectID, mode, candidates, protectedReasons, fingerprint, createdAt
    }

    /// Decodes plans saved before `createdAt` existed as made at `.distantPast`, so they are already expired.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        projectID = try container.decode(String.self, forKey: .projectID)
        mode = try container.decode(CleanupMode.self, forKey: .mode)
        candidates = try container.decode([CleanupCandidate].self, forKey: .candidates)
        protectedReasons = try container.decode([ProtectedPathReason].self, forKey: .protectedReasons)
        fingerprint = try container.decode(String.self, forKey: .fingerprint)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
    }

    public var estimatedBytes: UInt64 {
        candidates.reduce(0) { $0 + $1.estimatedBytes }
    }
}

public struct SafetyPolicy: Sendable {
    public let projectRoot: URL
    public let customGeneratedNames: Set<String>
    private let boundary: ProjectBoundary

    public init(projectRoot: URL, customGeneratedNames: Set<String> = []) {
        self.boundary = ProjectBoundary(projectRoot: projectRoot)
        self.projectRoot = boundary.root
        self.customGeneratedNames = Set(customGeneratedNames.map { $0.lowercased() })
    }

    /// Builds a cleanup plan without running Git.
    ///
    /// A discovered path becomes a candidate only when it still passes the local checks (a real top-level
    /// directory inside the project, not protected, matching a generated-data rule) and the project's
    /// `generatedItems` — produced by `GeneratedDataClassifier` — lists it as eligible. Every other discovered
    /// path, and every excluded generated item, is reported in `protectedReasons` with the reason it is left out.
    public func makePlan(
        project: ProjectRecord,
        discoveredPaths: [URL],
        mode: CleanupMode
    ) throws -> CleanupPlan {
        var itemsByName: [String: GeneratedItem] = [:]
        for item in project.generatedItems where itemsByName[item.relativePath] == nil {
            itemsByName[item.relativePath] = item
        }

        var candidates: [CleanupCandidate] = []
        var protectedReasons: [ProtectedPathReason] = []
        var reportedPaths = Set<String>()
        func report(_ path: URL, _ reason: String) {
            let reason = ProtectedPathReason(path: path, reason: reason)
            if reportedPaths.insert(reason.id).inserted { protectedReasons.append(reason) }
        }

        for path in discoveredPaths {
            switch evaluate(path, itemsByName: itemsByName) {
            case .candidate(let url):
                guard !candidates.contains(where: { $0.path == url }) else { continue }
                candidates.append(CleanupCandidate(
                    path: url,
                    reason: "Rebuildable generated data identified by BranchSpace's safe rule set.",
                    estimatedBytes: allocatedSize(of: url)
                ))
            case .protected(let url, let reason):
                report(url, reason)
            }
        }
        for item in project.generatedItems {
            guard let exclusion = item.exclusion else { continue }
            report(boundary.root.appendingPathComponent(item.relativePath), exclusion.message)
        }

        let fingerprint = Fingerprint.make(for: project, paths: candidates.map(\.path), mode: mode)
        return CleanupPlan(
            projectID: project.id,
            mode: mode,
            candidates: candidates,
            protectedReasons: protectedReasons,
            fingerprint: fingerprint,
            createdAt: Date()
        )
    }

    /// True when every candidate still has the identity, type and modification date it had at review, and the
    /// plan's mode is unchanged.
    public func isCurrent(_ plan: CleanupPlan, project: ProjectRecord) -> Bool {
        Fingerprint.make(for: project, paths: plan.candidates.map(\.path), mode: plan.mode) == plan.fingerprint
    }

    /// Why `url` may no longer be touched at execution time — it left the project boundary or is protected —
    /// or nil. The entry itself is judged where it sits, with only its parent resolved.
    func executionExclusionReason(for url: URL) -> String? {
        let located = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(url.lastPathComponent)
        guard boundary.isGeneratedEntryLocation(located) else { return ProjectBoundary.outsideReason }
        if boundary.isProtected(located) { return boundary.protectionReason(for: located) }
        return nil
    }

    private enum Evaluation {
        case candidate(URL)
        case protected(URL, String)
    }

    private func evaluate(_ path: URL, itemsByName: [String: GeneratedItem]) -> Evaluation {
        let standardPath = path.standardizedFileURL
        let resolvedPath = path.resolvingSymlinksInPath().standardizedFileURL
        if !boundary.contains(resolvedPath) {
            return .protected(standardPath, ProjectBoundary.outsideReason)
        }
        if standardPath != resolvedPath {
            return .protected(boundary.topLevelEntry(containing: standardPath), "Symlink boundaries are never crossed during cleanup.")
        }
        if boundary.isProtected(resolvedPath) {
            return .protected(boundary.topLevelEntry(containing: resolvedPath), boundary.protectionReason(for: resolvedPath))
        }
        let name = resolvedPath.lastPathComponent
        guard boundary.isGeneratedEntryLocation(resolvedPath),
              GeneratedDataRules.rule(
                  forEntryName: name,
                  siblingNames: GeneratedDataClassifier.siblingNames(of: resolvedPath),
                  customNames: customGeneratedNames
              ) != nil
        else {
            return .protected(boundary.topLevelEntry(containing: resolvedPath), "Source code and project configuration are never modified.")
        }
        switch EntryType(of: resolvedPath) {
        case .directory:
            break
        case .symbolicLink:
            return .protected(resolvedPath, "Symbolic links are never followed during cleanup.")
        case .other:
            return .protected(resolvedPath, "Is a file, not a folder — only generated folders are cleaned.")
        case .missing:
            return .protected(resolvedPath, "This folder no longer exists.")
        }
        guard let relativePath = boundary.relativePath(of: resolvedPath), let item = itemsByName[relativePath] else {
            return .protected(resolvedPath, "BranchSpace hasn't verified this folder yet. Scan again to include it.")
        }
        if let exclusion = item.exclusion {
            return .protected(resolvedPath, exclusion.message)
        }
        return .candidate(resolvedPath)
    }

    /// What moving `url` to the Trash would free once the Trash is emptied (clone-aware), so the review never
    /// promises more than the disk will get back.
    private func allocatedSize(of url: URL) -> UInt64 {
        (try? StorageMeasurer().freeableBytes(root: url)) ?? 0
    }
}

/// A digest of what the reviewed candidates were: for each one its path, type, file identity and modification date,
/// all read without following links, plus the plan's mode. A value that can't be read contributes `unreadable`.
private enum Fingerprint {
    static func make(for project: ProjectRecord, paths: [URL], mode: CleanupMode) -> String {
        let header = [project.id, project.path.standardizedFileURL.path, mode.rawValue]
        let entries = paths.sorted { $0.path < $1.path }.flatMap { path -> [String] in
            [path.standardizedFileURL.path] + attributes(of: path)
        }
        let digest = SHA256.hash(data: Data((header + entries).joined(separator: "|").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// isDirectory, isSymbolicLink, file identity (device:inode) and modification date, all from `lstat`.
    private static func attributes(of url: URL) -> [String] {
        var status = stat()
        guard lstat(url.path, &status) == 0 else { return ["unreadable"] }
        let type = status.st_mode & S_IFMT
        return [
            String(type == S_IFDIR),
            String(type == S_IFLNK),
            "\(status.st_dev):\(status.st_ino)",
            "\(status.st_mtimespec.tv_sec).\(status.st_mtimespec.tv_nsec)"
        ]
    }
}

public struct WakePlan: Codable, Equatable, Sendable {
    public let executable: String
    public let arguments: [String]
    public let workingDirectory: URL
    public let scriptsEnabled: Bool

    public init(executable: String, arguments: [String], workingDirectory: URL, scriptsEnabled: Bool) {
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.scriptsEnabled = scriptsEnabled
    }

    public var displayCommand: String {
        ([executable] + arguments).map { argument in
            argument.contains(" ") ? "\"\(argument)\"" : argument
        }.joined(separator: " ")
    }
}

public struct WakeCommandBuilder: Sendable {
    public init() {}

    public func make(for packageManager: PackageManager, workingDirectory: URL, scriptsEnabled: Bool = false) throws -> WakePlan {
        let arguments: [String]
        switch packageManager {
        case .npm: arguments = ["ci"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        // `--ignore-pnpmfile`: a project's .pnpmfile.cjs is code pnpm would otherwise load.
        case .pnpm: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts", "--ignore-pnpmfile"])
        case .yarn: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        case .bun: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        case .unknown: throw SafetyEngineError.noWakeCommand(packageManager)
        }
        let executable = packageManager == .npm ? "npm" : packageManager.rawValue
        return WakePlan(executable: executable, arguments: arguments, workingDirectory: workingDirectory, scriptsEnabled: scriptsEnabled)
    }

    /// Package-manager settings in `directory` or a folder above it (up to, not including, `stopAt`) that make an
    /// install run a program the project names, which `--ignore-scripts` doesn't stop. One line per setting, such as
    /// ".yarnrc.yml sets yarnPath". Empty when there are none.
    public static func projectCodeHooks(in directory: URL,
                                        stopAt: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        let stop = stopAt.standardizedFileURL.path
        var folder = directory.standardizedFileURL
        var hooks: [String] = []
        while folder.path != stop, folder.path != "/" {
            for (file, keys) in Self.codeSettings {
                guard let text = try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8) else { continue }
                let shown = folder.path == directory.standardizedFileURL.path ? file : folder.appendingPathComponent(file).path
                for key in Self.settingKeys(in: text, file: file) where keys.contains(key) {
                    hooks.append("\(shown) sets \(key)")
                }
            }
            folder = folder.deletingLastPathComponent()
        }
        return hooks
    }

    /// Config files npm, pnpm and yarn read from the project, and the keys in each that name a program to run.
    static let codeSettings: [(file: String, keys: Set<String>)] = [
        (".npmrc", ["git", "node-gyp", "script-shell", "shell", "onload-script", "globalconfig", "userconfig"]),
        (".yarnrc", ["yarn-path"]),
        (".yarnrc.yml", ["yarnPath", "plugins"]),
    ]

    /// Top-level keys of an .npmrc (`key=value`), .yarnrc (`key value`) or .yarnrc.yml (`key:`). npm keys are
    /// case-insensitive; yarn's YAML keys are not.
    static func settingKeys(in text: String, file: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix(";") else { return nil }
            switch file {
            case ".yarnrc.yml":
                guard line.first?.isWhitespace == false, let colon = trimmed.firstIndex(of: ":") else { return nil }
                return trimmed[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            case ".yarnrc":
                let key = trimmed.prefix { !$0.isWhitespace && $0 != "=" }
                return key.trimmingCharacters(in: CharacterSet(charactersIn: "\"'")).lowercased()
            default:
                guard let equals = trimmed.firstIndex(of: "=") else { return nil }
                return trimmed[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            }
        }
    }
}

public struct SignedLicense: Codable, Equatable, Sendable {
    public let edition: String
    public let customerID: String
    public let expiresAt: Date?
    public let signature: Data

    public init(edition: String, customerID: String, expiresAt: Date?, signature: Data) {
        self.edition = edition
        self.customerID = customerID
        self.expiresAt = expiresAt
        self.signature = signature
    }

    public var isLifetime: Bool { expiresAt == nil }
}

public struct LicenseVerifier: Sendable {
    private let publicKey: Curve25519.Signing.PublicKey

    public init(publicKeyData: Data) throws {
        self.publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
    }

    public func verify(_ license: SignedLicense) -> Bool {
        guard license.edition == "pro", license.expiresAt.map({ $0 > Date() }) ?? true else { return false }
        let expiry = license.expiresAt.map { String(format: "%.0f", $0.timeIntervalSince1970) } ?? "0"
        let payload = Data("\(license.edition)|\(license.customerID)|\(expiry)".utf8)
        return publicKey.isValidSignature(license.signature, for: payload)
    }
}
