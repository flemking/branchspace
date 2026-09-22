import Foundation
import Testing
import BranchSpaceModels
import ProServices
import ScannerCore
@testable import BranchSpaceApp

/// Scan work the test scripts one call at a time: each `scan()` takes the next step.
private final class ScriptedScanWork: @unchecked Sendable {
    enum Step {
        /// Returns at once.
        case finish(ScanResult)
        /// Blocks until `gate` is signalled, then returns — ignoring cancellation, like an engine that finishes late.
        case finishAfter(DispatchSemaphore, ScanResult)
        /// Reports `progress`, then works until `isCancelled` turns true and throws `CancellationError`.
        case reportThenRunUntilCancelled([ScanProgress])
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
                gate.wait()
                lock.withLock { returnedCount += 1 }
                return ScanController.ScanOutput(result: result, recommendations: [])
            case .reportThenRunUntilCancelled(let events):
                events.forEach(progress)
                let deadline = Date().addingTimeInterval(10)
                while !isCancelled(), Date() < deadline { usleep(2_000) }
                if isCancelled() { lock.withLock { cancellationObserved = true } }
                throw CancellationError()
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
        let gateA = DispatchSemaphore(value: 0)
        let gateB = DispatchSemaphore(value: 0)
        let script = ScriptedScanWork()
        script.enqueue(.finishAfter(gateA, Fixtures.result(for: rootA, projects: ["old-a"])))
        script.enqueue(.finishAfter(gateB, Fixtures.result(for: rootB, projects: ["new-b"])))
        let (controller, log) = makeController(script, defaults: defaults)

        controller.selectRoot(rootA)
        controller.selectRoot(rootB)

        // The old scan finishes while the new one is still running: it must change nothing.
        gateA.signal()
        #expect(await eventually { script.returned == 1 })
        try await Task.sleep(for: .milliseconds(250))
        #expect(controller.isScanning, "the old scan must not end the new scan")
        #expect(controller.projects.map(\.repositoryName).contains("old-a") == false)
        #expect(log.completedRoots.isEmpty)

        gateB.signal()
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
        let gateB = DispatchSemaphore(value: 0)
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: rootA, projects: ["a1", "a2"])))
        script.enqueue(.finishAfter(gateB, Fixtures.result(for: rootB, projects: ["b1"])))
        let (controller, _) = makeController(script, defaults: defaults)

        controller.selectRoot(rootA)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 2 })

        controller.selectRoot(rootB)
        #expect(controller.projects.isEmpty)
        #expect(controller.repositories.isEmpty)
        gateB.signal()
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
        let gate = DispatchSemaphore(value: 0)
        let script = ScriptedScanWork()
        script.enqueue(.finishAfter(gate, Fixtures.result(for: root, projects: ["fresh"])))
        // A saved root, as on relaunch.
        try ProjectRootStore(defaults: defaults.defaults).save(root: root)
        let (controller, _) = makeController(script, defaults: defaults)
        #expect(controller.root?.standardizedFileURL.path == root.standardizedFileURL.path)

        controller.showCachedResults(Fixtures.result(for: root, projects: ["cached"]), savedAt: savedAt)
        #expect(controller.projects.map(\.repositoryName) == ["cached"])
        #expect(controller.lastScannedAt == savedAt)

        controller.scan()
        #expect(controller.projects.map(\.repositoryName) == ["cached"], "cached rows stay until live results arrive")
        gate.signal()
        #expect(await eventually { !controller.isScanning })
        #expect(controller.projects.map(\.repositoryName) == ["fresh"])
        #expect(controller.lastScannedAt != savedAt)
    }
}

@MainActor
final class EventLog {
    var events: [ScanController.Event] = []

    var completedRoots: [URL] {
        events.compactMap { if case .completed(_, let root) = $0 { root } else { nil } }
    }

    var cancelledRoots: [URL] {
        events.compactMap { if case .cancelled(let root) = $0 { root } else { nil } }
    }

    var blockedByCleanupCount: Int {
        events.filter { if case .blockedByCleanup = $0 { true } else { false } }.count
    }

    var broadRootCount: Int {
        events.filter { if case .broadRoot = $0 { true } else { false } }.count
    }
}
