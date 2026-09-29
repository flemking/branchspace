import Foundation
import Testing
@testable import SafetyEngine
@testable import BranchSpaceModels

@Suite("Language rules")
struct LanguageRulesTests {
    private func classify(directories: [String], files: [String], ignored: Set<String> = [], tracked: [String: Int] = [:]) throws -> [String: GeneratedItem] {
        let project = try TemporaryProject(directories: directories, files: files)
        defer { project.remove() }
        let items = try GeneratedDataClassifier(
            projectRoot: project.root,
            gitProvider: StubGitTracking(tracked: tracked, ignored: ignored)
        ).classifyProject()
        return Dictionary(uniqueKeysWithValues: items.map { ($0.relativePath, $0) })
    }

    @Test("a Rust target folder needs Cargo.toml beside it and a .gitignore entry")
    func rustTarget() throws {
        let ignored = try classify(directories: ["target", "src"], files: ["Cargo.toml"], ignored: ["target"])
        #expect(ignored["target"]?.isEligible == true)
        #expect(ignored["target"]?.kind == .buildOutput)

        let notIgnored = try classify(directories: ["target"], files: ["Cargo.toml"])
        #expect(notIgnored["target"]?.exclusion?.code == .notIgnoredByGit)

        let tracked = try classify(directories: ["target"], files: ["Cargo.toml"], ignored: ["target"], tracked: ["target": 3])
        #expect(tracked["target"]?.exclusion?.code == .trackedByGit)
    }

    @Test("without the project file the name means nothing")
    func markerRequired() throws {
        let items = try classify(
            directories: ["target", ".venv", "vendor", "Pods", ".build", "_build"],
            files: ["README.md"],
            ignored: ["target", ".venv", "vendor", "Pods"]
        )
        #expect(items.isEmpty)
    }

    @Test("each ecosystem's project file unlocks its folder")
    func markersUnlockFolders() throws {
        let items = try classify(
            directories: [".venv", "vendor", "Pods", ".build", "_build"],
            files: ["uv.lock", "composer.json", "Podfile", "Package.swift", "mix.exs"],
            ignored: [".venv", "vendor", "Pods"]
        )
        #expect(Set(items.keys) == [".venv", "vendor", "Pods", ".build", "_build"])
        #expect(items.values.allSatisfy { $0.isEligible })
    }

    @Test("Python caches and Gradle need no project file")
    func cachesNeedNoMarker() throws {
        let items = try classify(
            directories: ["__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox", ".gradle"],
            files: ["README.md"]
        )
        #expect(items.count == 6)
        #expect(items.values.allSatisfy { $0.isEligible })
        #expect(items.values.allSatisfy { $0.kind == .cache })
    }

    @Test("Tier A ecosystem folders don't need to be ignored, only untracked")
    func tierAStillNeedsUntracked() throws {
        let items = try classify(directories: [".build", "__pycache__"], files: ["Package.swift"], tracked: [".build": 2])
        #expect(items[".build"]?.exclusion?.code == .trackedByGit)
        #expect(items["__pycache__"]?.isEligible == true)
    }

    @Test("a folder the user names is honoured even when the marker is missing")
    func customNameStillWorks() throws {
        let project = try TemporaryProject(directories: ["target"], files: ["README.md"])
        defer { project.remove() }
        let items = try GeneratedDataClassifier(
            projectRoot: project.root,
            customGeneratedNames: ["target"],
            gitProvider: StubGitTracking(ignored: ["target"])
        ).classifyProject()
        #expect(items.first?.relativePath == "target")
        #expect(items.first?.isEligible == true)
    }

    @Test("re-checking one entry reads its siblings from disk")
    func revalidateUsesSiblings() throws {
        let project = try TemporaryProject(directories: ["target"], files: ["Cargo.toml"])
        defer { project.remove() }
        let classifier = GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(ignored: ["target"]))
        #expect(classifier.revalidate(entry: project.root.appendingPathComponent("target")) == nil)

