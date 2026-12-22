import BranchSpaceModels
import Foundation
import SafetyEngine

/// What Docker says it could reclaim. Docker's data lives in a virtual disk, so walking folders can't tell this.
public struct DockerUsage: Equatable, Sendable {
    public let imagesReclaimable: UInt64
    public let buildCacheReclaimable: UInt64
    /// Shown for information only: BranchSpace never removes containers or volumes.
    public let containersReclaimable: UInt64
    public let volumesReclaimable: UInt64
    /// Untagged images nothing uses: all that `docker image prune -f` (without `-a`) removes, so what an automatic
    /// prune can count on.
    public let danglingImagesReclaimable: UInt64

    /// Everything inside Docker's virtual disk: images, containers, volumes and build cache.
    public let totalBytes: UInt64

    /// What BranchSpace's Docker cleaning can give back at most: unused images and build cache.
    public var cleanableBytes: UInt64 { imagesReclaimable + buildCacheReclaimable }

    public init(
        imagesReclaimable: UInt64, buildCacheReclaimable: UInt64, containersReclaimable: UInt64, volumesReclaimable: UInt64,
        totalBytes: UInt64 = 0, danglingImagesReclaimable: UInt64 = 0
    ) {
        self.imagesReclaimable = imagesReclaimable
        self.danglingImagesReclaimable = danglingImagesReclaimable
        self.buildCacheReclaimable = buildCacheReclaimable
        self.containersReclaimable = containersReclaimable
        self.volumesReclaimable = volumesReclaimable
        self.totalBytes = totalBytes
    }

    /// The same figures the Docker section shows, so the map and the section agree.
    public init(inventory: DockerInventory) {
        self.init(
            imagesReclaimable: inventory.unusedImageBytes,
            buildCacheReclaimable: inventory.buildCache.reclaimableBytes,
            containersReclaimable: 0,
            volumesReclaimable: inventory.volumes.filter { !$0.isInUse }.reduce(0) { $0 + $1.sizeBytes },
            totalBytes: inventory.totalBytes,
            danglingImagesReclaimable: DockerInventory.uniqueBytes(of: inventory.images.filter { $0.isDangling && !$0.isInUse })
        )
    }

    /// Reads `docker system df --format '{{json .}}'` output (one JSON object per line).
    public static func parse(_ output: String) -> DockerUsage? {
        var values: [String: UInt64] = [:]
        var total: UInt64 = 0
        for line in output.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = object["Type"] as? String,
                  let reclaimable = object["Reclaimable"] as? String else { continue }
            values[type] = DockerSize.bytes(reclaimable)
            total += DockerSize.bytes(object["Size"] as? String ?? "")
        }
        guard !values.isEmpty else { return nil }
        return DockerUsage(
            imagesReclaimable: values["Images"] ?? 0,
            buildCacheReclaimable: values["Build Cache"] ?? 0,
            containersReclaimable: values["Containers"] ?? 0,
            volumesReclaimable: values["Local Volumes"] ?? 0,
            totalBytes: total
        )
    }

    /// Asks Docker. Nil when Docker isn't installed or its engine isn't running.
    public static func read(runner: ToolCommandRunner = ToolCommandRunner(timeout: 30)) async -> DockerUsage? {
        let result = await runner.run(ToolCommand("docker", ["system", "df", "--format", "{{json .}}"]))
        guard result.succeeded else { return nil }
        return parse(result.output)
    }
}

/// Docker's human sizes ("10.56GB (27%)", "812.3MB", "0B") in bytes. Docker uses decimal units.
public enum DockerSize {
    public static func bytes(_ text: String) -> UInt64 {
        let value = text.split(separator: " ").first.map(String.init) ?? text
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("kB", 1e3), ("KB", 1e3), ("B", 1)]
        for (suffix, factor) in units where value.hasSuffix(suffix) {
            guard let number = Double(value.dropLast(suffix.count)) else { return 0 }
            return UInt64(max(0, number * factor))
        }
        return 0
    }

    /// The space a prune reported ("Total reclaimed space: 1.2GB", "Total:\t6.57GB"), summed over its output.
    public static func reclaimed(in output: String) -> UInt64 {
        output.split(separator: "\n").reduce(0) { total, line in
            let text = line.trimmingCharacters(in: .whitespaces)
            for prefix in ["Total reclaimed space:", "Total:"] where text.hasPrefix(prefix) {
                return total + bytes(text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces))
            }
            return total
        }
    }
}

