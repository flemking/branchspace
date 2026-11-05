import CoreGraphics
import Foundation
import Testing
import BranchSpaceModels
import DeveloperData
@testable import BranchSpaceApp

private let gigabyte: UInt64 = 1_000_000_000

private func measurement(_ id: String, freeable: UInt64) throws -> DevDataMeasurement {
    let target = try #require(DevDataCatalog.target(id: id))
    return DevDataMeasurement(target: target, locations: [], onDiskBytes: freeable, freeableBytes: freeable, isPartial: false, measuredAt: Date())
}

private func project(_ name: String, state: ProjectState, reclaimable: UInt64) -> ProjectRecord {
    ProjectRecord(
        id: name, repositoryName: name, branchName: "main", path: URL(fileURLWithPath: "/tmp/\(name)"), packageManager: .npm,
        lastSourceActivity: Date(), state: state, totalBytes: reclaimable * 2, reclaimableBytes: reclaimable
    )
}

private func node(
    _ path: String, kind: LensKind = .folder, bytes: UInt64 = 1, isDirectory: Bool = true,
    insideRepository: Bool = false, containsRepository: Bool = false, children: [LensNode] = []
) -> LensNode {
    LensNode(
        url: URL(fileURLWithPath: path), name: URL(fileURLWithPath: path).lastPathComponent, bytes: bytes,
        isDirectory: isDirectory, kind: kind, children: children, isTruncated: false, groupedCount: 0,
        isInsideRepository: insideRepository, containsRepository: containsRepository
    )
}

// MARK: - Bubbles

@Suite("Space Lens bubbles")
struct BubbleLayoutTests {
    @Test("bubbles never overlap and stay inside the area")
    func packsWithoutOverlap() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<30 {
            let count = Int.random(in: 1...36, using: &generator)
            let values = (0..<count).map { _ in pow(Double.random(in: 0.01...1, using: &generator), 3) * 1000 + 1 }.sorted(by: >)
            let size = CGSize(width: 820, height: 520)
            let bubbles = BubbleLayout.pack(values, in: size)
            #expect(bubbles.count == values.count)
            for (index, bubble) in bubbles.enumerated() {
                #expect(bubble.center.x - bubble.radius >= -0.5)
                #expect(bubble.center.y - bubble.radius >= -0.5)
                #expect(bubble.center.x + bubble.radius <= size.width + 0.5)
                #expect(bubble.center.y + bubble.radius <= size.height + 0.5)
                for other in bubbles[..<index] {
                    let distance = hypot(Double(bubble.center.x - other.center.x), Double(bubble.center.y - other.center.y))
                    #expect(distance >= Double(bubble.radius + other.radius) - 0.5)
                }
            }
        }
    }

    @Test("bigger values get bigger bubbles, by area")
    func areaFollowsValue() {
        let bubbles = BubbleLayout.pack([400, 100], in: CGSize(width: 600, height: 400))
        #expect(abs(Double(bubbles[0].radius / bubbles[1].radius) - 2) < 0.01)
    }

    @Test("nothing to draw gives nothing")
    func emptyInput() {
        #expect(BubbleLayout.pack([], in: CGSize(width: 100, height: 100)).isEmpty)
        #expect(BubbleLayout.pack([1], in: .zero).isEmpty)
        let zero = BubbleLayout.pack([0, 0], in: CGSize(width: 100, height: 100))
        #expect(zero.allSatisfy { $0.radius == 0 })
    }
}

// MARK: - Safety

@Suite("Space Lens: what may move to the Trash")
struct SpaceLensSafetyTests {
    let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    @Test("files and folders you'd delete in Finder can go")
    func ordinaryItemsAreAllowed() {
        #expect(SpaceLensSafety.verdict(for: node("/Users/tester/Downloads/big.dmg", kind: .file, isDirectory: false), home: home) == .allowed)
        #expect(SpaceLensSafety.verdict(for: node("/Users/tester/Movies/old-renders"), home: home) == .allowed)
    }

