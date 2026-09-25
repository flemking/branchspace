import Foundation
import Testing
import BranchSpaceModels
import BranchSpaceTestSupport
@testable import GitEngine

@Suite("Git engine")
struct GitEngineTests {
    @Test("worktree discovery groups linked worktrees by repository")
    func discoversWorktrees() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try ShellGitRepository.create(at: root.appendingPathComponent("repo"))
        let discovered = try GitRepositoryDiscoverer().discover(in: root).repositories

        #expect(discovered.count == 1)
        #expect(discovered.first?.repositoryName == "repo")
        #expect(discovered.first?.worktrees.count == 1)
    }

    @Test("linked worktrees are grouped under one repository")
    func groupsLinkedWorktrees() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-linked-git-\(UUID().uuidString)")
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        let linkedWorktree = root.appendingPathComponent("feature-worktree", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try ShellGitRepository.create(at: repository)
        let runner = GitCommandRunner()
        _ = try runner.run(arguments: ["worktree", "add", "-q", "-b", "feature/payment", linkedWorktree.path], at: repository)

        let discovered = try GitRepositoryDiscoverer().discover(in: root).repositories

        #expect(discovered.count == 1)
        #expect(discovered.first?.worktrees.count == 2)
        #expect(discovered.first?.worktrees.contains { $0.branchName == "feature/payment" } == true)
    }

    @Test("a repository is named after its main worktree, even when a linked worktree is found first")
    func namesRepositoryAfterMainWorktree() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-naming-git-\(UUID().uuidString)")
        let repository = root.appendingPathComponent("storefront", isDirectory: true)
        // Agent tools park worktrees in dot-folders, which a directory walk reaches before the repository itself.
        let agentWorktree = root.appendingPathComponent(".worktrees/storefront/claude-checkout", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try ShellGitRepository.create(at: repository)
        _ = try GitCommandRunner().run(arguments: ["worktree", "add", "-q", "-b", "claude/checkout", agentWorktree.path], at: repository)

        let discovered = try GitRepositoryDiscoverer().discover(in: root).repositories

        #expect(discovered.count == 1)
        #expect(discovered.first?.repositoryName == "storefront")
        #expect(discovered.first.map { CanonicalPath.of($0.root) } == CanonicalPath.of(repository))
        #expect(discovered.first?.worktrees.count == 2)
    }

    @Test("status output larger than a pipe buffer does not deadlock discovery")
    func largeStatusOutputCompletes() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-large-output-\(UUID().uuidString)")
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ShellGitRepository.create(at: repository)

        // 3,000 untracked files with ~100-character names: `status --porcelain -z` prints well over 256 KB.
        let padding = String(repeating: "x", count: 80)
        for index in 0..<3_000 {
            let name = "untracked-\(String(format: "%05d", index))-\(padding).txt"
            try Data().write(to: repository.appendingPathComponent(name))
        }

        let status = try GitCommandRunner().run(arguments: ["status", "--porcelain", "-z"], at: repository)
        #expect(status.utf8.count > 256 * 1024)

        let discovery = try GitRepositoryDiscoverer().discover(in: root)
        #expect(discovery.failures.isEmpty)
        #expect(discovery.repositories.first?.worktrees.first?.gitState == .dirty)
    }

    @Test("a program that outlives its timeout is stopped and reported")
    func timesOut() throws {
        let runner = GitCommandRunner(executableURL: URL(fileURLWithPath: "/bin/sleep"))
        let started = Date()

        #expect(throws: GitEngineError.timedOut(command: "sleep 5")) {
            try runner.execute(["5"], at: FileManager.default.temporaryDirectory, timeout: 0.5)
        }
        #expect(Date().timeIntervalSince(started) < 2)
    }

    @Test("a non-zero exit is returned as a result, not thrown")
    func nonZeroExitIsAResult() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-exit-status-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try ShellGitRepository.create(at: root)

        let result = try GitCommandRunner().execute(["check-ignore", "README.md"], at: root)

        #expect(result.status == 1)
        #expect(result.stdout.isEmpty)
    }

    @Test("git runs with an environment built from scratch")
    func hermeticEnvironment() {
        let environment = GitEnvironment.make(from: [
            "HOME": "/Users/dev",
            "USER": "dev",
            "LOGNAME": "dev",
            "TMPDIR": "/tmp/dev",
            "XDG_CONFIG_HOME": "/Users/dev/.config",
            "PATH": "/Users/dev/evil-bin:/usr/bin",
            "GIT_DIR": "/elsewhere/.git",
            "GIT_CONFIG_PARAMETERS": "'core.fsmonitor'='/tmp/evil'",
            "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib"
        ])

        #expect(environment == [
            "HOME": "/Users/dev",
            "USER": "dev",
            "LOGNAME": "dev",
            "TMPDIR": "/tmp/dev",
            "XDG_CONFIG_HOME": "/Users/dev/.config",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LC_ALL": "C",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_NO_LAZY_FETCH": "1"
        ])
    }

    @Test("the real git binary is resolved, never the /usr/bin shim")
    func resolvesRealGit() throws {
        let git = try #require(GitExecutable.resolved)
        #expect(git.path != "/usr/bin/git")
        #expect(FileManager.default.isExecutableFile(atPath: git.path))
    }

    @Test("one broken repository is reported without aborting discovery")
    func brokenRepositoryIsIsolated() throws {
        let root = try canonicalTemporaryDirectory("branchspace-isolation")
        defer { try? FileManager.default.removeItem(at: root) }
        let broken = root.appendingPathComponent("broken", isDirectory: true)
        try ShellGitRepository.create(at: root.appendingPathComponent("alpha", isDirectory: true))
        try ShellGitRepository.create(at: broken)
        try ShellGitRepository.create(at: root.appendingPathComponent("gamma", isDirectory: true))
        try Data("this is not a ref\n".utf8).write(to: broken.appendingPathComponent(".git/HEAD"))

        let discovery = try GitRepositoryDiscoverer().discover(in: root)

        #expect(discovery.repositories.map(\.repositoryName) == ["alpha", "gamma"])
        #expect(discovery.failures.count == 1)
        #expect(discovery.failures.first?.kind == .gitFailed)
        #expect(discovery.failures.first?.path.standardizedFileURL == broken.standardizedFileURL)
    }

    @Test("a bare repository is not a worktree; its linked worktree is")
    func bareRepositoryIsSkipped() throws {
        let base = try canonicalTemporaryDirectory("branchspace-bare")
        defer { try? FileManager.default.removeItem(at: base) }
        let source = base.appendingPathComponent("source", isDirectory: true)
        let root = base.appendingPathComponent("scan-root", isDirectory: true)
        let bare = root.appendingPathComponent("project.git", isDirectory: true)
        let linked = root.appendingPathComponent("project-main", isDirectory: true)
        try ShellGitRepository.create(at: source)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try ShellGitRepository.git(["clone", "-q", "--bare", source.path, bare.path], at: base)
        try ShellGitRepository.git(["worktree", "add", "-q", linked.path, "main"], at: bare)

        let discovery = try GitRepositoryDiscoverer().discover(in: root)

        #expect(discovery.failures.isEmpty)
        let worktrees = discovery.repositories.flatMap(\.worktrees)
        #expect(worktrees.map(\.path.standardizedFileURL) == [linked.standardizedFileURL])
        #expect(worktrees.first?.branchName == "main")
        #expect(worktrees.first?.isMainWorktree == false)
        #expect(worktrees.first?.gitState == .clean)
    }

    @Test("worktree Git state is clean or dirty from status")
    func reportsCleanAndDirtyState() throws {
        let root = try canonicalTemporaryDirectory("branchspace-tri-state")
        defer { try? FileManager.default.removeItem(at: root) }
        let clean = root.appendingPathComponent("clean", isDirectory: true)
        let dirty = root.appendingPathComponent("dirty", isDirectory: true)
        try ShellGitRepository.create(at: clean)
        try ShellGitRepository.create(at: dirty)
        try Data("# Edited\n".utf8).write(to: dirty.appendingPathComponent("README.md"))

        let states = try gitStatesByName(in: root)

        #expect(states == ["clean": .clean, "dirty": .dirty])
    }

    @Test("a worktree Git can't read is unknown, never clean")
    func unreadableStatusIsUnknown() throws {
        let root = try canonicalTemporaryDirectory("branchspace-unknown-state")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try Data("not an index".utf8).write(to: repository.appendingPathComponent(".git/index"))

        let state = try #require(try gitStatesByName(in: root)["repo"])

        guard case .unknown(let reason) = state else {
            Issue.record("Expected an unknown Git state, got \(state)")
            return
        }
        #expect(!reason.isEmpty)
    }

    @Test("a missing linked worktree is unknown and never inspected")
    func missingWorktreeIsUnknown() throws {
        let root = try canonicalTemporaryDirectory("branchspace-missing-worktree")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repo", isDirectory: true)
        let linked = root.appendingPathComponent("gone", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try ShellGitRepository.git(["worktree", "add", "-q", "--detach", linked.path], at: repository)
        try FileManager.default.removeItem(at: linked)

        let worktrees = try GitRepositoryDiscoverer().discover(in: root).repositories.flatMap(\.worktrees)
        let missing = try #require(worktrees.first { $0.path.lastPathComponent == "gone" })

        #expect(missing.gitState == .unknown(reason: "Worktree folder is missing"))
        #expect(missing.branchName == "HEAD")
    }

    @Test("an unreadable subfolder is reported instead of silently skipped")
    func unreadableFolderIsReported() throws {
        let root = try canonicalTemporaryDirectory("branchspace-permission")
        let locked = root.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }
        try ShellGitRepository.create(at: root.appendingPathComponent("repo", isDirectory: true))

        let discovery = try GitRepositoryDiscoverer().discover(in: root)

        #expect(discovery.repositories.count == 1)
        #expect(discovery.failures.map(\.kind) == [.permissionDenied])
        #expect(discovery.failures.first?.path.standardizedFileURL == locked.standardizedFileURL)
    }

    @Test("worktree list porcelain -z output is parsed, skipping bare records")
    func parsesWorktreeList() {
        let output = [
            "worktree /repos/project.git", "bare", "",
            "worktree /repos/main", "HEAD 1111111111111111111111111111111111111111", "branch refs/heads/feature/x", "",
            "worktree /repos/detached", "HEAD 2222222222222222222222222222222222222222", "detached", "prunable gitdir file points to non-existent location", ""
        ].joined(separator: "\0") + "\0"

        let entries = WorktreeListParser.parse(output)

        #expect(entries == [
            WorktreeListEntry(path: URL(fileURLWithPath: "/repos/main"), branchName: "feature/x", isMainWorktree: false),
            WorktreeListEntry(path: URL(fileURLWithPath: "/repos/detached"), branchName: "HEAD", isMainWorktree: false)
        ])
        #expect(WorktreeListParser.parse("worktree /repos/app\0HEAD 3333\0branch refs/heads/main\0\0").first?.isMainWorktree == true)
    }

    /// A fresh temporary directory with symlinks (`/var` → `/private/var`) resolved, as Git reports paths.
    private func canonicalTemporaryDirectory(_ prefix: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let resolved = try #require(realpath(directory.path, nil))
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }

    private func gitStatesByName(in root: URL) throws -> [String: GitWorkingState] {
        let discovery = try GitRepositoryDiscoverer().discover(in: root)
        return Dictionary(
            discovery.repositories.flatMap(\.worktrees).map { ($0.path.lastPathComponent, $0.gitState) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}
