import Foundation
import Testing
import BranchSpaceTestSupport
import ScannerCore
import SafetyEngine
import BranchSpaceModels
import BranchSpacePersistence
@testable import BranchSpaceCLICore

@Suite("Argument parsing")
struct ArgumentParsingTests {
    @Test("the path is the first non-flag token after the command")
    func pathFollowsCommand() throws {
        let parsed = try parseArguments(["apply", "--confirm", "/tmp/x"], allowedFlags: ["--confirm", "--hibernate"])
        #expect(parsed.path == URL(fileURLWithPath: "/tmp/x").standardizedFileURL)
        #expect(parsed.flags == ["--confirm"])
    }

    @Test("an unrecognized flag is an error")
    func unknownFlagErrors() {
        #expect(throws: ArgumentError.unknownFlag("--bogus")) {
            _ = try parseArguments(["apply", "--bogus", "/tmp/x"], allowedFlags: ["--confirm"])
        }
    }

    @Test("a missing path is an error")
    func missingPathErrors() {
        #expect(throws: ArgumentError.pathRequired) {
            _ = try parseArguments(["apply", "--confirm"], allowedFlags: ["--confirm"])
        }
    }
}

@Suite("CLI apply")
struct CLIApplyTests {
    @Test("a project in use is skipped, the other is cleaned, exit code 2")
    func skipsProjectInUse() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        let processes = [ProcessUsage(pid: 812, name: "node", workingDirectory: fixture.twoRoot.path)]
        deps.usage = { _ in [fixture.oneRoot: .free, fixture.twoRoot: .inUse(processes)] }
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--confirm", fixture.root.path], dependencies: deps)

        #expect(code == 2)
        let receipts = try output.decodeReceipts()
        #expect(receipts.count == 1)
        #expect(receipts[0].projectID == fixture.oneProject.id)
        #expect(receipts[0].status == .completed)
        #expect(trash.trashed == [fixture.candidatePath(fixture.oneRoot, "node_modules")])
        let expectedSkip = "skipped \(fixture.label(for: fixture.twoProject)): \(SafetyEngineError.projectInUse(processes).localizedDescription)"
        #expect(output.stderrLines.contains(expectedSkip))
    }

    @Test("a project that starts running after the initial sweep is still caught by the per-project re-check")
    func reSweepsBeforeEachProjectsOwnCleanup() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        let processes = [ProcessUsage(pid: 812, name: "node", workingDirectory: fixture.twoRoot.path)]
        deps.usage = { roots in
            // The upfront sweep (covering every project at once) still sees both as free; only the fresh
            // sweep `applyOne` takes right before project two's own cleanup sees the process that started
            // in between.
            if roots == [fixture.twoRoot] { return [fixture.twoRoot: .inUse(processes)] }
            return [fixture.oneRoot: .free, fixture.twoRoot: .free]
        }
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--confirm", fixture.root.path], dependencies: deps)

        #expect(code == 2)
        let receipts = try output.decodeReceipts()
        #expect(receipts.count == 1)
        #expect(receipts[0].projectID == fixture.oneProject.id)
        #expect(receipts[0].status == .completed)
        #expect(trash.trashed == [fixture.candidatePath(fixture.oneRoot, "node_modules")])
        let expectedError = "error \(fixture.label(for: fixture.twoProject)): \(SafetyEngineError.projectInUse(processes).localizedDescription)"
        #expect(output.stderrLines.contains(expectedError))
    }

    @Test("every project completed ⇒ exit code 0")
    func everyProjectCompleted() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        deps.usage = { _ in [fixture.oneRoot: .free, fixture.twoRoot: .free] }
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--confirm", fixture.root.path], dependencies: deps)

        #expect(code == 0)
        let receipts = try output.decodeReceipts()
        #expect(receipts.count == 2)
        #expect(receipts.allSatisfy { $0.status == .completed })
        #expect(Set(trash.trashed) == [
            fixture.candidatePath(fixture.oneRoot, "node_modules"),
            fixture.candidatePath(fixture.twoRoot, "node_modules")
        ])
        #expect(output.stderrLines.isEmpty)
    }

    @Test("a finalize failure is reported as a dedicated warning, not folded into an error line, and counts as an issue")
    func finalizeFailureIsReportedAsWarning() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        deps.usage = { _ in [fixture.oneRoot: .free, fixture.twoRoot: .free] }
        let dbURL = fixture.root.appendingPathComponent("history.sqlite")
        deps.historyStore = { try FailingFinalizeStore(inner: SQLiteStore(url: dbURL)) }
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--confirm", fixture.root.path], dependencies: deps)

        #expect(code == 2)
        let receipts = try output.decodeReceipts()
        #expect(receipts.count == 2)
        #expect(receipts.allSatisfy { $0.status == .completed })
        #expect(trash.trashed.count == 2)
        for project in [fixture.oneProject, fixture.twoProject] {
            let expectedWarning = "warning: \(fixture.label(for: project)): couldn't finalize the receipt (database is locked). The receipt stays open in History."
            #expect(output.stderrLines.contains(expectedWarning))
        }
        #expect(output.stderrLines.allSatisfy { !$0.hasPrefix("error ") })
    }

    @Test("--hibernate is refused, exit code 1, nothing changed")
    func hibernateRefused() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        deps.usage = { _ in [fixture.oneRoot: .free, fixture.twoRoot: .free] }
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--hibernate", "--confirm", fixture.root.path], dependencies: deps)

        #expect(code == 1)
        #expect(output.stderrLines == ["Hibernation arrives with BranchSpace Pro; nothing was changed."])
        #expect(trash.trashed.isEmpty)
        #expect(output.stdoutLines.isEmpty)
    }

    @Test("apply without --confirm is refused, exit code 1")
    func confirmRequired() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", fixture.root.path], dependencies: deps)

        #expect(code == 1)
        #expect(trash.trashed.isEmpty)
    }

    @Test("an unknown flag is refused, exit code 1")
    func unknownFlagRefused() async throws {
        let fixture = try TwoProjectFixture()
        defer { fixture.remove() }
        let trash = TrashCalls()
        var deps = fixture.dependencies(trash: trash)
        let output = CapturedOutput()
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["apply", "--confirm", "--bogus", fixture.root.path], dependencies: deps)

        #expect(code == 1)
        #expect(trash.trashed.isEmpty)
    }
}

