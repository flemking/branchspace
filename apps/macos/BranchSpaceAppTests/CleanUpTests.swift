import Foundation
import Testing
import BranchSpaceModels
@testable import BranchSpaceApp

@MainActor
@Suite("Clean Up: running, Done and its receipt")
struct CleanUpTests {
    private let gigabyte: UInt64 = 1_000_000_000

    @Test("durations read as seconds, minutes and hours")
    func duration() {
        #expect(CleanUpSummary.duration(0) == "0 s")
        #expect(CleanUpSummary.duration(40.4) == "40 s")
        #expect(CleanUpSummary.duration(120) == "2 min")
        #expect(CleanUpSummary.duration(160) == "2 min 40 s")
        #expect(CleanUpSummary.duration(3900) == "1 h 5 min")
        #expect(CleanUpSummary.duration(-3) == "0 s")
    }

    @Test("the status and the closing note only claim what the steps did")
    func summary() {
        #expect(CleanUpSummary.status([.done(1), .moved(2)]) == .completed)
        #expect(CleanUpSummary.status([.done(1), .skipped("Codex is open.")]) == .partial)
        #expect(CleanUpSummary.status([.skipped("Codex is open."), .failed("exit 1")]) == .failed)

        #expect(CleanUpSummary.note([.skipped("x")]) == nil)
        let pruned = CleanUpSummary.note([.done(1)])
        #expect(pruned?.contains("come back on the next install") == true)
        #expect(pruned?.contains("Trash") == false)
        let moved = CleanUpSummary.note([.moved(1)])
        #expect(moved?.contains("Put Back") == true)
        #expect(moved?.contains("next install") == false)
    }

    @Test("Activity's recovered total leaves out Clean Up summaries, whose steps are counted already")
    func recovered() {
        func receipt(_ id: String, project: String, bytes: UInt64, status: CleanupStatus = .completed) -> CleanupReceipt {
            CleanupReceipt(id: id, projectID: project, mode: .toolCommand, createdAt: Date(), paths: [], estimatedBytes: bytes,
                           status: status, wakeCommand: nil)
        }
        let receipts = [
            receipt("step-1", project: "devdata:npm", bytes: 3 * gigabyte),
            receipt("step-2", project: "devdata:pnpm", bytes: 2 * gigabyte),
            receipt("run", project: "cleanup:run", bytes: 5 * gigabyte),
            receipt("back", project: "p1", bytes: gigabyte, status: .reverted)
        ]
        #expect(receipts[2].isCleanUpSummary && !receipts[0].isCleanUpSummary)
        #expect(ReceiptPresentation.recoveredBytes(receipts) == 5 * gigabyte)
    }

    @Test("a run keeps one summary receipt, and running a skipped step again updates it")
    func receipt() async throws {
        let receipts = SummaryReceipts()
        let controller = ReliefController()
        var codexOpen = true
        let steps = [
            ReliefStep(id: "npm", title: "npm cache") { .freed(3 * gigabyte) },
            ReliefStep(id: "codex", title: "Codex sessions") { codexOpen ? .skipped("Codex is open.") : .moved(gigabyte) },
            ReliefStep(id: "apps", title: "Old apps") { .moved(2 * gigabyte) }
        ]
        controller.present()
        await controller.run(steps, availableBefore: 10 * gigabyte, opensLast: "Rebuildable folders in 2 idle projects", history: receipts)

        let planned = try #require(receipts.planned.first)
        #expect(receipts.planned.count == 1)
        #expect(planned.isCleanUpSummary && planned.status == .planned && planned.projectID == "cleanup:\(planned.id)")
        #expect(controller.receiptID == planned.id)
        #expect(controller.opensLast == "Rebuildable folders in 2 idle projects")
        #expect(receipts.results[1] == CandidateResult(path: "Codex sessions", outcome: .skipped(reason: "Codex is open.")))
        #expect(receipts.finalized?.status == .partial)
        #expect(receipts.finalized?.bytes == 5 * gigabyte)
        #expect(controller.duration != nil)

        codexOpen = false
        await controller.rerun("npm")
        #expect(controller.freedBytes == 3 * gigabyte, "a step that worked isn't run again")
        await controller.rerun("codex")
        #expect(controller.rows[1].status == .moved(gigabyte))
        #expect(receipts.results[1] == CandidateResult(path: "Codex sessions", outcome: .removed))
        #expect(receipts.finalized?.status == .completed)
        #expect(receipts.finalized?.bytes == 6 * gigabyte)
    }
}

@MainActor
private final class SummaryReceipts: ReceiptWriting {
    var planned: [CleanupReceipt] = []
    var results: [Int: CandidateResult] = [:]
    var finalized: (status: CleanupStatus, bytes: UInt64)?
    func insertPlannedReceipt(_ receipt: CleanupReceipt) async throws { planned.append(receipt) }
    func appendResult(receiptID: String, ordinal: Int, result: CandidateResult) async throws { results[ordinal] = result }
    func finalizeReceipt(id: String, status: CleanupStatus, paths: [String], estimatedBytes: UInt64) async throws {
        finalized = (status, estimatedBytes)
    }
}
