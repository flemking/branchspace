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
}
