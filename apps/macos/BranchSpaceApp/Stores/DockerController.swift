import Foundation
import Observation
import DeveloperData

/// Docker's images, build cache, containers and volumes, read from Docker itself.
@MainActor
@Observable
final class DockerController {
    private(set) var inventory: DockerInventory?
    /// Called after each successful read (the build-cache history records it).
    @ObservationIgnored var onLoaded: ((DockerInventory) -> Void)?
    /// False once Docker was asked and didn't answer (not installed, or its engine isn't running).
    private(set) var isAvailable: Bool?
    private(set) var isLoading = false
    private(set) var lastLoadedAt: Date?
    /// Safe-to-remove rows the user unticked (`DockerLanes.Row.id`). Everything else in that lane starts ticked.
    var deselected = Set<String>()
    /// Volumes the user ticked in Check first. Starts empty: a volume is never ticked for you.
    var tickedVolumes = Set<String>()

    /// Ticks or unticks a Safe to remove row. Docker can prune "everything" or "older than", never "only recent", so
    /// recent cache is ticked only along with the older cache.
    func setSafe(_ id: String, _ on: Bool) {
        if on { deselected.remove(id) } else { deselected.insert(id) }
        if id == DockerLanes.recentCacheID, on { deselected.remove(DockerLanes.buildCacheID) }
        if id == DockerLanes.buildCacheID, !on { deselected.insert(DockerLanes.recentCacheID) }
    }

    private let reader: @Sendable () async -> DockerInventory?

    init(reader: @escaping @Sendable () async -> DockerInventory? = { await DockerInventory.read() }) {
        self.reader = reader
    }

    func refreshIfStale(now: Date = Date()) {
        if let last = lastLoadedAt, now.timeIntervalSince(last) < 120, inventory != nil { return }
        refresh()
    }

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        let reader = self.reader
        let owner = self
        Task {
            let inventory = await reader()
            owner.inventory = inventory
            owner.isAvailable = inventory != nil
            if let inventory { owner.onLoaded?(inventory) }
            owner.lastLoadedAt = Date()
            owner.isLoading = false
        }
    }
}

/// The Docker page from one inventory: what Docker uses split three ways, and a lane for each. "Safe to remove" starts
/// ticked; unattached volumes can be ticked one by one; containers and what they use are never touched.
struct DockerLanes: Equatable {
    struct Row: Identifiable, Equatable {
        /// `DockerLanes.buildCacheID`, an image ID, a volume name, or a kept group.
        let id: String
        let name: String
        let detail: String
        let bytes: UInt64
    }

    static let buildCacheID = "build-cache"
    static let recentCacheID = "recent-cache"
    static func isCache(_ id: String) -> Bool { id == buildCacheID || id == recentCacheID }
    /// Unused build cache is safe to remove whatever its age, as My Mac's Clean Up does. What a build used within this
    /// long gets its own row, to untick when you'd rather keep the next builds fast.
    static let staleCacheDays = 7
    static var staleCacheAge: TimeInterval { TimeInterval(staleCacheDays) * 86_400 }

    let totalBytes: UInt64
    let inUseBytes: UInt64
    let safeBytes: UInt64
    let checkBytes: UInt64
    /// Unused build cache first, then one row per unused image (every name of it), largest first.
    let safe: [Row]
    /// Volumes no container is attached to, largest first.
    let check: [Row]
    /// Containers, images in use, build cache in use and attached volumes, grouped.
    let kept: [Row]

