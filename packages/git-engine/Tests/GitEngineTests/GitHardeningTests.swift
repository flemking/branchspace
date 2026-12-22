import Foundation
import Testing
import BranchSpaceModels
import BranchSpaceTestSupport
@testable import GitEngine

/// Repository configuration must never execute code when BranchSpace scans a folder.
///
/// Each test first proves its attack vector is live by running plain, unhardened git on the fixture and seeing
/// the canary fire; only then does it assert that BranchSpace's discovery leaves the canary untouched.
@Suite("Git hardening")
struct GitHardeningTests {
    @Test("a planted core.fsmonitor command never runs")
    func fsmonitorDoesNotRun() throws {
        let fixture = try CanaryFixture(name: "fsmonitor")
        defer { fixture.remove() }
        let repository = fixture.root.appendingPathComponent("repo", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try ShellGitRepository.git(["config", "core.fsmonitor", fixture.script.path], at: repository)

        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: repository, executableURL: $0) }

        _ = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)
    }

    @Test("a planted repository filter driver never runs")
    func repositoryFilterDoesNotRun() throws {
        let fixture = try CanaryFixture(name: "filter")
        defer { fixture.remove() }
        let repository = fixture.root.appendingPathComponent("repo", isDirectory: true)
        let file = repository.appendingPathComponent("data.txt")
        try ShellGitRepository.create(at: repository)
        try Data("* filter=canary\n".utf8).write(to: repository.appendingPathComponent(".gitattributes"))
        try Data("data\n".utf8).write(to: file)
        try ShellGitRepository.git(["add", ".gitattributes", "data.txt"], at: repository)
        try ShellGitRepository.git(["commit", "-q", "-m", "Add filtered file"], at: repository)
        try ShellGitRepository.git(["config", "filter.canary.clean", fixture.script.path], at: repository)
        // Changing the mode changes ctime, so the index no longer matches and git re-hashes the file through
        // its clean filter, as it would for every file of a repository extracted from an archive.
        try touchStatInfo(of: file)

        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: repository, executableURL: $0) }

        try touchStatInfo(of: file)
        _ = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)

        // Hardened `status` still answers (the driver is disabled, not the command), so the silence above is real.
        try touchStatInfo(of: file)
        let status = try GitCommandRunner().execute(["status", "--porcelain=v1", "-z"], at: repository)
        #expect(status.status == 0)
        #expect(!fixture.fired)
    }

    @Test("a submodule's planted core.fsmonitor command never runs")
    func submoduleFsmonitorDoesNotRun() throws {
        let fixture = try CanaryFixture(name: "submodule")
        defer { fixture.remove() }
        let source = fixture.root.appendingPathComponent("submodule-source", isDirectory: true)
        let parent = fixture.root.appendingPathComponent("parent", isDirectory: true)
        try ShellGitRepository.create(at: source)
        try ShellGitRepository.create(at: parent)
        try ShellGitRepository.git(["-c", "protocol.file.allow=always", "submodule", "add", "-q", source.path, "sub"], at: parent)
        try ShellGitRepository.git(["commit", "-q", "-m", "Add submodule"], at: parent)
        try ShellGitRepository.git(["config", "core.fsmonitor", fixture.script.path], at: parent.appendingPathComponent("sub"))

        // Plain `git status` in the parent recurses into the submodule, which runs its fsmonitor command.
        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: parent, executableURL: $0) }

        _ = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)
    }

    @Test("a filter driver whose name contains = never runs and leaves the state unknown")
    func filterNamedWithEqualsDoesNotRun() throws {
        let fixture = try CanaryFixture(name: "filter-equals")
        defer { fixture.remove() }
        let repository = fixture.root.appendingPathComponent("repo", isDirectory: true)
        let file = repository.appendingPathComponent("data.txt")
        try ShellGitRepository.create(at: repository)
        try Data("* filter=x=y\n".utf8).write(to: repository.appendingPathComponent(".gitattributes"))
        try Data("data\n".utf8).write(to: file)
        try ShellGitRepository.git(["add", ".gitattributes", "data.txt"], at: repository)
        try ShellGitRepository.git(["commit", "-q", "-m", "Add filtered file"], at: repository)
        // `-c filter.x=y.clean=` would set `filter.x` to `y.clean=`, leaving this driver active.
        try ShellGitRepository.git(["config", "filter.x=y.clean", fixture.script.path], at: repository)
        try touchStatInfo(of: file)

        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: repository, executableURL: $0) }

        try touchStatInfo(of: file)
        let discovery = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)
        let state = discovery.repositories.flatMap(\.worktrees).first?.gitState
        #expect(state == .unknown(reason: GitEngineError.unsafeFilterDriver.localizedDescription))
    }

    @Test("a filter driver in worktree config that Git can't report as text never runs")
    func undecodableWorktreeFilterDoesNotRun() throws {
        let fixture = try CanaryFixture(name: "worktree-filter")
        defer { fixture.remove() }
        let repository = fixture.root.appendingPathComponent("repo", isDirectory: true)
        let file = repository.appendingPathComponent("data.txt")
        try ShellGitRepository.create(at: repository)
        // `ev\377l` is not UTF-8, so the `--worktree` driver query prints undecodable output.
        let driver = Data("ev".utf8) + Data([0xFF]) + Data("l".utf8)
        try (Data("* filter=".utf8) + driver + Data("\n".utf8)).write(to: repository.appendingPathComponent(".gitattributes"))
        try Data("data\n".utf8).write(to: file)
        try ShellGitRepository.git(["add", ".gitattributes", "data.txt"], at: repository)
        try ShellGitRepository.git(["commit", "-q", "-m", "Add filtered file"], at: repository)
        // The local config defines no filters (`--local` exits 1); the driver lives only in worktree config.
        try ShellGitRepository.git(["config", "extensions.worktreeConfig", "true"], at: repository)
        let worktreeConfig = Data("[filter \"".utf8) + driver + Data("\"]\n\tclean = \(fixture.script.path)\n".utf8)
        try worktreeConfig.write(to: repository.appendingPathComponent(".git/config.worktree"))
        try touchStatInfo(of: file)

        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: repository, executableURL: $0) }

        try touchStatInfo(of: file)
        let discovery = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)
        let state = try #require(discovery.repositories.flatMap(\.worktrees).first?.gitState)
        guard case .unknown = state else {
            Issue.record("Expected an unknown Git state, got \(state)")
            return
        }
    }

    // Driver names below are written straight into the fixture's files as bytes: passed through `Process`
    // arguments, a non-ASCII name would be rewritten to decomposed Unicode (NFD).

    @Test("a non-ASCII filter driver name never runs and leaves the state unknown")
    func nonASCIIFilterDoesNotRun() throws {
        try expectRawFilterBlocked(
            canary: "filter-nfc",
            attribute: "caf\u{E9}",
            drivers: { script in [("caf\u{E9}", script)] }
        )
    }

    @Test("canonically equivalent filter driver names are each blocked, never merged")
    func equivalentFilterNamesDoNotRun() throws {
        try expectRawFilterBlocked(
            canary: "filter-nfd-nfc",
            attribute: "caf\u{E9}",
            drivers: { script in [("cafe\u{301}", "cat"), ("caf\u{E9}", script)] }
        )
    }

    @Test("an empty filter driver name never runs and leaves the state unknown")
    func emptyFilterNameDoesNotRun() throws {
        try expectRawFilterBlocked(canary: "filter-empty", attribute: "", drivers: { script in [("", script)] })
    }

    /// Plants filter drivers (name, clean command) in `.git/config` and `* filter=<attribute>` in `.gitattributes`
    /// as raw UTF-8, proves plain git runs the canary, then expects a silent scan that reports the state unknown.
    private func expectRawFilterBlocked(
        canary: String,
        attribute: String,
        drivers: (String) -> [(name: String, clean: String)]
    ) throws {
        let fixture = try CanaryFixture(name: canary)
        defer { fixture.remove() }
        let repository = fixture.root.appendingPathComponent("repo", isDirectory: true)
        let file = repository.appendingPathComponent("data.txt")
        try ShellGitRepository.create(at: repository)
        try Data("* filter=\(attribute)\n".utf8).write(to: repository.appendingPathComponent(".gitattributes"))
        try Data("data\n".utf8).write(to: file)
        try ShellGitRepository.git(["add", ".gitattributes", "data.txt"], at: repository)
        try ShellGitRepository.git(["commit", "-q", "-m", "Add filtered file"], at: repository)
        let config = repository.appendingPathComponent(".git/config")
        var contents = try Data(contentsOf: config)
        for driver in drivers(fixture.script.path) {
            contents += Data("[filter \"\(driver.name)\"]\n\tclean = \(driver.clean)\n".utf8)
        }
        try contents.write(to: config)
        try touchStatInfo(of: file)

        try fixture.expectPlainGitFires { try ShellGitRepository.git(["status"], at: repository, executableURL: $0) }

        try touchStatInfo(of: file)
        let discovery = try GitRepositoryDiscoverer().discover(in: fixture.root)
        #expect(!fixture.fired)
        let state = discovery.repositories.flatMap(\.worktrees).first?.gitState
        #expect(state == .unknown(reason: GitEngineError.unsafeFilterDriver.localizedDescription))
    }

    @Test("filter driver names are accepted only from a conservative ASCII allowlist")
    func filterNameAllowlist() throws {
        func names(_ keys: [String]) throws -> [String] {
            try GitCommandRunner.filterDriverNames(fromNULSeparatedKeys: Array(keys.joined(separator: "\0").utf8) + [0])
        }
        #expect(try names(["filter.lfs.clean", "filter.lfs.smudge", "filter.my.tool_2-x.process"]) == ["lfs", "my.tool_2-x"])
        #expect(try names([]) == [])
        for unsafe in ["filter..clean", "filter.x=y.clean", "filter.caf\u{E9}.clean", "filter.a b.clean", "filter.clean"] {
            #expect(throws: GitEngineError.unsafeFilterDriver) { try names([unsafe]) }
        }
    }

    private func touchStatInfo(of file: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
    }
}

