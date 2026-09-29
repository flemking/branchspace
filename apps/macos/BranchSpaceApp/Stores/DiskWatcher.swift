import AppKit
import Foundation
import Observation
import ProServices

/// Watches the free space of the disk your work lives on, so BranchSpace can warn before it runs out rather than
/// after. It reads the home folder's volume (the one that fills up), whichever folder is being scanned.
///
/// It polls faster the lower the disk gets, re-reads when the Mac wakes, and reports every reading through
/// `onReading`; the level logic itself lives in `ProServices.DiskPressure` so it is tested without any UI.
@MainActor
@Observable
final class DiskWatcher {
    /// One reading: what the disk has left and what that means.
    struct Reading: Equatable {
        let storage: VolumeStorage
        let level: DiskLevel
        let previousLevel: DiskLevel
        let burnRate: BurnRate?
    }

    private(set) var storage: VolumeStorage?
    private(set) var level: DiskLevel = .ok
    private(set) var burnRate: BurnRate?

    /// Free space, in GB, below which the level is low and critical. Changing either re-evaluates at once.
    var lowGB = AppSettings.defaultLowThresholdGB { didSet { if lowGB != oldValue { reevaluate() } } }
    var criticalGB = AppSettings.defaultCriticalThresholdGB { didSet { if criticalGB != oldValue { reevaluate() } } }

    /// Called after every reading, so the alert throttle can repeat and auto-prune can notice a level change.
    var onReading: ((Reading) -> Void)?

    private let read: () -> VolumeStorage?
    private let now: () -> Date
    private var samples: [DiskSample] = []
    private var loop: Task<Void, Never>?
    private var wakeObserver: (any NSObjectProtocol)?

    /// How many minutes of readings the burn rate looks at.
    private static let memory: TimeInterval = 35 * 60

    init(
        read: @escaping () -> VolumeStorage? = { VolumeStorage.read(from: FileManager.default.homeDirectoryForCurrentUser) },
        now: @escaping () -> Date = Date.init
    ) {
        self.read = read
        self.now = now
    }

    var thresholds: DiskThresholds {
        DiskThresholds(lowGB: lowGB, criticalGB: criticalGB, totalBytes: storage?.totalBytes ?? 0)
    }

    /// How long to wait before the next reading: the emptier the disk, the more often.
    static func interval(for level: DiskLevel) -> Duration {
        switch level {
        case .ok: .seconds(300)
        case .low: .seconds(60)
        case .critical, .emergency: .seconds(20)
        }
    }

    func start() {
        guard loop == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.sample()
                try? await Task.sleep(for: Self.interval(for: self.level))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    /// Reads free space now (after a cleanup, when the app comes forward, on wake).
    func sample() {
        guard let reading = read() else { return }
        let date = now()
        samples.append(DiskSample(date: date, availableBytes: reading.availableBytes))
        samples.removeAll { date.timeIntervalSince($0.date) > Self.memory }
        burnRate = BurnRate(samples: samples, now: date)
        evaluate(reading)
    }

    private func reevaluate() {
        guard let storage else { return }
        evaluate(storage)
    }

    private func evaluate(_ reading: VolumeStorage) {
        storage = reading
        let previous = level
        level = DiskPressure.level(available: reading.availableBytes, thresholds: thresholds, previous: previous)
        onReading?(Reading(storage: reading, level: level, previousLevel: previous, burnRate: burnRate))
    }
}
