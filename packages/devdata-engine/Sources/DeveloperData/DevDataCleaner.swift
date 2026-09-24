import Foundation

/// What Docker says it could reclaim. Docker's data lives in a virtual disk, so walking folders can't tell this.
public struct DockerUsage: Equatable, Sendable {
    public let imagesReclaimable: UInt64
    public let buildCacheReclaimable: UInt64
    /// Shown for information only: BranchSpace never removes containers or volumes.
    public let containersReclaimable: UInt64
    public let volumesReclaimable: UInt64

    /// What BranchSpace's Docker cleaning can give back at most: unused images and build cache.
    public var cleanableBytes: UInt64 { imagesReclaimable + buildCacheReclaimable }

    /// Reads `docker system df --format '{{json .}}'` output (one JSON object per line).
    public static func parse(_ output: String) -> DockerUsage? {
        var values: [String: UInt64] = [:]
        for line in output.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = object["Type"] as? String,
                  let reclaimable = object["Reclaimable"] as? String else { continue }
            values[type] = DockerSize.bytes(reclaimable)
        }
        guard !values.isEmpty else { return nil }
        return DockerUsage(
            imagesReclaimable: values["Images"] ?? 0,
            buildCacheReclaimable: values["Build Cache"] ?? 0,
            containersReclaimable: values["Containers"] ?? 0,
            volumesReclaimable: values["Local Volumes"] ?? 0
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

/// Cleans developer data outside projects. Nothing runs while the tool (or anything inside the folders) is in use, and
/// every figure is measured, not assumed.
public struct DevDataCleaner: Sendable {
    public typealias Run = @Sendable (ToolCommand, @escaping @Sendable (String) -> Void) async -> ToolCommandResult

    public let guardian: InUseGuard
    /// Runs one command; injectable for tests.
    public let run: Run
    /// Measures a target's freeable bytes; injectable for tests.
    public let measure: @Sendable (DevDataTarget, [URL]) -> UInt64

    public init(
        guardian: InUseGuard = InUseGuard(),
        run: @escaping Run = { command, onOutput in await ToolCommandRunner().run(command, onOutput: onOutput) },
        measure: @escaping @Sendable (DevDataTarget, [URL]) -> UInt64 = { target, locations in
            (try? DevDataScanner.measure(target, locations: locations).freeableBytes) ?? 0
        }
    ) {
        self.guardian = guardian
        self.run = run
        self.measure = measure
    }

    public enum Refusal: Error, Equatable, LocalizedError {
        case noCommands
        case inUse(String)

        public var errorDescription: String? {
            switch self {
            case .noCommands: "This item doesn't clean with a command."
            case .inUse(let reason): reason
            }
        }
    }

    /// Checks what would stop a cleanup right now, without changing anything.
    public func blockingReason(for target: DevDataTarget, locations: [URL]) -> String? {
        guardian.check(names: target.inUseProcesses, paths: locations).blockingReason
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
        if let reason = blockingReason(for: target, locations: locations) { throw .inUse(reason) }

        let measure = self.measure
        let isDocker = target.probe == .docker
        let before: UInt64
        if isDocker {
            before = 0
        } else if let bytesBefore {
            before = bytesBefore
        } else {
            before = await Task.detached { measure(target, locations) }.value
        }
        var results: [ToolCommandResult] = []
        for command in commands {
            onOutput("$ \(command.display)\n")
            let result = await run(command, onOutput)
            results.append(result)
            if !result.succeeded { break }
        }
        let freed: UInt64
        if isDocker {
            freed = results.reduce(0) { $0 + DockerSize.reclaimed(in: $1.output) }
        } else {
            let after = await Task.detached { measure(target, locations) }.value
            freed = before > after ? before - after : 0
        }
        return DevDataCommandOutcome(commands: commands, results: results, freedBytes: freed)
    }
}