        try FileManager.default.removeItem(at: project.root.appendingPathComponent("Cargo.toml"))
        let exclusion = classifier.revalidate(entry: project.root.appendingPathComponent("target"))
        #expect(exclusion != nil)
    }
}

@Suite("Repositories inside build folders")
struct BuildProducedRepositoryTests {
    private func project(_ folders: [String]) throws -> TemporaryProject {
        let project = try TemporaryProject(directories: [], files: ["Cargo.toml", "Package.swift"])
        for folder in folders {
            try FileManager.default.createDirectory(at: project.root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        return project
    }

    private func item(_ project: TemporaryProject, _ name: String) throws -> GeneratedItem? {
        try GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(ignored: ["target", ".build"]))
            .classifyProject().first { $0.relativePath == name }
    }

    @Test("a dependency cloned by a Cargo build script doesn't keep target from being cleaned")
    func cargoOutDir() throws {
        let project = try project(["target/debug/build/tauri-59f1/out/swift-rs/checkouts/swift-rs/.git", "target/debug/deps"])
        defer { project.remove() }
        #expect(try item(project, "target")?.isEligible == true)
    }

    @Test("any other repository inside target still does")
    func cargoOtherRepository() throws {
        let project = try project(["target/debug/build/tauri-59f1/out/dep/.git", "target/notes/my-work/.git"])
        defer { project.remove() }
        #expect(try item(project, "target")?.exclusion?.code == .nestedRepository)
        let sibling = try self.project(["target/debug/mystery/.git"])
        defer { sibling.remove() }
        #expect(try item(sibling, "target")?.exclusion?.code == .nestedRepository, "build/<x>/out is the only place")
        let almost = try self.project(["target/debug/build/only-two/.git"])
        defer { almost.remove() }
        #expect(try item(almost, "target")?.exclusion?.code == .nestedRepository)
    }

    @Test("SwiftPM's checkouts don't keep .build from being cleaned, other repositories do")
    func swiftCheckouts() throws {
        let clean = try project([".build/checkouts/swift-log/.git", ".build/debug"])
        defer { clean.remove() }
        #expect(try item(clean, ".build")?.isEligible == true)
        let other = try self.project([".build/checkouts/swift-log/.git", ".build/scratch/.git"])
        defer { other.remove() }
        #expect(try item(other, ".build")?.exclusion?.code == .nestedRepository)
        let deep = try self.project([".build/checkouts/swift-log/Sources/.git"])
        defer { deep.remove() }
        #expect(try item(deep, ".build")?.exclusion?.code == .nestedRepository)
    }

    @Test("other folders keep the plain rule: any repository inside means hands off")
    func otherRulesUnchanged() throws {
        let project = try TemporaryProject(directories: ["tmp/checkouts/x/.git"], files: [])
        defer { project.remove() }
        let items = try GeneratedDataClassifier(projectRoot: project.root, gitProvider: StubGitTracking(ignored: ["tmp"])).classifyProject()
        #expect(items.first { $0.relativePath == "tmp" }?.exclusion?.code == .nestedRepository)
    }

    @Test("the path rules")
    func pathRules() {
        #expect(GeneratedDataClassifier.isBuildProducedRepository(["debug", "build", "a-1", "out", "x", ".git"], ruleName: "target"))
        #expect(GeneratedDataClassifier.isBuildProducedRepository(["aarch64-apple-ios", "debug", "build", "a-1", "out", ".git"], ruleName: "target"))
        #expect(!GeneratedDataClassifier.isBuildProducedRepository(["debug", "build", "a-1", ".git"], ruleName: "target"))
        #expect(!GeneratedDataClassifier.isBuildProducedRepository([".git"], ruleName: "target"))
        #expect(GeneratedDataClassifier.isBuildProducedRepository(["checkouts", "pkg", ".git"], ruleName: ".build"))
        #expect(!GeneratedDataClassifier.isBuildProducedRepository(["checkouts", "pkg", "sub", ".git"], ruleName: ".build"))
        #expect(!GeneratedDataClassifier.isBuildProducedRepository(["checkouts", "pkg", ".git"], ruleName: "node_modules"))
    }
}
