import Foundation
import Testing
import BranchSpaceTestSupport
@testable import ScannerCore
@testable import BranchSpaceModels
@testable import GitEngine
@testable import StorageEngine

/// Counts `isCancelled` checks and reports cancellation from the `threshold`-th check on.
private final class CancellationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var checks = 0
    private var checksAfterCancel = 0
    let threshold: Int

    init(threshold: Int) { self.threshold = threshold }

    var totalChecks: Int { lock.withLock { checks } }
    var checksAfterCancellation: Int { lock.withLock { checksAfterCancel } }

    func check() -> Bool {
        lock.withLock {
            checks += 1
            if checks > threshold { checksAfterCancel += 1 }
            return checks >= threshold
        }
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [ScanProgress] = []
    var all: [ScanProgress] { lock.withLock { events } }
    func append(_ progress: ScanProgress) { lock.withLock { events.append(progress) } }
}

@Suite("Scan cancellation")
struct ScanCancellationTests {
    /// A plain (non-Git) project with many small files spread over a few folders.
    private func makeFixture(files: Int = 240) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-cancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: root.appendingPathComponent("package.json"))
        for folder in 0..<6 {
            let directory = root.appendingPathComponent("src\(folder)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for index in 0..<(files / 6) {
                try Data("file \(index)".utf8).write(to: directory.appendingPathComponent("f\(index).txt"))
            }
        }
        return root
    }

    @Test("a scan that is never cancelled checks isCancelled and still completes")
    func uncancelledScanCompletes() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = CancellationCounter(threshold: .max)

        let result = try ProjectScanner().scan(root: root, isCancelled: { counter.check() })

        #expect(result.projects.count == 1)
        #expect(counter.totalChecks > 240, "the engines should check cancellation for every entry they walk")
    }

    @Test("flipping isCancelled after a few checks throws CancellationError promptly, in every phase",
          arguments: [0.02, 0.4, 0.8])
    func cancellationStopsTheScanPromptly(fraction: Double) throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let baseline = CancellationCounter(threshold: .max)
        _ = try ProjectScanner().scan(root: root, isCancelled: { baseline.check() })
        let threshold = max(3, Int(Double(baseline.totalChecks) * fraction))
        let counter = CancellationCounter(threshold: threshold)
        let progressEvents = ProgressLog()

        var result: ScanResult?
        #expect(throws: CancellationError.self) {
            result = try ProjectScanner().scan(root: root, isCancelled: { counter.check() }) { progress in
                progressEvents.append(progress)
            }
        }

        #expect(result == nil, "a cancelled scan must not return a partial result")
        #expect(counter.checksAfterCancellation <= 2, "the scan should stop at the first check that reports cancellation")
        #expect(progressEvents.all.contains { $0.phase == .completed } == false)
    }

    @Test("an isCancelled that is already true stops the scan before any walking")
    func alreadyCancelled() throws {
        let root = try makeFixture(files: 12)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: CancellationError.self) {
            _ = try ProjectScanner().scan(root: root, isCancelled: { true })
        }
    }

    @Test("storage measurement throws CancellationError when cancelled mid-walk")
    func measurementIsCancellable() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let counter = CancellationCounter(threshold: 10)
        #expect(throws: CancellationError.self) {
            _ = try StorageMeasurer().measure(root: root, isCancelled: { counter.check() })
        }
        #expect(counter.checksAfterCancellation <= 1)
    }

    @Test("discovery reports progress for each repository it finishes")
    func discoveryReportsProgress() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-discovery-progress-\(UUID().uuidString)", isDirectory: true)
        try ShellGitRepository.create(at: root.appendingPathComponent("one", isDirectory: true))
        try ShellGitRepository.create(at: root.appendingPathComponent("two", isDirectory: true))
        defer { try? FileManager.default.removeItem(at: root) }
        let events = ProgressLog()

        _ = try ProjectScanner().scan(root: root, progress: { progress in
            events.append(progress)
        })

        let discovering = events.all.filter { $0.phase == .discovering }.map(\.discoveredRepositories)
        #expect(discovering.contains(1))
        #expect(discovering.contains(2))
        #expect(discovering == discovering.sorted(), "discovered counts only ever increase")
    }

    @Test("discovery is cancellable and throws CancellationError")
    func discoveryIsCancellable() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-discovery-cancel-\(UUID().uuidString)", isDirectory: true)
        try ShellGitRepository.create(at: root.appendingPathComponent("one", isDirectory: true))
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: CancellationError.self) {
            _ = try GitRepositoryDiscoverer().discover(in: root, isCancelled: { true })
        }
    }
}
