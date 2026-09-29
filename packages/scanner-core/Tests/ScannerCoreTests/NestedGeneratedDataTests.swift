import Foundation
import Testing
import BranchSpaceTestSupport
@testable import ScannerCore
@testable import BranchSpaceModels
@testable import SafetyEngine

/// Generated folders inside sub-projects of a repository: a Tauri app's `src-tauri/target`, a monorepo's
/// `frontend/node_modules`. Real Git, real folders.
@Suite("Generated data in sub-projects")
struct NestedGeneratedDataTests {
    @Test("a Tauri app's ignored src-tauri/target is found and counted")
    func nestedRustTarget() throws {
        let project = try scan { repository in
            try ShellGitRepository.write(".gitignore", text: "target/\n", in: repository)
            try ShellGitRepository.write("package.json", text: "{}", in: repository)
            try ShellGitRepository.write("src-tauri/Cargo.toml", text: "[package]\nname = \"app\"\n", in: repository)
            try ShellGitRepository.commit([".gitignore", "package.json", "src-tauri/Cargo.toml"], at: repository)
            try ShellGitRepository.write("src-tauri/target/debug/app", byteCount: 64_000, in: repository)
        }
        let item = try #require(project.generatedItems.first { $0.relativePath == "src-tauri/target" })
        #expect(item.isEligible)
        #expect(item.kind == .buildOutput)
        #expect(item.bytes > 0)
        #expect(project.generatedPaths.map { $0.path.hasSuffix("/src-tauri/target") } == [true])
        #expect(project.reclaimableBytes == item.bytes)
    }

    @Test("a nested build folder that Git doesn't ignore is left alone")
    func nestedNotIgnored() throws {
        let project = try scan { repository in
            try ShellGitRepository.write("src-tauri/Cargo.toml", text: "[package]\n", in: repository)
            try ShellGitRepository.commit(["src-tauri/Cargo.toml"], at: repository)
            try ShellGitRepository.write("src-tauri/target/debug/app", in: repository)
        }
        let item = try #require(project.generatedItems.first { $0.relativePath == "src-tauri/target" })
        #expect(item.exclusion?.code == .notIgnoredByGit)
        #expect(project.generatedPaths.isEmpty)
    }

    @Test("a nested folder with a file Git tracks is left alone")
    func nestedTracked() throws {
        let project = try scan { repository in
            try ShellGitRepository.write(".gitignore", text: "target/\n", in: repository)
            try ShellGitRepository.write("src-tauri/Cargo.toml", text: "[package]\n", in: repository)
            try ShellGitRepository.write("src-tauri/target/keep.txt", in: repository)
            try ShellGitRepository.commit([".gitignore", "src-tauri/Cargo.toml"], at: repository)
            try ShellGitRepository.commit(["src-tauri/target/keep.txt"], force: true, at: repository)
        }
        let item = try #require(project.generatedItems.first { $0.relativePath == "src-tauri/target" })
        #expect(item.exclusion?.code == .trackedByGit)
    }

    @Test("a monorepo package's node_modules is found without an ignore rule")
    func nestedNodeModules() throws {
        let project = try scan { repository in
            try ShellGitRepository.write("frontend/package.json", text: "{}", in: repository)
            try ShellGitRepository.commit(["frontend/package.json"], at: repository)
            try ShellGitRepository.write("frontend/node_modules/react/index.js", in: repository)
        }
        let item = try #require(project.generatedItems.first { $0.relativePath == "frontend/node_modules" })
        #expect(item.isEligible)
        #expect(item.kind == .dependencies)
    }

    @Test("without a project file beside it, a nested target is just a folder")
    func nestedNeedsProjectFile() throws {
        let project = try scan { repository in
            try ShellGitRepository.write(".gitignore", text: "target/\n", in: repository)
            try ShellGitRepository.write("docs/notes.md", text: "notes", in: repository)
            try ShellGitRepository.commit([".gitignore", "docs/notes.md"], at: repository)
            try ShellGitRepository.write("docs/target/output.bin", in: repository)
        }
        #expect(!project.generatedItems.contains { $0.relativePath.hasSuffix("target") })
    }

    @Test("sub-projects are looked for three folders deep, no more")
    func depthLimit() throws {
        let project = try scan { repository in
            try ShellGitRepository.write("a/b/c/package.json", text: "{}", in: repository)
            try ShellGitRepository.write("a/b/c/node_modules/x/index.js", in: repository)
            try ShellGitRepository.write("a/b/c/d/package.json", text: "{}", in: repository)
            try ShellGitRepository.write("a/b/c/d/node_modules/y/index.js", in: repository)
            try ShellGitRepository.commit(["a/b/c/package.json", "a/b/c/d/package.json"], at: repository)
        }
        let nested = project.generatedItems.map(\.relativePath)
        #expect(nested.contains("a/b/c/node_modules"))
        #expect(!nested.contains("a/b/c/d/node_modules"))
    }

