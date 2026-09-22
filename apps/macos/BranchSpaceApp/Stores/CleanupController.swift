import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine
import ScannerCore

struct CleanupReviewItem: Identifiable, Sendable {
    let project: ProjectRecord
    let plan: CleanupPlan

    var id: String { plan.id }
}

struct CleanupReview: Identifiable, Sendable {
    let items: [CleanupReviewItem]

    var id: String {
        items.map(\.id).joined(separator: ",")
    }

    var estimatedBytes: UInt64 {
        items.reduce(0) { $0 + $1.plan.estimatedBytes }
    }

    var candidateCount: Int {
        items.reduce(0) { $0 + $1.plan.candidates.count }
    }
}

/// What executing a review did: the receipts it finalized and, for every item that needs attention, why.
struct CleanupReviewOutcome {
    /// One item that didn't fully clean, with a plain sentence saying why.
    struct Failure: Sendable {
        let item: CleanupReviewItem
        /// "Repo / branch — reason", e.g. "BranchSpace / feature/login — Files changed since review. Review it again."
        let message: String
    }

    /// Every receipt that was finalized, whatever its status; each holds its per-path results.
    let receipts: [CleanupReceipt]
    /// Items that threw, or whose receipt isn't `.completed`, in review order.
    let failures: [Failure]
}

/// How far the running review has got, counted in candidates across all its items.
struct CleanupProgress: Equatable, Sendable {
    let completed: Int
    let total: Int
}

/// Prepares cleanup reviews off the main actor and executes the reviewed plans, recording a receipt and
/// a manifest in history for every project it cleans.
///
/// It owns the review's lifecycle but no app-level state: it reports through `onEvent`, and `AppModel`
/// turns events and outcomes into status text, alerts, receipt reloads and rescans.
@MainActor
@Observable
final class CleanupController {
    enum Event {
        /// Plans are being prepared for `projectCount` distinct projects.
        case preparing(projectCount: Int)
        /// Preparation finished. When it produced review items, `currentReview` already holds them.
        case prepared(CleanupPlanBuildResult)
        /// The history database can't be opened, so building or running a cleanup was refused: a cleanup
        /// must never change files without a place to keep its receipt.
        case historyUnavailable(reason: String)
    }

    var currentReview: CleanupReview?
    private(set) var isBuildingCleanupReview = false
    /// Set while a review executes; nil otherwise.
    private(set) var executionProgress: CleanupProgress?
    /// True while `executeCurrentReview()` runs. Scans are refused meanwhile, so files never change under a scan.
    private(set) var isExecuting = false

    /// Receives every event on the main actor. `AppModel` installs it.
    @ObservationIgnored var onEvent: (Event) -> Void = { _ in }

    private let history: HistoryStore
    private var cleanupPlanTask: Task<Void, Never>?
    private var cleanupPlanRequestID = UUID()

    init(history: HistoryStore) {
        self.history = history
    }

    func buildPlan(for project: ProjectRecord, mode: CleanupMode = .trash) {
        buildPlans(for: [project], mode: mode)
    }

    func buildPlans(for projects: [ProjectRecord], mode: CleanupMode = .trash) {
        let uniqueProjects = projects.reduce(into: [String: ProjectRecord]()) { result, project in
            result[project.id] = project
        }.values.sorted { $0.repositoryName.localizedCaseInsensitiveCompare($1.repositoryName) == .orderedAscending }

        cleanupPlanTask?.cancel()
        let requestID = UUID()
        cleanupPlanRequestID = requestID
        isBuildingCleanupReview = true
        onEvent(.preparing(projectCount: uniqueProjects.count))

        cleanupPlanTask = Task { @MainActor [weak self] in
            guard let self else { return }

            if let reason = await self.history.openFailureReason() {
                guard !Task.isCancelled, self.cleanupPlanRequestID == requestID else { return }
                self.isBuildingCleanupReview = false
                self.onEvent(.historyUnavailable(reason: reason))
                return
            }

            let result = await Task.detached(priority: .userInitiated) {
                CleanupPlanBuildResult.make(for: uniqueProjects, mode: mode)
            }.value

            guard !Task.isCancelled, self.cleanupPlanRequestID == requestID else { return }
            self.isBuildingCleanupReview = false
            if !result.reviewItems.isEmpty {
                self.currentReview = CleanupReview(items: result.reviewItems)
            }
            self.onEvent(.prepared(result))
        }
    }

