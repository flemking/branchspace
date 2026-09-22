import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

@Suite("Generated data classifier")
struct GeneratedDataClassifierTests {
    @Test("a Git check that fails excludes every matching entry as unverified")
    func gitFailureExcludesEverythingAsUnverified() throws {
        let project = try TemporaryProject(directories: ["node_modules", ".next", "dist", "tmp"], files: ["README.md"])
        defer { project.remove() }

        for stage in StubGitTracking.Stage.allCases {
            let classifier = GeneratedDataClassifier(
                projectRoot: project.root,
                gitProvider: StubGitTracking(ignored: ["dist", "tmp"], failingAt: stage)
            )
            let items = try classifier.classifyProject()

            #expect(Set(items.map(\.relativePath)) == ["node_modules", ".next", "dist", "tmp"], "stage \(stage)")
            #expect(items.allSatisfy { $0.exclusion?.code == .unverified }, "stage \(stage)")
            #expect(items.allSatisfy { $0.exclusion?.message == "Couldn't check Git: Git timed out." }, "stage \(stage)")
        }
    }

    @Test("without a Git provider nothing is treated as verified")
    func missingProviderFailsClosed() throws {
        let project = try TemporaryProject(directories: ["node_modules"])
        defer { project.remove() }

        let items = try GeneratedDataClassifier(projectRoot: project.root, gitProvider: nil).classifyProject()

        #expect(items.map(\.relativePath) == ["node_modules"])
        #expect(items.first?.exclusion?.code == .unverified)
    }

    @Test("rules match names case-insensitively and are evaluated in order")
    func rulesAreTieredAndOrdered() throws {
        let project = try TemporaryProject(
            directories: ["Node_Modules", "DIST", "coverage", ".turbo", "src", "tmp/vendor-repo/.git"],
            files: ["out"]
        )
        defer { project.remove() }
        try FileManager.default.createSymbolicLink(
            atPath: project.root.appendingPathComponent(".cache").path,
            withDestinationPath: "/tmp"
        )

        let classifier = GeneratedDataClassifier(
            projectRoot: project.root,
            gitProvider: StubGitTracking(tracked: ["coverage": 12], ignored: ["DIST", "coverage"])
        )
        let items = try classifier.classifyProject()
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.relativePath, $0) })

        #expect(Set(byName.keys) == ["Node_Modules", "DIST", "coverage", ".turbo", "tmp", "out", ".cache"])
        #expect(byName["Node_Modules"]?.kind == .dependencies)
        #expect(byName["Node_Modules"]?.isEligible == true)
        #expect(byName[".turbo"]?.kind == .cache)
        #expect(byName[".turbo"]?.isEligible == true)
        #expect(byName["DIST"]?.kind == .buildOutput)
        #expect(byName["DIST"]?.isEligible == true)
        #expect(byName["coverage"]?.exclusion == GeneratedItemExclusion(code: .trackedByGit, message: "Contains 12 files tracked by Git."))
        #expect(byName["tmp"]?.exclusion?.code == .nestedRepository)
        #expect(byName["out"]?.exclusion == GeneratedItemExclusion(
            code: .notADirectory,
            message: "Is a file, not a folder — only generated folders are cleaned."
        ))
        #expect(byName[".cache"]?.exclusion == GeneratedItemExclusion(
            code: .symbolicLink,
            message: "Symbolic links are never followed during cleanup."
        ))
    }
}

extension GeneratedDataClassifierTests {
    @Test("inside a working tree but below its top level, tracked folders are still excluded")
    func trackedContentBelowTopLevelIsExcluded() throws {
        let project = try TemporaryProject(directories: ["node_modules", ".next", "dist"])
        defer { project.remove() }

        let items = try GeneratedDataClassifier(
            projectRoot: project.root,
            gitProvider: StubGitTracking(location: .insideWorkingTree, tracked: ["node_modules": 2], ignored: ["dist"])
        ).classifyProject()
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.relativePath, $0) })

        #expect(byName["node_modules"]?.exclusion == GeneratedItemExclusion(code: .trackedByGit, message: "Contains 2 files tracked by Git."))
        #expect(byName[".next"]?.isEligible == true)
        #expect(byName["dist"]?.exclusion == GeneratedItemExclusion(
            code: .notIgnoredByGit,
            message: "Inside a larger Git repository, so BranchSpace can't confirm this folder is generated."
        ))

        let failing = try GeneratedDataClassifier(
            projectRoot: project.root,
            gitProvider: StubGitTracking(location: .insideWorkingTree, failingAt: .trackedFiles)
        ).classifyProject()
        #expect(failing.count == 3)
        #expect(failing.allSatisfy { $0.exclusion?.code == .unverified })
    }

    @Test("a generated folder with contents that can't be read is unverified")
    func unreadableContentsAreUnverified() throws {
        let project = try TemporaryProject(directories: ["node_modules/locked", ".turbo"])
        let locked = project.root.appendingPathComponent("node_modules/locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            project.remove()
        }

        let items = try GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking()).classifyProject()
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.relativePath, $0) })

        #expect(byName["node_modules"]?.exclusion == GeneratedItemExclusion(
            code: .unverified,
            message: "Couldn't read everything inside this folder."
        ))
        #expect(byName[".turbo"]?.isEligible == true)
    }
}

/// A `GitTrackingProviding` double with fixed answers, optionally failing at one stage.
struct StubGitTracking: GitTrackingProviding {
    enum Stage: CaseIterable, Sendable {
        case workingTreeRoot
        case trackedFiles
        case ignoreRules
    }

    struct Failure: Error, LocalizedError {
        var errorDescription: String? { "Git timed out." }
    }

    var location: WorkingTreeLocation
    var tracked: [String: Int] = [:]
    var ignored: Set<String> = []
    var failingAt: Stage?

    init(location: WorkingTreeLocation = .topLevel, tracked: [String: Int] = [:], ignored: Set<String> = [], failingAt: Stage? = nil) {
        self.location = location
        self.tracked = tracked
        self.ignored = ignored
        self.failingAt = failingAt
    }

    func workingTreeLocation(of directory: URL) throws -> WorkingTreeLocation {
        if failingAt == .workingTreeRoot { throw Failure() }
        return location
    }

    func trackedFileCounts(in workingTree: URL, entryNames: [String]) throws -> [String: Int] {
        if failingAt == .trackedFiles { throw Failure() }
        return Dictionary(uniqueKeysWithValues: entryNames.map { ($0, tracked[$0] ?? 0) })
    }

    func ignoredEntryNames(in workingTree: URL, entryNames: [String]) throws -> Set<String> {
        if failingAt == .ignoreRules { throw Failure() }
        return ignored.intersection(entryNames)
    }
}

/// A throwaway project folder under the temporary directory.
struct TemporaryProject {
    let root: URL

    init(directories: [String] = [], files: [String] = []) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("branchspace-classifier-\(UUID().uuidString)", isDirectory: true)
        for directory in directories {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 4_096).write(to: root.appendingPathComponent(directory).appendingPathComponent("content.bin"))
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for file in files {
            try Data("file".utf8).write(to: root.appendingPathComponent(file))
        }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}
