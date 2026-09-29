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

@Suite("Automatic prunes")
struct AutomaticPruneCatalogTests {
    @Test("only prunes that keep what's in use, and download again, may run on their own")
    func automatableTargetsAreSafePrunes() {
        let automatable = DevDataCatalog.targets.filter(\.automatable)
        #expect(!automatable.isEmpty)
        for target in automatable {
            guard case .toolCommands(let prune, _) = target.cleaning else {
                Issue.record("\(target.id) is automatable but doesn't clean with tool commands")
                continue
            }
            #expect(!prune.isEmpty, "\(target.id) has no prune command")
            #expect(target.category == .packageCaches || target.category == .containers, "\(target.id)")
        }
    }

    @Test("what runs unattended never uses -a, --force, volumes or a full clean")
    func automaticCommandsAreGentle() {
        for target in DevDataCatalog.targets where target.automatable {
            guard case .toolCommands(let prune, _) = target.cleaning else { continue }
            for command in prune {
                let words = Set(command.arguments)
                #expect(words.isDisjoint(with: ["-a", "--all", "--volumes", "--force", "--prune=all", "system"]), "\(command.display)")
                #expect(command.display != "npm cache clean --force")
            }
        }
    }

    @Test("the risky targets stay manual")
    func manualTargets() {
        let manual: Set<String> = ["xcode-simulators", "yarn", "bun", "pip", "cocoapods", "swiftpm", "huggingface", "ollama", "nvm", "playwright"]
        for id in manual { #expect(DevDataCatalog.target(id: id)?.automatable == false, "\(id)") }
        #expect(Set(DevDataCatalog.targets.filter(\.automatable).map(\.id)) == ["uv", "npm", "pnpm", "homebrew", "go", "orbstack", "docker-desktop"])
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
    @Test("Docker's figures come from Docker; the engine's folder is never walked, and only one engine is listed")
    func fromDocker() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("docker-home-\(UUID().uuidString)")
        let orbstack = home.appendingPathComponent("Library/Group Containers/HUAQ24HBR6.dev.orbstack")
        let desktop = home.appendingPathComponent("Library/Containers/com.docker.docker")
        for folder in [orbstack, desktop] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: home) }
        // A file inside that a walk would count.
        try Data(repeating: 7, count: 1_048_576).write(to: orbstack.appendingPathComponent("data.img"))

        let usage = DockerUsage(imagesReclaimable: 10_000_000_000, buildCacheReclaimable: 5_000_000_000, containersReclaimable: 0,
                                volumesReclaimable: 0, totalBytes: 40_000_000_000)
        let scanner = DevDataScanner(home: home, environment: [:], dockerProbe: { usage })
        let docker = try await scanner.scan().filter { $0.target.probe == .docker }
        #expect(docker.map(\.id) == ["orbstack"], "one engine, so images aren't counted twice")
        let orb = try #require(docker.first)
        #expect(orb.onDiskBytes == 40_000_000_000)
        #expect(orb.freeableBytes == 15_000_000_000)
        #expect(orb.note?.contains("virtual disk") == true)

        let stopped = DevDataScanner(home: home, environment: [:], dockerProbe: { nil })
        let off = try #require(try await stopped.scan().first { $0.id == "orbstack" })
        #expect(off.onDiskBytes == 0 && off.freeableBytes == 0, "the 1 MB file inside was never walked")
        #expect(off.note == "Start Docker to see what it holds and what can be cleaned.")
    }

    @Test func summaryTotalsEverythingDockerHolds() throws {
        let output = """
        {"Active":"34","Reclaimable":"10.56GB (27%)","Size":"37.95GB","TotalCount":"98","Type":"Images"}
        {"Active":"26","Reclaimable":"1.461GB (98%)","Size":"1.478GB","TotalCount":"43","Type":"Containers"}
        {"Active":"30","Reclaimable":"1.249GB (38%)","Size":"3.255GB","TotalCount":"66","Type":"Local Volumes"}
        {"Active":"0","Reclaimable":"5.694GB","Size":"6.57GB","TotalCount":"299","Type":"Build Cache"}
        """
        let usage = try #require(DockerUsage.parse(output))
        #expect(usage.totalBytes == 37_950_000_000 + 1_478_000_000 + 3_255_000_000 + 6_570_000_000)
        #expect(usage.cleanableBytes == 10_560_000_000 + 5_694_000_000)
    }

    @Test func mapAndDockerSectionShareFigures() throws {
        let inventory = try #require(DockerInventory.parse(DockerInventoryTests.sample))
        let usage = DockerUsage(inventory: inventory)
        #expect(usage.cleanableBytes == inventory.cleanableBytes)
        #expect(usage.totalBytes == inventory.totalBytes)
    }
}

