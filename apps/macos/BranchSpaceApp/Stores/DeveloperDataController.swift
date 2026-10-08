import Foundation
import Observation
import DeveloperData

/// The Developer Data map: package caches, Xcode data, containers, toolchains, AI models and agent data outside your
/// projects, plus memory that spilled onto the disk. Measured in the background; every figure is clone-aware.
@MainActor
@Observable
final class DeveloperDataController {
    private(set) var measurements: [DevDataMeasurement] = []
    private(set) var memory: SystemMemorySnapshot?
    private(set) var isScanning = false
    private(set) var lastScannedAt: Date?
    /// The target shown in the inspector.
    var selection: DevDataTarget.ID?
    /// How much each target grew this week, in bytes on disk (negative when it shrank).
    var growth: [DevDataTarget.ID: Int64] = [:]
    /// Called after each full scan, so the sizes can be recorded.
    var onScanned: (([DevDataMeasurement]) -> Void)?

    private let scanner: DevDataScanner
    private let memoryReader: @Sendable () -> SystemMemorySnapshot
    private var scanTask: Task<Void, Never>?
    /// A fresh map is reused for this long unless the user asks for a rescan.
    static let freshness: TimeInterval = 10 * 60

    init(scanner: DevDataScanner = DevDataScanner(), memoryReader: @escaping @Sendable () -> SystemMemorySnapshot = { SystemMemory.snapshot() }) {
        self.scanner = scanner
        self.memoryReader = memoryReader
    }

    // MARK: - Totals

    /// Everything found, on disk.
    var totalOnDiskBytes: UInt64 { measurements.reduce(0) { $0 + $1.onDiskBytes } }

    /// What cleaning could give back: freeable bytes of every target that can be cleaned (not the informational ones).
    var cleanableBytes: UInt64 {
        measurements.filter { $0.target.cleaning != .informational }.reduce(0) { $0 + $1.freeableBytes }
    }

    /// Cleanable bytes per category, largest first, for the map's bar — the same targets the headline counts, so
    /// folders shown for information (your settings and history) never inflate it.
    var bytesByCategory: [(category: DevDataCategory, bytes: UInt64)] {
        Dictionary(grouping: measurements.filter { $0.target.cleaning != .informational }, by: \.target.category)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.freeableBytes }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }

    /// Measurements grouped by category, in catalog order, each group largest first.
    var sections: [(category: DevDataCategory, items: [DevDataMeasurement])] {
        Dictionary(grouping: measurements, by: \.target.category)
            .map { ($0.key, $0.value.sorted { $0.freeableBytes > $1.freeableBytes }) }
            .sorted { $0.0 < $1.0 }
    }

    var selectedMeasurement: DevDataMeasurement? {
        selection.flatMap { id in measurements.first { $0.id == id } }
    }

    // MARK: - Scanning

    /// Rescans unless the map is still fresh. Memory is always re-read: it changes by the minute.
    func refreshIfStale(now: Date = Date()) {
        refreshMemory()
        if let last = lastScannedAt, now.timeIntervalSince(last) < Self.freshness, !measurements.isEmpty { return }
        refresh()
    }

    /// Measures everything again. Results appear one target at a time.
    func refresh() {
        scanTask?.cancel()
        isScanning = true
        refreshMemory()
        let scanner = self.scanner
        // Held strongly for the scan's length only, so each result can be published as it arrives.
        let owner = self
        scanTask = Task {
            let results = try? await scanner.scan { measurement in
                Task { @MainActor in owner.upsert(measurement) }
            }
            guard !Task.isCancelled else { return }
            if let results {
                owner.measurements = results
                owner.onScanned?(results)
            }
            owner.lastScannedAt = Date()
            owner.isScanning = false
        }
    }

    /// Measures everything again and returns when it's done.
    func refreshAndWait() async {
        refresh()
        await scanTask?.value
    }

    func refreshMemory() {
        let reader = memoryReader
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { reader() }.value
            if self?.memory != snapshot { self?.memory = snapshot }
        }
    }

    /// Measures one target again (after it was cleaned); drops it when its folders are gone.
    func remeasure(_ targetID: DevDataTarget.ID) {
        guard let target = DevDataCatalog.target(id: targetID) else { return }
        let scanner = self.scanner
        let owner = self
        Task {
            let fresh = try? await scanner.remeasure(target)
            if let fresh { owner.upsert(fresh) } else { owner.measurements.removeAll { $0.id == targetID } }
        }
        refreshMemory()
    }

    /// Measures the Docker engine listed in the map again, whichever it is (OrbStack or Docker Desktop).
    func remeasureDocker() {
        for measurement in measurements where measurement.target.probe == .docker { remeasure(measurement.id) }
    }

    private func upsert(_ measurement: DevDataMeasurement) {
        if let index = measurements.firstIndex(where: { $0.id == measurement.id }) {
            measurements[index] = measurement
        } else {
            measurements.append(measurement)
        }
    }
}
