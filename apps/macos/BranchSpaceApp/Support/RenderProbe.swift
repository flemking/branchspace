#if DEBUG
import Foundation
import os

/// DEBUG-only body-evaluation counter. Call `RenderProbe.tick("Sidebar")` from a view's body; once a second it
/// logs how many times each probe fired to the `render` category, so a view that re-renders during a scan shows
/// up in `script/build_and_run.sh --telemetry`.
@MainActor
enum RenderProbe {
    private static let logger = Logger(subsystem: "com.webxify.branchspace", category: "render")
    private static var counts: [String: Int] = [:]
    private static var flushScheduled = false

    static func tick(_ name: String) {
        counts[name, default: 0] += 1
        guard !flushScheduled else { return }
        flushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            for (name, count) in counts.sorted(by: { $0.key < $1.key }) {
                logger.info("\(name, privacy: .public): \(count) renders/s")
            }
            counts.removeAll()
            flushScheduled = false
        }
    }
}
#endif
