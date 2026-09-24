import Foundation
import Testing
import StorageEngine
@testable import DeveloperData

private struct TemporaryHome {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("devdata-home-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    @discardableResult
    func folder(_ path: String) throws -> URL {
        let folder = url.appendingPathComponent(path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    func file(_ path: String, bytes: Int) throws {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = [UInt8](repeating: 0, count: bytes)
        for index in data.indices { data[index] = UInt8.random(in: 0...255) }
        try Data(data).write(to: file)
    }
    func remove() { try? FileManager.default.removeItem(at: url) }
}

@Suite("Developer data catalog")
struct DevDataCatalogTests {
    @Test("every target has a unique id, a folder to look in and honest copy")
    func catalogIsWellFormed() {
        let ids = DevDataCatalog.targets.map(\.id)
        #expect(Set(ids).count == ids.count)
        for target in DevDataCatalog.targets {
            #expect(!target.paths.isEmpty, "\(target.id) has nowhere to look")
            #expect(target.paths.allSatisfy { !$0.hasPrefix("/") && !$0.contains("..") }, "\(target.id) paths are home-relative")
            #expect(!target.summary.isEmpty && !target.whySafe.isEmpty && !target.restore.isEmpty)
        }
    }

    @Test("folders that hold your data are never cleanable, and Docker never touches volumes")
    func conservativeChoices() {
        #expect(DevDataCatalog.target(id: "gemini")?.cleaning == .informational)
        #expect(DevDataCatalog.target(id: "hermes")?.cleaning == .informational)
        for id in ["orbstack", "docker-desktop"] {
            guard case .toolCommands(let prune, let full)? = DevDataCatalog.target(id: id)?.cleaning else {
                Issue.record("\(id) should clean with docker's own command")
                continue
            }
            for command in prune + full {
                #expect(!command.arguments.contains("--volumes"), "\(command.display) must never remove volumes")
            }
        }
    }

    @Test("prune is suggested before a full clean")
    func pruneFirst() {
        #expect(DevDataCatalog.target(id: "uv")?.cleaning.suggestedCommand?.display == "uv cache prune")
        #expect(DevDataCatalog.target(id: "npm")?.cleaning.suggestedCommand?.display == "npm cache verify")
        #expect(DevDataCatalog.target(id: "bun")?.cleaning.suggestedCommand?.display == "bun pm cache rm", "no prune: the full clean is the only command")
        #expect(DevDataCatalog.target(id: "bun")?.cleaning.commands(for: .keepInUse) == nil)
    }
}

@Suite("Developer data scanner")
struct DevDataScannerTests {
    @Test("only targets whose folders exist are detected")
    func detection() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.folder(".cache/uv")
        try home.folder("Library/Caches/ms-playwright")
        try Data().write(to: home.url.appendingPathComponent(".npm"))   // a file where a folder would be

        let ids = Set(DevDataScanner(home: home.url, environment: [:]).detect().map(\.target.id))
        #expect(ids == ["uv", "playwright"])
    }

    @Test("an environment override replaces the default folder")
    func environmentOverride() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.folder(".cache/uv")
        let moved = try home.folder("elsewhere/uv-cache")

        let detected = DevDataScanner(home: home.url, environment: ["UV_CACHE_DIR": moved.path]).detect()
        #expect(detected.first { $0.target.id == "uv" }?.locations.map(\.path) == [moved.path])
    }

    @Test("a symlink where a cache would be isn't followed")
    func symlinkNotFollowed() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let real = try home.folder("real-cache")
        try FileManager.default.createDirectory(at: home.url.appendingPathComponent(".cache"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent(".cache/uv"), withDestinationURL: real)

        #expect(DevDataScanner(home: home.url, environment: [:]).detect().isEmpty)
    }

    @Test("sizes add up across a target's folders, and clones don't count as freeable")
    func measurement() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.file("go/pkg/mod/a.bin", bytes: 1_048_576)
        try home.file("Library/Caches/go-build/b.bin", bytes: 1_048_576)
        try home.file("elsewhere/original.bin", bytes: 1_048_576)
        let original = home.url.appendingPathComponent("elsewhere/original.bin")
        let clone = home.url.appendingPathComponent("go/pkg/mod/clone.bin")
        let cloned = clonefile(original.path, clone.path, 0) == 0

        let results = try await DevDataScanner(home: home.url, environment: [:]).scan()
        let go = try #require(results.first { $0.target.id == "go" })
        #expect(go.locations.count == 2)
        #expect(go.onDiskBytes >= (cloned ? 3 : 2) * 1_048_576)
        #expect(go.freeableBytes >= 2 * 1_048_576)
        if cloned { #expect(go.freeableBytes < 3 * 1_048_576, "the clone shares its blocks, so it frees nothing") }
    }
}

@Suite("Memory on disk")
struct SystemMemoryTests {
    @Test("a live snapshot is sane")
    func snapshot() {
        let memory = SystemMemory.snapshot()
        #expect(memory.physicalMemoryBytes > 0)
        #expect(memory.swapFileBytes >= 0 && memory.reclaimableByRestartBytes == memory.swapFileBytes)
        #expect(memory.topApps.count <= 6)
        #expect(memory.topApps == memory.topApps.sorted { $0.residentBytes > $1.residentBytes })
    }

