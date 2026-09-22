import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import SafetyEngine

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

/// What executing a review did: the receipts it recorded and the items that still need attention.
struct CleanupReviewOutcome {
    let completedReceipts: [CleanupReceipt]
    let failedItems: [CleanupReviewItem]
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

    /// Executes every item of the current review and records each receipt and manifest in history.
    /// Afterwards the review is closed, or narrowed to the items that failed. Returns nil without a
    /// review, and also nil (after reporting `.historyUnavailable`) when history can't be opened: a
    /// cleanup must never change files without a place to keep its receipt.
    func executeCurrentReview() async -> CleanupReviewOutcome? {
        guard let currentReview else { return nil }

        if let reason = await history.openFailureReason() {
            onEvent(.historyUnavailable(reason: reason))
            return nil
        }

        var completedReceipts: [CleanupReceipt] = []
        var failedItems: [CleanupReviewItem] = []

        for item in currentReview.items {
            do {
                let policy = SafetyPolicy(projectRoot: item.project.path)
                let receipt = try CleanupExecutor().execute(
                    plan: item.plan,
                    project: item.project,
                    policy: policy,
                    confirmation: true
                )
                try await history.save(receipt: receipt)
                try await history.save(manifest: CleanupManifest(
                    receiptID: receipt.id,
                    projectID: receipt.projectID,
                    createdAt: receipt.createdAt,
                    paths: receipt.paths
                ))
                completedReceipts.append(receipt)
            } catch {
                failedItems.append(item)
            }
        }

        self.currentReview = failedItems.isEmpty ? nil : CleanupReview(items: failedItems)
        return CleanupReviewOutcome(completedReceipts: completedReceipts, failedItems: failedItems)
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
