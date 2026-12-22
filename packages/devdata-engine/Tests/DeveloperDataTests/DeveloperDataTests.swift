import Foundation
import Testing
import BranchSpaceModels
import SafetyEngine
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

    @Test func namesTheEngineOnlyWhenItIsKnown() {
        #expect(DockerInventory.engineName(fromInfo: "OrbStack|orbstack\n") == "OrbStack")
        #expect(DockerInventory.engineName(fromInfo: "Docker Desktop|docker-desktop") == "Docker Desktop")
        #expect(DockerInventory.engineName(fromInfo: "Ubuntu 24.04.1 LTS|colima") == "Colima")
        #expect(DockerInventory.engineName(fromInfo: "Alpine Linux v3.20|lima-rancher-desktop") == "Rancher Desktop")
        #expect(DockerInventory.engineName(fromInfo: "Ubuntu 22.04 LTS|build-server") == nil)
        #expect(DockerInventory.engineName(fromInfo: "") == nil)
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

// MARK: - Trash cleaning

private extension TemporaryHome {
    /// A file whose modification date is `daysAgo` days back.
    func file(_ path: String, bytes: Int, daysAgo: Double) throws {
        try file(path, bytes: bytes)
        let date = Date().addingTimeInterval(-daysAgo * 86_400)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.appendingPathComponent(path).path)
    }
}

private final class ResultLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [CandidateResult] = []
    var results: [CandidateResult] { lock.withLock { stored } }
    func record(_ result: CandidateResult) { lock.withLock { stored.append(result) } }
}

@Suite("Trash rules")
struct DevDataTrashRuleTests {
    @Test("keeping what's in use keeps recent recordings; everything takes all of them")
    func ageFilter() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.file(".gemini/antigravity-ide/browser_recordings/old/1.jpg", bytes: 200_000, daysAgo: 40)
        try home.file(".gemini/antigravity-ide/browser_recordings/new/1.jpg", bytes: 100_000, daysAgo: 1)
        let target = try #require(DevDataCatalog.target(id: "antigravity-recordings"))
        let measurement = try DevDataScanner.measure(target, locations: target.existingLocations(home: home.url, environment: [:]))

