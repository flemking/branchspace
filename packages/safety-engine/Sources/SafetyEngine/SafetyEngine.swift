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

    public static let builtInGeneratedNames: Set<String> = [
        "node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo", ".cache", ".parcel-cache",
        ".vite", ".angular", "dist", "build", "out", "coverage", "storybook-static", "tmp"
    ]

    public init(projectRoot: URL, customGeneratedNames: Set<String> = []) {
        self.projectRoot = projectRoot.resolvingSymlinksInPath().standardizedFileURL
        self.customGeneratedNames = Set(customGeneratedNames.map { $0.lowercased() })
    }

    public func makePlan(
        project: ProjectRecord,
        discoveredPaths: [URL],
        mode: CleanupMode
    ) throws -> CleanupPlan {
        let candidates = discoveredPaths.compactMap { path -> CleanupCandidate? in
            let standardPath = path.standardizedFileURL
            let resolvedPath = path.resolvingSymlinksInPath().standardizedFileURL
            guard standardPath == resolvedPath else { return nil }
            guard isWithinProject(resolvedPath) else { return nil }
            if isProtected(resolvedPath) { return nil }
            guard isGenerated(resolvedPath) else { return nil }
            return CleanupCandidate(
                path: resolvedPath,
                reason: "Rebuildable generated data identified by BranchSpace's safe rule set.",
                estimatedBytes: allocatedSize(of: resolvedPath)
            )
        }

        let protectedReasons = discoveredPaths.compactMap { path -> ProtectedPathReason? in
            let standardPath = path.standardizedFileURL
            let resolvedPath = path.resolvingSymlinksInPath().standardizedFileURL
            if !isWithinProject(resolvedPath) {
                return ProtectedPathReason(path: standardPath, reason: "Outside the selected project boundary.")
            }
            if standardPath != resolvedPath {
                return ProtectedPathReason(path: protectionBoundary(for: standardPath), reason: "Symlink boundaries are never crossed during cleanup.")
            }
            if isProtected(resolvedPath) {
                return ProtectedPathReason(path: protectionBoundary(for: resolvedPath), reason: protectionReason(for: resolvedPath))
            }
            if !isGenerated(resolvedPath) {
                return ProtectedPathReason(path: protectionBoundary(for: resolvedPath), reason: "Source code and project configuration are never modified.")
            }
            return nil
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

    private func isWithinProject(_ url: URL) -> Bool {
        let rootComponents = projectRoot.pathComponents
        let pathComponents = url.pathComponents
        return pathComponents.count > rootComponents.count
            && Array(pathComponents.prefix(rootComponents.count)) == rootComponents
    }

    private func isGenerated(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return Self.builtInGeneratedNames.contains(name) || customGeneratedNames.contains(name)
    }

    private func isProtected(_ url: URL) -> Bool {
        let components = url.pathComponents.map { $0.lowercased() }
        let name = url.lastPathComponent.lowercased()
        if components.contains(".git") { return true }
        if name == ".env" || name.hasPrefix(".env.") { return true }
        if name.hasSuffix(".lock") || name == "package-lock.json" || name == "pnpm-lock.yaml" || name == "yarn.lock" || name.hasPrefix("bun.lock") { return true }
        if name == "project.yml" || name == "project.pbxproj" || name == "branchspace.json" { return true }
        return false
    }

    private func protectionReason(for url: URL) -> String {
        let components = url.pathComponents.map { $0.lowercased() }
        let name = url.lastPathComponent.lowercased()
        if components.contains(".git") { return "Git history and worktree metadata are never modified." }
        if name == ".env" || name.hasPrefix(".env.") { return "Environment files are never modified." }
        if name.hasSuffix(".lock") || name == "package-lock.json" || name == "pnpm-lock.yaml" || name == "yarn.lock" || name.hasPrefix("bun.lock") { return "Lockfiles are required to restore dependencies." }
        return "Source code and project configuration are never modified."
    }

    private func protectionBoundary(for url: URL) -> URL {
        let relative = url.pathComponents.dropFirst(projectRoot.pathComponents.count)
        guard let first = relative.first else { return projectRoot }
        return projectRoot.appendingPathComponent(first)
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