    @Test("helper processes are grouped under their app")
    func appNames() {
        #expect(SystemMemory.appName(forExecutable: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)") == "Google Chrome")
        #expect(SystemMemory.appName(forExecutable: "/opt/homebrew/bin/node") == "node")
    }
}

// MARK: - Cleaning with tool commands

private struct FixedProcesses: RunningProcessSource {
    let list: [RunningProcess]?
    func processes() -> [RunningProcess]? { list }
}

private final class CommandLog: @unchecked Sendable {
    private let lock = NSLock()
    private var ran: [String] = []
    var commands: [String] { lock.withLock { ran } }
    func record(_ command: ToolCommand) { lock.withLock { ran.append(command.display) } }
}

@Suite("Docker")
struct DockerTests {
    @Test("system df output is read into what can be reclaimed; containers and volumes aren't counted as cleanable")
    func parse() throws {
        let output = """
        {"Active":"34","Reclaimable":"10.56GB (27%)","Size":"37.95GB","TotalCount":"98","Type":"Images"}
        {"Active":"26","Reclaimable":"1.461GB (98%)","Size":"1.478GB","TotalCount":"43","Type":"Containers"}
        {"Active":"30","Reclaimable":"1.249GB (38%)","Size":"3.255GB","TotalCount":"66","Type":"Local Volumes"}
        {"Active":"0","Reclaimable":"5.694GB","Size":"6.57GB","TotalCount":"299","Type":"Build Cache"}
        """
        let usage = try #require(DockerUsage.parse(output))
        #expect(usage.imagesReclaimable == 10_560_000_000)
        #expect(usage.buildCacheReclaimable == 5_694_000_000)
        #expect(usage.cleanableBytes == 16_254_000_000)
        #expect(usage.volumesReclaimable == 1_249_000_000)
        #expect(DockerUsage.parse("Cannot connect to the Docker daemon") == nil)
    }

    @Test("sizes and reclaimed totals are read from Docker's own words")
    func sizes() {
        #expect(DockerSize.bytes("812.3MB") == 812_300_000)
        #expect(DockerSize.bytes("0B") == 0)
        #expect(DockerSize.bytes("12kB") == 12_000)
        #expect(DockerSize.reclaimed(in: "ID\tRECLAIMABLE\nabc\ttrue\nTotal:\t6.57GB") == 6_570_000_000)
        #expect(DockerSize.reclaimed(in: "Deleted Images:\nuntagged: x\n\nTotal reclaimed space: 1.2GB") == 1_200_000_000)
    }

    @Test("cleaning Docker never removes containers or volumes")
    func neverContainersOrVolumes() {
        for level in DevDataCleanLevel.allCases {
            for command in DevDataCatalog.dockerCleaning.commands(for: level) ?? [] {
                #expect(!command.arguments.contains("--volumes"))
                #expect(!command.arguments.contains("container"))
                #expect(!["system"].contains(command.arguments.first ?? ""), "system prune would remove stopped containers")
            }
        }
    }
}

@Suite("Cleaning with tool commands")
struct ToolCommandCleaningTests {
    private let uv = DevDataCatalog.target(id: "uv")!
    private let location = [URL(fileURLWithPath: "/tmp/uv", isDirectory: true)]

    @Test("runs the level's command and reports the bytes measured before minus after")
    func runsAndMeasures() async throws {
        let log = CommandLog()
        let sizes = SizeSequence([9_000, 2_000])
        let cleaner = DevDataCleaner(
            guardian: InUseGuard(source: FixedProcesses(list: [])),
            run: { command, _ in log.record(command); return ToolCommandResult(exitStatus: 0, output: "Removed 1 file", timedOut: false) },
            measure: { _, _ in sizes.next() }
        )
        let outcome = try await cleaner.runCommands(for: uv, locations: location, level: .keepInUse)
        #expect(log.commands == ["uv cache prune"])
        #expect(outcome.succeeded)
        #expect(outcome.freedBytes == 7_000)
    }

