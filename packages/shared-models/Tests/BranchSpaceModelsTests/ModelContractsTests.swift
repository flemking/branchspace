import Foundation
import Testing
@testable import BranchSpaceModels

@Suite("Model contracts")
struct ModelContractsTests {
    @Test("Git working state round-trips through JSON", arguments: [
        GitWorkingState.clean,
        .dirty,
        .unknown(reason: "git status timed out")
    ])
    func gitWorkingStateRoundTrip(state: GitWorkingState) throws {
        #expect(try roundTrip(state) == state)
    }

    @Test("only a dirty working tree reports uncommitted changes")
    func uncommittedChanges() {
        #expect(GitWorkingState.dirty.hasUncommittedChanges)
        #expect(GitWorkingState.clean.hasUncommittedChanges == false)
        #expect(GitWorkingState.unknown(reason: "Not inspected").hasUncommittedChanges == false)
    }

    @Test("candidate results round-trip every outcome through JSON", arguments: [
        CandidateResult.Outcome.trashed(trashPath: "/Users/dev/.Trash/node_modules", device: 16_777_231, inode: 4_242),
        .trashed(trashPath: "/Users/dev/.Trash/dist", device: nil, inode: nil),
        .removed,
        .skipped(reason: "A process is using this project."),
        .failed(message: "Permission denied")
    ])
    func candidateResultRoundTrip(outcome: CandidateResult.Outcome) throws {
        let result = CandidateResult(path: "/Projects/BranchSpace/node_modules", outcome: outcome)

        #expect(try roundTrip(result) == result)
    }

    @Test("project records saved before Git state and generated items still decode")
    func legacyProjectRecordDecodes() throws {
        let json = """
        {
          "id": "project-1",
          "repositoryName": "BranchSpace",
          "branchName": "main",
          "path": "file:///Projects/BranchSpace",
          "packageManager": "pnpm",
          "lastSourceActivity": 0,
          "state": "dormant",
          "totalBytes": 10000,
          "reclaimableBytes": 8000,
          "generatedPaths": ["file:///Projects/BranchSpace/node_modules"],
          "isGitWorktree": true,
          "logicalBytes": 12000,
          "allocatedBytes": 10000,
          "sharedBytes": 0,
          "storageUncertainty": ["sharedPackageStore"]
        }
        """

        let project = try JSONDecoder().decode(ProjectRecord.self, from: Data(json.utf8))

        #expect(project.id == "project-1")
        #expect(project.packageManager == .pnpm)
        #expect(project.reclaimableBytes == 8_000)
        #expect(project.generatedPaths.map(\.lastPathComponent) == ["node_modules"])
        #expect(project.storageUncertainty == [.sharedPackageStore])
        #expect(project.gitState == .unknown(reason: "Not inspected"))
        #expect(project.generatedItems.isEmpty)
    }

    @Test("project records round-trip Git state and generated items")
    func projectRecordRoundTrip() throws {
        let project = ProjectRecord(
            id: "project-2",
            repositoryName: "BranchSpace",
            branchName: "feature/cache",
            path: URL(fileURLWithPath: "/Projects/BranchSpace"),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSinceReferenceDate: 1_000),
            state: .recent,
            totalBytes: 2_000,
            reclaimableBytes: 1_000,
            gitState: .dirty,
            generatedItems: [
                GeneratedItem(relativePath: "node_modules", kind: .dependencies, bytes: 1_000, isDirectory: true, exclusion: nil),
                GeneratedItem(
                    relativePath: "build",
                    kind: .buildOutput,
                    bytes: 500,
                    isDirectory: true,
                    exclusion: GeneratedItemExclusion(code: .trackedByGit, message: "Contains 12 files tracked by Git")
                )
            ]
        )

        let decoded = try roundTrip(project)