    /// Executes every item of the current review, off the main actor, and records it in history.
    ///
    /// For each item a planned receipt is written first; if that fails the item is not executed at all. Each
    /// result is recorded as it happens, then the receipt is finalized and the manifest saved. Afterwards the
    /// review is always closed: a plan that failed is never kept around to be retried stale.
    ///
    /// Returns nil without a review, and also nil (after reporting `.historyUnavailable`) when history can't be
    /// opened: a cleanup must never change files without a place to keep its receipt.
    func executeCurrentReview() async -> CleanupReviewOutcome? {
        guard let currentReview, !isExecuting else { return nil }
        isExecuting = true
        defer { isExecuting = false }

        if let reason = await history.openFailureReason() {
            onEvent(.historyUnavailable(reason: reason))
            return nil
        }

        var receipts: [CleanupReceipt] = []
        var failures: [CleanupReviewOutcome.Failure] = []
        let total = currentReview.candidateCount
        var completedBefore = 0
        executionProgress = CleanupProgress(completed: 0, total: total)

        for item in currentReview.items where !item.plan.candidates.isEmpty {
            let offset = completedBefore
            let progress: @Sendable (Int, Int) async -> Void = { [weak self] completed, _ in
                await self?.updateProgress(CleanupProgress(completed: offset + completed, total: total))
            }
            switch await execute(item, progress: progress) {
            case .finished(let receipt):
                receipts.append(receipt)
                if let reason = Self.attentionReason(for: receipt) {
                    failures.append(.init(item: item, message: Self.label(for: item) + " — " + reason))
                }
            case .interrupted(let receipt, let reason):
                if let receipt { receipts.append(receipt) }
                failures.append(.init(item: item, message: Self.label(for: item) + " — " + reason))
            }
            completedBefore += item.plan.candidates.count
            executionProgress = CleanupProgress(completed: completedBefore, total: total)
        }

        executionProgress = nil
        self.currentReview = nil
        return CleanupReviewOutcome(receipts: receipts, failures: failures)
    }

    private func updateProgress(_ progress: CleanupProgress) {
        executionProgress = progress
    }

    private enum ItemExecution {
        /// The executor ran to the end; the receipt is finalized (its status may still need attention).
        case finished(CleanupReceipt)
        /// The executor threw, or never ran. `receipt` is the finalized receipt when one was written.
        case interrupted(CleanupReceipt?, reason: String)
    }

    /// Runs the executor for `item` on a detached task and finalizes its receipt. The planned receipt is written
    /// by the `begin` hook, after every pre-flight check passed and before the first file operation, so a refused
    /// plan leaves no receipt behind.
    private func execute(_ item: CleanupReviewItem, progress: @escaping @Sendable (Int, Int) async -> Void) async -> ItemExecution {
        let project = item.project
        let plan = item.plan
        let receiptID = UUID().uuidString
        let createdAt = Date()
        let planned = CleanupExecutor.plannedReceipt(for: plan, project: project, id: receiptID, createdAt: createdAt)
        let policy = SafetyPolicy(projectRoot: project.path)

        let history = self.history
        let recorded = RecordedResults()
        let hooks = CleanupExecutionHooks.live(
            for: project,
            policy: policy,
            gitProvider: GitCLITrackingProvider(),
            begin: {
                try await history.insertPlannedReceipt(planned)
                await recorded.markBegan()
            },
            record: { ordinal, result in
                try await history.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
                await recorded.append(result)
            },
            progress: progress
        )

        let execution = await Task.detached(priority: .userInitiated) { () -> Result<CleanupReceipt, any Error> in
            do {
                return .success(try await CleanupExecutor().execute(
                    plan: plan,
                    project: project,
                    policy: policy,
                    confirmation: true,
                    receiptID: receiptID,
                    createdAt: createdAt,
                    hooks: hooks
                ))
            } catch {
                return .failure(error)
            }
        }.value

        switch execution {
        case .success(let receipt):
            do {
                try await history.finalizeReceipt(id: receiptID, status: receipt.status, paths: receipt.paths, estimatedBytes: receipt.estimatedBytes)
            } catch {
                return .interrupted(receipt, reason: "The cleanup ran, but BranchSpace couldn't finish its receipt: \(error.localizedDescription) \(Self.receiptStaysOpen)")
            }
            do {
                try await history.save(manifest: CleanupManifest(
                    receiptID: receipt.id,
                    projectID: receipt.projectID,
                    createdAt: receipt.createdAt,
                    paths: receipt.paths
                ))
            } catch {
                return .interrupted(receipt, reason: "The cleanup ran, but BranchSpace couldn't save its manifest: \(error.localizedDescription)")
            }
            return .finished(receipt)

        case .failure(let error):
            // Refused before `begin` succeeded: no receipt exists and nothing changed.
            guard await recorded.began else {
                return .interrupted(nil, reason: error.localizedDescription)
            }
            // Close the receipt with what actually happened, including a result that was carried out but couldn't
            // be recorded (say, a folder already in the Trash).
            var results = await recorded.all
            if case SafetyEngineError.receiptNotRecorded(_, let unrecorded?) = error {
                results.append(unrecorded)
            }
            let totals = CleanupTotals(results: results, plan: plan)
            var reason = error.localizedDescription
            do {
                try await history.finalizeReceipt(id: receiptID, status: totals.status, paths: totals.paths, estimatedBytes: totals.estimatedBytes)
            } catch {
                reason += " " + Self.receiptStaysOpen
            }
            let receipt = CleanupReceipt(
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
            return .interrupted(receipt, reason: reason)
        }
    }

    private static let receiptStaysOpen = "The receipt stays open in History."

    private static func label(for item: CleanupReviewItem) -> String {
        item.project.repositoryName + " / " + item.project.branchName
    }

    /// Why a finalized receipt needs attention, or nil when it completed.
    private static func attentionReason(for receipt: CleanupReceipt) -> String? {
        let firstProblem = receipt.results.lazy.compactMap { result -> String? in
            switch result.outcome {
            case .skipped(let reason): return URL(fileURLWithPath: result.path).lastPathComponent + ": " + reason
            case .failed(let message): return URL(fileURLWithPath: result.path).lastPathComponent + ": " + message
            case .trashed, .removed: return nil
            }
        }.first
        let detail = firstProblem.map { " " + $0 } ?? ""
        switch receipt.status {
        case .completed, .planned, .reverted:
            return nil
        case .partial:
            let cleaned = receipt.results.filter(CleanupTotals.succeeded).count
            return "Cleaned \(cleaned) of \(receipt.results.count) folders." + detail
        case .failed, .canceled:
            return "Nothing was cleaned." + detail
        }
    }
}

/// Whether the planned receipt was written, and the results recorded so far, kept so an interrupted execution
/// can be finalized honestly.
private actor RecordedResults {
    private(set) var began = false
    private(set) var all: [CandidateResult] = []

    func markBegan() {
        began = true
    }

    func append(_ result: CandidateResult) {
        all.append(result)
    }
}

/// A selected project that was left out of the review because something may be running in it.
struct BlockedProject: Sendable {
    let project: ProjectRecord
    let usage: ProjectUsage

