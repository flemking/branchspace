import Foundation
import Testing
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
        let discovered = try GitRepositoryDiscoverer().discover(in: root)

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

        let discovered = try GitRepositoryDiscoverer().discover(in: root)

        #expect(discovered.count == 1)
        #expect(discovered.first?.worktrees.count == 2)
        #expect(discovered.first?.worktrees.contains { $0.branchName == "feature/payment" } == true)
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

        let discovered = try GitRepositoryDiscoverer().discover(in: root)
        #expect(discovered.first?.worktrees.first?.isDirty == true)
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
}