        #expect(decoded == project)
        #expect(decoded.generatedItems.map(\.id) == ["node_modules", "build"])
        #expect(decoded.generatedItems.map(\.isEligible) == [true, false])
    }

    @Test("cleanup receipts saved before names and results still decode")
    func legacyCleanupReceiptDecodes() throws {
        let json = """
        {
          "id": "receipt-1",
          "projectID": "project-1",
          "mode": "trash",
          "createdAt": 0,
          "paths": ["/Projects/BranchSpace/node_modules"],
          "estimatedBytes": 1024,
          "status": "completed",
          "wakeCommand": "pnpm install --frozen-lockfile --ignore-scripts"
        }
        """

        let receipt = try JSONDecoder().decode(CleanupReceipt.self, from: Data(json.utf8))

        #expect(receipt.id == "receipt-1")
        #expect(receipt.paths == ["/Projects/BranchSpace/node_modules"])
        #expect(receipt.status == .completed)
        #expect(receipt.wakeCommand == "pnpm install --frozen-lockfile --ignore-scripts")
        #expect(receipt.repositoryName == nil)
        #expect(receipt.branchName == nil)
        #expect(receipt.results.isEmpty)
    }

    @Test("cleanup receipts round-trip names and results")
    func cleanupReceiptRoundTrip() throws {
        let receipt = CleanupReceipt(
            id: "receipt-2",
            projectID: "project-2",
            mode: .trash,
            createdAt: Date(timeIntervalSinceReferenceDate: 2_000),
            paths: ["/Projects/BranchSpace/node_modules"],
            estimatedBytes: 1_000,
            status: .partial,
            wakeCommand: nil,
            repositoryName: "BranchSpace",
            branchName: "feature/cache",
            results: [
                CandidateResult(
                    path: "/Projects/BranchSpace/node_modules",
                    outcome: .trashed(trashPath: "/Users/dev/.Trash/node_modules", device: 1, inode: 2)
                ),
                CandidateResult(path: "/Projects/BranchSpace/dist", outcome: .skipped(reason: "A process is using this project."))
            ]
        )

        #expect(try roundTrip(receipt) == receipt)
    }

    @Test("scan issues saved before issue kinds decode as unreadable")
    func legacyScanIssueDecodes() throws {
        let json = """
        {
          "id": "/Projects/missing",
          "path": "file:///Projects/missing",
          "message": "The folder could not be read."
        }
        """

        let issue = try JSONDecoder().decode(ScanIssue.self, from: Data(json.utf8))

        #expect(issue.kind == .unreadable)
        #expect(issue.path.path == "/Projects/missing")
        #expect(issue.message == "The folder could not be read.")
        #expect(issue.id == "unreadable:/Projects/missing")
    }

    @Test("scan issues on one path get distinct ids per kind")
    func scanIssueIdsIncludeKind() {
        let path = URL(fileURLWithPath: "/Projects/BranchSpace/worktrees/../worktrees/feature")
        let stale = ScanIssue(path: path, kind: .staleWorktree, message: "This Git worktree is no longer present on disk.")
        let unreadable = ScanIssue(path: path, kind: .unreadable, message: "The folder could not be read.")

        #expect(stale.id != unreadable.id)
        #expect(stale.id == "staleWorktree:/Projects/BranchSpace/worktrees/feature")
        #expect(unreadable.id == "unreadable:/Projects/BranchSpace/worktrees/feature")
    }

    @Test("scan issues round-trip a non-default kind")
    func scanIssueRoundTrip() throws {
        let issue = ScanIssue(
            path: URL(fileURLWithPath: "/Projects/BranchSpace/worktrees/feature"),
            kind: .staleWorktree,
            message: "This Git worktree is no longer present on disk."
        )

        let decoded = try roundTrip(issue)

        #expect(decoded == issue)
        #expect(decoded.kind == .staleWorktree)
    }

    @Test("worktree records saved with only isDirty still decode", arguments: [
        (true, GitWorkingState.dirty),
        (false, .clean)
    ])
    func legacyWorktreeRecordDecodes(isDirty: Bool, expected: GitWorkingState) throws {
        let json = """
        {
          "id": "worktree-1",
          "path": "file:///Projects/BranchSpace",
          "branchName": "main",
          "isMainWorktree": true,
          "isDirty": \(isDirty)
        }
        """

        let worktree = try JSONDecoder().decode(WorktreeRecord.self, from: Data(json.utf8))

        #expect(worktree.gitState == expected)
        #expect(worktree.isDirty == isDirty)
        #expect(worktree.branchName == "main")
        #expect(worktree.isMainWorktree)
    }

    @Test("worktree records round-trip an unknown Git state")
    func worktreeRecordRoundTrip() throws {
        let worktree = WorktreeRecord(
            id: "worktree-2",
            path: URL(fileURLWithPath: "/Projects/BranchSpace-feature"),
            branchName: "feature/payment",
            isMainWorktree: false,
            gitState: .unknown(reason: "Worktree folder is missing")
        )

        let decoded = try roundTrip(worktree)

        #expect(decoded == worktree)
        #expect(decoded.isDirty == false)
    }

    @Test("a put-back receipt is .reverted, stored as \"reverted\" and shown as \"Put back\"")
    func revertedStatus() throws {
        #expect(CleanupStatus.reverted.rawValue == "reverted")
        #expect(CleanupStatus.reverted.displayName == "Put back")
        #expect(CleanupStatus.completed.displayName == "Completed")
        #expect(CleanupStatus.partial.displayName == "Partial")
        #expect(CleanupStatus.failed.displayName == "Failed")
        #expect(CleanupStatus.canceled.displayName == "Canceled")
        #expect(CleanupStatus.planned.displayName == "Planned")
        #expect(try roundTrip([CleanupStatus.reverted]) == [.reverted])
    }

    private func roundTrip<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }
}
