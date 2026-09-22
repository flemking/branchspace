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

    public var errorDescription: String? {
        switch self {
        case .pathOutsideProject(let url): return "The path is outside the selected project: \(url.path)"
        case .confirmationRequired: return "An explicit confirmation is required before changing files."
        case .proAuthorizationRequired: return "Permanent hibernation requires a verified BranchSpace Pro entitlement."
        case .stalePlan: return "The cleanup plan is stale because the project changed after review."
        case .protectedPath(let url, let reason): return "Protected path \(url.path): \(reason)"
        case .noWakeCommand(let manager): return "No lockfile-compatible wake command is available for \(manager.rawValue)."
        }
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

    public init(
        projectID: String,
        mode: CleanupMode,
        candidates: [CleanupCandidate],
        protectedReasons: [ProtectedPathReason],
        fingerprint: String
    ) {
        self.id = "\(projectID):\(fingerprint)"
        self.projectID = projectID
        self.mode = mode
        self.candidates = candidates
        self.protectedReasons = protectedReasons
        self.fingerprint = fingerprint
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

        let fingerprint = Fingerprint.make(for: project, paths: candidates.map(\.path))
        return CleanupPlan(
            projectID: project.id,
            mode: mode,
            candidates: candidates,
            protectedReasons: protectedReasons,
            fingerprint: fingerprint
        )
    }

    public func isCurrent(_ plan: CleanupPlan, project: ProjectRecord) -> Bool {
        Fingerprint.make(for: project, paths: plan.candidates.map(\.path)) == plan.fingerprint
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
        guard boundary.isTopLevelEntry(resolvedPath),
              GeneratedDataRules.rule(forEntryName: name, customNames: customGeneratedNames) != nil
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
        guard let item = itemsByName[name] else {
            return .protected(resolvedPath, "BranchSpace hasn't verified this folder yet. Scan again to include it.")
        }
        if let exclusion = item.exclusion {
            return .protected(resolvedPath, exclusion.message)
        }
        return .candidate(resolvedPath)
    }

    private func allocatedSize(of url: URL) -> UInt64 {
        (try? StorageMeasurer().measure(root: url).uniqueAllocatedBytes) ?? 0
    }
}

private enum Fingerprint {
    static func make(for project: ProjectRecord, paths: [URL]) -> String {
        let signature = ([project.id, project.path.standardizedFileURL.path] + paths.sorted { $0.path < $1.path }.flatMap { path in
            let values = try? path.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return [path.standardizedFileURL.path, String(values?.fileSize ?? 0), String(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)]
        }).joined(separator: "|")
        let digest = SHA256.hash(data: Data(signature.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public struct CleanupExecutor: Sendable {
    public init() {}

    public func execute(
        plan: CleanupPlan,
        project: ProjectRecord,
        policy: SafetyPolicy,
        confirmation: Bool,
        allowPermanentRemoval: Bool = false,
        fileManager: FileManager = .default
    ) throws -> CleanupReceipt {
        guard confirmation else { throw SafetyEngineError.confirmationRequired }
        guard plan.mode == .trash || allowPermanentRemoval else { throw SafetyEngineError.proAuthorizationRequired }
        guard policy.isCurrent(plan, project: project) else { throw SafetyEngineError.stalePlan }

        var completedPaths: [String] = []
        var status: CleanupStatus = .completed
        for candidate in plan.candidates {
            guard fileManager.fileExists(atPath: candidate.path.path) else {
                status = .partial
                continue
            }
            do {
                if plan.mode == .trash {
                    try fileManager.trashItem(at: candidate.path, resultingItemURL: nil)
                } else {
                    try fileManager.removeItem(at: candidate.path)
                }
                completedPaths.append(candidate.path.path)
            } catch {
                status = completedPaths.isEmpty ? .failed : .partial
            }
        }

        return CleanupReceipt(
            id: UUID().uuidString,
            projectID: project.id,
            mode: plan.mode,
            createdAt: Date(),
            paths: completedPaths,
            estimatedBytes: plan.candidates.filter { completedPaths.contains($0.path.path) }.reduce(0) { $0 + $1.estimatedBytes },
            status: status,
            wakeCommand: try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path).displayCommand
        )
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
        case .pnpm: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        case .yarn: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        case .bun: arguments = ["install", "--frozen-lockfile"] + (scriptsEnabled ? [] : ["--ignore-scripts"])
        case .unknown: throw SafetyEngineError.noWakeCommand(packageManager)
        }
        let executable = packageManager == .npm ? "npm" : packageManager.rawValue
        return WakePlan(executable: executable, arguments: arguments, workingDirectory: workingDirectory, scriptsEnabled: scriptsEnabled)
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
