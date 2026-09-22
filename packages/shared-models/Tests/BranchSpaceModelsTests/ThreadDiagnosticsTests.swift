import Testing
@testable import BranchSpaceModels

@Suite("Thread diagnostics")
struct ThreadDiagnosticsTests {
    @Test("off-main checks are disabled unless the app turns them on")
    func disabledByDefault() {
        #expect(ThreadDiagnostics.isOffMainCheckEnabled == false)
        // Disabled, so this must not trap even on the main thread (the CLI runs engines there).
        ThreadDiagnostics.assertOffMain("ThreadDiagnosticsTests")
    }
}
