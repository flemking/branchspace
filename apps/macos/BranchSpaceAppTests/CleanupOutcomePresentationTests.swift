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
        #expect(row.lines.map(\.summary) == [
            ".next: A process is using this folder.",
            "dist: Permission denied."
        ])
        #expect(row.lines.map(\.path) == [a.project.path.appendingPathComponent(".next").path, a.project.path.appendingPathComponent("dist").path])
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
        #expect(results.rows[1].lines.map(\.summary) == ["The review expired before BranchSpace reached it — review it again."])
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
        #expect(results.rows.first?.lines.map(\.summary) == ["Files changed since review. Review it again."])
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

    @Test("same-named folders in a monorepo stay distinct: named relative to the project, keyed uniquely")
    func sameNamedPathsStayDistinct() {
        let a = OutcomeFixture.item("alpha", candidates: ["packages/a/node_modules", "packages/b/node_modules"])
        let receipt = OutcomeFixture.receipt(
            for: a,
            trashed: [],
            failed: ["packages/a/node_modules": "Permission denied.", "packages/b/node_modules": "Permission denied."],
            bytes: 0
        )
        let outcome = CleanupReviewOutcome(items: [
            .init(item: a, receipt: receipt, interruption: "Nothing was cleaned.", expired: false)
        ])

        let lines = CleanupResults(outcome: outcome).rows[0].lines

        #expect(lines.map(\.name) == ["packages/a/node_modules", "packages/b/node_modules", nil])
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test("Put Back problems are named relative to the project, or by full path when the project is unknown")
    func putBackProblemNames() {
        let a = OutcomeFixture.item("alpha", candidates: ["packages/a/node_modules", "packages/b/node_modules"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["packages/a/node_modules", "packages/b/node_modules"], bytes: 1)
        let results = receipt.results.map { TrashRestorer.Result(path: $0.path, outcome: .unavailable("No longer in the Trash.")) }

        let known = PutBackOutcome(receipts: [receipt], results: [receipt.id: results], projectRoots: [a.project.id: a.project.path])
        let unknown = PutBackOutcome(receipts: [receipt], results: [receipt.id: results])

        #expect(known.problems.map(\.name) == ["packages/a/node_modules", "packages/b/node_modules"])
        #expect(unknown.problems.map(\.name) == receipt.results.map(\.path))
        #expect(known.problems.map(\.path) == receipt.results.map(\.path))
    }

    @Test("a two-step Put Back ends with the receipt reverted")
    func twoStepPutBackReverts() async throws {
        let folder = try TemporaryFolder("put-back")
        defer { folder.remove() }
        let project = try folder.child("project")
        let trash = try folder.child("FakeTrash")
        var results: [CandidateResult] = []
        for name in ["node_modules", "dist"] {
            let original = project.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
            let trashed = trash.appendingPathComponent(name)
            try FileManager.default.moveItem(at: original, to: trashed)
            let attributes = try FileManager.default.attributesOfItem(atPath: trashed.path)
            results.append(CandidateResult(path: original.path, outcome: .trashed(
                trashPath: trashed.path,
                device: (attributes[.systemNumber] as? NSNumber)?.int64Value,
                inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
            )))
        }
        let receipt = CleanupReceipt(
            id: "two-step", projectID: "p", mode: .trash, createdAt: Date(), paths: results.map(\.path),
            estimatedBytes: 42, status: .completed, wakeCommand: nil, results: results
        )
        let blocker = project.appendingPathComponent("dist")
        try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: false)

        let first = await PutBackOutcome.perform(on: [receipt])
        #expect(first.restored == 1)
        #expect(first.revertedReceiptIDs.isEmpty)

        try FileManager.default.removeItem(at: blocker)
        let second = await PutBackOutcome.perform(on: [receipt])

        #expect(second.restored == 2)
        #expect(second.problems.isEmpty)
        #expect(second.revertedReceiptIDs == ["two-step"])
        #expect(CleanupToast.putBack(second).title == "Put back \(branchSpaceFormatBytes(42)).")
    }

    @Test("closing a cleanup sheet only ever closes that sheet and its own review")
    func sheetClosing() {
        // The user closes the sheet on screen.
        #expect(CleanupSheetClosing(presented: "old", currentReview: "old", requested: "old", isExecuting: false)
            .expected == .init(true, true))
        // Results on screen, review already cleared by the run.
        #expect(CleanupSheetClosing(presented: "old", currentReview: nil, requested: "old", isExecuting: false)
            .expected == .init(true, false))
        // A late nil for the old sheet after Review Again prepared a new review: nothing is touched.
        #expect(CleanupSheetClosing(presented: nil, currentReview: "new", requested: "old", isExecuting: false)
            .expected == .init(false, false))
        #expect(CleanupSheetClosing(presented: "new", currentReview: "new", requested: "old", isExecuting: false)
            .expected == .init(false, false))
        // Never mid-run.
        #expect(CleanupSheetClosing(presented: "old", currentReview: "old", requested: "old", isExecuting: true)
            .expected == .init(false, false))
    }

    // MARK: - Toasts

    @Test("the completion toast names the moved size and offers Put Back and Show in Trash")
    func completionToast() throws {
        let a = OutcomeFixture.item("alpha", candidates: ["node_modules"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["node_modules"], bytes: 1_500_000)

        let toast = try #require(CleanupToast.moved([receipt]))

        #expect(toast.title == "Moved \(branchSpaceFormatBytes(1_500_000)) to the Trash")
        #expect(toast.subtitle == "The space comes back when you empty the Trash.")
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

        let outcome = PutBackOutcome(receipts: [receipt], results: [receipt.id: results], projectRoots: [a.project.id: a.project.path])
        let toast = CleanupToast.putBack(outcome)

        #expect(outcome.revertedReceiptIDs.isEmpty)
        #expect(outcome.problems == [.init(path: paths[1], name: ".next", message: "Something already exists at the original location.")])
        #expect(toast.title == "Put back 1 of 2 folders.")
        #expect(toast.subtitle == ".next: Something already exists at the original location.")
        #expect(toast.actions == [.showInTrash])
    }

    @Test("nothing restored ⇒ \"Couldn't put the folders back.\" and at most three problem lines")
    func putBackNothing() {
        let a = OutcomeFixture.item("alpha", candidates: ["a", "b", "c", "d"])
        let receipt = OutcomeFixture.receipt(for: a, trashed: ["a", "b", "c", "d"], bytes: 1)
        let results = receipt.results.map { TrashRestorer.Result(path: $0.path, outcome: .unavailable("No longer in the Trash.")) }

        let toast = CleanupToast.putBack(PutBackOutcome(receipts: [receipt], results: [receipt.id: results], projectRoots: [a.project.id: a.project.path]))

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
            let name = String(candidate.path.path.dropFirst(item.project.path.path.count + 1))
            if trashed.contains(name) {
                let flat = name.replacingOccurrences(of: "/", with: "-")
                return CandidateResult(path: candidate.path.path, outcome: .trashed(
                    trashPath: "/Trash/\(item.project.repositoryName)-\(flat)", device: 1, inode: 2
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

private extension CleanupSheetClosing {
    var expected: Pair { Pair(closesSheet, clearsReview) }

    struct Pair: Equatable {
        let closes: Bool
        let clears: Bool
        init(_ closes: Bool, _ clears: Bool) { self.closes = closes; self.clears = clears }
    }
}

private extension CleanupResults.Line {
    /// "name: reason", or just the reason for a project-level note.
    var summary: String { name.map { "\($0): \(reason)" } ?? reason }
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
