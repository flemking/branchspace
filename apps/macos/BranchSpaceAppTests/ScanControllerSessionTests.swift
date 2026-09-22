import Foundation
import Testing
import BranchSpaceModels
import ProServices
import SafetyEngine
import ScannerCore
@testable import BranchSpaceApp

/// A one-shot gate the scripted work awaits without blocking a thread: `open()` resumes every waiter, now and later.
private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

private struct ScriptedFailure: Error {}

/// Scan work the test scripts one call at a time: each `scan()` takes the next step. Nothing here blocks a
/// cooperative-pool thread: waits are `await`s, so the tests can't starve on a machine with few cores.
private final class ScriptedScanWork: @unchecked Sendable {
    enum Step {
        /// Returns at once.
        case finish(ScanResult)
        /// Waits until `gate` opens, then returns — ignoring cancellation, like an engine that finishes late.
        case finishAfter(AsyncGate, ScanResult)
        /// Reports `progress`, then works until `isCancelled` turns true and throws `CancellationError`.
        case reportThenRunUntilCancelled([ScanProgress])
        /// Reports `progress`, waits until `gate` opens, then throws.
        case reportThenFailAfter([ScanProgress], AsyncGate)
    }

    private let lock = NSLock()
    private var steps: [Step] = []
    private var cancellationObserved = false
    private var returnedCount = 0

    var sawCancellation: Bool { lock.withLock { cancellationObserved } }
    var returned: Int { lock.withLock { returnedCount } }

    func enqueue(_ step: Step) {
        lock.withLock { steps.append(step) }
    }

    var work: ScanController.ScanWork {
        { [self] _, isCancelled, progress in
            let step = lock.withLock { steps.removeFirst() }
            switch step {
            case .finish(let result):
                lock.withLock { returnedCount += 1 }
                return ScanController.ScanOutput(result: result, recommendations: [])
            case .finishAfter(let gate, let result):
                await gate.wait()
                lock.withLock { returnedCount += 1 }
                return ScanController.ScanOutput(result: result, recommendations: [])
            case .reportThenRunUntilCancelled(let events):
                events.forEach(progress)
                let deadline = ContinuousClock.now.advanced(by: .seconds(10))
                while !isCancelled(), ContinuousClock.now < deadline {
                    try? await Task.sleep(for: .milliseconds(2))
                }
                if isCancelled() { lock.withLock { cancellationObserved = true } }
                throw CancellationError()
            case .reportThenFailAfter(let events, let gate):
                events.forEach(progress)
                await gate.wait()
                throw ScriptedFailure()
            }
        }
    }
}