        #expect(measurement.items.count == 2)
        #expect(measurement.items(for: .keepInUse)?.map(\.name) == ["old"])
        #expect(measurement.items(for: .everything)?.count == 2)
        #expect(measurement.keepInUseBytes >= 200_000 && measurement.keepInUseBytes < measurement.freeableBytes)
        #expect(measurement.items.first { $0.name == "new" }?.keepReason == "Changed in the last 14 days")
    }

    @Test("only entries at the rule's depth move; shallower files and hidden folders never do")
    func depthAndHidden() throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.file(".codex/sessions/2026/01/02/a.jsonl", bytes: 10_000, daysAgo: 90)
        try home.file(".codex/sessions/2026/notes.txt", bytes: 10_000, daysAgo: 90)
        try home.file(".codex/sessions/.hidden/01/02/b.jsonl", bytes: 10_000, daysAgo: 90)
        let target = try #require(DevDataCatalog.target(id: "codex-sessions"))
        let measurement = try DevDataScanner.measure(target, locations: target.existingLocations(home: home.url, environment: [:]))

        #expect(measurement.items.map(\.name) == ["2026/01/02"])
        #expect(measurement.items(for: .everything) == nil, "Codex sessions only offer what's older than 30 days")
    }

    @Test("the newest revision of each browser stays")
    func newestPerName() {
        let rule = DevDataTrashRule(keepNewest: 1, newestPerName: true)
        let base = URL(fileURLWithPath: "/tmp/ms-playwright")
        func item(_ name: String, _ daysAgo: Double) -> DevDataItem {
            DevDataItem(id: name, name: name, url: base.appendingPathComponent(name), freeableBytes: 1, lastModified: Date().addingTimeInterval(-daysAgo * 86_400))
        }
        let marked = rule.marked([item("chromium-1140", 90), item("chromium-1148", 5), item("firefox-1466", 60)], now: Date())
        #expect(marked.filter { $0.keepReason == nil }.map(\.name) == ["chromium-1140"])
    }

    @Test("a folder inside another target's folder is counted once, by its own row")
    func nestedCountedOnce() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.file(".gemini/settings.json", bytes: 50_000)
        try home.file(".gemini/antigravity-ide/browser_recordings/a/1.jpg", bytes: 500_000, daysAgo: 30)
        let results = try await DevDataScanner(home: home.url, environment: [:]).scan()
        let gemini = try #require(results.first { $0.id == "gemini" })
        let recordings = try #require(results.first { $0.id == "antigravity-recordings" })
        #expect(gemini.onDiskBytes < 200_000, "the recordings aren't part of .gemini's figure")
        #expect(recordings.onDiskBytes >= 500_000)
    }

    @Test("every age or newest promise in the copy is backed by the rule")
    func catalogHonesty() {
        for target in DevDataCatalog.targets {
            guard case .trash(let rule) = target.cleaning else { continue }
            if rule.olderThanDays > 0 { #expect(target.whySafe.contains("\(rule.olderThanDays) days"), "\(target.id)") }
            if rule.keepNewest > 0 { #expect(target.whySafe.lowercased().contains("newest"), "\(target.id)") }
        }
        for id in ["claude-projects", "nvm", "volta", "pyenv", "rustup", "ollama", "codex-runtimes", "claude-agent-sessions", "claude-desktop-vm"] {
            #expect(DevDataCatalog.target(id: id)?.cleaning == .informational, "\(id)")
        }
    }
}

@Suite("Moving to the Trash")
struct DevDataTrashCleaningTests {
    private func items(in home: TemporaryHome) throws -> (DevDataMeasurement, DevDataTarget) {
        try home.file(".gemini/antigravity-ide/browser_recordings/a/1.jpg", bytes: 100_000, daysAgo: 30)
        try home.file(".gemini/antigravity-ide/browser_recordings/b/1.jpg", bytes: 100_000, daysAgo: 30)
        let target = try #require(DevDataCatalog.target(id: "antigravity-recordings"))
        return (try DevDataScanner.measure(target, locations: target.existingLocations(home: home.url, environment: [:])), target)
    }

    @Test("each item is moved and recorded in order, with where it went")
    func movesInOrder() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let (measurement, _) = try items(in: home)
        let log = ResultLog()
        let cleaner = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: [])), moveToTrash: { url in
            TrashedItem(url: URL(fileURLWithPath: "/Trash").appendingPathComponent(url.lastPathComponent), device: 1, inode: 2)
        })
        let picked = try #require(measurement.items(for: .keepInUse))
        let outcome = try await cleaner.trash(picked, inside: measurement.locations, guardNames: ["Antigravity"]) { _, result in log.record(result) }

        #expect(log.results == outcome.results)
        #expect(outcome.results.count == 2)
        #expect(outcome.results.allSatisfy { if case .trashed(_, 1, 2) = $0.outcome { true } else { false } })
        #expect(outcome.movedBytes == picked.reduce(0) { $0 + $1.freeableBytes })
        #expect(outcome.stoppedReason == nil)
    }

    @Test("nothing moves while the app runs; outside items and links are skipped; a lost record stops the run")
    func guards() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        let (measurement, _) = try items(in: home)
        let running = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: [
            RunningProcess(pid: 1, name: "Antigravity", appName: "Antigravity", executablePath: "/Applications/Antigravity.app/Contents/MacOS/Antigravity")
        ])), moveToTrash: { _ in Issue.record("moved while in use"); throw CocoaError(.fileWriteUnknown) })
        await #expect(throws: DevDataCleaner.Refusal.self) {
            try await running.trash(measurement.items, inside: measurement.locations, guardNames: ["Antigravity"]) { _, _ in }
        }

        let outside = DevDataItem(id: "/etc", name: "etc", url: URL(fileURLWithPath: "/etc"), freeableBytes: 1, lastModified: nil)
        let linkURL = measurement.locations[0].appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: home.url)
        let link = DevDataItem(id: linkURL.path, name: "link", url: linkURL, freeableBytes: 1, lastModified: nil)
        let cleaner = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: [])), moveToTrash: { _ in
            Issue.record("should not move"); throw CocoaError(.fileWriteUnknown)
        })
        let skipped = try await cleaner.trash([outside, link], inside: measurement.locations, guardNames: []) { _, _ in }
        #expect(skipped.results.allSatisfy { if case .skipped = $0.outcome { true } else { false } })
        #expect(skipped.movedBytes == 0)

        struct Lost: Error {}
        let moving = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: [])), moveToTrash: { url in TrashedItem(url: url, device: nil, inode: nil) })
        let stopped = try await moving.trash(measurement.items, inside: measurement.locations, guardNames: []) { _, _ in throw Lost() }
        #expect(stopped.results.count == 1)
        #expect(stopped.stoppedReason != nil)
    }

    @Test("something running from one item keeps that item only — its executable or its script")
    func inUseItem() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        for name in ["tool", "script", "old"] { try home.file(".npm/_npx/\(name)/node_modules/a.js", bytes: 100_000, daysAgo: 60) }
        let target = try #require(DevDataCatalog.target(id: "npx"))
        let locations = target.existingLocations(home: home.url, environment: [:])
        let base = locations[0].path
        let processes = [
            RunningProcess(pid: 1, name: "donsetch", appName: nil, executablePath: base + "/tool/node_modules/bin/donsetch"),
            RunningProcess(pid: 2, name: "node", appName: nil, executablePath: "/opt/homebrew/bin/node",
                           arguments: ["node", base + "/script/node_modules/.bin/server"])
        ]
        let measured = try DevDataScanner.measure(target, locations: locations, processes: processes)
        #expect(measured.items(for: .keepInUse)?.map(\.name) == ["old"], "the figure leaves out what's in use")
        #expect(measured.items.first { $0.name == "tool" }?.keepReason == "donsetch is running from here")

        // Started since the scan: the cleaner sees it too, and still moves the rest.
        let before = try DevDataScanner.measure(target, locations: locations)
        let cleaner = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: processes)),
                                     moveToTrash: { url in TrashedItem(url: url, device: nil, inode: nil) })
        let outcome = try await cleaner.trash(try #require(before.items(for: .keepInUse)), inside: locations, guardNames: []) { _, _ in }
        let moved = outcome.results.filter { if case .trashed = $0.outcome { true } else { false } }
        #expect(moved.map { ($0.path as NSString).lastPathComponent } == ["old"])
    }
}

