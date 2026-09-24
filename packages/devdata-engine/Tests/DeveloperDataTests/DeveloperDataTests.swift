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
            guard case .toolCommand(let prune, let full)? = DevDataCatalog.target(id: id)?.cleaning else {
                Issue.record("\(id) should clean with docker's own command")
                continue
            }
            for command in [prune, full].compactMap({ $0 }) {
                #expect(!command.arguments.contains("--volumes"), "\(command.display) must never remove volumes")
            }
        }
    }

    @Test("prune is suggested before a full clean")
    func pruneFirst() {
        #expect(DevDataCatalog.target(id: "uv")?.cleaning.suggestedCommand?.display == "uv cache prune")
        #expect(DevDataCatalog.target(id: "npm")?.cleaning.suggestedCommand?.display == "npm cache verify")
        #expect(DevDataCatalog.target(id: "bun")?.cleaning.suggestedCommand?.display == "bun pm cache rm", "no prune: the full clean is the only command")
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
