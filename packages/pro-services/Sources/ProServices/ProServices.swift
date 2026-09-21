import Foundation
import BranchSpaceModels
import SafetyEngine

public enum BranchSpaceEdition: String, Codable, Sendable {
    case basic
    case pro
}

public enum ProFeature: String, CaseIterable, Codable, Sendable {
    case smartRecommendations
    case bulkHibernation
    case oneClickWake
    case automation
    case menuBarCompanion
    case agentDetection
}

public struct ProFeatureGate: Sendable {
    public let edition: BranchSpaceEdition

    public init(edition: BranchSpaceEdition) {
        self.edition = edition
    }

    public func isEnabled(_ feature: ProFeature) -> Bool {
        edition == .pro
    }
}

public enum ProLifecycleError: Error, LocalizedError, Sendable {
    case entitlementRequired

    public var errorDescription: String? {
        switch self {
        case .entitlementRequired: return "This lifecycle action requires a verified BranchSpace Pro entitlement."
        }
    }
}

public struct ProHibernationService: Sendable {
    private let gate: ProFeatureGate

    public init(gate: ProFeatureGate) {
        self.gate = gate
    }

    public func execute(
        plan: CleanupPlan,
        project: ProjectRecord,
        policy: SafetyPolicy,
        confirmation: Bool,
        fileManager: FileManager = .default
    ) throws -> CleanupReceipt {
        guard gate.isEnabled(.bulkHibernation), plan.mode == .hibernate else {
            throw ProLifecycleError.entitlementRequired
        }
        return try CleanupExecutor().execute(
            plan: plan,
            project: project,
            policy: policy,
            confirmation: confirmation,
            allowPermanentRemoval: true,
            fileManager: fileManager
        )
    }
}

public enum AgentProvider: String, Codable, CaseIterable, Sendable {
    case codex
    case cursor
    case claude
    case aider
    case windsurf
    case `continue`

    var markerName: String {
        switch self {
        case .codex: return ".codex"
        case .cursor: return ".cursor"
        case .claude: return ".claude"
        case .aider: return ".aider"
        case .windsurf: return ".windsurf"
        case .continue: return ".continue"
        }
    }
}

public enum DetectionConfidence: String, Codable, Sendable {
    case high
}

public struct AgentDetection: Codable, Equatable, Sendable {
    public let provider: AgentProvider
    public let marker: URL
    public let confidence: DetectionConfidence

    public init(provider: AgentProvider, marker: URL, confidence: DetectionConfidence) {
        self.provider = provider
        self.marker = marker
        self.confidence = confidence
    }
}

public struct AgentDetector: Sendable {
    public init() {}

    public func detect(in root: URL) -> [AgentDetection] {
        AgentProvider.allCases.compactMap { provider in
            let marker = root.appendingPathComponent(provider.markerName)
            guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
            return AgentDetection(provider: provider, marker: marker, confidence: .high)
        }
    }
}

public enum RecommendationKind: String, Codable, Sendable {
    case dormantWorktree
    case agentWorkspace
    case mergedBranch
    case unusedEnvironment
}

public struct Recommendation: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let projectID: String
    public let kind: RecommendationKind
    public let estimatedBytes: UInt64
    public let explanation: String
    public let confidence: DetectionConfidence

    public init(projectID: String, kind: RecommendationKind, estimatedBytes: UInt64, explanation: String, confidence: DetectionConfidence) {
        self.id = "\(projectID):\(kind.rawValue)"
        self.projectID = projectID
        self.kind = kind
        self.estimatedBytes = estimatedBytes
        self.explanation = explanation
        self.confidence = confidence
    }
}

public struct RecommendationContext: Sendable {
    public let lockedProjectIDs: Set<String>
    public let agentWorkspaceProjectIDs: Set<String>
    public let mergedBranchProjectIDs: Set<String>

    public init(
        lockedProjectIDs: Set<String> = [],
        agentWorkspaceProjectIDs: Set<String> = [],
        mergedBranchProjectIDs: Set<String> = []
    ) {
        self.lockedProjectIDs = lockedProjectIDs
        self.agentWorkspaceProjectIDs = agentWorkspaceProjectIDs
        self.mergedBranchProjectIDs = mergedBranchProjectIDs
    }
}

public struct RecommendationEngine: Sendable {
    public init() {}

    public func recommend(for projects: [ProjectRecord], now: Date = Date()) -> [Recommendation] {
        recommend(for: projects, context: RecommendationContext(), now: now)
    }