@Suite("CLI wake")
struct CLIWakeTests {
    @Test("a project with an unknown package manager is skipped, the other is included, exit code 0")
    func skipsUnknownPackageManager() async throws {
        let fixture = try PackageManagerFixture()
        defer { fixture.remove() }
        let output = CapturedOutput()
        var deps = CLIDependencies.live(historyStoreURL: fixture.root.appendingPathComponent("history.sqlite"))
        deps.io = output.io

        let code = await BranchSpaceCLICore.run(arguments: ["wake", fixture.root.path], dependencies: deps)

        #expect(code == 0)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let plans = try decoder.decode([WakePlan].self, from: Data(output.stdoutLines.joined().utf8))
        #expect(plans.count == 1)
        #expect(plans[0].workingDirectory == fixture.jsRoot)
        let expectedSkip = "skipped \(fixture.label(for: fixture.otherProject)): no lockfile-compatible install command"
        #expect(output.stderrLines.contains(expectedSkip))
    }
}

/// The project in `scanned` whose path is `root`, once standardized.
private func project(in scanned: ScanResult, at root: URL) -> ProjectRecord? {
    let target = root.standardizedFileURL
    return scanned.projects.first { $0.path.standardizedFileURL == target }
}

// MARK: - Shared test support

/// Captures a command's stdout and stderr lines instead of writing to the real console.
private final class CapturedOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var _stdout: [String] = []
    private var _stderr: [String] = []

    var stdoutLines: [String] { lock.withLock { _stdout } }
    var stderrLines: [String] { lock.withLock { _stderr } }

    var io: CLIIO {
        CLIIO(
            stdout: { [self] line in lock.withLock { _stdout.append(line) } },
            stderr: { [self] line in lock.withLock { _stderr.append(line) } }
        )
    }

    /// Decodes stdout as the single JSON array of receipts a successful `apply` prints.
    func decodeReceipts() throws -> [CleanupReceipt] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([CleanupReceipt].self, from: Data(stdoutLines.joined().utf8))
    }
}

/// Records every URL the CLI asked to trash. Never touches the real Trash.
private final class TrashCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var _trashed: [URL] = []

    var trashed: [URL] { lock.withLock { _trashed } }

    func record(_ url: URL) -> TrashedItem {
        lock.withLock { _trashed.append(url) }
        return TrashedItem(url: URL(fileURLWithPath: "/fake-trash").appendingPathComponent(url.lastPathComponent), device: 1, inode: 2)
    }
}