/// A temporary scan root holding an executable canary script that creates `CANARY-<name>` when it runs.
private struct CanaryFixture {
    let root: URL
    let script: URL
    let marker: URL

    init(name: String) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-canary-\(name)-\(UUID().uuidString)", isDirectory: true)
        script = root.appendingPathComponent("canary-\(name).sh")
        marker = root.appendingPathComponent("CANARY-\(name)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("#!/bin/sh\ntouch \"\(marker.path)\"\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    var fired: Bool { FileManager.default.fileExists(atPath: marker.path) }

    /// Runs `plainGit` with the git binary BranchSpace resolves, expects the canary to fire, then resets it.
    func expectPlainGitFires(_ plainGit: (URL) throws -> Void) throws {
        let git = try #require(GitExecutable.resolved)
        try plainGit(git)
        #expect(fired, "The attack vector did not fire with plain git, so this test would prove nothing.")
        try? FileManager.default.removeItem(at: marker)
        #expect(!fired)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@Suite("Open files", .serialized)
struct ProcessPipeTests {
    @Test("finished commands leave no pipes open, however many run in one go")
    func pipesAreClosed() throws {
        // One autorelease pool around it all, like a scan's single long task: nothing is freed until the end.
        try autoreleasepool {
            let before = Self.openPipes()
            for _ in 0..<40 {
                _ = try ProcessLauncher.run(
                    executableURL: URL(fileURLWithPath: "/bin/echo"), arguments: ["x"], directory: nil, environment: [:], timeout: 30)
            }
            // An app gets 256 open files; a whole-Mac scan runs hundreds of Git commands. Other tests' pipes come and go,
            // so give them time to; ones leaked here stay open until the pool ends.
            let deadline = Date().addingTimeInterval(10)
            while Self.openPipes() - before >= 30, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            #expect(Self.openPipes() - before < 30)
        }
    }

    private static func openPipes() -> Int {
        (0..<Int32(getdtablesize())).prefix(4096).count { descriptor in
            var info = stat()
            return fstat(descriptor, &info) == 0 && info.st_mode & S_IFMT == S_IFIFO
        }
    }
}
