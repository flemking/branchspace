import Foundation
import Testing
@testable import SafetyEngine

@Suite("Process usage detector")
struct ProcessUsageDetectorTests {
    @Test("a process working beneath a project root keeps the project in use")
    func detectsProcessWorkingBeneathProject() throws {
        let fixture = try UsageFixture()
        defer { fixture.remove() }
        let sleeper = try Sleeper(workingDirectory: fixture.project.appendingPathComponent("src"))
        defer { sleeper.stop() }

        let usage = ProcessUsageDetector().waitForUsage(of: fixture.project)

        guard case .inUse(let processes) = usage else {
            Issue.record("Expected the project to be in use, got \(String(describing: usage))")
            return
        }
        let sleep = try #require(processes.first { $0.pid == sleeper.pid })
        #expect(sleep.name == "sleep")
        #expect(sleep.workingDirectory == fixture.canonicalPath(of: fixture.project.appendingPathComponent("src")))
    }

    @Test("a sibling folder sharing the project's name prefix stays free")
    func siblingWithSharedPrefixIsFree() throws {
        let fixture = try UsageFixture()
        defer { fixture.remove() }
        let sleeper = try Sleeper(workingDirectory: fixture.project)
        defer { sleeper.stop() }

        let detector = ProcessUsageDetector()
        let usage = detector.waitForUsage(of: fixture.project)
        guard case .inUse = usage else {
            Issue.record("Expected the project to be in use, got \(String(describing: usage))")
            return
        }

        let results = detector.usage(for: [fixture.project, fixture.sibling])
        #expect(results[fixture.sibling] == .free)
        if case .inUse = results[fixture.project] {} else {
            Issue.record("Expected the project to stay in use, got \(String(describing: results[fixture.project]))")
        }
    }

    @Test("a /var root matches a process the kernel reports under /private/var")
    func canonicalizesBothSides() throws {
        let fixture = try UsageFixture()
        defer { fixture.remove() }
        let canonicalProject = fixture.canonicalPath(of: fixture.project)
        try #require(canonicalProject.hasPrefix("/private/var/"))
        let varSpelling = URL(fileURLWithPath: String(canonicalProject.dropFirst("/private".count)), isDirectory: true)
        let sleeper = try Sleeper(workingDirectory: fixture.project)
        defer { sleeper.stop() }

        let usage = ProcessUsageDetector().waitForUsage(of: varSpelling)

        guard case .inUse(let processes) = usage else {
            Issue.record("Expected the /var spelling to be in use, got \(String(describing: usage))")
            return
        }
        let sleep = try #require(processes.first { $0.pid == sleeper.pid })
        #expect(sleep.workingDirectory == canonicalProject)
    }

    @Test("a failed process listing makes every project unknown")
    func listingFailureFailsClosed() {
        let roots = [URL(fileURLWithPath: "/"), FileManager.default.temporaryDirectory]
        let detector = ProcessUsageDetector(source: FakeProcessSource(snapshot: nil), ownPID: 900)

        let results = detector.usage(for: roots)

        #expect(results.count == roots.count)
        for root in roots {
            #expect(results[root] == .unknown(reason: "Couldn't list running processes, so BranchSpace can't confirm this project is idle."))
        }
    }

    @Test("a listing that holds only BranchSpace and its ancestors is treated as a failed listing")
    func listingOfOnlyOurselvesFailsClosed() {
        let root = FileManager.default.temporaryDirectory
        let source = FakeProcessSource(
            snapshot: ProcessSnapshot(processes: [ProcessUsage(pid: 900, name: "branchspace", workingDirectory: "/")], uninspectableCount: 0),
            parents: [900: 1]
        )

        let results = ProcessUsageDetector(source: source, ownPID: 900).usage(for: [root])

        #expect(results[root] == .unknown(reason: "Couldn't list running processes, so BranchSpace can't confirm this project is idle."))
    }

