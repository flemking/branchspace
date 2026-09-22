import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

@Suite("Cleanup executor")
struct CleanupExecutorTests {
    @Test("every candidate trashed ⇒ completed, recorded in order, progress reaches the end")
    func everyCandidateTrashed() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let calls = HookCalls()

        let receipt = try await fixture.execute(hooks: calls.hooks())

        #expect(receipt.status == .completed)
        #expect(receipt.results == fixture.candidates.map { candidate in
            CandidateResult(path: candidate.path.path, outcome: .trashed(
                trashPath: HookCalls.trashURL(for: candidate.path).path,
                device: 7,
                inode: HookCalls.inode(for: candidate.path)
            ))
        })
        #expect(calls.recordedOrdinals == [0, 1])
        #expect(calls.events.first == "begin")
        #expect(calls.events.filter { $0 == "begin" }.count == 1)
        #expect(calls.progress.last == HookCalls.Progress(completed: 2, total: 2))
        #expect(receipt.paths == fixture.candidates.map(\.path.path))
        #expect(receipt.estimatedBytes == fixture.plan.estimatedBytes)
        #expect(receipt.repositoryName == "BranchSpace")
        #expect(receipt.branchName == "feature/login")
    }

    @Test("a failure followed by a success is partial, not failed")
    func failureThenSuccessIsPartial() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let first = fixture.candidates[0].path
        let calls = HookCalls(failingTrash: [first])

        let receipt = try await fixture.execute(hooks: calls.hooks())

        #expect(receipt.status == .partial)
        #expect(receipt.results.count == 2)
        #expect(receipt.results[0] == CandidateResult(path: first.path, outcome: .failed(message: HookCalls.TrashFailure().localizedDescription)))
        if case .trashed = receipt.results[1].outcome {} else {
            Issue.record("second candidate should be trashed, got \(receipt.results[1].outcome)")
        }
        #expect(receipt.paths == [fixture.candidates[1].path.path])
        #expect(receipt.estimatedBytes == fixture.candidates[1].estimatedBytes)
    }

    @Test("every trash failing ⇒ failed")
    func everyFailureIsFailed() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let calls = HookCalls(failingTrash: Set(fixture.candidates.map(\.path)))

        let receipt = try await fixture.execute(hooks: calls.hooks())

        #expect(receipt.status == .failed)
        #expect(receipt.paths.isEmpty)
        #expect(receipt.estimatedBytes == 0)
        #expect(receipt.results.allSatisfy { if case .failed = $0.outcome { true } else { false } })
    }

    @Test("a candidate deleted during execution is skipped as no longer existing")
    func deletedCandidateIsSkipped() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let deleted = fixture.candidates[1].path
        let calls = HookCalls()
        var hooks = calls.hooks()
        // The usage check runs after the plan's fingerprint is verified, so this deletion races execution.
        hooks.projectUsage = {
            try? FileManager.default.removeItem(at: deleted)
            return .free
        }

        let receipt = try await fixture.execute(hooks: hooks)

        #expect(receipt.results[1] == CandidateResult(path: deleted.path, outcome: .skipped(reason: "No longer exists.")))
        #expect(receipt.status == .partial)
        #expect(calls.trashedURLs == [fixture.candidates[0].path])
    }

    @Test("a candidate replaced by a symbolic link after review makes the plan stale")
    func symlinkReplacementIsStale() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let replaced = fixture.candidates[0].path
        try FileManager.default.removeItem(at: replaced)
        try FileManager.default.createSymbolicLink(at: replaced, withDestinationURL: fixture.root.appendingPathComponent(".next"))
        let calls = HookCalls()

        await #expect(throws: SafetyEngineError.stalePlan) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(calls.trashedURLs.isEmpty)
        #expect(calls.recordedOrdinals.isEmpty)
        #expect(calls.beginCount == 0)
    }

    @Test("a plan older than ten minutes is refused before anything is touched")
    func expiredPlanIsRefused() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules"])
        defer { fixture.remove() }
        let calls = HookCalls()
        var hooks = calls.hooks()
        let expiry = fixture.plan.createdAt.addingTimeInterval(601)
        hooks.now = { expiry }

        await #expect(throws: SafetyEngineError.planExpired) {
            _ = try await fixture.execute(hooks: hooks)
        }
        #expect(calls.trashedURLs.isEmpty)
        #expect(calls.beginCount == 0)
    }

    @Test("a project in use, or one whose usage is unknown, is refused before any file is touched")
    func projectUsageBlocksExecution() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules"])
        defer { fixture.remove() }
        let processes = [
            ProcessUsage(pid: 812, name: "node", workingDirectory: fixture.root.path),
            ProcessUsage(pid: 700, name: "zsh", workingDirectory: fixture.root.path)
        ]

        let inUse = HookCalls()
        var inUseHooks = inUse.hooks()
        inUseHooks.projectUsage = { .inUse(processes) }
        await #expect(throws: SafetyEngineError.projectInUse(processes)) {
            _ = try await fixture.execute(hooks: inUseHooks)
        }
        #expect(inUse.trashedURLs.isEmpty)
        #expect(inUse.beginCount == 0)
        #expect(SafetyEngineError.projectInUse(processes).localizedDescription == "In use by node (pid 812), zsh (pid 700).")

        let unknown = HookCalls()
        var unknownHooks = unknown.hooks()
        unknownHooks.projectUsage = { .unknown(reason: "Couldn't list running processes.") }
        await #expect(throws: SafetyEngineError.usageUnknown("Couldn't list running processes.")) {
            _ = try await fixture.execute(hooks: unknownHooks)
        }
        #expect(unknown.trashedURLs.isEmpty)
        #expect(unknown.beginCount == 0)
    }

    @Test("a candidate that fails revalidation is skipped with the classifier's reason")
    func revalidationExclusionSkips() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let excluded = fixture.candidates[0].path
        let exclusion = GeneratedItemExclusion(code: .trackedByGit, message: "Contains 1 file tracked by Git.")
        let calls = HookCalls()
        var hooks = calls.hooks()
        hooks.revalidate = { candidate in candidate.path == excluded ? exclusion : nil }

        let receipt = try await fixture.execute(hooks: hooks)

        #expect(receipt.results[0] == CandidateResult(path: excluded.path, outcome: .skipped(reason: exclusion.message)))
        if case .trashed = receipt.results[1].outcome {} else {
            Issue.record("second candidate should be trashed, got \(receipt.results[1].outcome)")
        }
        #expect(calls.trashedURLs == [fixture.candidates[1].path])
    }

    @Test("a result that can't be recorded stops execution immediately")
    func recordingFailureStops() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let calls = HookCalls(failingRecord: true)
        let first = fixture.candidates[0].path
        let unrecorded = CandidateResult(path: first.path, outcome: .trashed(
            trashPath: HookCalls.trashURL(for: first).path,
            device: 7,
            inode: HookCalls.inode(for: first)
        ))
        let expected = SafetyEngineError.receiptNotRecorded(reason: HookCalls.RecordFailure().localizedDescription, unrecorded: unrecorded)

        await #expect(throws: expected) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(calls.trashedURLs == [first])
        #expect(FileManager.default.fileExists(atPath: fixture.candidates[1].path.path))
        #expect(calls.progress.isEmpty)
        #expect(expected.localizedDescription == "BranchSpace moved node_modules to the Trash (/fake-trash/node_modules) but couldn't record it: database is locked. It stopped before changing anything else.")
    }

    @Test("an empty plan has nothing to clean")
    func emptyPlanHasNothingToClean() async throws {
        let fixture = try ExecutionFixture(names: [])
        defer { fixture.remove() }
        #expect(fixture.plan.candidates.isEmpty)
        let calls = HookCalls()

        await #expect(throws: SafetyEngineError.nothingToClean) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(calls.recordedOrdinals.isEmpty)
        #expect(calls.beginCount == 0)
    }

    @Test("a pre-flight refusal writes no receipt")
    func preflightRefusalWritesNoReceipt() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        try Data("changed".utf8).write(to: fixture.candidates[0].path.appendingPathComponent("new.bin"))
        let calls = HookCalls()

        await #expect(throws: SafetyEngineError.stalePlan) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(calls.events.isEmpty)
    }

    @Test("a planned receipt that can't be written touches nothing")
    func beginFailureTouchesNothing() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules", ".next"])
        defer { fixture.remove() }
        let calls = HookCalls(failingBegin: true)

        await #expect(throws: SafetyEngineError.receiptNotStarted(HookCalls.RecordFailure().localizedDescription)) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(SafetyEngineError.receiptNotStarted("x").localizedDescription == "Couldn't record a receipt, so nothing was changed.")
        #expect(calls.events == ["begin"])
        #expect(calls.trashedURLs.isEmpty)
        #expect(calls.recordedOrdinals.isEmpty)
        #expect(calls.progress.isEmpty)
    }

    @Test(
        "the production trash hook captures where the item went",
        .enabled(if: ProcessInfo.processInfo.environment["BRANCHSPACE_REAL_TRASH_TEST"] == "1")
    )
    func productionTrashCapturesLocation() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-real-trash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 1_024).write(to: folder.appendingPathComponent("content.bin"))
        defer { try? FileManager.default.removeItem(at: folder) }

        let trashed = try CleanupExecutionHooks.moveToTrash(folder)
        defer { try? FileManager.default.removeItem(at: trashed.url) }

        #expect(FileManager.default.fileExists(atPath: trashed.url.path))
        #expect(FileManager.default.fileExists(atPath: folder.path) == false)
        #expect(trashed.device != nil)
        #expect(trashed.inode != nil)
    }
}