    /// A sentence naming the project and why it was blocked: the processes using it, or why BranchSpace couldn't check.
    var message: String {
        let label = project.repositoryName + " / " + project.branchName
        switch usage {
        case .inUse(let processes):
            let sorted = processes.sorted { $0.pid < $1.pid }
            let shown = sorted.prefix(3).map { "\($0.name) (pid \($0.pid))" }
            let hidden = sorted.count - shown.count
            let names = hidden > 0
                ? shown.joined(separator: ", ") + " and \(hidden) more"
                : Self.joinedWithAnd(shown)
            let stop = sorted.count == 1 ? "Stop that process" : "Stop those processes"
            return "\(label) is in use by \(names). \(stop) and try again."
        case .unknown(let reason):
            return "\(label): \(reason)"
        case .free:
            return "\(label) is idle."
        }
    }

    private static func joinedWithAnd(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }
}

struct CleanupPlanBuildResult: Sendable {
    let reviewItems: [CleanupReviewItem]
    let blockedProjects: [BlockedProject]
    let failures: [String]

    static func make(for projects: [ProjectRecord], mode: CleanupMode) -> Self {
        var reviewItems: [CleanupReviewItem] = []
        var blockedProjects: [BlockedProject] = []
        var failures: [String] = []

        // One sweep of running processes covers every selected project. Anything but `.free` blocks the project:
        // `.unknown` means BranchSpace couldn't confirm it is idle, so it fails closed.
        let usages = ProcessUsageDetector().usage(for: projects.map(\.path))

        for project in projects {
            if Task.isCancelled { break }
            let usage = usages[project.path] ?? .unknown(reason: "BranchSpace couldn't check this project for running processes.")
            guard usage == .free else {
                blockedProjects.append(BlockedProject(project: project, usage: usage))
                continue
            }

            do {
                let plan = try SafetyPolicy(projectRoot: project.path).makePlan(
                    project: project,
                    discoveredPaths: project.generatedPaths,
                    mode: mode
                )
                reviewItems.append(CleanupReviewItem(project: project, plan: plan))
            } catch {
                failures.append("Could not prepare \(project.repositoryName) / \(project.branchName): \(error.localizedDescription)")
            }
        }

        return Self(reviewItems: reviewItems, blockedProjects: blockedProjects, failures: failures)
    }
}