    @Test("processes that couldn't be inspected keep otherwise idle projects unknown")
    func uninspectableProcessesFailClosed() throws {
        let fixture = try UsageFixture()
        defer { fixture.remove() }
        let project = fixture.canonicalPath(of: fixture.project)
        let source = FakeProcessSource(
            snapshot: ProcessSnapshot(
                processes: [
                    ProcessUsage(pid: 900, name: "branchspace", workingDirectory: "/"),
                    ProcessUsage(pid: 812, name: "node", workingDirectory: project)
                ],
                uninspectableCount: 2
            ),
            parents: [900: 1]
        )

        let results = ProcessUsageDetector(source: source, ownPID: 900).usage(for: [fixture.project, fixture.sibling])

        #expect(results[fixture.project] == .inUse([ProcessUsage(pid: 812, name: "node", workingDirectory: project)]))
        #expect(results[fixture.sibling] == .unknown(reason: "Couldn't inspect 2 running processes, so BranchSpace can't confirm this project is idle."))
    }

    @Test("BranchSpace and its ancestor shells never count as using a project")
    func ownProcessAndAncestorsAreExcluded() throws {
        let fixture = try UsageFixture()
        defer { fixture.remove() }
        let project = fixture.canonicalPath(of: fixture.project)
        let source = FakeProcessSource(
            snapshot: ProcessSnapshot(
                processes: [
                    ProcessUsage(pid: 900, name: "branchspace", workingDirectory: project),
                    ProcessUsage(pid: 800, name: "zsh", workingDirectory: project),
                    ProcessUsage(pid: 700, name: "login", workingDirectory: project),
                    ProcessUsage(pid: 650, name: "Finder", workingDirectory: "/")
                ],
                uninspectableCount: 0
            ),
            parents: [900: 800, 800: 700, 700: 1]
        )

        let results = ProcessUsageDetector(source: source, ownPID: 900).usage(for: [fixture.project])

        #expect(results[fixture.project] == .free)
    }

    @Test("the ancestor walk follows parents up to launchd")
    func ancestorWalkStopsAtLaunchd() {
        let parents: [Int32: Int32] = [900: 800, 800: 700, 700: 1]

        #expect(ProcessAncestry.selfAndAncestors(of: 900) { parents[$0] } == [900, 800, 700])
    }

    @Test("the ancestor walk stops on a cycle or an unknown parent")
    func ancestorWalkStopsOnCyclesAndGaps() {
        let cyclic: [Int32: Int32] = [900: 800, 800: 900]
        let gap: [Int32: Int32] = [900: 800]

        #expect(ProcessAncestry.selfAndAncestors(of: 900) { cyclic[$0] } == [900, 800])
        #expect(ProcessAncestry.selfAndAncestors(of: 900) { gap[$0] } == [900, 800])
    }
}

private struct FakeProcessSource: ProcessSource {
    let snapshot: ProcessSnapshot?
    var parents: [Int32: Int32] = [:]

    func takeSnapshot() -> ProcessSnapshot? { snapshot }
    func parentPID(of pid: Int32) -> Int32? { parents[pid] }
}

/// `<temp>/branchspace-usage-<uuid>/fixture` and its prefix-sharing sibling `fixture-2`.
private struct UsageFixture {
    let container: URL
    let project: URL
    let sibling: URL

    init() throws {
        container = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-usage-\(UUID().uuidString)", isDirectory: true)
        project = container.appendingPathComponent("fixture", isDirectory: true)
        sibling = container.appendingPathComponent("fixture-2", isDirectory: true)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
    }

    func canonicalPath(of url: URL) -> String {
        guard let resolved = realpath(url.path, nil) else { return url.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    func remove() {
        try? FileManager.default.removeItem(at: container)
    }
}

/// A `/bin/sleep 30` child working in a given folder. Always call `stop()` (via `defer`).
private final class Sleeper {
    private let process = Process()

    var pid: Int32 { process.processIdentifier }

    init(workingDirectory: URL) throws {
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        process.currentDirectoryURL = workingDirectory
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func stop() {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }
}

private extension ProcessUsageDetector {
    /// Sweeps until `root` shows as in use (or about two seconds pass), then returns the last answer.
    func waitForUsage(of root: URL) -> ProjectUsage? {
        var usage: ProjectUsage?
        for _ in 0..<100 {
            usage = self.usage(for: [root])[root]
            if case .inUse = usage { return usage }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return usage
    }
}