    public func recommend(
        for projects: [ProjectRecord],
        context: RecommendationContext,
        now: Date = Date()
    ) -> [Recommendation] {
        projects.compactMap { project in
            guard !context.lockedProjectIDs.contains(project.id) else { return nil }
            guard project.state == .dormant || project.reclaimableBytes > 0 else { return nil }
            let ageDays = max(1, Int(now.timeIntervalSince(project.lastSourceActivity) / (24 * 60 * 60)))
            let bytes = formatBytes(project.reclaimableBytes)
            let kind: RecommendationKind
            let explanation: String
            if context.agentWorkspaceProjectIDs.contains(project.id) {
                kind = .agentWorkspace
                explanation = "A known coding-agent workspace marker is present in \(project.branchName), which has had no source changes for \(ageDays) days and contains \(bytes) of rebuildable data."
            } else if context.mergedBranchProjectIDs.contains(project.id) {
                kind = .mergedBranch
                explanation = "The \(project.branchName) branch is merged and has had no source changes for \(ageDays) days; \(bytes) of rebuildable data can be reviewed."
            } else if project.isGitWorktree {
                kind = .dormantWorktree
                explanation = "Your \(project.branchName) worktree has had no source changes for \(ageDays) days and contains \(bytes) of rebuildable dependencies."
            } else {
                kind = .unusedEnvironment
                explanation = "This project has had no source changes for \(ageDays) days and contains \(bytes) of rebuildable data."
            }
            return Recommendation(projectID: project.id, kind: kind, estimatedBytes: project.reclaimableBytes, explanation: explanation, confidence: .high)
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1_000_000_000 { return String(format: "%.1f GB", value / 1_000_000_000) }
        if value >= 1_000_000 { return String(format: "%.1f MB", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1f KB", value / 1_000) }
        return "\(bytes) bytes"
    }
}

public struct LaunchAgentManifest: Sendable {
    public let label: String
    public let command: String

    public init(label: String, command: String) {
        self.label = label
        self.command = command
    }

    public var installURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    public func plistData() throws -> Data {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [command, "--scheduled-scan"],
            "RunAtLoad": false,
            "StartInterval": 86_400,
            "StandardOutPath": FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BranchSpace.log").path,
            "StandardErrorPath": FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BranchSpace.error.log").path
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    public func install() throws {
        let directory = installURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try plistData().write(to: installURL, options: .atomic)
    }
}

public enum WakeExecutionError: Error, LocalizedError, Sendable {
    case executableUnavailable
    case failed(Int32, String)
    case canceled

    public var errorDescription: String? {
        switch self {
        case .executableUnavailable: return "The package manager could not be started."
        case .failed(let status, let output): return "Wake command failed with status \(status): \(output)"
        case .canceled: return "Wake command was canceled."
        }
    }
}

public struct WakeExecutionResult: Sendable {
    public let output: String
    public let exitStatus: Int32
}

public final class WakeCommandRunner: @unchecked Sendable {
    private var process: Process?

    public init() {}

    public func run(plan: WakePlan, onOutput: @escaping @Sendable (String) -> Void = { _ in }) throws -> WakeExecutionResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [plan.executable] + plan.arguments
        process.currentDirectoryURL = plan.workingDirectory
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        self.process = process
        do {
            try process.run()
        } catch {
            throw WakeExecutionError.executableUnavailable
        }
        var output = Data()
        while process.isRunning {
            let chunk = pipe.fileHandleForReading.readData(ofLength: 4_096)
            guard !chunk.isEmpty else { break }
            output.append(chunk)
            if let text = String(data: chunk, encoding: .utf8) { onOutput(text) }
        }
        process.waitUntilExit()
        let finalChunk = pipe.fileHandleForReading.readDataToEndOfFile()
        output.append(finalChunk)
        if let text = String(data: finalChunk, encoding: .utf8), !text.isEmpty { onOutput(text) }
        guard process.terminationStatus == 0 else {
            throw WakeExecutionError.failed(process.terminationStatus, String(data: output, encoding: .utf8) ?? "")
        }
        return WakeExecutionResult(output: String(data: output, encoding: .utf8) ?? "", exitStatus: process.terminationStatus)
    }

    public func cancel() {
        process?.terminate()
    }
}

public struct ActiveProcessDetector: Sendable {
    public init() {}

    public func isLocked(projectRoot: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-t", "+D", projectRoot.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        let ownProcessID = String(ProcessInfo.processInfo.processIdentifier)
        let activeProcessIDs = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { $0 != ownProcessID } ?? []
        return !activeProcessIDs.isEmpty
    }
}
