import Darwin
import Foundation
import BranchSpaceModels

/// Where `CleanupExecutionHooks.trash` put an item: its URL in the Trash and, when `lstat` could read it, the
/// device and inode that identify it there.
public struct TrashedItem: Sendable, Equatable {
    public let url: URL
    public let device: Int64?
    public let inode: UInt64?

    public init(url: URL, device: Int64?, inode: UInt64?) {
        self.url = url
        self.device = device
        self.inode = inode
    }
}

/// Everything `CleanupExecutor` does outside its own checks, injectable so tests never touch the real Trash.
///
/// `revalidate`, `projectUsage`, `begin` and `record` have no defaults: each must be answered by the caller, and any
/// doubt must come back as an exclusion, a non-`.free` usage or a thrown error — never as "safe".
public struct CleanupExecutionHooks: Sendable {
    /// Re-runs the classifier for one candidate right before it is touched; an exclusion skips it.
    public var revalidate: @Sendable (CleanupCandidate) async -> GeneratedItemExclusion?
    /// Whether anything is running in the project. Anything but `.free` stops execution before any file changes.
    public var projectUsage: @Sendable () async -> ProjectUsage
    /// Moves an item to the Trash and reports where it went.
    public var trash: @Sendable (URL) throws -> TrashedItem
    /// Permanently removes an item (permanent-removal mode only).
    public var remove: @Sendable (URL) throws -> Void
    /// Durably records the planned receipt. Called once, after every pre-flight check passed and before the first
    /// candidate is considered; throwing stops execution with nothing changed.
    public var begin: @Sendable () async throws -> Void
    /// Durably records one candidate's result in the receipt. Throwing stops execution immediately.
    public var record: @Sendable (_ ordinal: Int, _ result: CandidateResult) async throws -> Void
    /// Reports progress after each recorded result.
    public var progress: @Sendable (_ completed: Int, _ total: Int) async -> Void
    /// The current time, for the plan's expiry check.
    public var now: @Sendable () -> Date

    public init(
        revalidate: @escaping @Sendable (CleanupCandidate) async -> GeneratedItemExclusion?,
        projectUsage: @escaping @Sendable () async -> ProjectUsage,
        trash: @escaping @Sendable (URL) throws -> TrashedItem = CleanupExecutionHooks.moveToTrash,
        remove: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) },
        begin: @escaping @Sendable () async throws -> Void,
        record: @escaping @Sendable (_ ordinal: Int, _ result: CandidateResult) async throws -> Void,
        progress: @escaping @Sendable (_ completed: Int, _ total: Int) async -> Void = { _, _ in },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.revalidate = revalidate
        self.projectUsage = projectUsage
        self.trash = trash
        self.remove = remove
        self.begin = begin
        self.record = record
        self.progress = progress
        self.now = now
    }

    /// The production hooks for `project`: the classifier (with `policy`'s custom names and `gitProvider`) for
    /// revalidation, one process sweep for usage, the real Trash, and the caller's `begin`, `record` and `progress`.
    public static func live(
        for project: ProjectRecord,
        policy: SafetyPolicy,
        gitProvider: any GitTrackingProviding,
        begin: @escaping @Sendable () async throws -> Void,
        record: @escaping @Sendable (_ ordinal: Int, _ result: CandidateResult) async throws -> Void,
        progress: @escaping @Sendable (_ completed: Int, _ total: Int) async -> Void = { _, _ in }
    ) -> CleanupExecutionHooks {
        let root = project.path
        let classifier = GeneratedDataClassifier(
            projectRoot: root,
            customGeneratedNames: policy.customGeneratedNames,
            gitProvider: gitProvider
        )
        return CleanupExecutionHooks(
            revalidate: { candidate in classifier.revalidate(entry: candidate.path) },
            projectUsage: {
                ProcessUsageDetector().usage(for: [root])[root]
                    ?? .unknown(reason: "BranchSpace couldn't check this project for running processes.")
            },
            begin: begin,
            record: record,
            progress: progress
        )
    }

    /// Moves `url` to the Trash with `FileManager` and captures the resulting location and its device and inode.
    public static func moveToTrash(_ url: URL) throws -> TrashedItem {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        guard let trashedURL = resulting as URL? else { throw TrashLocationUnknown() }
        var status = stat()
        guard lstat(trashedURL.path, &status) == 0 else {
            return TrashedItem(url: trashedURL, device: nil, inode: nil)
        }
        return TrashedItem(url: trashedURL, device: Int64(status.st_dev), inode: UInt64(status.st_ino))
    }

    private struct TrashLocationUnknown: Error, LocalizedError {
        var errorDescription: String? { "macOS moved the folder to the Trash but didn't say where." }
    }
}

/// What a plan's recorded results add up to, for finalizing its receipt.
public struct CleanupTotals: Sendable, Equatable {
    /// `.completed` when every candidate succeeded (was trashed or removed), `.failed` when none did, `.partial`
    /// otherwise — and `.canceled` when no result was recorded at all, because execution stopped before it
    /// considered any candidate.
    public let status: CleanupStatus
    /// The succeeded candidates' paths, in plan order.
    public let paths: [String]
    /// The succeeded candidates' estimated bytes.
    public let estimatedBytes: UInt64

    /// `results` may be shorter than the plan when execution stopped early.
    public init(results: [CandidateResult], plan: CleanupPlan) {
        let succeededPaths = Set(results.filter(Self.succeeded).map(\.path))
        let succeeded = plan.candidates.filter { succeededPaths.contains($0.path.path) }
        paths = succeeded.map(\.path.path)
        estimatedBytes = succeeded.reduce(0) { $0 + $1.estimatedBytes }
        if results.isEmpty {
            status = .canceled
        } else if succeeded.isEmpty {
            status = .failed
        } else {
            status = succeeded.count == plan.candidates.count ? .completed : .partial
        }
    }