    init(_ inventory: DockerInventory, now: Date = Date()) {
        var safe: [Row] = []
        let stale = inventory.buildCache.reclaimable(unusedFor: Self.staleCacheAge, now: now)
        let staleBytes = stale.reduce(0) { $0 + $1.bytes }
        if staleBytes > 0 {
            safe.append(Row(id: Self.buildCacheID, name: "Build cache · \(Self.staleCacheDays)+ days",
                            detail: "\(stale.count) entr\(stale.count == 1 ? "y" : "ies") no build used in a week", bytes: staleBytes))
        }
        let recentCache = inventory.buildCache.reclaimableBytes - min(staleBytes, inventory.buildCache.reclaimableBytes)
        if recentCache > 0 {
            safe.append(Row(id: Self.recentCacheID, name: "Build cache · last \(Self.staleCacheDays) days",
                            detail: "Next builds start slower", bytes: recentCache))
        }
        var seen = Set<String>()
        for image in inventory.unusedImages where seen.insert(image.imageID).inserted {
            let extra = inventory.images.filter { $0.imageID == image.imageID }.count - 1
            let name = image.displayName + (extra > 0 ? " +\(extra) more name\(extra == 1 ? "" : "s")" : "")
            safe.append(Row(id: image.imageID, name: name,
                            detail: image.createdSince.isEmpty ? "Image" : "Image · created \(image.createdSince)",
                            bytes: image.uniqueBytes))
        }

        let unattached = inventory.volumes.filter { !$0.isInUse }.sorted { $0.sizeBytes > $1.sizeBytes }
        let check = unattached.map { volume in
            Row(id: volume.name,
                name: volume.isAnonymous ? "\(volume.name.prefix(4))…\(volume.name.suffix(4))" : volume.name,
                detail: volume.isAnonymous ? "Anonymous volume · no container attached" : "Named volume · no container attached",
                bytes: volume.sizeBytes)
        }

        var kept: [Row] = []
        let running = inventory.containers.filter(\.isRunning)
        let stopped = inventory.containers.filter { !$0.isRunning }
        if !running.isEmpty {
            kept.append(Row(id: "running", name: Self.count(running.count, "running container"),
                            detail: Self.list(running.map(\.name)), bytes: running.reduce(0) { $0 + $1.sizeBytes }))
        }
        if !stopped.isEmpty {
            kept.append(Row(id: "stopped", name: Self.count(stopped.count, "stopped container"),
                            detail: "Kept with the changes made inside them", bytes: stopped.reduce(0) { $0 + $1.sizeBytes }))
        }
        let inUseImages = inventory.images.filter(\.isInUse)
        let imagesInUseBytes = inventory.totalImageBytes - min(inventory.unusedImageBytes, inventory.totalImageBytes)
        if !inUseImages.isEmpty || imagesInUseBytes > 0 {
            var names: [String] = []
            for image in inUseImages where !names.contains(image.displayName) { names.append(image.displayName) }
            kept.append(Row(id: "images", name: "Images in use",
                            detail: names.isEmpty ? "Layers images share" : Self.list(names), bytes: imagesInUseBytes))
        }
        let cacheInUse = inventory.buildCache.totalBytes - min(inventory.buildCache.reclaimableBytes, inventory.buildCache.totalBytes)
        if cacheInUse > 0 {
            kept.append(Row(id: "cache", name: "Build cache in use", detail: "Builds reference it", bytes: cacheInUse))
        }
        let attached = inventory.volumes.filter(\.isInUse)
        if !attached.isEmpty {
            kept.append(Row(id: "volumes", name: Self.count(attached.count, "attached volume"),
                            detail: Self.list(attached.map(\.name)), bytes: attached.reduce(0) { $0 + $1.sizeBytes }))
        }

        self.safe = safe
        self.check = check
        self.kept = kept
        totalBytes = inventory.totalBytes
        safeBytes = inventory.unusedImageBytes + staleBytes + recentCache
        checkBytes = unattached.reduce(0) { $0 + $1.sizeBytes }
        inUseBytes = totalBytes - min(totalBytes, safeBytes + checkBytes)
    }

    /// The ticked safe rows.
    func selected(excluding deselected: Set<String>) -> [Row] { safe.filter { !deselected.contains($0.id) } }

    /// The ticked volume rows that still exist.
    func selectedVolumes(_ ticked: Set<String>) -> [Row] { check.filter { ticked.contains($0.id) } }

    /// The build cache's change today against yesterday, in bytes; nil until both days have a sample.
    static func todayChange(_ points: [TrendPoint], now: Date = Date(), calendar: Calendar = .current) -> Double? {
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
              let last = points.last(where: { calendar.isDate($0.date, inSameDayAs: today) }),
              let before = points.last(where: { calendar.isDate($0.date, inSameDayAs: yesterday) }) else { return nil }
        return last.value - before.value
    }

    /// The build-cache history the card draws: the last 14 days, today included.
    static func lastTwoWeeks(_ points: [TrendPoint], now: Date = Date(), calendar: Calendar = .current) -> [TrendPoint] {
        guard let start = calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: now)) else { return points }
        return points.filter { $0.date >= start }
    }

    /// The left end of the card's axis: "2 weeks ago" once history spans the two weeks, else how far back it goes.
    static func axisStart(_ first: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "Today"
        case 1: return "Yesterday"
        case 13...: return "2 weeks ago"
        default: return "\(days) days ago"
        }
    }

    /// "+3.1 GB today", "−800 MB today", "No change today".
    static func changeText(_ change: Double) -> String {
        let bytes = UInt64(abs(change))
        guard bytes >= 1_000_000 else { return "No change today" }
        return "\(change > 0 ? "+" : "−")\(branchSpaceFormatBytes(bytes)) today"
    }

    private static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    private static func list(_ names: [String]) -> String {
        names.count <= 3 ? names.joined(separator: ", ") : names.prefix(3).joined(separator: ", ") + " and \(names.count - 3) more"
    }
}

/// "Every item": everything Docker holds, one tab per kind. Ticks are the lanes' own (`DockerController.deselected`
/// for Safe to remove, `tickedVolumes` for unattached volumes), so both views clean the same selection; containers and
/// anything in use are locked.
enum DockerEveryItem {
    enum Tab: String, CaseIterable, Identifiable {
        case images = "Images", containers = "Containers", volumes = "Volumes", buildCache = "Build cache"
        var id: String { rawValue }
    }

    enum Status: String { case unused = "Unused", inUse = "In use", running = "Running", stopped = "Stopped",
                               unattached = "Unattached", recent = "Recent" }