@Suite("Docker inventory")
struct DockerInventoryTests {
    static let sample = """
    {"Images":[
      {"Containers":"1","CreatedAt":"2026-09-24 21:38:31 +0100 WAT","CreatedSince":"48 minutes ago","ID":"sha256:aaaa1111bbbb2222","Repository":"web","SharedSize":"55.45MB","Size":"81.1MB","Tag":"latest","UniqueSize":"25.68MB"},
      {"Containers":"0","CreatedAt":"2026-08-01 10:00:00 +0000 UTC","CreatedSince":"7 weeks ago","ID":"sha256:cccc3333dddd4444","Repository":"<none>","SharedSize":"10MB","Size":"1.2GB","Tag":"<none>","UniqueSize":"1.19GB"},
      {"Containers":"0","CreatedAt":"2026-08-02 10:00:00 +0000 UTC","CreatedSince":"7 weeks ago","ID":"sha256:eeee5555ffff6666","Repository":"postgres","SharedSize":"0B","Size":"400MB","Tag":"16","UniqueSize":"400MB"}
    ],
    "Containers":[{"ID":"88fc","Image":"web","Names":"web-1","Size":"254kB","State":"running","Status":"Up 47 minutes"},
                  {"ID":"99ab","Image":"old","Names":"old-1","Size":"0B","State":"exited","Status":"Exited (0) 2 days ago"}],
    "Volumes":[{"Links":"0","Name":"3905afb9f3611a02f9a209cdb8e7ecc296ff45b0f53b55c0f8c4ac38db2567bc","Size":"0B"},
               {"Links":"1","Name":"pgdata","Size":"300MB"}],
    "BuildCache":[{"ID":"a","InUse":"false","Shared":"false","Size":"136MB"},
                  {"ID":"b","InUse":"true","Shared":"false","Size":"50MB"},
                  {"ID":"c","InUse":"false","Shared":"true","Size":"20MB"}]}
    """

    @Test func parsesEverythingDockerHolds() throws {
        let inventory = try #require(DockerInventory.parse(Self.sample))
        #expect(inventory.images.count == 3)
        #expect(inventory.containers.count == 2)
        #expect(inventory.containers.filter(\.isRunning).count == 1)
        #expect(inventory.volumes.first?.isAnonymous == true)
        #expect(inventory.volumes.last?.isAnonymous == false)
        #expect(inventory.buildCache.entries == 3)
        #expect(inventory.buildCache.reclaimableBytes == 136_000_000)
        #expect(inventory.images[0].createdAt != nil)
        #expect(inventory.images[1].displayName == "Untagged image")
        #expect(inventory.images[2].displayName == "postgres:16")
    }

    @Test func onlyUnusedImagesCountAsCleanable() throws {
        let inventory = try #require(DockerInventory.parse(Self.sample))
        #expect(inventory.unusedImages.map(\.repository) == ["<none>", "postgres"])
        #expect(inventory.unusedImageBytes == 1_190_000_000 + 400_000_000)
        #expect(inventory.cleanableBytes == inventory.unusedImageBytes + 136_000_000)
    }

    @Test func removeCommandNeverIncludesAnImageInUse() throws {
        let inventory = try #require(DockerInventory.parse(Self.sample))
        let command = try #require(DockerInventory.removeCommand(for: inventory.images))
        #expect(command.arguments == ["image", "rm", "sha256:cccc3333dddd4444", "sha256:eeee5555ffff6666"])
        #expect(!command.arguments.contains("-f") && !command.arguments.contains("--force"))
        #expect(DockerInventory.removeCommand(for: inventory.images.filter(\.isInUse)) == nil)
    }

