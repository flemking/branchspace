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
    /// The target shown in the inspector (what gets cleaned is `cleanSelection`).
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

    /// What cleaning everything would give back: each target that can be cleaned, keeping what's in use.
    var cleanableBytes: UInt64 { DevDataSelection.bytes(DevDataSelection.defaultSelection(measurements), in: measurements) }

    // MARK: - Clean selection

    /// Your own picks for "Clean", once you've changed them; nil means the default (everything that can be cleaned).
    var cleanChoice: Set<DevDataTarget.ID>?
    /// Map or List.
    var viewMode: BSViewMode = .map

    /// The targets "Clean" runs.
    var cleanSelection: Set<DevDataTarget.ID> { DevDataSelection.effective(cleanChoice, in: measurements) }

    func toggleClean(_ id: DevDataTarget.ID) {
        cleanChoice = DevDataSelection.toggled(id, in: cleanSelection, measurements: measurements)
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

/// What the Developer Data map and list can select and clean, and how the map presents it. Pure, so it's testable.
enum DevDataSelection {
    /// Whether a target can go in "Clean": a tool or the Trash cleans it, and keeping what's in use still leaves
    /// something to give back. "Your data" (informational targets) never can.
    static func isCleanable(_ measurement: DevDataMeasurement) -> Bool {
        measurement.target.cleaning != .informational && measurement.oneClickBytes > 0
    }

    /// Selected until you change it: every target that can be cleaned — the set "Clean All" always ran. Each one keeps
    /// what's in use, and Docker only loses build cache and unused images, never containers or volumes.
    static func defaultSelection(_ measurements: [DevDataMeasurement]) -> Set<DevDataTarget.ID> {
        Set(measurements.filter(isCleanable).map(\.id))
    }

    /// Your picks (or the default), limited to what can be cleaned right now.
    static func effective(_ choice: Set<DevDataTarget.ID>?, in measurements: [DevDataMeasurement]) -> Set<DevDataTarget.ID> {
        let available = defaultSelection(measurements)
        return (choice ?? available).intersection(available)
    }

    static func toggled(_ id: DevDataTarget.ID, in selection: Set<DevDataTarget.ID>, measurements: [DevDataMeasurement]) -> Set<DevDataTarget.ID> {
        var next = selection
        if next.contains(id) {
            next.remove(id)
        } else if measurements.contains(where: { $0.id == id && isCleanable($0) }) {
            next.insert(id)
        }
        return next
    }

    /// Whether any of these only has an "up to" figure: its tool decides what stays.
    static func isUpperBound(_ ids: Set<DevDataTarget.ID>, in measurements: [DevDataMeasurement]) -> Bool {
        measurements.contains { ids.contains($0.id) && $0.oneClickIsUpperBound }
    }

    /// What cleaning these targets gives back, keeping what's in use.
    static func bytes(_ ids: Set<DevDataTarget.ID>, in measurements: [DevDataMeasurement]) -> UInt64 {
        measurements.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.oneClickBytes }
    }

    /// Net change on disk this week across every target; nil until there's a scan from a few days ago to compare with.
    static func weeklyGrowth(_ deltas: [DevDataTarget.ID: Int64]) -> Int64? {
        deltas.isEmpty ? nil : deltas.values.reduce(0, +)
    }

    enum BlockText { case none, small, medium, large }

    /// How much text a map block has room for. Tiny blocks show none and rely on their tooltip and label.
    static func blockText(for size: CGSize) -> BlockText {
        if size.width < 60 || size.height < 38 { return .none }
        if size.width >= 180 && size.height >= 120 { return .large }
        if size.width >= 110 && size.height >= 64 { return .medium }
        return .small
    }
}