extension CleanupExecutorTests {
    @Test("cleanup execution requires explicit confirmation")
    func cleanupRequiresConfirmation() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules"], mode: .hibernate)
        defer { fixture.remove() }
        let calls = HookCalls()

        #expect(fixture.plan.estimatedBytes > 0)
        await #expect(throws: SafetyEngineError.confirmationRequired) {
            _ = try await fixture.execute(hooks: calls.hooks(), confirmation: false)
        }
        #expect(calls.trashedURLs.isEmpty)
    }

    @Test("permanent hibernation requires Pro authorization")
    func permanentHibernationRequiresAuthorization() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules"], mode: .hibernate)
        defer { fixture.remove() }
        let calls = HookCalls()

        await #expect(throws: SafetyEngineError.proAuthorizationRequired) {
            _ = try await fixture.execute(hooks: calls.hooks())
        }
        #expect(calls.removedURLs.isEmpty)
    }

    @Test("authorized permanent removal records removed results")
    func authorizedRemovalRemoves() async throws {
        let fixture = try ExecutionFixture(names: ["node_modules"], mode: .hibernate)
        defer { fixture.remove() }
        let calls = HookCalls()

        let receipt = try await fixture.execute(hooks: calls.hooks(), allowPermanentRemoval: true)

        #expect(receipt.status == .completed)
        #expect(receipt.results == [CandidateResult(path: fixture.candidates[0].path.path, outcome: .removed)])
        #expect(calls.removedURLs == [fixture.candidates[0].path])
        #expect(calls.trashedURLs.isEmpty)
    }

    @Test("a plan decoded without a creation date is already expired")
    func legacyPlanIsExpired() throws {
        let fixture = try ExecutionFixture(names: ["node_modules"])
        defer { fixture.remove() }
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fixture.plan)) as? [String: Any] ?? [:]
        #expect(json["createdAt"] != nil)
        json["createdAt"] = nil

        let decoded = try JSONDecoder().decode(CleanupPlan.self, from: JSONSerialization.data(withJSONObject: json))

        #expect(decoded.createdAt == .distantPast)
    }

    @Test("the fingerprint changes when the plan's mode changes")
    func fingerprintCoversMode() throws {
        let fixture = try ExecutionFixture(names: ["node_modules"])
        defer { fixture.remove() }
        let hibernate = try SafetyPolicy(projectRoot: fixture.root).makePlan(
            project: fixture.project,
            discoveredPaths: fixture.project.generatedPaths,
            mode: .hibernate
        )

        #expect(hibernate.fingerprint != fixture.plan.fingerprint)
    }

    @Test("revalidation re-runs the classifier and catches a nested repository in the folder")
    func revalidationCatchesNestedRepository() throws {
        let project = try TemporaryProject(directories: ["node_modules", ".next", "tmp/.git"])
        defer { project.remove() }
        let classifier = GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(ignored: ["tmp"]))

        #expect(classifier.revalidate(entry: project.root.appendingPathComponent(".next")) == nil)

        try FileManager.default.createDirectory(
            at: project.root.appendingPathComponent("node_modules/vendored/.git"),
            withIntermediateDirectories: true
        )
        #expect(classifier.revalidate(entry: project.root.appendingPathComponent("node_modules"))?.code == .nestedRepository)
        #expect(classifier.revalidate(entry: project.root.appendingPathComponent("tmp"))?.code == .nestedRepository)

        let tracked = GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(tracked: [".next": 1]))
        #expect(tracked.revalidate(entry: project.root.appendingPathComponent(".next"))?.code == .trackedByGit)

        let failing = GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(failingAt: .trackedFiles))
        #expect(failing.revalidate(entry: project.root.appendingPathComponent(".next"))?.code == .unverified)
    }
}

