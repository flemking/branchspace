#if DEBUG
import Dispatch
import os

/// DEBUG-only main-thread stall detector.
///
/// A background timer pings the main queue every 100 ms. When a ping takes longer than 250 ms to be serviced, it
/// logs `Main thread stalled for <n> ms` to the `watchdog` category, so a hang shows up in Console even when it's
/// too short to notice. Only one ping is outstanding at a time.
final class MainThreadWatchdog: @unchecked Sendable {
    static let shared = MainThreadWatchdog()

    private static let pingInterval: DispatchTimeInterval = .milliseconds(100)
    private static let stallThresholdMilliseconds: UInt64 = 250

    private let logger = Logger(subsystem: "com.webxify.branchspace", category: "watchdog")
    private let queue = DispatchQueue(label: "com.webxify.branchspace.watchdog", qos: .utility)
    private let pingOutstanding = OSAllocatedUnfairLock(initialState: false)
    /// Created once by `start()`, on the watchdog queue, and never replaced.
    private var timer: (any DispatchSourceTimer)?

    private init() {}

    /// Starts pinging. Calling it again does nothing.
    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + Self.pingInterval, repeating: Self.pingInterval)
            source.setEventHandler { [weak self] in self?.ping() }
            timer = source
            source.resume()
        }
    }

    private func ping() {
        let shouldPing = pingOutstanding.withLock { outstanding in
            guard !outstanding else { return false }
            outstanding = true
            return true
        }
        guard shouldPing else { return }
        let sentAt = DispatchTime.now().uptimeNanoseconds
        DispatchQueue.main.async { [self] in
            let milliseconds = (DispatchTime.now().uptimeNanoseconds - sentAt) / 1_000_000
            if milliseconds > Self.stallThresholdMilliseconds {
                logger.warning("Main thread stalled for \(milliseconds) ms")
            }
            pingOutstanding.withLock { $0 = false }
        }
    }
}
#endif
