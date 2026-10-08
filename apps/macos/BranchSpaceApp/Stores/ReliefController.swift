import Foundation
import Observation

/// One thing "Free space now" or an automatic prune runs, and how to run it.
struct ReliefStep {
    let id: String
    let title: String
    let run: @MainActor () async -> ReliefStepResult
}

enum ReliefStepResult: Equatable {
    case freed(UInt64)
    /// Moved to the Trash: it comes back only once the Trash is emptied.
    case moved(UInt64)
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
    }

    var isPresented = false
    private(set) var phase: Phase = .choosing
    private(set) var rows: [Row] = []
    private(set) var freedBytes: UInt64 = 0
    /// What went to the Trash and is still there: never counted as freed.
    private(set) var movedBytes: UInt64 = 0
    /// Free space when the run started, to show "now N free" against.
    private(set) var availableBefore: UInt64?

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
        guard phase != .running else { isPresented = true; return }
        phase = .choosing
        rows = []
        freedBytes = 0
        movedBytes = 0
        hasChosen = false
        chosen = []
        isPresented = true
    }

    func dismiss() {
        guard phase != .running else { return }
        isPresented = false
    }

    /// Runs the steps in order, each after the one before has finished, and records how each went.
    func run(_ steps: [ReliefStep], availableBefore: UInt64?) async {
        guard phase != .running, !steps.isEmpty else { return }
        phase = .running
        freedBytes = 0
        movedBytes = 0
        self.availableBefore = availableBefore
        rows = steps.map { Row(id: $0.id, title: $0.title, status: .waiting) }
        for (index, step) in steps.enumerated() {
            rows[index].status = .running
            let result = await step.run()
            switch result {
            case .freed(let bytes):
                freedBytes += bytes
                rows[index].status = .done(bytes)
            case .moved(let bytes):
                movedBytes += bytes
                rows[index].status = .moved(bytes)
            case .skipped(let reason):
                rows[index].status = .skipped(reason)
            case .failed(let reason):
                rows[index].status = .failed(reason)
            }
        }
        phase = .finished
    }

    /// The Trash was emptied after the run: what it moved is freed now.
    func trashEmptied(freedBytes bytes: UInt64) {
        freedBytes += bytes
        movedBytes = 0
    }
}