    @Test("nothing runs while the tool is running, or when processes can't be checked")
    func guardBlocks() async {
        let log = CommandLog()
        let running = DevDataCleaner(
            guardian: InUseGuard(source: FixedProcesses(list: [RunningProcess(pid: 1, name: "uv", appName: nil, executablePath: "/opt/homebrew/bin/uv")])),
            run: { command, _ in log.record(command); return ToolCommandResult(exitStatus: 0, output: "", timedOut: false) },
            measure: { _, _ in 0 }
        )
        await #expect(throws: DevDataCleaner.Refusal.self) { try await running.runCommands(for: uv, locations: location, level: .everything) }

        let blind = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: nil)), run: { command, _ in log.record(command); return ToolCommandResult(exitStatus: 0, output: "", timedOut: false) }, measure: { _, _ in 0 })
        await #expect(throws: DevDataCleaner.Refusal.self) { try await blind.runCommands(for: uv, locations: location, level: .keepInUse) }
        #expect(log.commands.isEmpty)
    }

    @Test("a failing command stops the rest and says why")
    func stopsOnFailure() async throws {
        let log = CommandLog()
        let docker = DevDataCatalog.target(id: "orbstack")!
        let cleaner = DevDataCleaner(
            guardian: InUseGuard(source: FixedProcesses(list: [])),
            run: { command, _ in log.record(command); return ToolCommandResult(exitStatus: 1, output: "Cannot connect to the Docker daemon", timedOut: false) },
            measure: { _, _ in 0 }
        )
        let outcome = try await cleaner.runCommands(for: docker, locations: location, level: .keepInUse)
        #expect(log.commands == ["docker builder prune -f"], "the image prune never ran")
        #expect(!outcome.succeeded)
        #expect(outcome.failureReason == "Cannot connect to the Docker daemon")
    }

    @Test("Docker's freed space comes from what Docker reports")
    func dockerReported() async throws {
        let docker = DevDataCatalog.target(id: "orbstack")!
        let cleaner = DevDataCleaner(
            guardian: InUseGuard(source: FixedProcesses(list: [])),
            run: { command, _ in
                let output = command.arguments.first == "builder" ? "Total:\t5.694GB" : "Total reclaimed space: 1.2GB"
                return ToolCommandResult(exitStatus: 0, output: output, timedOut: false)
            },
            measure: { _, _ in 0 }
        )
        let outcome = try await cleaner.runCommands(for: docker, locations: location, level: .keepInUse)
        #expect(outcome.freedBytes == 6_894_000_000)
    }

    @Test("the tool's own time limit and missing tools get plain reasons")
    func failureReasons() {
        #expect(ToolCommandResult(exitStatus: 127, output: "", timedOut: false).failureReason?.contains("isn't installed") == true)
        #expect(ToolCommandResult(exitStatus: 15, output: "", timedOut: true).failureReason == "It took too long and was stopped.")
    }
}

private final class SizeSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UInt64]
    init(_ values: [UInt64]) { self.values = values }
    func next() -> UInt64 { lock.withLock { values.isEmpty ? 0 : values.removeFirst() } }
}

@Suite("Docker figures on the Mac")
struct DockerFigureTests {
    @Test("what comes back is capped at what Docker's virtual disk occupies on the Mac")
    func capped() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("docker-home-\(UUID().uuidString)")
        let disk = home.appendingPathComponent("OrbStack/data.img")
        try FileManager.default.createDirectory(at: disk.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        var bytes = [UInt8](repeating: 0, count: 1_048_576)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: disk)

        let usage = DockerUsage(imagesReclaimable: 10_000_000_000, buildCacheReclaimable: 5_000_000_000, containersReclaimable: 0, volumesReclaimable: 0)
        let scanner = DevDataScanner(home: home, environment: [:], dockerProbe: { usage })
        let orb = try #require(try await scanner.scan().first { $0.id == "orbstack" })
        #expect(orb.freeableBytes == orb.onDiskBytes, "never more than the disk takes")
        #expect(orb.note?.contains("the most that can come back") == true)

        let stopped = DevDataScanner(home: home, environment: [:], dockerProbe: { nil })
        let off = try #require(try await stopped.scan().first { $0.id == "orbstack" })
        #expect(off.freeableBytes == 0)
        #expect(off.note == "Start Docker to see what can be cleaned.")
    }
}