// MARK: - Fixtures

/// A temporary project with the given Tier A folders, a scan record listing them as eligible, and a fresh plan.
private struct ExecutionFixture {
    let root: URL
    let project: ProjectRecord
    let plan: CleanupPlan

    var candidates: [CleanupCandidate] { plan.candidates }

    init(names: [String], mode: CleanupMode = .trash) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-executor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in names {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 4_096).write(to: folder.appendingPathComponent("content.bin"))
        }
        project = ProjectRecord(
            id: "project-executor",
            repositoryName: "BranchSpace",
            branchName: "feature/login",
            path: root,
            packageManager: .npm,
            lastSourceActivity: Date(),
            state: .dormant,
            totalBytes: 100,
            reclaimableBytes: 50,
            generatedPaths: names.map(root.appendingPathComponent),
            generatedItems: names.map {
                GeneratedItem(relativePath: $0, kind: .dependencies, bytes: 4_096, isDirectory: true, exclusion: nil)
            }
        )
        plan = try SafetyPolicy(projectRoot: root).makePlan(project: project, discoveredPaths: project.generatedPaths, mode: mode)
    }

    func execute(
        hooks: CleanupExecutionHooks,
        confirmation: Bool = true,
        allowPermanentRemoval: Bool = false
    ) async throws -> CleanupReceipt {
        try await CleanupExecutor().execute(
            plan: plan,
            project: project,
            policy: SafetyPolicy(projectRoot: root),
            confirmation: confirmation,
            allowPermanentRemoval: allowPermanentRemoval,
            receiptID: "receipt-\(UUID().uuidString)",
            hooks: hooks
        )
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

/// Records every hook call. Trash and remove never touch the file system.
private final class HookCalls: @unchecked Sendable {
    struct Progress: Equatable { let completed: Int; let total: Int }
    struct TrashFailure: Error, LocalizedError { var errorDescription: String? { "The folder is locked." } }
    struct RecordFailure: Error, LocalizedError { var errorDescription: String? { "database is locked" } }

    private let lock = NSLock()
    private var _trashed: [URL] = []
    private var _removed: [URL] = []
    private var _recorded: [Int] = []
    private var _progress: [Progress] = []
    private var _events: [String] = []
    private let failingTrash: Set<URL>
    private let failingRecord: Bool
    private let failingBegin: Bool

    init(failingTrash: Set<URL> = [], failingRecord: Bool = false, failingBegin: Bool = false) {
        self.failingTrash = failingTrash
        self.failingRecord = failingRecord
        self.failingBegin = failingBegin
    }

    /// Every begin, trash, remove and record call, in order.
    var events: [String] { lock.withLock { _events } }
    var beginCount: Int { events.filter { $0 == "begin" }.count }

    var trashedURLs: [URL] { lock.withLock { _trashed } }
    var removedURLs: [URL] { lock.withLock { _removed } }
    var recordedOrdinals: [Int] { lock.withLock { _recorded } }
    var progress: [Progress] { lock.withLock { _progress } }

    static func trashURL(for url: URL) -> URL {
        URL(fileURLWithPath: "/fake-trash").appendingPathComponent(url.lastPathComponent)
    }

    static func inode(for url: URL) -> UInt64 {
        UInt64(url.lastPathComponent.utf8.count)
    }

    func hooks() -> CleanupExecutionHooks {
        CleanupExecutionHooks(
            revalidate: { _ in nil },
            projectUsage: { .free },
            trash: { [self] url in
                lock.withLock { _trashed.append(url); _events.append("trash") }
                if failingTrash.contains(url) { throw TrashFailure() }
                return TrashedItem(url: Self.trashURL(for: url), device: 7, inode: Self.inode(for: url))
            },
            remove: { [self] url in
                lock.withLock { _removed.append(url); _events.append("remove") }
            },
            begin: { [self] in
                lock.withLock { _events.append("begin") }
                if failingBegin { throw RecordFailure() }
            },
            record: { [self] ordinal, _ in
                lock.withLock { _events.append("record") }
                if failingRecord { throw RecordFailure() }
                lock.withLock { _recorded.append(ordinal) }
            },
            progress: { [self] completed, total in
                lock.withLock { _progress.append(Progress(completed: completed, total: total)) }
            }
        )
    }
}
