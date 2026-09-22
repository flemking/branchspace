import os
import BranchSpaceModels
import ScannerCore

/// Collects scan progress on the engine's thread so the main actor can apply it in batches without losing any.
///
/// The engine calls `record(_:)` synchronously for every event, so events keep their order. Every newly measured
/// project is appended; the counters are kept only as the latest event, tagged with an increasing sequence
/// number. The main actor calls `drain(after:)` every ~100 ms and applies all the projects it gets, plus the
/// counters when they are newer than the ones it last applied.
final class ScanProgressAccumulator: Sendable {
    struct Drain: Sendable {
        /// Every project recorded since the previous drain, in the order the engine measured them.
        let projects: [ProjectRecord]
        /// The latest progress, or nil when it isn't newer than the sequence the caller already applied.
        let progress: ScanProgress?
        /// The sequence number of the latest recorded event (0 before any).
        let sequence: Int
    }

    private struct State {
        var pendingProjects: [ProjectRecord] = []
        var lastRecordedProject: ProjectRecord?
        var latest: ScanProgress?
        var sequence = 0
    }

    // `OSAllocatedUnfairLock`, not `Mutex`: the app targets macOS 14 and `Mutex` needs macOS 15.
    private let state = OSAllocatedUnfairLock(initialState: State())

    func record(_ progress: ScanProgress) {
        state.withLock { state in
            state.sequence += 1
            state.latest = progress
            // The engine repeats the last measured project on events that only update counters.
            if let project = progress.latestProject, project != state.lastRecordedProject {
                state.pendingProjects.append(project)
                state.lastRecordedProject = project
            }
        }
    }

    func drain(after appliedSequence: Int) -> Drain {
        state.withLock { state in
            let projects = state.pendingProjects
            state.pendingProjects.removeAll(keepingCapacity: true)
            let progress = state.sequence > appliedSequence ? state.latest : nil
            return Drain(projects: projects, progress: progress, sequence: state.sequence)
        }
    }
}