    @Test("an image with two names is removed by both, never forced, and counted once")
    func multiNamedImage() throws {
        let json = """
        {"Images":[
          {"Containers":"0","ID":"sha256:9d0bd9ee8be3aaaa","Repository":"cloudflare-dev/backend","Tag":"8bbb1143","Size":"323MB","UniqueSize":"322.9MB","SharedSize":"0B","CreatedSince":"2 weeks ago"},
          {"Containers":"0","ID":"sha256:9d0bd9ee8be3aaaa","Repository":"registry.example.com/waabloo-backend","Tag":"592bf8e7","Size":"323MB","UniqueSize":"322.9MB","SharedSize":"0B","CreatedSince":"2 weeks ago"},
          {"Containers":"0","ID":"sha256:cccc3333dddd4444","Repository":"<none>","Tag":"<none>","Size":"10MB","UniqueSize":"10MB","SharedSize":"0B","CreatedSince":"7 weeks ago"}
        ],"Containers":[],"Volumes":[],"BuildCache":[]}
        """
        let inventory = try #require(DockerInventory.parse(json))
        #expect(Set(inventory.images.map(\.id)).count == 3, "each row has its own id")
        #expect(inventory.unusedImageBytes == 322_900_000 + 10_000_000, "the two-name image counts once")

        // Selecting one name selects the image: every name goes into the command.
        let selection = inventory.allNames(of: [inventory.images[0]])
        #expect(selection.count == 2)
        let command = try #require(DockerInventory.removeCommand(for: selection + [inventory.images[2]]))
        #expect(command.arguments == ["image", "rm", "cloudflare-dev/backend:8bbb1143", "registry.example.com/waabloo-backend:592bf8e7", "sha256:cccc3333dddd4444"])
        #expect(!command.arguments.contains("-f") && !command.arguments.contains("--force"))

        let output = """
        Untagged: cloudflare-dev/backend:8bbb1143
        Untagged: registry.example.com/waabloo-backend:592bf8e7
        Deleted: sha256:9d0bd9ee8be3aaaa
        """
        #expect(DockerInventory.freed(by: output, images: selection) == 322_900_000)
    }

    @Test("names Docker's disk report leaves out come from the image list")
    func namesFromImageList() throws {
        let json = """
        {"Images":[{"Containers":"0","ID":"sha256:9d0bd9ee8be3aaaa","Repository":"cloudflare-dev/backend","Tag":"8bbb1143","Size":"323MB","UniqueSize":"322.9MB","SharedSize":"0B","CreatedSince":"2 weeks ago"}],
         "Containers":[],"Volumes":[],"BuildCache":[]}
        """
        let list = """
        sha256:9d0bd9ee8be3aaaa\tcloudflare-dev/backend:8bbb1143
        sha256:9d0bd9ee8be3aaaa\tregistry.example.com/waabloo-backend:592bf8e7
        sha256:cccc3333dddd4444\t<none>:<none>
        """
        let inventory = try #require(DockerInventory.parse(json)).withNames(fromImageList: list)
        #expect(inventory.images[0].otherNames == ["registry.example.com/waabloo-backend:592bf8e7"])
        let command = try #require(DockerInventory.removeCommand(for: inventory.images))
        #expect(command.arguments == ["image", "rm", "cloudflare-dev/backend:8bbb1143", "registry.example.com/waabloo-backend:592bf8e7"])
    }

    @Test func freedCountsOnlyImagesDockerReportsDeleted() throws {
        let inventory = try #require(DockerInventory.parse(Self.sample))
        let output = """
        Untagged: postgres:16
        Deleted: sha256:eeee5555ffff6666
        Deleted: sha256:0123456789ab
        Error response from daemon: conflict: unable to delete cccc3333dddd (cannot be forced)
        """
        #expect(DockerInventory.freed(by: output, images: inventory.unusedImages) == 400_000_000)
    }

    @Test func notRunningIsNil() {
        #expect(DockerInventory.parse("Cannot connect to the Docker daemon") == nil)
    }
}

@Suite("Command output")
struct ToolCommandOutputTests {
    @Test func keepsLargeReportsWholeAndMultibyteCharactersIntact() {
        // 400,000 "é" (800,000 bytes) crosses many pipe chunks, so some end mid-character.
        let command = ToolCommand("sh", ["-c", "printf '{'; yes é | head -n 400000 | tr -d '\\n'; printf '}'"])
        let result = ToolCommandRunner.runBlocking(command, path: "/usr/bin:/bin", timeout: 30, outputLimit: 4 * 1024 * 1024) { _ in }
        #expect(result.succeeded)
        #expect(result.output.hasPrefix("{") && result.output.hasSuffix("}"))
        #expect(result.output.count == 400_002)
        #expect(result.output.dropFirst().prefix(3) == "ééé")
        #expect(!result.output.contains("\u{FFFD}"))
    }

    @Test func keepsOnlyTheMostRecentOutputPastTheLimit() {
        let command = ToolCommand("sh", ["-c", "yes a | head -n 10000 | tr -d '\\n'; printf END"])
        let result = ToolCommandRunner.runBlocking(command, path: "/usr/bin:/bin", timeout: 30, outputLimit: 1000) { _ in }
        #expect(result.output.utf8.count == 1000)
        #expect(result.output.hasSuffix("END"))
    }
}
