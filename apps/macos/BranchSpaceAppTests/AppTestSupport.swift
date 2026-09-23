import Foundation
import BranchSpaceModels
import ScannerCore
@testable import BranchSpaceApp

/// A throwaway folder under the temporary directory, removed by `remove()`.
struct TemporaryFolder {
    let url: URL

    init(_ name: String = "branchspace-app") throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func child(_ name: String) throws -> URL {
        let child = url.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        return child
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// A private `UserDefaults` suite, removed by `remove()`, so tests never touch the app's real preferences.
///
/// The suite name is an absolute path, which CFPreferences treats as a file domain: its plist lives in a
/// throwaway folder under the temporary directory instead of ~/Library/Preferences. A named suite there
/// leaks one plist per test, because cfprefsd writes the emptied domain back to disk asynchronously,
/// after any attempt to delete it.
struct TemporaryDefaults {
    private let folder: URL
    let suiteName: String
    var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    init() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suiteName = folder.appendingPathComponent("defaults").path
    }

    func remove() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        CFPreferencesAppSynchronize(suiteName as CFString)
        try? FileManager.default.removeItem(at: folder)
    }
}

enum Fixtures {
    static func project(_ name: String, under root: URL) -> ProjectRecord {
        ProjectRecord(
            id: "\(root.lastPathComponent)/\(name)",
            repositoryName: name,
            branchName: "main",
            path: root.appendingPathComponent(name, isDirectory: true),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSince1970: 1_700_000_000),
            state: .active,
            totalBytes: 1_024,
            reclaimableBytes: 512
        )
    }

    static func result(for root: URL, projects names: [String], scannedAt: Date = Date(timeIntervalSince1970: 1_750_000_000)) -> ScanResult {
        let projects = names.map { project($0, under: root) }
        let repositories = names.map { name in
            RepositoryRecord(id: "repo-\(name)", repositoryName: name, root: root.appendingPathComponent(name), worktrees: [])
        }
        return ScanResult(
            root: root,
            scannedAt: scannedAt,
            repositories: repositories,
            projects: projects,
            issues: [ScanIssue(path: root, kind: .unreadable, message: "fixture issue for \(root.lastPathComponent)")]
        )
    }

    static func progress(latest project: ProjectRecord?, measured: Int, total: Int = 10) -> ScanProgress {
        ScanProgress(
            phase: .measuring,
            discoveredRepositories: total,
            totalRepositories: total,
            measuredProjects: measured,
            totalProjects: total,
            latestProject: project
        )
    }
}

/// Waits (polling the main actor) until `condition` holds or `timeout` passes; returns whether it held.
@MainActor
func eventually(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

// MARK: - Scripted scans

/// A one-shot gate the scripted work awaits without blocking a thread: `open()` resumes every waiter, now and later.
actor AsyncGate {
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

struct ScriptedFailure: Error {}

/// Scan work the test scripts one call at a time: each `scan()` takes the next step. Nothing here blocks a
/// cooperative-pool thread: waits are `await`s, so the tests can't starve on a machine with few cores.
final class ScriptedScanWork: @unchecked Sendable {
    enum Step {
        /// Returns at once.
        case finish(ScanResult)
        /// Waits until `gate` opens, then returns — ignoring cancellation, like an engine that finishes late.
        case finishAfter(AsyncGate, ScanResult)
        /// Reports `progress`, then works until `isCancelled` turns true and throws `CancellationError`.
        case reportThenRunUntilCancelled([ScanProgress])
        /// Reports `progress`, waits until `gate` opens, then throws.
        case reportThenFailAfter([ScanProgress], AsyncGate)
        /// Reports each of `progress` `interval` apart, like a real scan streaming rows, then returns `result`.
        case reportSlowly([ScanProgress], every: Duration, then: ScanResult)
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
            case .reportSlowly(let events, let interval, let result):
                for event in events {
                    if isCancelled() { throw CancellationError() }
                    progress(event)
                    try? await Task.sleep(for: interval)
                }
                lock.withLock { returnedCount += 1 }
                return ScanController.ScanOutput(result: result, recommendations: [])
            }
        }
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
