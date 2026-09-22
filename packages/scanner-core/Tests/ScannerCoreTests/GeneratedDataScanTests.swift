import Foundation
import Testing
import BranchSpaceTestSupport
@testable import ScannerCore
@testable import BranchSpaceModels
import SafetyEngine

@Suite("Generated data in Git projects")
struct GeneratedDataScanTests {
    @Test("a file named like a build folder is excluded and never a cleanup path")
    func buildFileIsNotACandidate() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write("BUILD", text: "load(\"//tools:defs.bzl\", \"app\")\n", in: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "BUILD" })
        #expect(item.exclusion?.code == .notADirectory)
        #expect(item.exclusion?.message == "Is a file, not a folder — only generated folders are cleaned.")
        #expect(item.isDirectory == false)
        #expect(project.generatedPaths.isEmpty)
    }

    @Test("a build folder with a tracked file is excluded")
    func trackedBuildFolderIsExcluded() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write("build/icon.png", in: repository)
            try ShellGitRepository.commit(["build/icon.png"], at: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "build" })
        #expect(item.kind == .buildOutput)
        #expect(item.exclusion?.code == .trackedByGit)
        #expect(item.exclusion?.message == "Contains 1 file tracked by Git.")
        #expect(!project.generatedPaths.contains { $0.lastPathComponent == "build" })
    }

    @Test("an ignored, untracked dist folder is eligible")
    func ignoredDistIsEligible() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write(".gitignore", text: "dist/\n", in: repository)
            try ShellGitRepository.commit([".gitignore"], at: repository)
            try ShellGitRepository.write("dist/app.js", in: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "dist" })
        #expect(item.kind == .buildOutput)
        #expect(item.isEligible)
        #expect(project.generatedPaths.map(\.lastPathComponent) == ["dist"])
    }

    @Test("an untracked node_modules folder is eligible without an ignore rule")
    func untrackedNodeModulesIsEligible() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write("node_modules/left-pad/index.js", in: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "node_modules" })
        #expect(item.kind == .dependencies)
        #expect(item.isEligible)
        #expect(project.generatedPaths.map(\.lastPathComponent) == ["node_modules"])
    }

    @Test("an ignored tmp folder containing a nested repository is excluded")
    func nestedRepositoryIsExcluded() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write(".gitignore", text: "tmp/\n", in: repository)
            try ShellGitRepository.commit([".gitignore"], at: repository)
            try ShellGitRepository.create(at: repository.appendingPathComponent("tmp/vendor-repo"))
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "tmp" })
        #expect(item.exclusion?.code == .nestedRepository)
        #expect(item.exclusion?.message == "Contains a nested Git repository.")
        #expect(project.generatedPaths.isEmpty)
    }

    @Test("a force-added file inside node_modules excludes the folder")
    func forceAddedDependencyIsExcluded() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write(".gitignore", text: "node_modules/\n", in: repository)
            try ShellGitRepository.write("node_modules/patch.js", in: repository)
            try ShellGitRepository.write("node_modules/react/index.js", in: repository)
            try ShellGitRepository.commit([".gitignore", "node_modules/patch.js"], force: true, at: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "node_modules" })
        #expect(item.exclusion?.code == .trackedByGit)
        #expect(item.exclusion?.message == "Contains 1 file tracked by Git.")
        #expect(project.generatedPaths.isEmpty)
    }

    @Test("an untracked out folder that isn't ignored is excluded")
    func unignoredOutIsExcluded() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write("out/notes.md", in: repository)
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "out" })
        #expect(item.exclusion?.code == .notIgnoredByGit)
        #expect(item.exclusion?.message == "Not listed in .gitignore — it may contain source files.")
        #expect(project.generatedPaths.isEmpty)
    }

    @Test("reclaimable bytes count eligible items only")
    func reclaimableBytesCountEligibleItemsOnly() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write(".gitignore", text: "dist/\n", in: repository)
            try ShellGitRepository.commit([".gitignore"], at: repository)
            try ShellGitRepository.write("dist/bundle.js", byteCount: 64 * 1_024, in: repository)
            try ShellGitRepository.write("node_modules/react/index.js", byteCount: 32 * 1_024, in: repository)
            try ShellGitRepository.write("out/source.swift", byteCount: 256 * 1_024, in: repository)
            try ShellGitRepository.write("coverage/lcov.info", byteCount: 128 * 1_024, in: repository)
            try ShellGitRepository.commit(["coverage/lcov.info"], at: repository)
        }

        let eligible = project.generatedItems.filter(\.isEligible)
        let excluded = project.generatedItems.filter { !$0.isEligible }
        #expect(Set(eligible.map(\.relativePath)) == ["dist", "node_modules"])
        #expect(Set(excluded.map(\.relativePath)) == ["out", "coverage"])
        #expect(excluded.allSatisfy { $0.bytes > 0 })
        #expect(project.reclaimableBytes == eligible.reduce(0) { $0 + $1.bytes })
        #expect(project.reclaimableBytes > 0)
        #expect(Set(project.generatedPaths.map(\.lastPathComponent)) == ["dist", "node_modules"])
    }

    @Test("a standalone project inside another repository keeps only dependency folders eligible")
    func standaloneProjectInsideParentRepository() throws {
        let root = try canonicalTemporaryDirectory("branchspace-standalone")
        defer { try? FileManager.default.removeItem(at: root) }
        try ShellGitRepository.create(at: root)
        try ShellGitRepository.write(".gitignore", text: "*\n", in: root)
        let standalone = root.appendingPathComponent("apps/standalone", isDirectory: true)
        try ShellGitRepository.write("package.json", text: "{}", in: standalone)
        try ShellGitRepository.write("dist/app.js", in: standalone)
        try ShellGitRepository.write("node_modules/react/index.js", in: standalone)

        #expect(try GitCLITrackingProvider().isWorkingTreeRoot(standalone) == false)
        let result = try ProjectScanner().scan(root: standalone)
        let project = try #require(result.projects.first)

        let dist = try #require(project.generatedItems.first { $0.relativePath == "dist" })
        #expect(dist.exclusion?.code == .notIgnoredByGit)
        #expect(dist.exclusion?.message == "Inside a larger Git repository, so BranchSpace can't confirm this folder is generated.")
        let nodeModules = try #require(project.generatedItems.first { $0.relativePath == "node_modules" })
        #expect(nodeModules.isEligible)
        #expect(project.generatedPaths.map(\.lastPathComponent) == ["node_modules"])
    }

    @Test("a pnpm symlink inside node_modules is neither measured nor a candidate")
    func pnpmWorkspaceSymlinkIsNotFollowed() throws {
        let project = try scanRepository { repository in
            try ShellGitRepository.write("packages/lib/big.bin", byteCount: 512 * 1_024, in: repository)
            try ShellGitRepository.commit(["packages/lib/big.bin"], at: repository)
            try ShellGitRepository.write("node_modules/.modules.yaml", byteCount: 16, in: repository)
            let scope = repository.appendingPathComponent("node_modules/@acme")
            try FileManager.default.createDirectory(at: scope, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                atPath: scope.appendingPathComponent("lib").path,
                withDestinationPath: "../../packages/lib"
            )
        }

        let item = try #require(project.generatedItems.first { $0.relativePath == "node_modules" })
        #expect(item.isEligible)
        #expect(item.bytes < 512 * 1_024)
        #expect(!project.generatedItems.contains { $0.relativePath.hasPrefix("packages") })
        #expect(project.generatedPaths.map(\.lastPathComponent) == ["node_modules"])
    }

    @Test("a project below a repository's top level never qualifies tracked dependencies")
    func trackedDependenciesBelowTopLevelAreExcluded() throws {
        for tracksDependencies in [true, false] {
            let root = try canonicalTemporaryDirectory("branchspace-subproject")
            defer { try? FileManager.default.removeItem(at: root) }
            try ShellGitRepository.create(at: root)
            let project = root.appendingPathComponent("sub", isDirectory: true)
            try ShellGitRepository.write("package.json", text: "{}", in: project)
            try ShellGitRepository.write("node_modules/pkg/index.js", in: project)
            if tracksDependencies {
                try ShellGitRepository.commit(["sub/node_modules/pkg/index.js"], at: root)
            }

            #expect(try GitCLITrackingProvider().workingTreeLocation(of: project) == .insideWorkingTree)
            let items = GeneratedDataClassifier(projectRoot: project, gitProvider: GitCLITrackingProvider())
                .classify(entries: [project.appendingPathComponent("node_modules")], allocatedBytesByName: [:], nestedRepositoryNames: [], unreadableEntryNames: [])
            let nodeModules = try #require(items.first)
            if tracksDependencies {
                #expect(nodeModules.exclusion == GeneratedItemExclusion(code: .trackedByGit, message: "Contains 1 file tracked by Git."))
            } else {
                #expect(nodeModules.isEligible)
            }

            let scanned = try #require(try ProjectScanner().scan(root: project).projects.first)
            #expect(scanned.generatedPaths.isEmpty == tracksDependencies)
        }
    }

    @Test("a folder below a broken repository link is unverified, never non-Git")
    func brokenParentRepositoryLinkFailsClosed() throws {
        for insideOuterRepository in [false, true] {
            let root = try canonicalTemporaryDirectory("branchspace-broken-parent")
            defer { try? FileManager.default.removeItem(at: root) }
            if insideOuterRepository { try ShellGitRepository.create(at: root) }
            let parent = root.appendingPathComponent("parent", isDirectory: true)
            // A linked worktree whose main repository was moved away: its `.git` file points nowhere.
            try ShellGitRepository.write(".git", text: "gitdir: \(root.path)/moved-away/.git/worktrees/parent\n", in: parent)
            let project = parent.appendingPathComponent("sub", isDirectory: true)
            try ShellGitRepository.write("node_modules/pkg/index.js", in: project)

            #expect(throws: (any Error).self) {
                _ = try GitCLITrackingProvider().workingTreeLocation(of: project)
            }
            let items = GeneratedDataClassifier(projectRoot: project, gitProvider: GitCLITrackingProvider())
                .classify(entries: [project.appendingPathComponent("node_modules")], allocatedBytesByName: [:], nestedRepositoryNames: [], unreadableEntryNames: [])
            #expect(items.count == 1)
            #expect(items.first?.exclusion?.code == .unverified, "inside outer repository: \(insideOuterRepository)")
        }
    }

    // MARK: - Fixtures

    /// Creates a Git repository, lets `configure` shape it, scans it, and returns the repository's project record.
    private func scanRepository(_ configure: (URL) throws -> Void) throws -> ProjectRecord {
        let root = try canonicalTemporaryDirectory("branchspace-generated")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try configure(repository)

        let result = try ProjectScanner().scan(root: root)
        return try #require(result.projects.first { $0.path.standardizedFileURL == repository.standardizedFileURL })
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
