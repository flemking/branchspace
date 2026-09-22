import Dispatch
import os

/// DEBUG-only checks that engine work never runs on the main thread.
///
/// Off by default: the CLI runs the engines on its main thread, so only the app turns the checks on, at launch,
/// in DEBUG builds. In release builds `assertOffMain` does nothing.
public enum ThreadDiagnostics {
    private static let enabled = OSAllocatedUnfairLock(initialState: false)

    /// Whether `assertOffMain` checks the calling thread. Only the app sets this, and only in DEBUG.
    public static var isOffMainCheckEnabled: Bool {
        get { enabled.withLock { $0 } }
        set { enabled.withLock { $0 = newValue } }
    }

    /// Traps (DEBUG builds, checks enabled) when called on the main queue. `what` names the entry point for
    /// whoever reads the crash.
    public static func assertOffMain(_ what: StaticString) {
        #if DEBUG
        guard isOffMainCheckEnabled else { return }
        dispatchPrecondition(condition: .notOnQueue(.main))
        #endif
    }
}
