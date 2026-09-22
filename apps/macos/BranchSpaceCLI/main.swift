import Foundation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import ScannerCore

@main
struct BranchSpaceCLI {
    static func main() async {
        do {
            try await run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run(arguments: [String]) async throws {
        guard let command = arguments.first else {
            printUsage()
            return
        }
        switch command {
        case "scan", "analyze":
            let result = try ProjectScanner().scan(root: path(arguments.dropFirst())) { progress in
                let location = progress.currentLocation?.lastPathComponent ?? "selected folder"
                let line = "progress: \(progress.phase.rawValue) · \(progress.discoveredRepositories) repositories · \(progress.measuredProjects)/\(progress.totalProjects) projects · \(location)\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
            let store = try historyStore()
            try store.save(scan: ScanSnapshot(
                root: result.root,
                scannedAt: result.scannedAt,
                projectCount: result.projects.count,
                repositoryCount: result.repositories.count
            ))
            try printJSON(result)
        case "plan":
            let root = try path(arguments.dropFirst())
            let mode = arguments.contains("--hibernate") ? CleanupMode.hibernate : .trash
            let result = try ProjectScanner().scan(root: root)
            let plans = try result.projects.map { project in
                try SafetyPolicy(projectRoot: project.path).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: mode)
            }
            try printJSON(plans)
        case "apply":
            let root = try path(arguments.dropFirst())
            let mode = arguments.contains("--hibernate") ? CleanupMode.hibernate : .trash
            guard arguments.contains("--confirm") else { throw CLIError.confirmationRequired }
            let result = try ProjectScanner().scan(root: root)
            let store = try historyStore()
            for project in result.projects {
                let plan = try SafetyPolicy(projectRoot: project.path).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: mode)
                guard !plan.candidates.isEmpty else { continue }
                let receipt = try await apply(plan, to: project, store: store)
                try store.save(manifest: CleanupManifest(
                    receiptID: receipt.id,
                    projectID: receipt.projectID,
                    createdAt: receipt.createdAt,
                    paths: receipt.paths
                ))
                try printJSON(receipt)
            }
        case "wake":
            let root = try path(arguments.dropFirst())
            let result = try ProjectScanner().scan(root: root)
            let scriptsEnabled = arguments.contains("--allow-scripts")
            let plans = try result.projects.map { project in
                try WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path, scriptsEnabled: scriptsEnabled)
            }
            try printJSON(plans)
        case "help", "--help", "-h":
            printUsage()
        default:
            throw CLIError.unknownCommand(command)
        }
    }

    /// Executes `plan` with the production hooks (fresh classification, process-usage check, the real Trash) and
    /// finalizes its receipt. The planned receipt is written by `begin`, after every pre-flight check passed and
    /// before the first file operation; nothing is changed when it can't be written.
    private static func apply(_ plan: CleanupPlan, to project: ProjectRecord, store: SQLiteStore) async throws -> CleanupReceipt {
        let receiptID = UUID().uuidString
        let createdAt = Date()
        let policy = SafetyPolicy(projectRoot: project.path)
        let planned = CleanupExecutor.plannedReceipt(for: plan, project: project, id: receiptID, createdAt: createdAt)
        let recorded = RecordedResults()
        let hooks = CleanupExecutionHooks.live(
            for: project,
            policy: policy,
            gitProvider: GitCLITrackingProvider(),
            begin: {
                try store.insertPlannedReceipt(planned)
                recorded.markBegan()
            },
            record: { ordinal, result in
                try store.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
                recorded.append(result)
            }
        )
        let receipt: CleanupReceipt
        do {
            receipt = try await CleanupExecutor().execute(
                plan: plan,
                project: project,
                policy: policy,
                confirmation: true,
                receiptID: receiptID,
                createdAt: createdAt,
                hooks: hooks
            )
        } catch {
            // Close the receipt with what actually happened, including a result that was carried out but couldn't
            // be recorded. A plan refused before `begin` has no receipt to close.
            if recorded.began {
                var results = recorded.all
                if case SafetyEngineError.receiptNotRecorded(_, let unrecorded?) = error {
                    results.append(unrecorded)
                }
                let totals = CleanupTotals(results: results, plan: plan)
                do {
                    try store.finalizeReceipt(id: receiptID, status: totals.status, paths: totals.paths, estimatedBytes: totals.estimatedBytes)
                } catch {
                    warn("couldn't finalize receipt \(receiptID): \(error.localizedDescription). The receipt stays open in History.")
                }
            }
            throw error
        }
        try store.finalizeReceipt(id: receiptID, status: receipt.status, paths: receipt.paths, estimatedBytes: receipt.estimatedBytes)
        return receipt
    }

    private static func warn(_ message: String) {
        FileHandle.standardError.write(Data("warning: \(message)\n".utf8))
    }

    private static func path<S: Sequence>(_ arguments: S) throws -> URL where S.Element == String {
        guard let value = arguments.first(where: { _ in true }) else { throw CLIError.pathRequired }
        return URL(fileURLWithPath: value).standardizedFileURL
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        print(String(data: try encoder.encode(value), encoding: .utf8) ?? "{}")
    }

    private static func historyStore() throws -> SQLiteStore {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("BranchSpace", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try SQLiteStore(url: directory.appendingPathComponent("history.sqlite"))
    }

    private static func printUsage() {
        print("""
        BranchSpace CLI

        Usage:
          branchspace scan <folder>
          branchspace analyze <folder>
          branchspace plan <folder> [--hibernate]
          branchspace apply <folder> [--hibernate] --confirm
          branchspace wake <folder> [--allow-scripts]
        """)
    }
}

/// Whether the planned receipt was written, and the results recorded so far. The executor calls one hook at a
/// time, so access never overlaps; the lock only makes that explicit.
private final class RecordedResults: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [CandidateResult] = []
    private var hasBegun = false

    func markBegan() { lock.withLock { hasBegun = true } }
    var began: Bool { lock.withLock { hasBegun } }
    func append(_ result: CandidateResult) { lock.withLock { results.append(result) } }
    var all: [CandidateResult] { lock.withLock { results } }
}

private enum CLIError: Error, LocalizedError {
    case pathRequired
    case confirmationRequired
    case unknownCommand(String)

    var errorDescription: String? {
        switch self {
        case .pathRequired: return "A folder path is required."
        case .confirmationRequired: return "apply requires --confirm because it changes files."
        case .unknownCommand(let command): return "Unknown command: \(command). Run branchspace help."
        }
    }
}