    /// True when the candidate was trashed or removed.
    public static func succeeded(_ result: CandidateResult) -> Bool {
        switch result.outcome {
        case .trashed, .removed: return true
        case .skipped, .failed: return false
        }
    }
}

/// Executes a reviewed `CleanupPlan`, re-checking everything right before each change and recording each result
/// before moving on.
public struct CleanupExecutor: Sendable {
    public init() {}

    /// Executes `plan`, in this order:
    /// 1. confirmation is required, and permanent removal needs `allowPermanentRemoval`;
    /// 2. an empty plan throws `.nothingToClean`;
    /// 3. a plan older than `CleanupPlan.maximumAge` throws `.planExpired`;
    /// 4. a candidate that changed since review throws `.stalePlan`;
    /// 5. a project in use throws `.projectInUse`, one whose usage is unknown `.usageUnknown`;
    /// 6. `begin` records the planned receipt; if it throws, `.receiptNotStarted`;
    /// 7. each candidate gets exactly one result (skipped, trashed/removed or failed), which is recorded before
    ///    the next candidate is considered. A result that can't be recorded throws `.receiptNotRecorded` at once,
    ///    carrying that result.
    ///
    /// Nothing on disk changes before steps 1–6 pass, and nothing is recorded when steps 1–5 refuse.
    ///
    /// - Returns: the receipt, with id `receiptID`, the succeeded paths and bytes, and every result in order.
    public func execute(
        plan: CleanupPlan,
        project: ProjectRecord,
        policy: SafetyPolicy,
        confirmation: Bool,
        allowPermanentRemoval: Bool = false,
        receiptID: String,
        createdAt: Date = Date(),
        hooks: CleanupExecutionHooks
    ) async throws -> CleanupReceipt {
        guard confirmation else { throw SafetyEngineError.confirmationRequired }
        guard plan.mode == .trash || allowPermanentRemoval else { throw SafetyEngineError.proAuthorizationRequired }
        guard !plan.candidates.isEmpty else { throw SafetyEngineError.nothingToClean }
        guard hooks.now() <= plan.createdAt.addingTimeInterval(CleanupPlan.maximumAge) else {
            throw SafetyEngineError.planExpired
        }
        guard policy.isCurrent(plan, project: project) else { throw SafetyEngineError.stalePlan }
        switch await hooks.projectUsage() {
        case .free: break
        case .inUse(let processes): throw SafetyEngineError.projectInUse(processes)
        case .unknown(let reason): throw SafetyEngineError.usageUnknown(reason)
        }
        do {
            try await hooks.begin()
        } catch {
            throw SafetyEngineError.receiptNotStarted(error.localizedDescription)
        }

        var results: [CandidateResult] = []
        for (ordinal, candidate) in plan.candidates.enumerated() {
            ThreadDiagnostics.assertOffMain("CleanupExecutor.execute file operation")
            let result = CandidateResult(
                path: candidate.path.path,
                outcome: await outcome(for: candidate, mode: plan.mode, policy: policy, hooks: hooks)
            )
            do {
                try await hooks.record(ordinal, result)
            } catch {
                throw SafetyEngineError.receiptNotRecorded(reason: error.localizedDescription, unrecorded: result)
            }
            results.append(result)
            await hooks.progress(ordinal + 1, plan.candidates.count)
        }

        let totals = CleanupTotals(results: results, plan: plan)
        return CleanupReceipt(
            id: receiptID,
            projectID: project.id,
            mode: plan.mode,
            createdAt: createdAt,
            paths: totals.paths,
            estimatedBytes: totals.estimatedBytes,
            status: totals.status,
            wakeCommand: Self.wakeCommand(for: project),
            repositoryName: project.repositoryName,
            branchName: project.branchName,
            results: results
        )
    }

    /// The receipt to record before `plan` runs: status `.planned`, the project's names, no paths or results.
    public static func plannedReceipt(
        for plan: CleanupPlan,
        project: ProjectRecord,
        id: String,
        createdAt: Date = Date()
    ) -> CleanupReceipt {
        CleanupReceipt(
            id: id,
            projectID: project.id,
            mode: plan.mode,
            createdAt: createdAt,
            paths: [],
            estimatedBytes: 0,
            status: .planned,
            wakeCommand: wakeCommand(for: project),
            repositoryName: project.repositoryName,
            branchName: project.branchName,
            results: []
        )
    }

    // MARK: - One candidate

    private func outcome(
        for candidate: CleanupCandidate,
        mode: CleanupMode,
        policy: SafetyPolicy,
        hooks: CleanupExecutionHooks
    ) async -> CandidateResult.Outcome {
        switch EntryType(of: candidate.path) {
        case .missing: return .skipped(reason: "No longer exists.")
        case .symbolicLink: return .skipped(reason: "Changed into a symbolic link since review.")
        case .other: return .skipped(reason: "Is no longer a folder.")
        case .directory: break
        }
        if let reason = policy.executionExclusionReason(for: candidate.path) {
            return .skipped(reason: reason)
        }
        if let exclusion = await hooks.revalidate(candidate) {
            return .skipped(reason: exclusion.message)
        }
        do {
            if mode == .trash {
                let trashed = try hooks.trash(candidate.path)
                return .trashed(trashPath: trashed.url.path, device: trashed.device, inode: trashed.inode)
            }
            try hooks.remove(candidate.path)
            return .removed
        } catch {
            return .failed(message: error.localizedDescription)
        }
    }

    private static func wakeCommand(for project: ProjectRecord) -> String? {
        try? WakeCommandBuilder().make(for: project.packageManager, workingDirectory: project.path).displayCommand
    }
}