@Suite("What one click gives back")
struct OneClickEstimateTests {
    @Test("prunes that empty a known folder count that folder; the others are an upper bound")
    func estimates() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.file("go/pkg/mod/a", bytes: 900_000)
        try home.file("Library/Caches/go-build/a", bytes: 100_000)
        try home.file(".npm/_cacache/a", bytes: 100_000)
        try home.file("Library/Caches/Yarn/a", bytes: 100_000)
        try home.file("Library/Developer/CoreSimulator/Devices/a", bytes: 900_000)
        let found = try await DevDataScanner(home: home.url, environment: [:], simulatorProbe: { nil },
                                             unavailableSimulatorsProbe: { 50_000 }, processes: FixedProcesses(list: [])).scan()
        func one(_ id: String) throws -> DevDataMeasurement { try #require(found.first { $0.id == id }) }

        let go = try one("go")
        #expect(go.oneClickBytes >= 100_000 && go.oneClickBytes < 200_000, "go clean -cache leaves the modules")
        #expect(!go.oneClickIsUpperBound)
        #expect(go.freeableBytes >= 1_000_000)
        #expect(try one("xcode-simulators").oneClickBytes == 50_000)
        #expect(try one("npm").oneClickIsUpperBound)
        #expect(try one("yarn").oneClickLevel == .everything, "Yarn has no prune, so its own clean is what runs")
        #expect(try !one("yarn").oneClickIsUpperBound)
    }

    @Test("only simulators without a runtime count, and a process's arguments leave out its environment")
    func parsing() {
        let json = #"{"devices":{"iOS-17":[{"isAvailable":false,"dataPathSize":700},{"isAvailable":true,"dataPathSize":5}],"iOS-26":[]}}"#
        #expect(SimulatorRuntimes.unavailableDeviceBytes(devicesJSON: json) == 700)
        #expect(SimulatorRuntimes.unavailableDeviceBytes(devicesJSON: "?") == nil)

        let raw: [UInt8] = [2, 0, 0, 0] + Array("/bin/node\0\0\0node\0/a/b.js\0SECRET=1\0".utf8)
        #expect(LibprocRunningProcesses.parseArguments(raw[...]) == ["node", "/a/b.js"])
        #expect(LibprocRunningProcesses.parseArguments([1, 0]) == [])
        #expect(LibprocRunningProcesses().processes()?.first { $0.pid == getpid() }?.arguments.isEmpty == false)
    }
}