    @Test("build folders inside a project can go, its source can't")
    func onlyBuildFoldersInsideRepositories() {
        let modules = node("/Users/tester/Developer/app/node_modules", kind: .rebuildable, insideRepository: true)
        let source = node("/Users/tester/Developer/app/src", insideRepository: true)
        #expect(SpaceLensSafety.verdict(for: modules, home: home) == .allowed)
        #expect(SpaceLensSafety.verdict(for: source, home: home).isAllowed == false)
    }

    @Test("repositories, Git history, standard folders and app data never move")
    func protectedItems() {
        let blocked: [LensNode] = [
            node("/Users/tester/Developer/app", kind: .repository, containsRepository: true),
            node("/Users/tester/Developer", containsRepository: true),
            node("/Users/tester/Projects/team", containsRepository: true),
            node("/Users/tester/Developer/app/.git", insideRepository: true),
            node("/Users/tester/Documents"),
            node("/Users/tester/Library"),
            node("/Users/tester/Library/Application Support/Slack"),
            node("/Users/tester/Pictures/Photos Library.photoslibrary"),
            node("/Applications/Xcode.app", kind: .app),
            node("/Users/tester/Downloads", kind: .grouped)
        ]
        for item in blocked {
            #expect(SpaceLensSafety.verdict(for: item, home: home).isAllowed == false, "\(item.url.path) should be locked")
        }
    }

    @Test("caches and Xcode build data inside ~/Library can go")
    func libraryAllowList() {
        #expect(SpaceLensSafety.verdict(for: node("/Users/tester/Library/Caches/com.spotify.client"), home: home) == .allowed)
        #expect(SpaceLensSafety.verdict(for: node("/Users/tester/Library/Developer/Xcode/DerivedData/App-abc"), home: home) == .allowed)
        #expect(SpaceLensSafety.verdict(for: node("/Users/tester/Library/Caches"), home: home).isAllowed == false)
    }
}

// MARK: - Tree

@Suite("Space Lens tree")
struct LensNodeTests {
    @Test("replacing or removing a child adjusts the folder's size")
    func replacingAdjustsSize() {
        let a = node("/r/a", bytes: 70)
        let b = node("/r/b", bytes: 30)
        let root = node("/r", bytes: 100, children: [a, b])
        let removed = root.replacingChild(a.id, with: nil)
        #expect(removed.bytes == 30)
        #expect(removed.children.map(\.id) == [b.id])
        let grown = root.replacingChild(b.id, with: node("/r/b", bytes: 130))
        #expect(grown.bytes == 200)
        #expect(grown.children.first?.id == "/r/b")
    }

    @Test("the scanner sizes a folder, spots repositories and build folders, and folds small items")
    func scansAFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lens-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = root.appendingPathComponent("app", isDirectory: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("node_modules/dep"), withIntermediateDirectories: true)
        try Data(count: 200_000).write(to: repo.appendingPathComponent("node_modules/dep/index.js"))
        try Data(count: 10_000).write(to: repo.appendingPathComponent("main.swift"))
        for index in 0..<8 { try Data(count: 1_000).write(to: root.appendingPathComponent("note-\(index).txt")) }

        let scanner = SpaceLensScanner(keptDepth: 4, maxChildren: 5, homeDirectory: URL(fileURLWithPath: "/nonexistent-home"))
        let tree = try scanner.scan(root, progress: LensProgress())
        #expect(tree.bytes > 200_000)
        #expect(tree.containsRepository)
        let app = try #require(tree.children.first { $0.name == "app" })
        #expect(app.kind == .repository)
        let modules = try #require(app.children.first { $0.name == "node_modules" })
        #expect(modules.kind == .rebuildable)
        #expect(modules.isInsideRepository)
        #expect(tree.children.count == 5)
        #expect(tree.children.contains { $0.kind == .grouped })
    }

    @Test("folders deeper than the kept depth are totals, opened by scanning again")
    func truncatesDeepFolders() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lens-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let deep = root.appendingPathComponent("a/b/c", isDirectory: true)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try Data(count: 50_000).write(to: deep.appendingPathComponent("file.bin"))

        let tree = try SpaceLensScanner(keptDepth: 1, homeDirectory: URL(fileURLWithPath: "/nonexistent-home")).scan(root, progress: LensProgress())
        let a = try #require(tree.children.first)
        #expect(a.isTruncated)
        #expect(a.children.isEmpty)
        #expect(a.bytes == tree.bytes)
    }
}

