import Foundation
import Observation
import BranchSpaceModels
import DeveloperData

/// One thing "Free space now" or an automatic prune runs, and how to run it.
struct ReliefStep {
    /// Something the step covers, for the Done list.
    struct Item: Equatable {
        let name: String
        var bytes: UInt64?
    }

    let id: String
    let title: String
    /// How it frees space ("pnpm store prune", "In the Trash · Put Back works").
    var how: String?
    var items: [Item] = []
    /// What it's doing while it runs ("pnpm store prune…").
    var doing: String?
    var category: DevDataCategory?
    let run: @MainActor () async -> ReliefStepResult
}

enum ReliefStepResult: Equatable {
    case freed(UInt64)
    /// Moved to the Trash: it comes back only once the Trash is emptied.
    case moved(UInt64)
    /// Part of it worked; the reason says why the rest stayed.
    case partly(bytes: UInt64, moved: Bool, reason: String)
    /// Left alone on purpose: something that uses it is running.
    case skipped(String)
    case failed(String)
}

/// The "Free space now" sheet's state: what's chosen, and how the steps went while they run one after another.
@MainActor
@Observable
final class ReliefController {
    enum Phase: Equatable {
        case choosing
        case running
        case finished
    }

    enum Status: Equatable {
        case waiting
        case running
        case done(UInt64)
        case moved(UInt64)
        case skipped(String)
        case failed(String)
    }

    struct Row: Identifiable, Equatable {
        let id: String
        let title: String
        var status: Status
        var how: String?
        var items: [ReliefStep.Item] = []
        var doing: String?
        var category: DevDataCategory?
        /// Why part of it stayed, when the step worked otherwise.
        var leftBehind: String?
    }

    var isPresented = false
    private(set) var phase: Phase = .choosing
    private(set) var rows: [Row] = []
    private(set) var freedBytes: UInt64 = 0
    /// What went to the Trash and is still there: never counted as freed.
    private(set) var movedBytes: UInt64 = 0
    /// Free space when the run started, to show "now N free" against.
    private(set) var availableBefore: UInt64?
    private(set) var startedAt: Date?
    private(set) var finishedAt: Date?
    /// A review that opens once the sheet closes (idle projects' folders), shown as the last step.
    private(set) var opensLast: String?
    /// The run's summary receipt in Activity, once it's recorded.
    private(set) var receiptID: String?

    private var steps: [ReliefStep] = []
    private var history: (any ReceiptWriting)?

    var duration: TimeInterval? {
        guard let startedAt, let finishedAt else { return nil }
        return finishedAt.timeIntervalSince(startedAt)
    }

    /// A step is running: the run itself, or one step run again from Done.
    var isBusy: Bool { phase == .running || rows.contains { $0.status == .running } }

    private var chosen: Set<String> = []
    private var hasChosen = false

    /// The selection to show: the user's own once they've changed it, otherwise what's suggested now (suggestions can
    /// still be arriving while Docker answers).
    func selection(suggested: Set<String>, available: Set<String>) -> Set<String> {
        (hasChosen ? chosen : suggested).intersection(available)
    }

    func toggle(_ id: String, currentSelection: Set<String>) {
        var next = currentSelection
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        chosen = next
        hasChosen = true
    }

    func present() {
        guard !isBusy else { isPresented = true; return }
        phase = .choosing
        rows = []
        freedBytes = 0
        movedBytes = 0
        opensLast = nil
        receiptID = nil
        hasChosen = false
        chosen = []
        isPresented = true
    }

    func dismiss() {
        guard !isBusy else { return }
        isPresented = false
    }

    /// Runs the steps in order, each after the one before has finished, and records how each went. With `history`, the
    /// run keeps one summary receipt (`cleanup:<id>`) next to the receipts each step writes for itself.
    func run(_ steps: [ReliefStep], availableBefore: UInt64?, opensLast: String? = nil, history: (any ReceiptWriting)? = nil) async {
        guard !isBusy, !steps.isEmpty else { return }
        phase = .running
        freedBytes = 0
        movedBytes = 0
        self.availableBefore = availableBefore
        self.opensLast = opensLast
        self.steps = steps
        self.history = history
        startedAt = Date()
        finishedAt = nil
        receiptID = nil
        rows = steps.map(Row.init)
        if let history {
            let id = UUID().uuidString
            let receipt = CleanupReceipt(
                id: id, projectID: CleanUpSummary.projectIDPrefix + id, mode: .toolCommand, createdAt: startedAt ?? Date(),
                paths: [], estimatedBytes: 0, status: .planned, wakeCommand: nil,
                repositoryName: "Clean Up", branchName: "\(steps.count) step\(steps.count == 1 ? "" : "s")"
            )
            // Each step records itself first; the summary is a convenience, so a failed write doesn't stop the run.
            if (try? await history.insertPlannedReceipt(receipt)) != nil { receiptID = id }
        }
        for index in steps.indices {
            await perform(index)
        }
        finishedAt = Date()
        phase = .finished
        await finalizeReceipt()
    }

    /// Runs one skipped or failed step again from Done, and updates the run's receipt.
    func rerun(_ id: String) async {
        guard phase == .finished, !isBusy, let index = rows.firstIndex(where: { $0.id == id }), index < steps.count else { return }
        switch rows[index].status {
        case .skipped, .failed: break
        default: return
        }
        await perform(index)
        await finalizeReceipt()
    }

    /// Runs one more step from Done (an app that was in the way has quit), and adds it to the run's receipt.
    func add(_ step: ReliefStep) async {
        guard phase == .finished, !isBusy, !rows.contains(where: { $0.id == step.id }) else { return }
        steps.append(step)
        rows.append(Row(step))
        await perform(rows.count - 1)
        await finalizeReceipt()
    }

    private func perform(_ index: Int) async {
        rows[index].status = .running
        rows[index].leftBehind = nil
        let result = await steps[index].run()
        switch result {
        case .freed(let bytes):
            freedBytes += bytes
            rows[index].status = .done(bytes)
        case .moved(let bytes):
            movedBytes += bytes
            rows[index].status = .moved(bytes)
        case .partly(let bytes, let moved, let reason):
            if moved { movedBytes += bytes } else { freedBytes += bytes }
            rows[index].status = moved ? .moved(bytes) : .done(bytes)
            rows[index].leftBehind = reason
        case .skipped(let reason):
            rows[index].status = .skipped(reason)
        case .failed(let reason):
            rows[index].status = .failed(reason)
        }
        if let history, let receiptID {
            let result = CleanUpSummary.result(title: rows[index].title, status: rows[index].status)
            try? await history.appendResult(receiptID: receiptID, ordinal: index, result: result)
        }
    }

    private func finalizeReceipt() async {
        guard let history, let receiptID else { return }
        try? await history.finalizeReceipt(
            id: receiptID, status: CleanUpSummary.status(rows.map(\.status)), paths: [], estimatedBytes: freedBytes + movedBytes)
    }

    /// The Trash was emptied after the run: what it moved is freed now.
    func trashEmptied(freedBytes bytes: UInt64) {
        freedBytes += bytes
        movedBytes = 0
    }
}

extension ReliefController.Row {
    init(_ step: ReliefStep) {
        self.init(id: step.id, title: step.title, status: .waiting, how: step.how, items: step.items, doing: step.doing, category: step.category)
    }
}