/// The result of cleaning a target with its own commands.
public struct DevDataCommandOutcome: Equatable, Sendable {
    public let commands: [ToolCommand]
    public let results: [ToolCommandResult]
    /// What actually came back: measured before and after (Docker reports its own figure).
    public let freedBytes: UInt64
    public var succeeded: Bool { results.count == commands.count && results.allSatisfy(\.succeeded) }
    public var failureReason: String? { results.first { !$0.succeeded }?.failureReason }

    public init(commands: [ToolCommand], results: [ToolCommandResult], freedBytes: UInt64) {
        self.commands = commands
        self.results = results
        self.freedBytes = freedBytes
    }
}

/// What moving a Trash target's items did.
public struct DevDataTrashOutcome: Equatable, Sendable {
    /// One per item, in order, each recorded before the next move.
    public let results: [CandidateResult]
    /// What the moved items held. It comes back only once they're deleted from the Trash.
    public let movedBytes: UInt64
    /// Why it stopped before the last item, when a result couldn't be recorded.
    public let stoppedReason: String?
}

/// Cleans developer data outside projects. Nothing runs while the tool (or anything inside the folders) is in use, and
/// every figure is measured, not assumed.
public struct DevDataCleaner: Sendable {
    public typealias Run = @Sendable (ToolCommand, @escaping @Sendable (String) -> Void) async -> ToolCommandResult

    public let guardian: InUseGuard
    /// Runs one command; injectable for tests.
    public let run: Run
    /// Measures a target's freeable bytes; injectable for tests.
    public let measure: @Sendable (DevDataTarget, [URL]) -> UInt64
    /// Moves one item to the Trash; injectable for tests.
    public let moveToTrash: @Sendable (URL) throws -> TrashedItem

    public init(
        guardian: InUseGuard = InUseGuard(),
        run: @escaping Run = { command, onOutput in await ToolCommandRunner().run(command, onOutput: onOutput) },
        measure: @escaping @Sendable (DevDataTarget, [URL]) -> UInt64 = { target, locations in
            (try? DevDataScanner.measure(target, locations: locations).freeableBytes) ?? 0
        },
        moveToTrash: @escaping @Sendable (URL) throws -> TrashedItem = CleanupExecutionHooks.moveToTrash
    ) {
        self.guardian = guardian
        self.run = run
        self.measure = measure
        self.moveToTrash = moveToTrash
    }

    public enum Refusal: Error, Equatable, LocalizedError {
        case noCommands
        case nothingToMove
        case inUse(String)

        public var errorDescription: String? {
            switch self {
            case .noCommands: "This item doesn't clean with a command."
            case .nothingToMove: "Nothing here needs to go right now."
            case .inUse(let reason): reason
            }
        }
    }

    /// Checks what would stop a cleanup right now, without changing anything.
    public func blockingReason(for target: DevDataTarget, locations: [URL]) -> String? {
        guardian.check(names: target.inUseProcesses, paths: locations).blockingReason
    }

    /// How to tell what a cleanup freed.
    public enum FreedMeasure: Sendable {
        /// Measure the target's folders before (unless given) and after.
        case measure(DevDataTarget, locations: [URL], before: UInt64?)
        /// Docker prints what each prune reclaimed.
        case dockerReported
        /// `docker image rm`: the unique size of each image it deleted.
        case dockerImages([DockerInventory.Image])
        /// One figure per command (a simulator runtime's size), counted when that command succeeded.
        case perCommand([UInt64])
    }

