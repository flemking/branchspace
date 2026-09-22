import Foundation
import Testing
import BranchSpaceModels
import SafetyEngine
@testable import BranchSpaceApp

@Suite("Cleanup outcome presentation")
struct CleanupOutcomePresentationTests {
    // MARK: - Results view

    @Test("every item completed ⇒ no results view, one toast for everything moved")
    func allCompleted() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules", ".next"])
        let b = OutcomeFixture.item("beta", candidates: ["dist"])
        let outcome = CleanupReviewOutcome(items: [
            .init(item: a, receipt: OutcomeFixture.receipt(for: a, trashed: ["node_modules", ".next"], bytes: 3_000_000), interruption: nil, expired: false),
            .init(item: b, receipt: OutcomeFixture.receipt(for: b, trashed: ["dist"], bytes: 2_000_000), interruption: nil, expired: false)
        ])

        let results = CleanupResults(outcome: outcome)

        #expect(!results.needsAttention)
        #expect(results.rows.map(\.badge) == [.completed, .completed])
        #expect(results.rows.allSatisfy { $0.lines.isEmpty })
        #expect(results.retryProjects.isEmpty)
        #expect(results.movedReceipts.map(\.id) == outcome.receipts.map(\.id))
        #expect(results.movedBytes == 5_000_000)
    }

    @Test("a partial item lists each failed or skipped path with its reason and is offered for review again")
    func partialListsPerPathReasons() throws {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules", ".next", "dist"])
        let receipt = OutcomeFixture.receipt(
            for: a,
            trashed: ["node_modules"],
            skipped: [".next": "A process is using this folder."],
            failed: ["dist": "Permission denied."],
            bytes: 1_000
        )
        let outcome = CleanupReviewOutcome(items: [.init(item: a, receipt: receipt, interruption: nil, expired: false)])

        let results = CleanupResults(outcome: outcome)

        #expect(results.needsAttention)
        let row = try #require(results.rows.first)
        #expect(row.title == "alpha / main")
        #expect(row.badge == .partial)
        #expect(row.badge.title == "Partial")
        #expect(row.lines == [
            .init(name: ".next", reason: "A process is using this folder."),
            .init(name: "dist", reason: "Permission denied.")
        ])
        #expect(results.retryProjects.map(\.id) == [a.project.id])
        #expect(results.movedReceipts.map(\.id) == [receipt.id])
        #expect(results.movedBytes == 1_000)
    }

    @Test("an expired item reads the expiry sentence, is failed and is included in Review Again")
    func expiredItem() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let b = OutcomeFixture.item("beta", candidates: ["dist"])
        let outcome = CleanupReviewOutcome(items: [
            .init(item: a, receipt: OutcomeFixture.receipt(for: a, trashed: ["node_modules"], bytes: 10), interruption: nil, expired: false),
            .init(item: b, receipt: nil, interruption: SafetyEngineError.planExpired.localizedDescription, expired: true)
        ])

        let results = CleanupResults(outcome: outcome)

        #expect(results.needsAttention)
        #expect(results.rows.map(\.badge) == [.completed, .failed])
        #expect(results.rows[1].lines == [.init(name: nil, reason: "The review expired before BranchSpace reached it — review it again.")])
        #expect(results.retryProjects.map(\.id) == [b.project.id])
        #expect(results.movedBytes == 10)
    }

    @Test("an item refused before it began is failed with the refusal as its only line")
    func refusedItem() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let outcome = CleanupReviewOutcome(items: [
            .init(item: a, receipt: nil, interruption: "Files changed since review. Review it again.", expired: false)
        ])

        let results = CleanupResults(outcome: outcome)

        #expect(results.rows.first?.badge == .failed)
        #expect(results.rows.first?.lines == [.init(name: nil, reason: "Files changed since review. Review it again.")])
        #expect(results.retryProjects.map(\.id) == [a.project.id])
        #expect(results.movedReceipts.isEmpty)
    }

    @Test("everything moved but the receipt couldn't be finished ⇒ completed with a note, not retried")
    func completedWithRecordingProblem() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules"], bytes: 10)
        let outcome = CleanupReviewOutcome(items: [
            .init(item: a, receipt: receipt, interruption: "The cleanup ran, but BranchSpace couldn't save its manifest: disk full", expired: false)
        ])

        let results = CleanupResults(outcome: outcome)

        #expect(results.needsAttention)
        #expect(results.rows.first?.badge == .completed)
        #expect(results.rows.first?.lines.count == 1)
        #expect(results.retryProjects.isEmpty)
    }

    // MARK: - Toasts

    @Test("the completion toast names the moved size and offers Put Back and Show in Trash")
    func completionToast() throws {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules"], bytes: 1_500_000)

        let toast = try #require(CleanupToast.moved([receipt]))

        #expect(toast.title == "Moved \(branchSpaceFormatBytes(1_500_000)) to the Trash")
        #expect(toast.subtitle == "Disk space returns when the Trash is emptied.")
        #expect(toast.actions == [.putBack, .showInTrash])
        #expect(toast.receipts.map(\.id) == [receipt.id])
        #expect(CleanupToast.moved([]) == nil)
    }

    @Test("Put Back of everything ⇒ \"Put back <size>.\" and every receipt reverted")
    func putBackEverything() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules", ".next"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules", ".next"], bytes: 4_000_000)
        let restored = TrashRestorer().outcomesForTest(receipt, all: .restored)

        let outcome = PutBackOutcome(receipts: [receipt], results: [receipt.id: restored])
        let toast = CleanupToast.putBack(outcome)

        #expect(outcome.revertedReceiptIDs == [receipt.id])
        #expect(outcome.restored == 2)
        #expect(outcome.attempted == 2)
        #expect(outcome.problems.isEmpty)
        #expect(toast.title == "Put back \(branchSpaceFormatBytes(4_000_000)).")
        #expect(toast.actions.isEmpty)
    }

    @Test("a Put Back with problems keeps the receipt's status and lists what couldn't be restored")
    func putBackWithProblems() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules", ".next"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules", ".next"], bytes: 4_000_000)
        let paths = receipt.results.map(\.path)
        let results = [
            TrashRestorer.Result(path: paths[0], outcome: .restored),
            TrashRestorer.Result(path: paths[1], outcome: .conflict("Something already exists at the original location."))
        ]

        let outcome = PutBackOutcome(receipts: [receipt], results: [receipt.id: results])
        let toast = CleanupToast.putBack(outcome)

        #expect(outcome.revertedReceiptIDs.isEmpty)
        #expect(outcome.problems == [.init(name: ".next", message: "Something already exists at the original location.")])
        #expect(toast.title == "Put back 1 of 2 folders.")
        #expect(toast.subtitle == ".next: Something already exists at the original location.")
        #expect(toast.actions == [.showInTrash])
    }

    @Test("nothing restored ⇒ \"Couldn't put the folders back.\" and at most three problem lines")
    func putBackNothing() {
        let a = OutcomeFixture.item("alpha", candidates: ["a", "b", "c", "d"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["a", "b", "c", "d"], bytes: 1)
        let results = receipt.results.map { TrashRestorer.Result(path: $0.path, outcome: .unavailable("No longer in the Trash.")) }

        let toast = CleanupToast.putBack(PutBackOutcome(receipts: [receipt], results: [receipt.id: results]))

        #expect(toast.title == "Couldn't put the folders back.")
        #expect(toast.subtitle == """
        a: No longer in the Trash.
        b: No longer in the Trash.
        c: No longer in the Trash.
        and 1 more
        """)
    }

    @Test("a status that couldn't be recorded is reported, and that receipt isn't counted as reverted")
    func putBackHistoryFailure() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules"], bytes: 10)
        let outcome = PutBackOutcome(receipts: [receipt], results: [receipt.id: TrashRestorer().outcomesForTest(receipt, all: .restored)])
            .recordingFailed(receiptID: receipt.id, reason: "database is locked")

        let toast = CleanupToast.putBack(outcome)

        #expect(outcome.revertedReceiptIDs.isEmpty)
        #expect(toast.title == "Put back \(branchSpaceFormatBytes(10)).")
        #expect(toast.subtitle == "History couldn't be updated: database is locked")
    }

    @Test("Show in Trash targets only trashed results")
    func trashURLs() {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules", "dist"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules"], failed: ["dist": "Nope."], bytes: 1)

        #expect(PutBackOutcome.trashURLs(in: [receipt]) == [URL(fileURLWithPath: "/Trash/alpha-node_modules")])
    }
}

private enum OutcomeFixture {
    static let root = URL(fileURLWithPath: "/Projects", isDirectory: true)

    static func item(_ name: String, candidates names: [String]) -> CleanupReviewItem {
        let project = Fixtures.project(name, under: root)
        let candidates = names.map {
            CleanupCandidate(path: project.path.appendingPathComponent($0), reason: "Generated.", estimatedBytes: 1)
        }
        let plan = CleanupPlan(projectID: project.id, mode: .trash, candidates: candidates, protectedReasons: [], fingerprint: name)
        return CleanupReviewItem(project: project, plan: plan)
    }

    static func receipt(
        for item: CleanupReviewItem,
        trashed: [String],
        skipped: [String: String] = [:],
        failed: [String: String] = [:],
        bytes: UInt64
    ) -> CleanupReceipt {
        let results = item.plan.candidates.compactMap { candidate -> CandidateResult? in
            let name = candidate.path.lastPathComponent
            if trashed.contains(name) {
                return CandidateResult(path: candidate.path.path, outcome: .trashed(
                    trashPath: "/Trash/\(item.project.repositoryName)-\(name)", device: 1, inode: 2
                ))
            }
            if let reason = skipped[name] { return CandidateResult(path: candidate.path.path, outcome: .skipped(reason: reason)) }
            if let message = failed[name] { return CandidateResult(path: candidate.path.path, outcome: .failed(message: message)) }
            return nil
        }
        let totals = CleanupTotals(results: results, plan: item.plan)
        return CleanupReceipt(
            id: "receipt-\(item.project.repositoryName)",
            projectID: item.project.id,
            mode: .trash,
            createdAt: Date(timeIntervalSince1970: 1_000),
            paths: totals.paths,
            estimatedBytes: bytes,
            status: totals.status,
            wakeCommand: nil,
            repositoryName: item.project.repositoryName,
            branchName: item.project.branchName,
            results: results
        )
    }
}

private extension TrashRestorer {
    /// The same outcome for every trashed result of `receipt`, without touching the file system.
    func outcomesForTest(_ receipt: CleanupReceipt, all outcome: Outcome) -> [Result] {
        receipt.results.compactMap { result in
            guard case .trashed = result.outcome else { return nil }
            return Result(path: result.path, outcome: outcome)
        }
    }
}