/// Wraps a real, hermetic `SQLiteStore` but makes `finalizeReceipt` always fail — so a test can exercise the
/// CLI's finalize-failure reporting without reaching into SQLite internals. Every other call is forwarded to the
/// real store, so `insertPlannedReceipt`/`appendResult` still behave normally.
private final class FailingFinalizeStore: CLIHistoryStoring, @unchecked Sendable {
    struct FinalizeFailure: Error, LocalizedError {
        var errorDescription: String? { "database is locked" }
    }

    private let inner: SQLiteStore

    init(inner: SQLiteStore) {
        self.inner = inner
    }

    func save(scan: ScanSnapshot) throws { try inner.save(scan: scan) }
    func insertPlannedReceipt(_ receipt: CleanupReceipt) throws { try inner.insertPlannedReceipt(receipt) }
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) throws {
        try inner.appendResult(receiptID: receiptID, ordinal: ordinal, result: result)
    }
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) throws {
        throw FinalizeFailure()
    }
    func save(manifest: CleanupManifest) throws { try inner.save(manifest: manifest) }
}

/// Two hermetic Git projects, each with an eligible `node_modules` folder, under one scan root.
private struct TwoProjectFixture {
    let root: URL
    let oneRoot: URL
    let twoRoot: URL
    let oneProject: ProjectRecord
    let twoProject: ProjectRecord

    init() throws {
        root = try Self.canonicalTemporaryDirectory("branchspace-cli-apply")
        oneRoot = root.appendingPathComponent("one", isDirectory: true)
        twoRoot = root.appendingPathComponent("two", isDirectory: true)
        try ShellGitRepository.create(at: oneRoot)
        try ShellGitRepository.write("node_modules/pkg.js", in: oneRoot)
        try ShellGitRepository.create(at: twoRoot)
        try ShellGitRepository.write("node_modules/pkg.js", in: twoRoot)

        let scanned = try ProjectScanner().scan(root: root)
        oneProject = try #require(project(in: scanned, at: oneRoot))
        twoProject = try #require(project(in: scanned, at: twoRoot))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func label(for project: ProjectRecord) -> String {
        "\(project.repositoryName) / \(project.branchName)"
    }

    /// `projectRoot/name`, resolved exactly as `SafetyPolicy` resolves a candidate — `resolvingSymlinksInPath()`
    /// quietly strips the `/private` prefix macOS's temp directory carries, so the fixture's own canonicalized
    /// root no longer matches a candidate path string-for-string without going through the same resolution.
    func candidatePath(_ projectRoot: URL, _ name: String) -> URL {
        projectRoot.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
    }

    /// Live dependencies pointed at a temp history database under this fixture's root, with the given trash
    /// recorder injected and `remove` a no-op — so tests never touch the real Trash or the real history DB.
    func dependencies(trash: TrashCalls) -> CLIDependencies {
        var deps = CLIDependencies.live(historyStoreURL: root.appendingPathComponent("history.sqlite"))
        deps.trash = { url in trash.record(url) }
        deps.remove = { _ in }
        return deps
    }

    fileprivate static func canonicalTemporaryDirectory(_ prefix: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let resolved = try #require(realpath(directory.path, nil))
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }
}

/// One npm project and one project with no recognizable package manager, under one scan root.
private struct PackageManagerFixture {
    let root: URL
    let jsRoot: URL
    let otherRoot: URL
    let otherProject: ProjectRecord

    init() throws {
        root = try TwoProjectFixture.canonicalTemporaryDirectory("branchspace-cli-wake")
        jsRoot = root.appendingPathComponent("js", isDirectory: true)
        otherRoot = root.appendingPathComponent("other", isDirectory: true)
        try ShellGitRepository.create(at: jsRoot)
        try ShellGitRepository.write("package-lock.json", text: "{}\n", in: jsRoot)
        try ShellGitRepository.commit(["package-lock.json"], at: jsRoot)
        try ShellGitRepository.create(at: otherRoot)

        let scanned = try ProjectScanner().scan(root: root)
        otherProject = try #require(project(in: scanned, at: otherRoot))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    func label(for project: ProjectRecord) -> String {
        "\(project.repositoryName) / \(project.branchName)"
    }
}