    /// Runs the level's commands in order, stopping at the first failure. `bytesBefore` can come from a fresh scan to
    /// save a walk; it's measured when nil.
    public func runCommands(
        for target: DevDataTarget,
        locations: [URL],
        level: DevDataCleanLevel,
        bytesBefore: UInt64? = nil,
        onOutput: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws(Refusal) -> DevDataCommandOutcome {
        guard let commands = target.cleaning.commands(for: level) else { throw .noCommands }
        return try await run(
            commands,
            guardNames: target.inUseProcesses,
            guardPaths: locations,
            freed: target.probe == .docker ? .dockerReported : .measure(target, locations: locations, before: bytesBefore),
            onOutput: onOutput
        )
    }

    /// Runs reviewed commands in order after the in-use check, stopping at the first failure, and measures what
    /// actually came back.
    public func run(
        _ commands: [ToolCommand],
        guardNames: [String],
        guardPaths: [URL],
        freed measure: FreedMeasure,
        onOutput: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws(Refusal) -> DevDataCommandOutcome {
        guard !commands.isEmpty else { throw .noCommands }
        if let reason = guardian.check(names: guardNames, paths: guardPaths).blockingReason { throw .inUse(reason) }

        let measureFolders = self.measure
        var before: UInt64 = 0
        if case .measure(let target, let locations, let given) = measure {
            if let given { before = given } else { before = await Task.detached { measureFolders(target, locations) }.value }
        }
        var results: [ToolCommandResult] = []
        for command in commands {
            onOutput("$ \(command.display)\n")
            let result = await run(command, onOutput)
            results.append(result)
            if !result.succeeded { break }
        }
        let freed: UInt64
        switch measure {
        case .measure(let target, let locations, _):
            let after = await Task.detached { measureFolders(target, locations) }.value
            freed = before > after ? before - after : 0
        case .dockerReported:
            freed = results.reduce(0) { $0 + DockerSize.reclaimed(in: $1.output) }
        case .dockerImages(let images):
            freed = DockerInventory.freed(by: results.map(\.output).joined(separator: "\n"), images: images)
        case .perCommand(let bytes):
            freed = zip(results, bytes).reduce(0) { $0 + ($1.0.succeeded ? $1.1 : 0) }
        }
        return DevDataCommandOutcome(commands: commands, results: results, freedBytes: freed)
    }

    /// After the in-use check, moves each item to the Trash one at a time, recording each result before the next move.
    /// Right before each move it checks again that the item is still there, strictly inside `locations`, and not a link.
    public func trash(
        _ items: [DevDataItem],
        inside locations: [URL],
        guardNames: [String],
        record: @escaping @Sendable (_ ordinal: Int, _ result: CandidateResult) async throws -> Void
    ) async throws(Refusal) -> DevDataTrashOutcome {
        guard items.contains(where: { $0.url != nil }) else { throw .nothingToMove }
        // The app that owns these folders stops everything; something running from one item only keeps that item.
        guard let processes = guardian.source.processes() else { throw .inUse(InUseGuard.unlisted.blockingReason ?? "") }
        if let reason = InUseGuard.check(names: guardNames, paths: [], processes: processes).blockingReason { throw .inUse(reason) }

        let move = moveToTrash
        let bases = locations.map { $0.standardizedFileURL.path + "/" }
        var results: [CandidateResult] = []
        var moved: UInt64 = 0
        for item in items {
            guard let url = item.url?.standardizedFileURL else { continue }
            var info = stat()
            let outcome: CandidateResult.Outcome
            if !bases.contains(where: { url.path.hasPrefix($0) }) {
                outcome = .skipped(reason: "It isn't inside this item's folders.")
            } else if lstat(url.path, &info) != 0 {
                outcome = .skipped(reason: "It's no longer there.")
            } else if (info.st_mode & S_IFMT) == S_IFLNK {
                outcome = .skipped(reason: "It's a link, so what it points to stays.")
            } else if let user = processes.first(where: { $0.runs(from: url.path) }) {
                outcome = .skipped(reason: "\(user.appName ?? user.name) is running from here.")
            } else {
                do {
                    let trashed = try await Task.detached { try move(url) }.value
                    outcome = .trashed(trashPath: trashed.url.path, device: trashed.device, inode: trashed.inode)
                    moved += item.freeableBytes
                } catch {
                    outcome = .failed(message: error.localizedDescription)
                }
            }
            let result = CandidateResult(path: url.path, outcome: outcome)
            results.append(result)
            do {
                try await record(results.count - 1, result)
            } catch {
                return DevDataTrashOutcome(results: results, movedBytes: moved,
                                           stoppedReason: "BranchSpace couldn't record what it moved, so it stopped: \(error.localizedDescription)")
            }
        }
        return DevDataTrashOutcome(results: results, movedBytes: moved, stoppedReason: nil)
    }
}
