import Foundation
import Testing
import BranchSpaceTestSupport
@testable import ScannerCore
@testable import BranchSpaceModels
@testable import GitEngine

@Suite("Scanner core")
struct ScannerCoreTests {
    @Test("scanner detects project metadata and package manager")
    func scansProjectMetadata() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try Data("{}".utf8).write(to: root.appendingPathComponent("package.json"))
        try Data("lock".utf8).write(to: root.appendingPathComponent("pnpm-lock.yaml"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)

        let result = try ProjectScanner().scan(root: root)

        #expect(result.projects.count == 1)
        #expect(result.projects.first?.packageManager == .pnpm)
        #expect(result.projects.first?.generatedPaths.contains { $0.lastPathComponent == "node_modules" } == true)
        #expect((result.projects.first?.logicalBytes ?? 0) > 0)
        #expect((result.projects.first?.allocatedBytes ?? 0) > 0)
        #expect(result.projects.first?.gitState == .unknown(reason: "Not a Git working tree"))
    }

    @Test("scanner discovers repositories nested inside a selected development folder")
    func scansNestedRepository() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-nested-scan-\(UUID().uuidString)")
        let repositoryRoot = root.appendingPathComponent("GitHub/fixture-repository", isDirectory: true)
        try ShellGitRepository.create(at: repositoryRoot)
        defer { try? FileManager.default.removeItem(at: root) }

        let result = try ProjectScanner().scan(root: root)

        #expect(result.repositories.count == 1)
        #expect(result.projects.count == 1)
        #expect(result.projects.first?.repositoryName == "fixture-repository")
        #expect(result.projects.first?.path.standardizedFileURL == repositoryRoot.standardizedFileURL)
        #expect(result.projects.first?.gitState == .clean)
    }

    @Test("scanner records uncommitted changes as a dirty Git state")
    func recordsDirtyGitState() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-dirty-scan-\(UUID().uuidString)")
        let repositoryRoot = root.appendingPathComponent("fixture-repository", isDirectory: true)
        try ShellGitRepository.create(at: repositoryRoot)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("# Fixture with uncommitted edits\n".utf8).write(to: repositoryRoot.appendingPathComponent("README.md"))

        let result = try ProjectScanner().scan(root: root)

        #expect(result.projects.count == 1)
        #expect(result.projects.first?.gitState == .dirty)
    }

    @Test("stale linked worktrees become non-blocking scan issues")
    func reportsMissingLinkedWorktreeWithoutFailingScan() throws {
        let root = try canonicalTemporaryDirectory("branchspace-stale-worktree")
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        let staleWorktree = root.appendingPathComponent("worktrees/data-pipeline", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try ShellGitRepository.create(at: repository)
        let runner = GitCommandRunner()
        _ = try runner.run(arguments: ["worktree", "add", "-q", "--detach", staleWorktree.path], at: repository)
        try FileManager.default.removeItem(at: staleWorktree)

        let result = try ProjectScanner().scan(root: root)

        #expect(result.projects.count == 1)
        #expect(result.projects.first?.path.standardizedFileURL == repository.standardizedFileURL)
        #expect(result.issues.count == 1)
        #expect(result.issues.first?.path.standardizedFileURL == URL(fileURLWithPath: staleWorktree.path).standardizedFileURL)
        #expect(result.issues.first?.kind == .staleWorktree)
        #expect(result.issues.first?.message == "This Git worktree is no longer present on disk. It was skipped and no files were changed.")
    }

    @Test("a repository Git can't read becomes a scan issue and the scan continues")
    func reportsBrokenRepositoryWithoutFailingScan() throws {
        let root = try canonicalTemporaryDirectory("branchspace-broken-repository")
        defer { try? FileManager.default.removeItem(at: root) }
        let healthy = root.appendingPathComponent("healthy", isDirectory: true)
        let broken = root.appendingPathComponent("broken", isDirectory: true)
        try ShellGitRepository.create(at: healthy)
        try ShellGitRepository.create(at: broken)
        try Data("this is not a ref\n".utf8).write(to: broken.appendingPathComponent(".git/HEAD"))

        let result = try ProjectScanner().scan(root: root)

        #expect(result.projects.map(\.repositoryName) == ["healthy"])
        #expect(result.projects.first?.gitState == .clean)
        #expect(result.issues.count == 1)
        #expect(result.issues.first?.kind == .gitFailed)
        #expect(result.issues.first?.path.standardizedFileURL == broken.standardizedFileURL)
    }

    /// A fresh temporary directory with symlinks (`/var` → `/private/var`) resolved, so fixture paths match the
    /// paths Git reports.
    private func canonicalTemporaryDirectory(_ prefix: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let resolved = try #require(realpath(directory.path, nil))
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }
}
