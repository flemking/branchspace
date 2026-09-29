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
    /// A caveat to show with the figure ("Start Docker to see what can be cleaned").
    public let note: String?

    public init(target: DevDataTarget, locations: [URL], onDiskBytes: UInt64, freeableBytes: UInt64, isPartial: Bool, measuredAt: Date, note: String? = nil) {
        self.target = target
        self.locations = locations
        self.onDiskBytes = onDiskBytes
        self.freeableBytes = freeableBytes
        self.isPartial = isPartial
        self.measuredAt = measuredAt
        self.note = note
    }

    /// The same measurement with "could come back" taken from somewhere better than the folders.
    public func replacingFreeable(_ bytes: UInt64, note: String?) -> DevDataMeasurement {
        DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDiskBytes, freeableBytes: bytes, isPartial: isPartial, measuredAt: measuredAt, note: note)
    }
}

/// Finds the catalog targets that exist and measures them, off the main actor, a few at a time.
public struct DevDataScanner: Sendable {
    public let home: URL
    public let environment: [String: String]
    public let catalog: [DevDataTarget]
    /// Targets measured at the same time. Measuring is disk-bound, so more doesn't help.
    public let concurrency: Int
    /// Asks Docker what it could reclaim; injectable for tests.
    public let dockerProbe: @Sendable () async -> DockerUsage?

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        catalog: [DevDataTarget] = DevDataCatalog.targets,
        concurrency: Int = 3,
        dockerProbe: @escaping @Sendable () async -> DockerUsage? = { await DockerInventory.read().map(DockerUsage.init(inventory:)) }
    ) {
        self.home = home
        self.environment = environment
        self.catalog = catalog
        self.concurrency = max(1, concurrency)
        self.dockerProbe = dockerProbe
    }

    /// The targets with at least one existing folder, with those folders.
    /// Only one Docker engine is listed: the `docker` command talks to one at a time, so a second would count the
    /// same images twice.
    public func detect() -> [(target: DevDataTarget, locations: [URL])] {
        var sawDocker = false
        return catalog.compactMap { target in
            let locations = target.existingLocations(home: home, environment: environment)
            guard !locations.isEmpty else { return nil }
            if target.probe == .docker {
                guard !sawDocker else { return nil }
                sawDocker = true
            }
            return (target, locations)
        }
    }

    /// Measures every detected target. `progress` is called as each one finishes, in no particular order.
    public func scan(progress: @escaping @Sendable (DevDataMeasurement) -> Void = { _ in }) async throws -> [DevDataMeasurement] {
        let detected = detect()
        return try await withThrowingTaskGroup(of: DevDataMeasurement.self) { group in
            var results: [DevDataMeasurement] = []
            let dockerProbe = self.dockerProbe
            var iterator = detected.makeIterator()
            func addNext() {
                guard let next = iterator.next() else { return }
                let probe = dockerProbe
                group.addTask { try await Self.measure(next.target, locations: next.locations, dockerProbe: probe) }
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

    /// Measures one target again, e.g. right after it was cleaned. Nil when its folders are gone.
    public func remeasure(_ target: DevDataTarget) async throws -> DevDataMeasurement? {
        let locations = target.existingLocations(home: home, environment: environment)
        guard !locations.isEmpty else { return nil }
        return try await Self.measure(target, locations: locations, dockerProbe: dockerProbe)
    }

    /// Measures a target. A Docker engine's data lives in a virtual disk (and OrbStack's folder in your home is a network
    /// mount of its Linux file systems), so its folders are never walked: Docker itself says what it holds.
    static func measure(_ target: DevDataTarget, locations: [URL], dockerProbe: @Sendable () async -> DockerUsage?) async throws -> DevDataMeasurement {
        guard target.probe == .docker else { return try measure(target, locations: locations) }
        guard let usage = await dockerProbe() else {
            return DevDataMeasurement(target: target, locations: locations, onDiskBytes: 0, freeableBytes: 0, isPartial: true, measuredAt: Date(),
                                      note: "Start Docker to see what it holds and what can be cleaned.")
        }
        let format = { (bytes: UInt64) in ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
        let note = "Inside Docker's virtual disk, Docker can remove \(format(usage.imagesReclaimable)) of unused images and "
            + "\(format(usage.buildCacheReclaimable)) of build cache. Your Mac gets the space back as that disk shrinks, usually "
            + "within a few minutes. Containers and volumes are never touched."
        return DevDataMeasurement(target: target, locations: locations, onDiskBytes: usage.totalBytes, freeableBytes: usage.cleanableBytes,
                                  isPartial: false, measuredAt: Date(), note: note)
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
            var finished = false
            while !finished {
                // Temporary Foundation objects are released entry by entry: a model or cache folder can hold millions of files.
                try autoreleasepool {
                    guard let item = enumerator?.nextObject() as? URL else {
                        finished = true
                        return
                    }
                    try Task.checkCancellation()
                    guard let values = try? item.resourceValues(forKeys: keys) else { partial = true; return }
                    if values.isSymbolicLink == true {
                        if values.isDirectory == true { enumerator?.skipDescendants() }
                        return
                    }
                    guard values.isDirectory != true else { return }
                    if let identifier = values.fileResourceIdentifier, !seen.insert(String(describing: identifier)).inserted { return }
                    let allocated = UInt64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                    onDisk += allocated
                    freeable += min(allocated, StorageMeasurer.privateSize(of: item) ?? allocated)
                }
            }
        }
        return DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDisk, freeableBytes: freeable, isPartial: partial, measuredAt: now)
    }
}
