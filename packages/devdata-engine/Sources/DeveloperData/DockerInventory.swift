import Foundation

/// Everything Docker holds, from `docker system df -v`: images with what removing each would free, containers,
/// volumes and build cache. BranchSpace only ever removes unused images and build cache.
public struct DockerInventory: Equatable, Sendable {
    /// One row of `docker image ls`: an image under one of its names. An image with two tags is two rows.
    public struct Image: Identifiable, Equatable, Sendable {
        /// The row: the image and the name it's listed under.
        public var id: String { "\(imageID) \(repository):\(tag)" }
        /// Docker's image ID (`sha256:…`), shared by every name of the image.
        public let imageID: String
        public let repository: String
        public let tag: String
        public let containers: Int
        public let sizeBytes: UInt64
        /// What removing it frees: layers no other image shares.
        public let uniqueBytes: UInt64
        public let createdAt: Date?
        public let createdSince: String

        public var isInUse: Bool { containers > 0 }
        public var isDangling: Bool { repository == "<none>" }
        public var displayName: String { isDangling ? "Untagged image" : (tag == "<none>" ? repository : "\(repository):\(tag)") }
        public var shortID: String { String(imageID.replacingOccurrences(of: "sha256:", with: "").prefix(12)) }
        /// The name to remove it by (`repository:tag`), nil for an untagged image.
        public var reference: String? { isDangling || tag == "<none>" ? nil : "\(repository):\(tag)" }
        /// Every name the image has. `docker system df -v` lists one; `docker image ls` fills in the rest.
        public var names: [String]
        public var otherNames: [String] { names.filter { $0 != reference } }

        public init(imageID: String, repository: String, tag: String, containers: Int, sizeBytes: UInt64, uniqueBytes: UInt64, createdAt: Date?, createdSince: String) {
            self.imageID = imageID
            self.repository = repository
            self.tag = tag
            self.containers = containers
            self.sizeBytes = sizeBytes
            self.uniqueBytes = uniqueBytes
            self.createdAt = createdAt
            self.createdSince = createdSince
            names = (repository == "<none>" || tag == "<none>") ? [] : ["\(repository):\(tag)"]
        }
    }

