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
    /// What can go one by one: a Trash target's folders, or simulator runtimes, each marked with why it stays.
    public let items: [DevDataItem]
    /// What keeping what's in use would free: the prune, or the items without a keep reason. `freeableBytes` is the
    /// "up to" figure.
    public let keepInUseBytes: UInt64

    public init(
        target: DevDataTarget, locations: [URL], onDiskBytes: UInt64, freeableBytes: UInt64, isPartial: Bool, measuredAt: Date,
        note: String? = nil, items: [DevDataItem] = [], keepInUseBytes: UInt64? = nil
    ) {
        self.target = target
        self.locations = locations
        self.onDiskBytes = onDiskBytes
        self.freeableBytes = freeableBytes
        self.isPartial = isPartial
        self.measuredAt = measuredAt
        self.note = note
        self.items = items
        self.keepInUseBytes = keepInUseBytes ?? freeableBytes
    }

    /// The same measurement with "could come back" taken from somewhere better than the folders.
    public func replacingFreeable(_ bytes: UInt64, note: String?) -> DevDataMeasurement {
        DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDiskBytes, freeableBytes: bytes, isPartial: isPartial,
                           measuredAt: measuredAt, note: note, items: items, keepInUseBytes: min(keepInUseBytes, bytes))
    }

    /// The level one click runs: the one that keeps what's in use, or — for a pure download cache whose tool has no
    /// prune (Yarn, Bun, pip…) — the tool's own "empty it" command, since that's all there is to run.
    public var oneClickLevel: DevDataCleanLevel {
        if target.probe == nil, case .toolCommands(let prune, let full) = target.cleaning, prune.isEmpty, !full.isEmpty { return .everything }
        return .keepInUse
    }

    /// What that click gives back. When `oneClickIsUpperBound`, only the tool knows how much of it it will keep.
    public var oneClickBytes: UInt64 { oneClickLevel == .everything ? freeableBytes : keepInUseBytes }

    public var oneClickIsUpperBound: Bool {
        guard target.probe == nil, oneClickLevel == .keepInUse, case .toolCommands = target.cleaning else { return false }
        return target.pruneEstimate == .unknown
    }

    /// The same measurement with what its prune gives back now known.
    func replacingKeepInUse(_ bytes: UInt64) -> DevDataMeasurement {
        DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDiskBytes, freeableBytes: freeableBytes, isPartial: isPartial,
                           measuredAt: measuredAt, note: note, items: items, keepInUseBytes: min(bytes, freeableBytes))
    }

    /// What a level removes one by one, or nil when the target doesn't clean item by item, the level isn't offered,
    /// or nothing would go.
    public func items(for level: DevDataCleanLevel) -> [DevDataItem]? {
        let everything: Bool
        switch (target.cleaning, target.probe) {
        case (.trash(let rule), _): everything = rule.allowsEverything
        case (_, .simulatorRuntimes): everything = true
        default: return nil
        }
        let picked = level == .keepInUse ? items.filter { $0.keepReason == nil } : (everything ? items : [])
        return picked.isEmpty ? nil : picked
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
    /// Asks simctl for the installed simulator runtimes; injectable for tests.
    public let simulatorProbe: @Sendable () async -> [DevDataItem]?
    /// Asks simctl how big the simulators without a runtime are; injectable for tests.
    public let unavailableSimulatorsProbe: @Sendable () async -> UInt64?
    /// Who's running, so an item something runs from is marked to stay; injectable for tests.
    public let processes: any RunningProcessSource

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        catalog: [DevDataTarget] = DevDataCatalog.targets,
        concurrency: Int = 3,
        dockerProbe: @escaping @Sendable () async -> DockerUsage? = { await DockerInventory.read().map(DockerUsage.init(inventory:)) },
        simulatorProbe: @escaping @Sendable () async -> [DevDataItem]? = { await SimulatorRuntimes.read() },
        unavailableSimulatorsProbe: @escaping @Sendable () async -> UInt64? = { await SimulatorRuntimes.unavailableDeviceBytes() },
        processes: any RunningProcessSource = LibprocRunningProcesses()
    ) {
        self.home = home
        self.environment = environment
        self.catalog = catalog
        self.concurrency = max(1, concurrency)
        self.dockerProbe = dockerProbe
        self.simulatorProbe = simulatorProbe
        self.unavailableSimulatorsProbe = unavailableSimulatorsProbe
        self.processes = processes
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

    /// The folders of other walked targets that sit inside this target's folders, so the walk skips them and nothing
    /// is counted twice (`.gemini` leaves Antigravity's recordings to their own row).
    static func skipping(for target: DevDataTarget, locations: [URL], detected: [(target: DevDataTarget, locations: [URL])]) -> Set<String> {
        let bases = locations.map { $0.standardizedFileURL.path + "/" }
        return Set(detected
            .filter { $0.target.id != target.id && $0.target.probe == nil }
            .flatMap(\.locations)
            .map(\.standardizedFileURL.path)
            .filter { path in bases.contains { path.hasPrefix($0) } })
    }

    /// Measures every detected target. `progress` is called as each one finishes, in no particular order.
    public func scan(progress: @escaping @Sendable (DevDataMeasurement) -> Void = { _ in }) async throws -> [DevDataMeasurement] {
        let detected = detect()
        return try await withThrowingTaskGroup(of: DevDataMeasurement.self) { group in
            var results: [DevDataMeasurement] = []
            let scanner = self
            var iterator = detected.makeIterator()
            func addNext() {
                guard let next = iterator.next() else { return }
                let skipped = Self.skipping(for: next.target, locations: next.locations, detected: detected)
                group.addTask { try await scanner.measure(next.target, locations: next.locations, skipping: skipped) }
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
        return try await measure(target, locations: locations, skipping: Self.skipping(for: target, locations: locations, detected: detect()))
    }

    /// Measures a target. A Docker engine's data lives in a virtual disk (and OrbStack's folder in your home is a network
    /// mount of its Linux file systems), so its folders are never walked: Docker itself says what it holds. Simulator
    /// runtimes are disk images outside your home, so simctl says what they hold.
    func measure(_ target: DevDataTarget, locations: [URL], skipping: Set<String>) async throws -> DevDataMeasurement {
        switch target.probe {
        case nil:
            // Only a Trash target picks item by item; its cleaner checks again right before moving.
            let running = if case .trash = target.cleaning { processes.processes() ?? [] } else { [RunningProcess]() }
            let measured = try Self.measure(target, locations: locations, skipping: skipping, processes: running)
            guard target.pruneEstimate == .unavailableSimulators else { return measured }
            return measured.replacingKeepInUse(await unavailableSimulatorsProbe() ?? 0)
        case .simulatorRuntimes:
            guard let runtimes = await simulatorProbe() else {
                return DevDataMeasurement(target: target, locations: locations, onDiskBytes: 0, freeableBytes: 0, isPartial: true, measuredAt: Date(),
                                          note: "Xcode's simulator tools didn't answer, so runtimes couldn't be measured.")
            }
            let total = runtimes.reduce(0) { $0 + $1.freeableBytes }
            return DevDataMeasurement(target: target, locations: locations, onDiskBytes: total, freeableBytes: total, isPartial: false, measuredAt: Date(),
                                      note: "Stored in /Library/Developer/CoreSimulator and managed by Xcode.", items: runtimes,
                                      keepInUseBytes: runtimes.filter { $0.keepReason == nil }.reduce(0) { $0 + $1.freeableBytes })
        case .docker: break
        }
        guard let usage = await dockerProbe() else {
            return DevDataMeasurement(target: target, locations: locations, onDiskBytes: 0, freeableBytes: 0, isPartial: true, measuredAt: Date(),
                                      note: "Start Docker to see what it holds and what can be cleaned.")
        }
        let format = { (bytes: UInt64) in ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
        let note = "Inside Docker's virtual disk, Docker can remove \(format(usage.imagesReclaimable)) of unused images and "
            + "\(format(usage.buildCacheReclaimable)) of build cache. Your Mac gets the space back as that disk shrinks, usually "
            + "within a few minutes. Containers and volumes are never touched."
        return DevDataMeasurement(target: target, locations: locations, onDiskBytes: usage.totalBytes, freeableBytes: usage.cleanableBytes,
                                  isPartial: false, measuredAt: Date(), note: note,
                                  keepInUseBytes: usage.danglingImagesReclaimable + usage.buildCacheReclaimable)
    }

    /// Measures one target's folders in a single walk: allocated and freeable bytes, hard links once, symlinks and
    /// `skipping` folders left out. For a Trash target it also adds up each item and its newest file.
    public static func measure(_ target: DevDataTarget, locations: [URL], skipping: Set<String> = [], processes: [RunningProcess] = [], now: Date = Date()) throws -> DevDataMeasurement {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey,
                                         .fileResourceIdentifierKey, .contentModificationDateKey]
        let rule: DevDataTrashRule? = if case .trash(let rule) = target.cleaning { rule } else { nil }
        var seen = Set<String>()
        var onDisk: UInt64 = 0
        var freeable: UInt64 = 0
        var partial = false
        var items: [String: DevDataItem] = [:]
        var pruned: UInt64 = 0
        let emptied: [String] = if case .empties(let paths) = target.pruneEstimate { paths.map { "/" + $0 } } else { [] }
        for location in locations {
            let freeableBefore = freeable
            let base = location.standardizedFileURL.path + "/"
            // Skipped folders and items are named by their path below the location: enumerator URLs can differ in
            // prefix (/var vs /private/var), but their levels can't.
            let skipped = Set(skipping.filter { $0.hasPrefix(base) }.map { String($0.dropFirst(base.count)) })
            let trackedDepth = max(rule?.depth ?? 0, skipped.map { $0.split(separator: "/").count }.max() ?? 0)
            var names: [String] = []
            let enumerator = FileManager.default.enumerator(at: location, includingPropertiesForKeys: Array(keys), options: []) { _, _ in
                partial = true
                return true
            }
            var finished = false
            while !finished {
                // Temporary Foundation objects are released entry by entry: a model or cache folder can hold millions of files.
                try autoreleasepool {
                    guard let enumerator, let item = enumerator.nextObject() as? URL else {
                        finished = true
                        return
                    }
                    try Task.checkCancellation()
                    let level = enumerator.level
                    if level <= trackedDepth { names = Array(names.prefix(level - 1)) + [item.lastPathComponent] }
                    guard let values = try? item.resourceValues(forKeys: keys) else { partial = true; return }
                    if values.isSymbolicLink == true {
                        if values.isDirectory == true { enumerator.skipDescendants() }
                        return
                    }
                    if values.isDirectory == true {
                        if level <= trackedDepth, skipped.contains(names.joined(separator: "/")) { enumerator.skipDescendants() }
                        return
                    }
                    if let identifier = values.fileResourceIdentifier, !seen.insert(String(describing: identifier)).inserted { return }
                    let allocated = UInt64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                    let unshared = min(allocated, StorageMeasurer.privateSize(of: item) ?? allocated)
                    onDisk += allocated
                    freeable += unshared
                    guard let rule, level >= rule.depth else { return }
                    let path = names.prefix(rule.depth)
                    guard !path.contains(where: { $0.hasPrefix(".") }) else { return }
                    let url = location.appendingPathComponent(path.joined(separator: "/"))
                    let previous = items[url.path]
                    let modified = [previous?.lastModified, values.contentModificationDate].compactMap { $0 }.max()
                    items[url.path] = DevDataItem(id: url.path, name: path.joined(separator: "/"), url: url,
                                                  freeableBytes: (previous?.freeableBytes ?? 0) + unshared, lastModified: modified)
                }
            }
            if emptied.contains(where: { location.standardizedFileURL.path.hasSuffix($0) }) { pruned += freeable - freeableBefore }
        }
        guard let rule else {
            return DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDisk, freeableBytes: freeable, isPartial: partial, measuredAt: now,
                                      keepInUseBytes: emptied.isEmpty ? nil : pruned)
        }
        // A Trash target can give back only what its items hold: everything when that level is offered, else what goes.
        // Something running from an item keeps it, however old it is.
        let marked = rule.marked(items.values.sorted { $0.freeableBytes > $1.freeableBytes }, now: now).map { item in
            guard let url = item.url,
                  let user = processes.first(where: { $0.runs(from: url.path) }) else { return item }
            var kept = item
            kept.keepReason = "\(user.appName ?? user.name) is running from here"
            return kept
        }
        let keepInUse = marked.filter { $0.keepReason == nil }.reduce(0) { $0 + $1.freeableBytes }
        let upTo = rule.allowsEverything ? marked.reduce(0) { $0 + $1.freeableBytes } : keepInUse
        return DevDataMeasurement(target: target, locations: locations, onDiskBytes: onDisk, freeableBytes: upTo, isPartial: partial, measuredAt: now,
                                  items: marked, keepInUseBytes: keepInUse)
    }
}
