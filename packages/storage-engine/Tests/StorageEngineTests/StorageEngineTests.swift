import Foundation
import Testing
@testable import StorageEngine

@Suite("Storage engine")
struct StorageEngineTests {
    @Test("hard-linked files are counted once")
    func hardLinksAreDeduplicated() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = root.appendingPathComponent("first.bin")
        let second = root.appendingPathComponent("second.bin")
        let data = Data(repeating: 1, count: 4_096)
        try data.write(to: first)
        try FileManager.default.linkItem(at: first, to: second)

        let measurement = try StorageMeasurer().measure(root: root)

        #expect(measurement.logicalBytes >= 8_192)
        #expect(measurement.uniqueAllocatedBytes > 0)
        #expect(measurement.uniqueAllocatedBytes < measurement.logicalBytes)
        #expect(measurement.hardLinkCount == 1)
    }
}

@Suite("Storage engine: generated folders")
struct StorageGeneratedFolderTests {
    @Test("top-level folders containing a nested repository or worktree are recorded")
    func recordsNestedRepositories() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-nested-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        // The project's own repository metadata is not a nested repository.
        try fileManager.createDirectory(at: root.appendingPathComponent(".git/objects"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: root.appendingPathComponent("tmp/vendor-repo/.git"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: root.appendingPathComponent("Build/deep/linked"), withIntermediateDirectories: true)
        try Data("gitdir: /elsewhere\n".utf8).write(to: root.appendingPathComponent("Build/deep/linked/.git"))
        try fileManager.createDirectory(at: root.appendingPathComponent("dist"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 16).write(to: root.appendingPathComponent("dist/app.js"))

        let measurement = try StorageMeasurer().measure(root: root)

        #expect(measurement.nestedRepositoryNames == ["tmp", "build"])
    }

    @Test("symbolic links inside a generated folder are not measured through")
    func symlinksAreNotFollowed() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-symlink-measure-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root.appendingPathComponent("packages/lib"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 512 * 1_024).write(to: root.appendingPathComponent("packages/lib/big.bin"))
        try fileManager.createDirectory(at: root.appendingPathComponent("node_modules/@acme"), withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(
            atPath: root.appendingPathComponent("node_modules/@acme/lib").path,
            withDestinationPath: "../../packages/lib"
        )

        let measurement = try StorageMeasurer().measure(root: root)

        #expect((measurement.generatedAllocatedBytes["node_modules"] ?? 0) == 0)
        #expect((measurement.generatedAllocatedBytes["packages"] ?? 0) >= 512 * 1_024)
        #expect(measurement.nestedRepositoryNames.isEmpty)
    }

    @Test("folders the walk can't read are recorded against their top-level entry")
    func recordsUnreadableFolders() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-unreadable-\(UUID().uuidString)")
        let locked = root.appendingPathComponent("tmp/locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("dist"), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }

        let measurement = try StorageMeasurer().measure(root: root)

        #expect(measurement.unreadableEntryNames == ["tmp"])
    }

    @Test("repository metadata is recognized whatever its case")
    func gitMetadataNameIsCaseInsensitive() {
        #expect(StorageMeasurer.isGitMetadataName(".git"))
        #expect(StorageMeasurer.isGitMetadataName(".GIT"))
        #expect(StorageMeasurer.isGitMetadataName(".Git"))
        #expect(!StorageMeasurer.isGitMetadataName(".github"))
        #expect(!StorageMeasurer.isGitMetadataName("git"))
    }

    @Test("a nested repository is detected even when its metadata folder is uppercase")
    func detectsUppercaseNestedRepository() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-uppercase-git-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("dist/vendor/.GIT"), withIntermediateDirectories: true)
        try Data("ref: refs/heads/main\n".utf8).write(to: root.appendingPathComponent("dist/vendor/.GIT/HEAD"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("out"), withIntermediateDirectories: true)

        let measurement = try StorageMeasurer().measure(root: root)

        #expect(measurement.nestedRepositoryNames == ["dist"])
    }
}

@Suite("Storage engine: APFS clones")
struct StorageCloneTests {
    /// A 1 MB file of non-repeating bytes, so APFS stores every block.
    private func writeRandomFile(_ url: URL) throws {
        var bytes = [UInt8](repeating: 0, count: 1_048_576)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: url)
    }

    @Test("rebuildable files that are clones of files elsewhere free nothing, so they aren't counted as recoverable")
    func clonesAreNotRecoverable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("branchspace-clones-\(UUID().uuidString)")
        let project = root.appendingPathComponent("project")
        let cache = root.appendingPathComponent("cache")
        let modules = project.appendingPathComponent("node_modules")
        try FileManager.default.createDirectory(at: modules, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // A package manager's global cache, cloned into the project (as Bun does), plus one file of its own.
        let cached = cache.appendingPathComponent("lib.bin")
        try writeRandomFile(cached)
        let cloned = modules.appendingPathComponent("lib.bin")
        guard clonefile(cached.path, cloned.path, 0) == 0 else {
            // Not APFS (clonefile needs it): nothing to check here.
            return
        }
        try writeRandomFile(modules.appendingPathComponent("own.bin"))

        let measurement = try StorageMeasurer().measure(root: project)
        let recoverable = measurement.generatedAllocatedBytes["node_modules"] ?? 0

        #expect(StorageMeasurer.privateSize(of: cloned) == 0, "every block of the clone is shared with the cache")
        #expect(recoverable >= 1_048_576, "the project's own file still counts")
        #expect(recoverable < 2_097_152, "the clone doesn't")
        #expect(measurement.generatedCloneSharedBytes >= 1_048_576)
        #expect(measurement.uniqueAllocatedBytes >= 2_097_152, "on-disk totals still include the clone")
    }

    @Test("an ordinary file's private size is its whole allocation")
    func ordinaryFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("branchspace-private-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("plain.bin")
        try writeRandomFile(file)
        let allocated = try file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize ?? 0
        #expect(StorageMeasurer.privateSize(of: file) == UInt64(allocated))
    }
}

@Suite("Storage engine: freeable bytes")
struct StorageFreeableTests {
    @Test("a folder of clones frees only its own blocks; plain files free everything")
    func freeable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("branchspace-freeable-\(UUID().uuidString)")
        let store = root.appendingPathComponent("store")
        let modules = root.appendingPathComponent("node_modules")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: modules, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var bytes = [UInt8](repeating: 0, count: 1_048_576)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: store.appendingPathComponent("pkg.bin"))
        guard clonefile(store.appendingPathComponent("pkg.bin").path, modules.appendingPathComponent("pkg.bin").path, 0) == 0 else { return }
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: modules.appendingPathComponent("own.bin"))

        let freeable = try StorageMeasurer().freeableBytes(root: modules)
        let allocated = try StorageMeasurer().measure(root: modules).uniqueAllocatedBytes
        #expect(allocated >= 2_097_152)
        #expect(freeable >= 1_048_576 && freeable < 2_097_152, "the clone frees nothing, the own file frees 1 MB")
    }
}
