import Foundation
import StorageEngine

/// What a target occupies right now.
public struct DevDataMeasurement: Identifiable, Equatable, Sendable {
    public var id: String { target.id }
    public let target: DevDataTarget
    public let locations: [URL]
    /// Allocated bytes on disk, hard links once.
    public let onDiskBytes: UInt64
    /// What removing it would actually free: allocated bytes less blocks shared with APFS clones elsewhere.
    public let freeableBytes: UInt64
    /// Folders inside that couldn't be read, so the figures may be low.
    public let isPartial: Bool
    public let measuredAt: Date

    public init(target: DevDataTarget, locations: [URL], onDiskBytes: UInt64, freeableBytes: UInt64, isPartial: Bool, measuredAt: Date) {
        self.target = target
        self.locations = locations
        self.onDiskBytes = onDiskBytes
        self.freeableBytes = freeableBytes
        self.isPartial = isPartial
        self.measuredAt = measuredAt
    }
}

/// Finds the catalog targets that exist and measures them, off the main actor, a few at a time.
public struct DevDataScanner: Sendable {
    public let home: URL
    public let environment: [String: String]
    public let catalog: [DevDataTarget]
    /// Targets measured at the same time. Measuring is disk-bound, so more doesn't help.
    public let concurrency: Int

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        catalog: [DevDataTarget] = DevDataCatalog.targets,
        concurrency: Int = 3
    ) {
        self.home = home
        self.environment = environment
        self.catalog = catalog
        self.concurrency = max(1, concurrency)
    }

    /// The targets with at least one existing folder, with those folders.
    public func detect() -> [(target: DevDataTarget, locations: [URL])] {
        catalog.compactMap { target in
            let locations = target.existingLocations(home: home, environment: environment)
            return locations.isEmpty ? nil : (target, locations)
        }
    }

    /// Measures every detected target. `progress` is called as each one finishes, in no particular order.
    public func scan(progress: @escaping @Sendable (DevDataMeasurement) -> Void = { _ in }) async throws -> [DevDataMeasurement] {
        let detected = detect()
        return try await withThrowingTaskGroup(of: DevDataMeasurement.self) { group in
            var results: [DevDataMeasurement] = []
            var iterator = detected.makeIterator()
            func addNext() {
                guard let next = iterator.next() else { return }
                group.addTask { try Self.measure(next.target, locations: next.locations) }
            }
            for _ in 0..<concurrency { addNext() }
            while let measurement = try await group.next() {
                results.append(measurement)
                progress(measurement)
                addNext()
            }
            return results.sorted { $0.freeableBytes > $1.freeableBytes }
        }
    }

    /// Measures one target's folders in a single walk: allocated and freeable bytes, hard links once, symlinks skipped.
    public static func measure(_ target: DevDataTarget, locations: [URL], now: Date = Date()) throws -> DevDataMeasurement {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey, .fileResourceIdentifierKey]
        var seen = Set<String>()
        var onDisk: UInt64 = 0
        var freeable: UInt64 = 0
        var partial = false
        for location in locations {
            let enumerator = FileManager.default.enumerator(at: location, includingPropertiesForKeys: Array(keys), options: []) { _, _ in
                partial = true
                return true
            }
            while let item = enumerator?.nextObject() as? URL {
                try Task.checkCancellation()
                guard let values = try? item.resourceValues(forKeys: keys) else { partial = true; continue }
                if values.isSymbolicLink == true {
                    if values.isDirectory == true { enumerator?.skipDescendants() }
                    continue
                }
                guard values.isDirectory != true else { continue }
                if let identifier = values.fileResourceIdentifier, !seen.insert(String(describing: identifier)).inserted { continue }
                let allocated = UInt64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                onDisk += allocated
                freeable += min(allocated, StorageMeasurer.privateSize(of: item) ?? allocated)
            }
        }
        return DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDisk, freeableBytes: freeable, isPartial: partial, measuredAt: now)
    }
}
