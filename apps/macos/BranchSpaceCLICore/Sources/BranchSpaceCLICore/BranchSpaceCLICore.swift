import Foundation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import ScannerCore

/// The CLI's command logic, callable without spawning the `branchspace` binary. `main.swift` is a thin wrapper
/// around `run(arguments:dependencies:)`.
public enum BranchSpaceCLICore {
    /// Runs one command and returns the process exit code; never throws.
    public static func run(arguments: [String], dependencies: CLIDependencies) async -> Int32 {
        guard let command = arguments.first else {
            printUsage(dependencies.io)
            return 0
        }
        switch command {
        case "scan", "analyze":
            return await runScan(arguments, deps: dependencies)
        case "plan":
            return await runPlan(arguments, deps: dependencies)
        case "apply":
            return await runApply(arguments, deps: dependencies)
        case "wake":
            return await runWake(arguments, deps: dependencies)
        case "help", "--help", "-h":
            printUsage(dependencies.io)
            return 0
        default:
            dependencies.io.stderr("error: \(CLIError.unknownCommand(command).localizedDescription)")
            return 1
        }
    }

    // MARK: - scan / analyze

    private static func runScan(_ arguments: [String], deps: CLIDependencies) async -> Int32 {
        do {
            let parsed = try parseArguments(arguments, allowedFlags: [])
            let result = try deps.scan(parsed.path) { progress in
                let location = progress.currentLocation?.lastPathComponent ?? "selected folder"
                deps.io.stderr("progress: \(progress.phase.rawValue) · \(progress.discoveredRepositories) repositories · \(progress.measuredProjects)/\(progress.totalProjects) projects · \(location)")
            }
            let store = try deps.historyStore()
            try store.save(scan: ScanSnapshot(
                root: result.root,
                scannedAt: result.scannedAt,
                projectCount: result.projects.count,
                repositoryCount: result.repositories.count
            ))
            try printJSON(result, io: deps.io)
            return 0
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }
    }

    // MARK: - plan