@MainActor
@Suite("Scan session", .serialized)
struct ScanControllerSessionTests {
    private func makeController(_ script: ScriptedScanWork, defaults: TemporaryDefaults) -> (ScanController, EventLog) {
        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: script.work)
        let log = EventLog()
        controller.onEvent = { log.events.append($0) }
        return (controller, log)
    }

    @Test("results from an older generation are never published after a newer scan started")
    func olderGenerationNeverPublishes() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let gateA = AsyncGate()
        let gateB = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.finishAfter(gateA, Fixtures.result(for: rootA, projects: ["old-a"])))
        script.enqueue(.finishAfter(gateB, Fixtures.result(for: rootB, projects: ["new-b"])))
        let (controller, log) = makeController(script, defaults: defaults)

        controller.selectRoot(rootA)
        controller.selectRoot(rootB)

        // The old scan finishes while the new one is still running: it must change nothing.
        await gateA.open()
        #expect(await eventually { script.returned == 1 })
        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.isScanning, "the old scan must not end the new scan")
        #expect(controller.projects.map(\.repositoryName).contains("old-a") == false)
        #expect(log.completedRoots.isEmpty)

        await gateB.open()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["new-b"])
        #expect(controller.root == rootB)
        #expect(log.completedRoots == [rootB])
    }

    @Test("switching folders clears the previous folder's rows at once")
    func switchingFoldersClearsOldRows() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let gateB = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: rootA, projects: ["a1", "a2"])))
        script.enqueue(.finishAfter(gateB, Fixtures.result(for: rootB, projects: ["b1"])))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(rootA)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 2 })

        controller.selectRoot(rootB)
        #expect(controller.projects.isEmpty)
        #expect(controller.repositories.isEmpty)
        await gateB.open()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["b1"])
    }

    @Test("cancel stops the engine and restores the results showing before the scan")
    func cancelRestoresPreviousResults() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let previous = Fixtures.result(for: root, projects: ["kept-1", "kept-2"])
        let live = Fixtures.project("live-only", under: root)
        let script = ScriptedScanWork()
        script.enqueue(.finish(previous))
        script.enqueue(.reportThenRunUntilCancelled([Fixtures.progress(latest: live, measured: 1)]))
        let (controller, log) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 2 })
        let lastScannedAt = try #require(controller.lastScannedAt)

        controller.scan()
        #expect(controller.isScanning)
        #expect(await eventually { controller.projects.contains { $0.id == live.id } }, "live progress should reach the list")

        controller.cancelScan()

        #expect(controller.isScanning == false)
        #expect(controller.projects == previous.projects)
        #expect(controller.repositories == previous.repositories)
        #expect(controller.scanIssues == previous.issues)
        #expect(controller.lastScannedAt == lastScannedAt)
        #expect(controller.scanProgress == nil)
        #expect(log.cancelledRoots == [root])
        #expect(log.cancelRestoredPrevious == [true], "AppModel then says the previous results are showing")
        #expect(await eventually { script.sawCancellation }, "the engine's isCancelled must turn true")

        // Nothing from the cancelled scan arrives later.
        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.projects == previous.projects)
        #expect(log.completedRoots == [root])
        #expect(log.cancelledRoots == [root])
    }

    @Test("every measured project reaches the list, even between drains")
    func progressIsLossless() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let measured = (1...40).map { Fixtures.project("p\($0)", under: root) }
        let events = measured.enumerated().map { Fixtures.progress(latest: $1, measured: $0 + 1, total: 40) }
        let script = ScriptedScanWork()
        script.enqueue(.reportThenRunUntilCancelled(events))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(await eventually { controller.projects.count == 40 })
        #expect(controller.projects.map(\.id) == measured.map(\.id))
        #expect(controller.scanProgress?.measuredProjects == 40)
        controller.cancelScan()
    }

    @Test("scan does nothing while a cleanup is running")
    func noScanDuringCleanup() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: root, projects: ["one"])))
        let (controller, log) = makeController(script, defaults: defaults)
        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning })

        var cleanupRunning = true
        controller.canStartScan = { !cleanupRunning }
        controller.scan()

        #expect(controller.isScanning == false)
        #expect(log.blockedByCleanupCount == 1)
        cleanupRunning = false
    }

    @Test("the root and the home folder count as broad roots; project folders don't")
    func broadRoots() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        #expect(ScanController.isBroadRoot(URL(fileURLWithPath: "/"), home: home))
        #expect(ScanController.isBroadRoot(URL(fileURLWithPath: "/Users/tester/"), home: home))
        #expect(ScanController.isBroadRoot(URL(fileURLWithPath: "/Users/tester/Developer"), home: home) == false)
    }

    @Test("a broad root is reported before the scan runs, and the scan proceeds")
    func broadRootEventIsEmitted() async throws {
        let defaults = TemporaryDefaults()
        let folder = try TemporaryFolder()
        defer { folder.remove(); defaults.remove() }
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: folder.url, projects: [])))
        let controller = ScanController(
            rootStore: ProjectRootStore(defaults: defaults.defaults),
            work: script.work,
            homeDirectory: folder.url
        )
        let log = EventLog()
        controller.onEvent = { log.events.append($0) }

        controller.selectRoot(folder.url)

        #expect(log.broadRootCount == 1)
        #expect(await eventually { !controller.isScanning })
        #expect(log.completedRoots.count == 1)
    }

    @Test("cached results show immediately with their saved date, and a live scan replaces them")
    func cachedResultsShowUntilLiveResultsArrive() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let savedAt = Date(timeIntervalSince1970: 1_760_000_000)
        let gate = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.finishAfter(gate, Fixtures.result(for: root, projects: ["fresh"])))
        // A saved root, as on relaunch.
        try ProjectRootStore(defaults: defaults.defaults).save(root: root)
        let (controller, _) = makeController(script, defaults: defaults)
        #expect(controller.root?.standardizedFileURL.path == root.standardizedFileURL.path)

        #expect(controller.showCachedResults(Fixtures.result(for: root, projects: ["cached"]), savedAt: savedAt))
        #expect(controller.projects.map(\.repositoryName) == ["cached"])
        #expect(controller.lastScannedAt == savedAt)

        controller.scan()
        #expect(controller.projects.map(\.repositoryName) == ["cached"], "cached rows stay until live results arrive")
        await gate.open()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["fresh"])
        #expect(controller.lastScannedAt != savedAt)
    }

    @Test("switching folders while the old scan is mid-measure drops its live rows at once, for A→B→C too")
    func switchingMidScanDropsLiveRows() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let rootC = try folder.child("C")
        let liveA = Fixtures.project("live-a", under: rootA)
        let liveB = Fixtures.project("live-b", under: rootB)
        let gateC = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.reportThenRunUntilCancelled([Fixtures.progress(latest: liveA, measured: 1)]))
        script.enqueue(.reportThenRunUntilCancelled([Fixtures.progress(latest: liveB, measured: 1)]))
        script.enqueue(.finishAfter(gateC, Fixtures.result(for: rootC, projects: ["c1"])))
        // First launch: nothing was showing before A, so no root was known for the live rows.
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(rootA)
        #expect(await eventually { controller.projects.map(\.id) == [liveA.id] }, "A's live row was drained")

        controller.selectRoot(rootB)
        #expect(controller.projects.isEmpty, "A's live rows must disappear immediately")
        #expect(controller.repositories.isEmpty)
        #expect(await eventually { controller.projects.map(\.id) == [liveB.id] }, "only B's rows appear")

        controller.selectRoot(rootC)
        #expect(controller.projects.isEmpty, "B's live rows must disappear immediately")
        await gateC.open()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["c1"])
    }

    @Test("cancelling a scan with nothing to restore reports that nothing was restored")
    func cancelWithNothingToRestore() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let script = ScriptedScanWork()
        script.enqueue(.reportThenRunUntilCancelled([Fixtures.progress(latest: Fixtures.project("live", under: rootA), measured: 1)]))
        script.enqueue(.finish(Fixtures.result(for: rootA, projects: ["a1"])))
        script.enqueue(.reportThenRunUntilCancelled([Fixtures.progress(latest: Fixtures.project("live", under: rootB), measured: 1)]))
        let (controller, log) = makeController(script, defaults: defaults)

        // A first scan cancelled: nothing showed before it.
        controller.selectRoot(rootA)
        #expect(await eventually { !controller.projects.isEmpty })
        controller.cancelScan()
        #expect(controller.projects.isEmpty)
        #expect(log.cancelRestoredPrevious == [false], "AppModel then says only \"Scan canceled.\"")

        // A's results, then a switch to B cancelled: A's rows are another folder's, so nothing is restored.
        controller.scan()
        #expect(await eventually { !controller.isScanning && controller.projects.count == 1 })
        controller.selectRoot(rootB)
        #expect(await eventually { !controller.projects.isEmpty })
        controller.cancelScan()
        #expect(controller.projects.isEmpty)
        #expect(controller.repositories.isEmpty)
        #expect(controller.lastScannedAt == nil)
        #expect(log.cancelRestoredPrevious == [false, false])
    }

    @Test("a failed scan leaves no partial rows: the folder's previous results come back and progress resets")
    func failureRestoresPreviousResults() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let previous = Fixtures.result(for: root, projects: ["kept"])
        let gate = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.finish(previous))
        script.enqueue(.reportThenFailAfter([Fixtures.progress(latest: Fixtures.project("partial", under: root), measured: 1)], gate))
        let (controller, log) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 1 })
        controller.scan()
        #expect(await eventually { controller.projects.count == 2 }, "the partial row was drained")
        await gate.open()

        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects == previous.projects)
        #expect(controller.scanIssues == previous.issues)
        #expect(controller.scanProgress == nil)
        #expect(log.failureCount == 1)
    }

    @Test("a cache that loads after a scan completed is refused and never moves lastScannedAt back")
    func lateCacheIsRefused() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let fresh = Fixtures.result(for: root, projects: ["fresh"], scannedAt: Date(timeIntervalSince1970: 1_770_000_000))
        let script = ScriptedScanWork()
        script.enqueue(.finish(fresh))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning })
        let applied = controller.showCachedResults(Fixtures.result(for: root, projects: ["stale"]), savedAt: Date(timeIntervalSince1970: 1_760_000_000))

        #expect(applied == false)
        #expect(controller.projects.map(\.repositoryName) == ["fresh"])
        #expect(controller.lastScannedAt == fresh.scannedAt)
    }

    @Test("a cache that loads while a scan runs is refused")
    func cacheDuringScanIsRefused() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let gate = AsyncGate()
        let script = ScriptedScanWork()
        script.enqueue(.finishAfter(gate, Fixtures.result(for: root, projects: ["fresh"])))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(controller.showCachedResults(Fixtures.result(for: root, projects: ["stale"]), savedAt: Date()) == false)
        await gate.open()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["fresh"])
    }

    @Test("after a scan completes, projectUsage is swept off the main actor and published keyed by project id")
    func projectUsageSweepsAfterScanCompletes() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        // A real, empty folder: no process has its working directory here, so the sweep is deterministically `.free`.
        let projectPath = try folder.child("Projects/idle")
        let project = ProjectRecord(
            id: "Projects/idle",
            repositoryName: "idle",
            branchName: "main",
            path: projectPath,
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSince1970: 1_700_000_000),
            state: .active,
            totalBytes: 1_024,
            reclaimableBytes: 512
        )
        let result = ScanResult(
            root: root,
            scannedAt: Date(timeIntervalSince1970: 1_750_000_000),
            repositories: [],
            projects: [project],
            issues: []
        )
        let script = ScriptedScanWork()
        script.enqueue(.finish(result))
        let (controller, _) = makeController(script, defaults: defaults)

        #expect(controller.projectUsage.isEmpty)
        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 1 })
        #expect(await eventually { controller.projectUsage[project.id] == .free })
    }

    @Test("refreshing usage for a subset merges into projectUsage without touching entries for other projects")
    func refreshProjectUsageMergesWithoutClearingOthers() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("Projects")
        let pathA = try folder.child("Projects/a")
        let pathB = try folder.child("Projects/b")
        let projectA = ProjectRecord(
            id: "Projects/a", repositoryName: "a", branchName: "main", path: pathA,
            packageManager: .npm, lastSourceActivity: Date(timeIntervalSince1970: 1_700_000_000),
            state: .active, totalBytes: 1_024, reclaimableBytes: 512
        )
        let projectB = ProjectRecord(
            id: "Projects/b", repositoryName: "b", branchName: "main", path: pathB,
            packageManager: .npm, lastSourceActivity: Date(timeIntervalSince1970: 1_700_000_000),
            state: .active, totalBytes: 1_024, reclaimableBytes: 512
        )
        let result = ScanResult(
            root: root,
            scannedAt: Date(timeIntervalSince1970: 1_750_000_000),
            repositories: [],
            projects: [projectA, projectB],
            issues: []
        )
        let script = ScriptedScanWork()
        script.enqueue(.finish(result))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(root)
        #expect(await eventually { controller.projectUsage[projectA.id] == .free && controller.projectUsage[projectB.id] == .free })

        // Refreshing only A must not remove B's already-known usage.
        controller.refreshProjectUsage(for: [projectA])
        #expect(await eventually { controller.projectUsage[projectA.id] == .free })
        #expect(controller.projectUsage[projectB.id] == .free)
    }
}

@MainActor
final class EventLog {
    var events: [ScanController.Event] = []

    var completedRoots: [URL] {
        events.compactMap { if case .completed(_, let root) = $0 { root } else { nil } }
    }

    var cancelledRoots: [URL] {
        events.compactMap { if case .cancelled(let root, _) = $0 { root } else { nil } }
    }

    var cancelRestoredPrevious: [Bool] {
        events.compactMap { if case .cancelled(_, let restored) = $0 { restored } else { nil } }
    }

    var failureCount: Int {
        events.filter { if case .failed = $0 { true } else { false } }.count
    }

    var blockedByCleanupCount: Int {
        events.filter { if case .blockedByCleanup = $0 { true } else { false } }.count
    }

    var broadRootCount: Int {
        events.filter { if case .broadRoot = $0 { true } else { false } }.count
    }
}