    public struct Container: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let image: String
        public let state: String
        public let status: String
        public let sizeBytes: UInt64
        public var isRunning: Bool { state == "running" }
    }

    public struct Volume: Identifiable, Equatable, Sendable {
        public var id: String { name }
        public let name: String
        public let links: Int
        public let sizeBytes: UInt64
        public var isInUse: Bool { links > 0 }
        /// Anonymous volumes have a 64-character hex name.
        public var isAnonymous: Bool { name.count == 64 && name.allSatisfy(\.isHexDigit) }
    }

    public struct BuildCache: Equatable, Sendable {
        /// A reclaimable entry: when a build last used it (or made it, if never used; nil if Docker gave no date).
        public struct Entry: Equatable, Sendable {
            public let lastUsed: Date?
            public let bytes: UInt64
            public init(lastUsed: Date?, bytes: UInt64) {
                self.lastUsed = lastUsed
                self.bytes = bytes
            }
        }

        public let entries: Int
        public let totalBytes: UInt64
        /// Not used by any build right now: what `docker builder prune -a` removes.
        public let reclaimableBytes: UInt64
        /// The reclaimable entries with their dates, for `docker builder prune --filter until=…`.
        public var reclaimable: [Entry] = []

        /// Reclaimable entries no build has used for `interval`. Undated ones count as recent.
        public func reclaimable(unusedFor interval: TimeInterval, now: Date = Date()) -> [Entry] {
            reclaimable.filter { $0.lastUsed.map { now.timeIntervalSince($0) >= interval } ?? false }
        }
    }

    public let images: [Image]
    public let containers: [Container]
    public let volumes: [Volume]
    public let buildCache: BuildCache
    /// "OrbStack", "Docker Desktop", "Colima" or "Rancher Desktop"; nil when the engine isn't one of those.
    public var engine: String?

    /// Unused rows, largest saving first.
    public var unusedImages: [Image] { images.filter { !$0.isInUse }.sorted { $0.uniqueBytes > $1.uniqueBytes } }
    /// Counts each image once, however many names it has.
    public var unusedImageBytes: UInt64 { Self.uniqueBytes(of: images.filter { !$0.isInUse }) }
    public var totalImageBytes: UInt64 { Self.uniqueBytes(of: images) + sharedBytes }

    /// What removing these rows' images frees, each image counted once.
    public static func uniqueBytes(of images: [Image]) -> UInt64 {
        var seen = Set<String>()
        return images.reduce(0) { total, image in seen.insert(image.imageID).inserted ? total + image.uniqueBytes : total }
    }

    /// Every row of the same images as `selection`: removing an image removes all its names.
    public func allNames(of selection: [Image]) -> [Image] {
        let ids = Set(selection.map(\.imageID))
        return images.filter { ids.contains($0.imageID) }
    }
    /// Layers shared between images, counted once.
    public let sharedBytes: UInt64
    /// Everything inside Docker's disk. Shared image layers are counted once, from the largest share (a lower bound).
    public var totalBytes: UInt64 {
        totalImageBytes + containers.reduce(0) { $0 + $1.sizeBytes } + volumes.reduce(0) { $0 + $1.sizeBytes } + buildCache.totalBytes
    }
    /// What BranchSpace can clean at most, inside Docker's disk: unused images and build cache.
    public var cleanableBytes: UInt64 { unusedImageBytes + buildCache.reclaimableBytes }

    /// Reads `docker system df -v --format '{{json .}}'`.
    public static func parse(_ output: String) -> DockerInventory? {
        guard let start = output.firstIndex(of: "{"),
              let data = String(output[start...]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func list(_ key: String) -> [[String: Any]] { root[key] as? [[String: Any]] ?? [] }
        func text(_ object: [String: Any], _ key: String) -> String { object[key] as? String ?? "" }
        func number(_ object: [String: Any], _ key: String) -> Int { Int(text(object, key)) ?? 0 }
        let dateParser = DateFormatter()
        dateParser.locale = Locale(identifier: "en_US_POSIX")
        dateParser.dateFormat = "yyyy-MM-dd HH:mm:ss Z"

        let imageObjects = list("Images")
        let images = imageObjects.map { object in
            Image(
                imageID: text(object, "ID"), repository: text(object, "Repository"), tag: text(object, "Tag"),
                containers: number(object, "Containers"), sizeBytes: DockerSize.bytes(text(object, "Size")),
                uniqueBytes: DockerSize.bytes(text(object, "UniqueSize")),
                createdAt: dateParser.date(from: String(text(object, "CreatedAt").split(separator: " ").prefix(3).joined(separator: " "))),
                createdSince: text(object, "CreatedSince")
            )
        }
        // Shared layers are counted in every image's SharedSize; count each image's share once overall by taking the
        // largest (a close lower bound without layer detail).
        let shared = imageObjects.map { DockerSize.bytes(text($0, "SharedSize")) }.max() ?? 0
        let containers = list("Containers").map { object in
            Container(
                id: text(object, "ID"), name: text(object, "Names"), image: text(object, "Image"),
                state: text(object, "State"), status: text(object, "Status"), sizeBytes: DockerSize.bytes(text(object, "Size"))
            )
        }
        let volumes = list("Volumes").map { object in
            Volume(name: text(object, "Name"), links: number(object, "Links"), sizeBytes: DockerSize.bytes(text(object, "Size")))
        }
        // "2026-10-21 14:52:47.742801009 +0000 UTC": the fraction dropped, the zone name ignored.
        func cacheDate(_ value: String) -> Date? {
            let parts = value.split(separator: " ").prefix(3).map(String.init)
            guard parts.count == 3 else { return nil }
            return dateParser.date(from: [parts[0], String(parts[1].split(separator: ".")[0]), parts[2]].joined(separator: " "))
        }
        let cacheObjects = list("BuildCache")
        let reclaimable = cacheObjects.filter { text($0, "InUse") != "true" && text($0, "Shared") != "true" }.map { object in
            BuildCache.Entry(lastUsed: cacheDate(text(object, "LastUsedAt")) ?? cacheDate(text(object, "CreatedAt")),
                             bytes: DockerSize.bytes(text(object, "Size")))
        }
        let cache = BuildCache(
            entries: cacheObjects.count,
            totalBytes: cacheObjects.reduce(0) { $0 + DockerSize.bytes(text($1, "Size")) },
            reclaimableBytes: reclaimable.reduce(0) { $0 + $1.bytes },
            reclaimable: reclaimable
        )
        return DockerInventory(images: images, containers: containers, volumes: volumes, buildCache: cache, sharedBytes: shared)
    }

    public init(images: [Image], containers: [Container], volumes: [Volume], buildCache: BuildCache, sharedBytes: UInt64) {
        self.images = images
        self.containers = containers
        self.volumes = volumes
        self.buildCache = buildCache
        self.sharedBytes = sharedBytes
    }

    /// Asks Docker. Nil when it isn't installed or its engine isn't running.
    public static func read(runner: ToolCommandRunner = ToolCommandRunner(timeout: 90, outputLimit: 64 * 1024 * 1024)) async -> DockerInventory? {
        let result = await runner.run(ToolCommand("docker", ["system", "df", "-v", "--format", "{{json .}}"]))
        guard result.succeeded, var inventory = parse(result.output) else { return nil }
        let names = await runner.run(ToolCommand("docker", ["image", "ls", "--no-trunc", "--format", "{{.ID}}\t{{.Repository}}:{{.Tag}}"]))
        if names.succeeded { inventory = inventory.withNames(fromImageList: names.output) }
        let info = await runner.run(ToolCommand("docker", ["info", "--format", "{{.OperatingSystem}}|{{.Name}}"]))
        if info.succeeded { inventory.engine = engineName(fromInfo: info.output) }
        return inventory
    }

    /// The engine from `docker info --format '{{.OperatingSystem}}|{{.Name}}'`. Colima and Rancher Desktop report their
    /// Linux; their VM's host name gives them away.
    public static func engineName(fromInfo output: String) -> String? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|", maxSplits: 1).map(String.init)
        let system = parts.first ?? "", host = parts.count > 1 ? parts[1] : ""
        if system.contains("OrbStack") { return "OrbStack" }
        if system.contains("Docker Desktop") { return "Docker Desktop" }
        if host.hasPrefix("colima") { return "Colima" }
        if host.contains("rancher-desktop") { return "Rancher Desktop" }
        return nil
    }

    /// Adds every name each image has, from `docker image ls --format '{{.ID}}\t{{.Repository}}:{{.Tag}}'`.
    public func withNames(fromImageList output: String) -> DockerInventory {
        var names: [String: [String]] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, !parts[1].contains("<none>") else { continue }
            if !(names[parts[0]] ?? []).contains(parts[1]) { names[parts[0], default: []].append(parts[1]) }
        }
        let named = images.map { image -> Image in
            var image = image
            for name in names[image.imageID] ?? [] where !image.names.contains(name) { image.names.append(name) }
            return image
        }
        return DockerInventory(images: named, containers: containers, volumes: volumes, buildCache: buildCache, sharedBytes: sharedBytes)
    }

    /// The command that removes the given images, never forced, so Docker refuses anything a container uses. An image
    /// with several names is removed by all of them (by ID Docker would insist on forcing): its `names`, and every row
    /// of it, as `allNames(of:)` gives. Refuses any image a container uses.
    public static func removeCommand(for images: [Image]) -> ToolCommand? {
        let removable = images.filter { !$0.isInUse }
        guard !removable.isEmpty else { return nil }
        var arguments: [String] = []
        var handled = Set<String>()
        for image in removable where handled.insert(image.imageID).inserted {
            var names: [String] = []
            for row in removable where row.imageID == image.imageID {
                for name in row.names where !names.contains(name) { names.append(name) }
            }
            arguments += names.count > 1 ? names : [image.imageID]
        }
        return ToolCommand("docker", ["image", "rm"] + arguments)
    }

    /// The space a `docker image rm` freed: the unique size of each image it reported deleting, each counted once.
    public static func freed(by output: String, images: [Image]) -> UInt64 {
        let deleted = output.split(separator: "\n").compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("Deleted: ") else { return nil }
            return String(text.dropFirst("Deleted: ".count))
        }
        return uniqueBytes(of: images.filter { image in deleted.contains { $0 == image.imageID || image.imageID.hasSuffix($0) || $0.hasSuffix(image.shortID) } })
    }
}
