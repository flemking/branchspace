import Foundation
import Testing
import BranchSpaceTestSupport
@testable import ScannerCore
import SafetyEngine

@Suite("Git tracking provider")
struct GitCLITrackingProviderTests {
    @Test("a repository's top level is a working-tree root even through the /var symlink")
    func recognizesWorkingTreeRootThroughSymlinkedTemporaryPath() throws {
        // `temporaryDirectory` is under /var, while Git reports /private/var.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-provider-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ShellGitRepository.create(at: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)

        let provider = GitCLITrackingProvider()
        #expect(try provider.isWorkingTreeRoot(root))
        #expect(try provider.isWorkingTreeRoot(root.appendingPathComponent("src")) == false)
        #expect(try provider.workingTreeLocation(of: root) == .topLevel)
        #expect(try provider.workingTreeLocation(of: root.appendingPathComponent("src")) == .insideWorkingTree)
    }

    @Test("a folder outside any repository is not a working-tree root")
    func folderOutsideRepositoryIsNotARoot() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-no-repo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(try GitCLITrackingProvider().isWorkingTreeRoot(folder) == false)
        #expect(try GitCLITrackingProvider().workingTreeLocation(of: folder) == .notInRepository)
    }

    @Test("tracked counts and ignore rules come from one Git call each")
    func countsTrackedFilesAndIgnoredNames() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-provider-counts-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ShellGitRepository.create(at: root)
        try ShellGitRepository.write(".gitignore", text: "dist/\n/tmp\n.cache\n!keep\nwe*\n", in: root)
        for path in ["build/a.png", "build/icons/b.png", "dist/app.js", "tmp/x", ".cache/y", "keep/z", "we\"ird/w", "out/o"] {
            try ShellGitRepository.write(path, in: root)
        }
        try ShellGitRepository.commit([".gitignore", "build/a.png", "build/icons/b.png"], at: root)

        let provider = GitCLITrackingProvider()
        let counts = try provider.trackedFileCounts(in: root, entryNames: ["build", "dist", "out"])
        #expect(counts == ["build": 2, "dist": 0, "out": 0])

        let ignored = try provider.ignoredEntryNames(in: root, entryNames: ["dist", "tmp", ".cache", "keep", "we\"ird", "out"])
        #expect(ignored == ["dist", "tmp", ".cache", "we\"ird"])
    }

    @Test("tracked files are found even when the folder's case differs from the index")
    func countsTrackedFilesCaseInsensitively() throws {
        let paths = "Build/icon.png\u{0}node_modules/patch.js\u{0}src/main.swift\u{0}"
        let counts = GitCLITrackingProvider.trackedFileCounts(fromNULSeparatedPaths: paths, entryNames: ["build", "node_modules", "dist"])
        #expect(counts == ["build": 1, "node_modules": 1, "dist": 0])
    }

    @Test("quoted check-ignore paths are decoded, and unexpected ones fail")
    func parsesCheckIgnoreOutput() throws {
        let output = "dist\n\"we\\\"ird\"\n\"\\303\\251\"\n"
        let ignored = try GitCLITrackingProvider.ignoredEntryNames(fromCheckIgnoreOutput: output, entryNames: ["dist", "we\"ird", "é", "out"])
        #expect(ignored == ["dist", "we\"ird", "é"])

        #expect(throws: (any Error).self) {
            _ = try GitCLITrackingProvider.ignoredEntryNames(fromCheckIgnoreOutput: "src\n", entryNames: ["dist"])
        }
    }
}