@Suite("Simulator runtimes")
struct SimulatorRuntimeTests {
    static let runtimes = """
    {"A":{"identifier":"A","deletable":true,"version":"26.5","platformIdentifier":"com.apple.platform.iphonesimulator","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-26-5","sizeBytes":8494282293,"lastUsedAt":"2026-07-18T14:18:42Z"},
     "B":{"identifier":"B","deletable":true,"version":"26.4.1","platformIdentifier":"com.apple.platform.iphonesimulator","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-26-4","sizeBytes":8485014416},
     "C":{"identifier":"C","deletable":true,"version":"18.0","platformIdentifier":"com.apple.platform.iphonesimulator","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-0","sizeBytes":7000000000},
     "D":{"identifier":"D","deletable":false,"version":"11.0","platformIdentifier":"com.apple.platform.watchsimulator","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.watchOS-11-0","sizeBytes":3000000000}}
    """
    static let devices = """
    {"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-0":[{"name":"iPhone 16"}],"com.apple.CoreSimulator.SimRuntime.iOS-26-4":[]}}
    """

    @Test("the newest of each platform and any runtime a simulator uses stay; non-deletable ones aren't listed")
    func keepReasons() throws {
        let items = try #require(SimulatorRuntimes.items(runtimesJSON: Self.runtimes, devicesJSON: Self.devices))
        #expect(Set(items.map(\.id)) == ["A", "B", "C"])
        #expect(items.first { $0.id == "A" }?.keepReason == "The newest one is kept")
        #expect(items.first { $0.id == "C" }?.keepReason == "A simulator uses it")
        #expect(items.filter { $0.keepReason == nil }.map(\.name) == ["iOS 26.4.1"])
    }

    @Test("each runtime is deleted by its own identifier, never all or unavailable")
    func deleteCommands() throws {
        let item = try #require(SimulatorRuntimes.items(runtimesJSON: Self.runtimes, devicesJSON: Self.devices)?.first { $0.id == "B" })
        #expect(SimulatorRuntimes.deleteCommand(for: item).display == "xcrun simctl runtime delete B")
    }

    @Test("the scanner measures runtimes by asking simctl")
    func measuredByProbe() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.folder("Library/Developer/CoreSimulator")
        let items = SimulatorRuntimes.items(runtimesJSON: Self.runtimes, devicesJSON: Self.devices)
        let scanner = DevDataScanner(home: home.url, environment: [:], simulatorProbe: { items })
        let runtimes = try #require(try await scanner.scan().first { $0.id == "simulator-runtimes" })
        #expect(runtimes.keepInUseBytes == 8485014416)
        #expect(runtimes.freeableBytes == 8494282293 + 8485014416 + 7000000000)
        #expect(runtimes.items(for: .everything)?.count == 3)
    }

    @Test("a command's freed figure counts only when it succeeded")
    func perCommand() async throws {
        let cleaner = DevDataCleaner(guardian: InUseGuard(source: FixedProcesses(list: [])), run: { command, _ in
            ToolCommandResult(exitStatus: command.arguments.last == "A" ? 0 : 1, output: "", timedOut: false)
        })
        let outcome = try await cleaner.run([ToolCommand("xcrun", ["simctl", "runtime", "delete", "A"]), ToolCommand("xcrun", ["simctl", "runtime", "delete", "B"])],
                                            guardNames: [], guardPaths: [], freed: .perCommand([5, 7]))
        #expect(outcome.freedBytes == 5)
    }
}

@Suite("Docker automatic prune estimate")
struct DockerDanglingTests {
    @Test("only untagged unused images count toward what an automatic prune frees")
    func dangling() throws {
        let inventory = try #require(DockerInventory.parse(DockerInventoryTests.sample))
        let usage = DockerUsage(inventory: inventory)
        #expect(usage.danglingImagesReclaimable == 1_190_000_000)
    }

    @Test("Docker's keep-in-use figure is dangling images plus build cache")
    func keepInUse() async throws {
        let home = try TemporaryHome()
        defer { home.remove() }
        try home.folder("Library/Group Containers/HUAQ24HBR6.dev.orbstack")
        let usage = DockerUsage(imagesReclaimable: 10_000_000_000, buildCacheReclaimable: 1_000_000, containersReclaimable: 0,
                                volumesReclaimable: 0, danglingImagesReclaimable: 100_000_000)
        let orb = try #require(try await DevDataScanner(home: home.url, environment: [:], dockerProbe: { usage }).scan().first { $0.id == "orbstack" })
        #expect(orb.freeableBytes == 10_001_000_000)
        #expect(orb.keepInUseBytes == 101_000_000)
    }
}
