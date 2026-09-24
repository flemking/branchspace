import Foundation

/// Everything Docker holds, from `docker system df -v`: images with what removing each would free, containers,
/// volumes and build cache. BranchSpace only ever removes unused images and build cache.
public struct DockerInventory: Equatable, Sendable {
    public struct Image: Identifiable, Equatable, Sendable {
        public let id: String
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
        public var shortID: String { String(id.replacingOccurrences(of: "sha256:", with: "").prefix(12)) }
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
        public let entries: Int
        public let totalBytes: UInt64
        /// Not used by any build right now: what `docker builder prune -a` removes.
        public let reclaimableBytes: UInt64
    }

    public let images: [Image]
    public let containers: [Container]
    public let volumes: [Volume]
    public let buildCache: BuildCache

    /// Unused images, largest saving first.
    public var unusedImages: [Image] { images.filter { !$0.isInUse }.sorted { $0.uniqueBytes > $1.uniqueBytes } }
    public var unusedImageBytes: UInt64 { images.filter { !$0.isInUse }.reduce(0) { $0 + $1.uniqueBytes } }
    public var totalImageBytes: UInt64 { images.reduce(0) { $0 + $1.uniqueBytes } + sharedBytes }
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
                id: text(object, "ID"), repository: text(object, "Repository"), tag: text(object, "Tag"),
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
        let cacheObjects = list("BuildCache")
        let cache = BuildCache(
            entries: cacheObjects.count,
            totalBytes: cacheObjects.reduce(0) { $0 + DockerSize.bytes(text($1, "Size")) },
            reclaimableBytes: cacheObjects.filter { text($0, "InUse") != "true" && text($0, "Shared") != "true" }
                .reduce(0) { $0 + DockerSize.bytes(text($1, "Size")) }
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
        guard result.succeeded else { return nil }
        return parse(result.output)
    }

    /// The command that removes the given images. Refuses any image a container uses, so it can never be forced.
    public static func removeCommand(for images: [Image]) -> ToolCommand? {
        let removable = images.filter { !$0.isInUse }
        guard !removable.isEmpty else { return nil }
        return ToolCommand("docker", ["image", "rm"] + removable.map(\.id))
    }

    /// The space an `docker image rm` freed: the unique size of each image it reported deleting.
    public static func freed(by output: String, images: [Image]) -> UInt64 {
        let deleted = output.split(separator: "\n").compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("Deleted: ") else { return nil }
            return String(text.dropFirst("Deleted: ".count))
        }
        return images.filter { image in deleted.contains { $0 == image.id || image.id.hasSuffix($0) || $0.hasSuffix(image.shortID) } }
            .reduce(0) { $0 + $1.uniqueBytes }
    }
}