    private static func runPlan(_ arguments: [String], deps: CLIDependencies) async -> Int32 {
        do {
            let parsed = try parseArguments(arguments, allowedFlags: ["--hibernate"])
            guard !parsed.flags.contains("--hibernate") else {
                deps.io.stderr(CLIError.hibernationUnavailable.localizedDescription)
                return 1
            }
            let result = try deps.scan(parsed.path, nil)
            let plans = try result.projects.map { project in
                try SafetyPolicy(projectRoot: project.path).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: .trash)
            }
            try printJSON(plans, io: deps.io)
            return 0
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }
    }

    // MARK: - apply

    private static func runApply(_ arguments: [String], deps: CLIDependencies) async -> Int32 {
        let parsed: ParsedArguments
        do {
            parsed = try parseArguments(arguments, allowedFlags: ["--confirm", "--hibernate"])
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }
        guard !parsed.flags.contains("--hibernate") else {
            deps.io.stderr(CLIError.hibernationUnavailable.localizedDescription)
            return 1
        }
        guard parsed.flags.contains("--confirm") else {
            deps.io.stderr("error: \(CLIError.confirmationRequired.localizedDescription)")
            return 1
        }

        let result: ScanResult
        let store: any CLIHistoryStoring
        do {
            result = try deps.scan(parsed.path, nil)
            store = try deps.historyStore()
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }

        // An upfront sweep across every scanned project, used only to skip obviously-busy projects early with a
        // clear message before any plan is built for them. `applyOne` re-sweeps each project's usage on its own,
        // right before that project's cleanup runs, so a project that started running a build after this sweep
        // (or during a long run over many projects) is still caught.
        let usageByRoot = deps.usage(result.projects.map(\.path))

        var receipts: [CleanupReceipt] = []
        var sawIssue = false

        for project in result.projects {
            let label = Self.label(for: project)
            let policy = SafetyPolicy(projectRoot: project.path)
            let plan: CleanupPlan
            do {
                plan = try policy.makePlan(project: project, discoveredPaths: project.generatedPaths, mode: .trash)
            } catch {
                deps.io.stderr("error \(label): \(error.localizedDescription)")
                sawIssue = true
                continue
            }
            guard !plan.candidates.isEmpty else { continue }

            let usage = usageByRoot[project.path] ?? .unknown(reason: "BranchSpace couldn't check this project for running processes.")
            guard usage == .free else {
                deps.io.stderr("skipped \(label): \(Self.usageReason(usage))")
                sawIssue = true
                continue
            }

            let (receipt, hadIssue) = await applyOne(plan, to: project, policy: policy, store: store, deps: deps)
            if let receipt {
                receipts.append(receipt)
                if receipt.status != .completed { sawIssue = true }
            }
            if hadIssue { sawIssue = true }
        }

        do {
            try printJSON(receipts, io: deps.io)
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }
        return sawIssue ? 2 : 0
    }

    /// Executes `plan` with production-shaped hooks (fresh classification, the injected Trash) and finalizes its
    /// receipt. The planned receipt is written by `begin`, after every pre-flight check passed and before the
    /// first file operation, so a refused plan leaves no receipt behind.
    ///
    /// Every problem is reported on stderr as it's found — an `error <repo> / <branch>: …` line for something
    /// that stopped the cleanup itself, or a dedicated `warning: <repo> / <branch>: …` line when the cleanup ran
    /// but its receipt couldn't be finalized. Returns the receipt produced (nil when nothing was ever recorded)
    /// and whether anything was reported, so the caller can fold it into the run's exit code.
    private static func applyOne(
        _ plan: CleanupPlan,
        to project: ProjectRecord,
        policy: SafetyPolicy,
        store: any CLIHistoryStoring,
        deps: CLIDependencies
    ) async -> (receipt: CleanupReceipt?, hadIssue: Bool) {
        let label = Self.label(for: project)
        let receiptID = UUID().uuidString
        let createdAt = deps.now()
        let planned = CleanupExecutor.plannedReceipt(for: plan, project: project, id: receiptID, createdAt: createdAt)
        let recorded = RecordedResults()
        let classifier = GeneratedDataClassifier(
            projectRoot: project.path,
            customGeneratedNames: policy.customGeneratedNames,
            gitProvider: deps.gitProvider
        )
        let root = project.path
        let hooks = CleanupExecutionHooks(
            revalidate: { candidate in classifier.revalidate(entry: candidate.path) },
            // A fresh sweep of just this project, taken right before its cleanup runs — not the one sweep
            // taken across every project at the top of the loop, which could be stale by the time a later
            // project in a long run is reached.
            projectUsage: {
                deps.usage([root])[root]
                    ?? .unknown(reason: "BranchSpace couldn't check this project for running processes.")
            },
            trash: deps.trash,
            remove: deps.remove,
            begin: {
                try store.insertPlannedReceipt(planned)
                await recorded.markBegan()
            },
            record: { ordinal, result in
                try store.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
                await recorded.append(result)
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
            // Refused before `begin` succeeded: no receipt exists and nothing changed.
            guard await recorded.began else {
                deps.io.stderr("error \(label): \(error.localizedDescription)")
                return (nil, true)
            }
            // Close the receipt with what actually happened, including a result that was carried out but
            // couldn't be recorded (say, a folder already moved to the Trash).
            var results = await recorded.all
            if case SafetyEngineError.receiptNotRecorded(_, let unrecorded?) = error {
                results.append(unrecorded)
            }
            let totals = CleanupTotals(results: results, plan: plan)
            deps.io.stderr("error \(label): \(error.localizedDescription)")
            do {
                try store.finalizeReceipt(id: receiptID, status: totals.status, paths: totals.paths, estimatedBytes: totals.estimatedBytes)
            } catch {
                deps.io.stderr(Self.finalizeWarning(label: label, reason: error.localizedDescription))
            }
            let interrupted = CleanupReceipt(
                id: receiptID,
                projectID: project.id,
                mode: plan.mode,
                createdAt: createdAt,
                paths: totals.paths,
                estimatedBytes: totals.estimatedBytes,
                status: totals.status,
                wakeCommand: planned.wakeCommand,
                repositoryName: project.repositoryName,
                branchName: project.branchName,
                results: results
            )
            return (interrupted, true)
        }

        do {
            try store.finalizeReceipt(id: receiptID, status: receipt.status, paths: receipt.paths, estimatedBytes: receipt.estimatedBytes)
        } catch {
            deps.io.stderr(Self.finalizeWarning(label: label, reason: error.localizedDescription))
            return (receipt, true)
        }
        do {
            try store.save(manifest: CleanupManifest(
                receiptID: receipt.id,
                projectID: receipt.projectID,
                createdAt: receipt.createdAt,
                paths: receipt.paths
            ))
        } catch {
            deps.io.stderr("error \(label): The cleanup ran, but BranchSpace couldn't save its manifest: \(error.localizedDescription)")
            return (receipt, true)
        }
        return (receipt, false)
    }

    private static let receiptStaysOpen = "The receipt stays open in History."

    private static func finalizeWarning(label: String, reason: String) -> String {
        "warning: \(label): couldn't finalize the receipt (\(reason)). \(Self.receiptStaysOpen)"
    }

    private static func label(for project: ProjectRecord) -> String {
        "\(project.repositoryName) / \(project.branchName)"
    }

    private static func usageReason(_ usage: ProjectUsage) -> String {
        switch usage {
        case .free: return ""
        case .inUse(let processes): return SafetyEngineError.projectInUse(processes).localizedDescription
        case .unknown(let reason): return reason
        }
    }

    // MARK: - wake

    private static func runWake(_ arguments: [String], deps: CLIDependencies) async -> Int32 {
        do {
            let parsed = try parseArguments(arguments, allowedFlags: ["--allow-scripts"])
            let scriptsEnabled = parsed.flags.contains("--allow-scripts")
            let result = try deps.scan(parsed.path, nil)
            var plans: [WakePlan] = []
            for project in result.projects {
                do {
                    plans.append(try WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path, scriptsEnabled: scriptsEnabled))
                    for hook in WakeCommandBuilder.projectCodeHooks(in: project.path) {
                        deps.io.stderr("warning: \(Self.label(for: project)): \(hook), which runs code during the install even with --ignore-scripts")
                    }
                } catch {
                    deps.io.stderr("skipped \(Self.label(for: project)): no lockfile-compatible install command")
                }
            }
            try printJSON(plans, io: deps.io)
            return 0
        } catch {
            deps.io.stderr("error: \(error.localizedDescription)")
            return 1
        }
    }

    // MARK: - Output

    private static func printJSON<T: Encodable>(_ value: T, io: CLIIO) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        io.stdout(String(data: try encoder.encode(value), encoding: .utf8) ?? "{}")
    }

    private static func printUsage(_ io: CLIIO) {
        io.stdout("""
        BranchSpace CLI

        Usage:
          branchspace scan <folder>
          branchspace analyze <folder>
          branchspace plan <folder>
          branchspace apply <folder> --confirm
          branchspace wake <folder> [--allow-scripts]
        """)
    }
}

/// Whether the planned receipt was written, and the results recorded so far, kept so an interrupted execution
/// can be finalized honestly. The executor calls one hook at a time, so access never overlaps.
private actor RecordedResults {
    private(set) var began = false
    private(set) var all: [CandidateResult] = []

    func markBegan() { began = true }
    func append(_ result: CandidateResult) { all.append(result) }
}

enum CLIError: Error, LocalizedError, Equatable {
    case confirmationRequired
    case hibernationUnavailable
    case unknownCommand(String)

    var errorDescription: String? {
        switch self {
        case .confirmationRequired: return "apply requires --confirm because it changes files."
        case .hibernationUnavailable: return "Hibernation arrives with BranchSpace Pro; nothing was changed."
        case .unknownCommand(let command): return "Unknown command: \(command). Run branchspace help."
        }
    }
}