// MARK: - Smart Scan

@Suite("Smart Scan tiles")
struct SmartScanPlanTests {
    @Test("everything found lands on the right tile, largest parts first")
    func groupsSuggestions() throws {
        let suggestions = ReliefPlanner.plan(ReliefInputs(
            measurements: [try measurement("uv", freeable: 2 * gigabyte), try measurement("xcode-deriveddata", freeable: 9 * gigabyte)],
            projects: [project("old", state: .dormant, reclaimable: 3 * gigabyte), project("now", state: .active, reclaimable: 5 * gigabyte)],
            trashedBytes: gigabyte
        ))
        let groups = SmartScanPlan.groups(from: suggestions)
        #expect(groups.map(\.kind) == [.projects, .caches, .trash])
        let caches = try #require(groups.first { $0.kind == .caches })
        #expect(caches.bytes == 11 * gigabyte)
        #expect(caches.parts.first == "Xcode DerivedData")
        let projects = try #require(groups.first { $0.kind == .projects })
        #expect(projects.projectIDs == ["old"], "active projects are never in a one-click clean")
    }

    @Test("Xcode DerivedData is cleaned, not just pointed at")
    func derivedDataIsActionable() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(measurements: [try measurement("xcode-deriveddata", freeable: 12 * gigabyte)]))
        let item = try #require(plan.first { $0.id == "trash-xcode-deriveddata" })
        #expect(item.runsInBatch)
        #expect(item.isPermanent == false)
        #expect(plan.contains { $0.id == "look-xcode-deriveddata" } == false)
    }

    @Test("archives and models stay a choice, never in a one-click clean")
    func keepsTheUsersStuff() throws {
        let plan = ReliefPlanner.plan(ReliefInputs(measurements: [
            try measurement("xcode-archives", freeable: 4 * gigabyte), try measurement("ollama", freeable: 20 * gigabyte)
        ]))
        #expect(SmartScanPlan.groups(from: plan).isEmpty)
    }

    @Test("emptying the Trash is opt-in")
    func trashIsOptIn() {
        #expect(SmartScanPlan.isCheckedByDefault(.trash) == false)
        #expect(SmartScanPlan.isCheckedByDefault(.projects))
        #expect(SmartScanPlan.isCheckedByDefault(.caches))
    }

    @Test("a reminder waits for 5 GB and at least three days since the last one")
    func reminderRule() {
        let now = Date()
        #expect(JunkReminder.isDue(bytes: 6 * gigabyte, lastShown: nil, now: now))
        #expect(JunkReminder.isDue(bytes: 4 * gigabyte, lastShown: nil, now: now) == false)
        #expect(JunkReminder.isDue(bytes: 9 * gigabyte, lastShown: now.addingTimeInterval(-86_400), now: now) == false)
        #expect(JunkReminder.isDue(bytes: 9 * gigabyte, lastShown: now.addingTimeInterval(-4 * 86_400), now: now))
    }
}

// MARK: - Finding projects

@Suite("Finding project folders on first run")
struct ProjectFolderFinderTests {
    @Test("the folder with the most projects comes first; empty ones are left out")
    func ranksByProjects() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let manager = FileManager.default
        for name in ["one", "two", "three"] {
            try manager.createDirectory(at: home.appendingPathComponent("Developer/\(name)/.git"), withIntermediateDirectories: true)
        }
        try manager.createDirectory(at: home.appendingPathComponent("Projects/site"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: home.appendingPathComponent("Projects/site/package.json"))
        try manager.createDirectory(at: home.appendingPathComponent("src/empty"), withIntermediateDirectories: true)

        let found = ProjectFolderFinder.find(home: home).map(\.lastPathComponent)
        #expect(found.first == "Developer")
        #expect(found.contains("Projects"))
        #expect(found.contains("src") == false)
    }
}