    @Test("folders inside node_modules or another repository are never treated as sub-projects")
    func doesNotDescendIntoGeneratedOrRepositories() throws {
        let project = try scan { repository in
            try ShellGitRepository.write("package.json", text: "{}", in: repository)
            try ShellGitRepository.write("node_modules/pkg/package.json", text: "{}", in: repository)
            try ShellGitRepository.write("node_modules/pkg/node_modules/dep/index.js", in: repository)
            try ShellGitRepository.write("vendored/package.json", text: "{}", in: repository)
            try ShellGitRepository.write("vendored/node_modules/dep/index.js", in: repository)
            try ShellGitRepository.write("vendored/.git/HEAD", text: "ref: refs/heads/main\n", in: repository)
            try ShellGitRepository.commit(["package.json"], at: repository)
        }
        let nested = project.generatedItems.map(\.relativePath).filter { $0.contains("/") }
        #expect(nested.isEmpty, "found \(nested)")
    }

    @Test("a linked folder is never followed into")
    func symlinkedSubprojectIsIgnored() throws {
        let project = try scan { repository in
            let outside = repository.deletingLastPathComponent().appendingPathComponent("elsewhere", isDirectory: true)
            try FileManager.default.createDirectory(at: outside.appendingPathComponent("node_modules/x"), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: outside.appendingPathComponent("package.json"))
            try FileManager.default.createSymbolicLink(at: repository.appendingPathComponent("linked"), withDestinationURL: outside)
            try ShellGitRepository.write("package.json", text: "{}", in: repository)
        }
        #expect(!project.generatedItems.contains { $0.relativePath.hasPrefix("linked") })
    }

    @Test("a cleanup plan accepts the nested folder, and refuses one the scan didn't verify")
    func planAcceptsNested() throws {
        let root = try canonical("branchspace-nested-plan")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try ShellGitRepository.write(".gitignore", text: "target/\n", in: repository)
        try ShellGitRepository.write("src-tauri/Cargo.toml", text: "[package]\n", in: repository)
        try ShellGitRepository.write("tools/Cargo.toml", text: "[package]\n", in: repository)
        try ShellGitRepository.commit([".gitignore", "src-tauri/Cargo.toml", "tools/Cargo.toml"], at: repository)
        try ShellGitRepository.write("src-tauri/target/debug/app", byteCount: 8_000, in: repository)
        let project = try #require(try ProjectScanner().scan(root: root).projects.first)

        // Made after the scan: the plan must not trust it.
        try ShellGitRepository.write("tools/target/debug/x", in: repository)

        let policy = SafetyPolicy(projectRoot: project.path)
        let plan = try policy.makePlan(
            project: project,
            discoveredPaths: [
                repository.appendingPathComponent("src-tauri/target"),
                repository.appendingPathComponent("tools/target"),
                repository.appendingPathComponent("src-tauri/Cargo.toml")
            ],
            mode: .trash
        )
        #expect(plan.candidates.map { $0.path.path.hasSuffix("/src-tauri/target") } == [true])
        #expect(plan.protectedReasons.contains { $0.path.path.hasSuffix("/tools/target") })
        #expect(plan.protectedReasons.contains { $0.reason == "Source code and project configuration are never modified." })
        #expect(!plan.candidates.contains { $0.path.lastPathComponent == "Cargo.toml" })
        #expect(policy.executionExclusionReason(for: repository.appendingPathComponent("src-tauri/target")) == nil)
    }

    @Test("just before it runs, a nested folder is checked again and stopped if Git now tracks it")
    func revalidationStopsTracked() throws {
        let root = try canonical("branchspace-nested-revalidate")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try ShellGitRepository.write(".gitignore", text: "target/\n", in: repository)
        try ShellGitRepository.write("src-tauri/Cargo.toml", text: "[package]\n", in: repository)
        try ShellGitRepository.commit([".gitignore", "src-tauri/Cargo.toml"], at: repository)
        try ShellGitRepository.write("src-tauri/target/keep.txt", in: repository)

        let classifier = GeneratedDataClassifier(projectRoot: repository, gitProvider: GitCLITrackingProvider())
        let entry = repository.appendingPathComponent("src-tauri/target")
        #expect(classifier.revalidate(entry: entry) == nil)

        try ShellGitRepository.commit(["src-tauri/target/keep.txt"], force: true, at: repository)
        #expect(classifier.revalidate(entry: entry)?.code == .trackedByGit)
    }

    // MARK: - Helpers

    private func scan(_ configure: (URL) throws -> Void) throws -> ProjectRecord {
        let root = try canonical("branchspace-nested")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = root.appendingPathComponent("repository", isDirectory: true)
        try ShellGitRepository.create(at: repository)
        try configure(repository)
        let result = try ProjectScanner().scan(root: root)
        return try #require(result.projects.first { $0.path.standardizedFileURL == repository.standardizedFileURL })
    }

    private func canonical(_ prefix: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let resolved = try #require(realpath(directory.path, nil))
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }
}