    enum Tick: Equatable {
        /// A Safe to remove row, ticked unless the user unticked it.
        case safe
        /// An unattached volume, ticked only by hand.
        case volume
        case locked
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let name: String
        let detail: String
        let status: Status
        let bytes: UInt64
        let tick: Tick
        var monospaced = true
    }

    static func items(_ tab: Tab, inventory: DockerInventory, lanes: DockerLanes) -> [Item] {
        switch tab {
        case .images:
            let unused = lanes.safe.filter { !DockerLanes.isCache($0.id) }
                .map { Item(id: $0.id, name: $0.name, detail: $0.detail, status: .unused, bytes: $0.bytes, tick: .safe) }
            var seen = Set<String>()
            let inUse = inventory.images.filter(\.isInUse).sorted { $0.uniqueBytes > $1.uniqueBytes }
                .filter { seen.insert($0.imageID).inserted }
                .map { image in
                    let extra = inventory.images.filter { $0.imageID == image.imageID }.count - 1
                    return Item(id: image.imageID, name: image.displayName + (extra > 0 ? " +\(extra) more" : ""),
                                detail: "\(image.containers) container\(image.containers == 1 ? "" : "s")",
                                status: .inUse, bytes: image.uniqueBytes, tick: .locked)
                }
            return unused + inUse
        case .containers:
            return inventory.containers.sorted { ($0.isRunning ? 0 : 1, $0.name) < ($1.isRunning ? 0 : 1, $1.name) }.map {
                Item(id: $0.id, name: $0.name, detail: "\($0.image) · \($0.status)", status: $0.isRunning ? .running : .stopped,
                     bytes: $0.sizeBytes, tick: .locked)
            }
        case .volumes:
            let unattached = lanes.check.map { Item(id: $0.id, name: $0.name, detail: $0.detail, status: .unattached, bytes: $0.bytes, tick: .volume) }
            let attached = inventory.volumes.filter(\.isInUse).sorted { $0.sizeBytes > $1.sizeBytes }.map {
                Item(id: $0.name, name: $0.isAnonymous ? "\($0.name.prefix(4))…\($0.name.suffix(4))" : $0.name,
                     detail: "Used by \($0.links) container\($0.links == 1 ? "" : "s")", status: .inUse, bytes: $0.sizeBytes, tick: .locked)
            }
            return unattached + attached
        case .buildCache:
            let stale = lanes.safe.filter { DockerLanes.isCache($0.id) }
                .map { Item(id: $0.id, name: $0.name, detail: $0.detail, status: $0.id == DockerLanes.recentCacheID ? .recent : .unused, bytes: $0.bytes, tick: .safe, monospaced: false) }
            let kept = lanes.kept.filter { $0.id == "cache" }.map {
                Item(id: $0.id, name: $0.name, detail: $0.detail, status: .inUse, bytes: $0.bytes,
                     tick: .locked, monospaced: false)
            }
            return stale + kept
        }
    }
}

extension AppModel {
    /// Cleans the Docker page's selection in the Free Space sheet: the build-cache prune (all unused cache, as Clean Up
    /// does, or only what no build used in 7 days when recent cache is unticked), `docker image rm` of the chosen unused images by every name, then `docker volume rm`
    /// of the volumes the user ticked and confirmed (only ones no container is attached to).
    func cleanUpDocker(imageIDs: Set<String>, buildCache: Bool, recentCache: Bool, volumeNames: Set<String> = []) {
        guard let inventory = docker.inventory, relief.phase != .running else { return }
        var steps: [ReliefStep] = []
        let stale = inventory.buildCache.reclaimable(unusedFor: DockerLanes.staleCacheAge).reduce(0) { $0 + $1.bytes }
        if recentCache {
            steps.append(cleaningStep(.dockerBuildCache(everything: false, estimatedBytes: inventory.buildCache.reclaimableBytes), id: "docker-build-cache"))
        } else if buildCache, stale > 0 {
            steps.append(cleaningStep(.dockerBuildCache(everything: false, unusedForDays: DockerLanes.staleCacheDays, estimatedBytes: stale),
                                      id: "docker-build-cache"))
        }
        if let plan = DevDataCleaningPlan.dockerImages(inventory.images.filter { imageIDs.contains($0.imageID) }) {
            steps.append(cleaningStep(plan, id: "docker-images"))
        }
        if let plan = DevDataCleaningPlan.dockerVolumes(inventory.volumes.filter { volumeNames.contains($0.name) }) {
            steps.append(cleaningStep(plan, id: "docker-volumes"))
        }
        guard !steps.isEmpty, requirePro(.devData) else { return }
        relief.present()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.relief.run(steps, availableBefore: self.volumeStorage?.availableBytes, history: self.history)
            await self.history.reloadReceipts()
            self.docker.deselected = []
            self.docker.tickedVolumes = []
            await self.refreshDiskState()
            self.updateDockBadge()
        }
    }
}
