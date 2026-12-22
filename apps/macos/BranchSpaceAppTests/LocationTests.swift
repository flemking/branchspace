import Foundation
import Testing
import BranchSpaceModels
import ScannerCore
@testable import BranchSpaceApp

@Suite("Locations")
struct LocationSetTests {
    private let base = URL(fileURLWithPath: "/tmp/branchspace-locations", isDirectory: true)
    private func folder(_ path: String) -> URL { base.appendingPathComponent(path, isDirectory: true) }

    @Test("a new, unrelated folder is added after the primary")
    func addsUnrelated() {
        var set = LocationSet([folder("GitHub")])
        let added = set.add(folder("Work"))
        #expect(added == .added(LocationSet.canonical(folder("Work"))))
        #expect(set.locations.map(\.lastPathComponent) == ["GitHub", "Work"])
        #expect(set.primary?.lastPathComponent == "GitHub")
        #expect(set.additional.map(\.lastPathComponent) == ["Work"])
    }

    @Test("a folder inside a location, or the location itself, is already included")
    func coveredFolder() {
        var set = LocationSet([folder("GitHub")])
        let inside = set.add(folder("GitHub/app"))
        #expect(inside == .alreadyIncluded(LocationSet.canonical(folder("GitHub/app")), by: LocationSet.canonical(folder("GitHub"))))
        let same = set.add(folder("GitHub"))
        #expect(same == .alreadyIncluded(LocationSet.canonical(folder("GitHub")), by: LocationSet.canonical(folder("GitHub"))))
        #expect(set.locations.count == 1)
    }

    @Test("a folder containing locations replaces them, keeping the primary's place")
    func containingFolderReplaces() {
        var set = LocationSet([folder("code/a"), folder("other"), folder("code/b")])
        let outcome = set.add(folder("code"))
        #expect(outcome == .replaced([LocationSet.canonical(folder("code/a")), LocationSet.canonical(folder("code/b"))], by: LocationSet.canonical(folder("code"))))
        #expect(set.locations.map(\.lastPathComponent) == ["code", "other"])
    }

    @Test("sibling folders sharing a name prefix don't cover each other")
    func prefixIsNotContainment() {
        var set = LocationSet([folder("app")])
        let sibling = set.add(folder("app-old"))
        #expect(sibling == .added(LocationSet.canonical(folder("app-old"))))
    }

    @Test("removing promotes the next location; the last one stays")
    func removal() {
        var set = LocationSet([folder("a"), folder("b")])
        let removedFirst = set.remove(folder("a"))
        #expect(removedFirst)
        #expect(set.primary?.lastPathComponent == "b")
        let removedLast = set.remove(folder("b"))
        #expect(!removedLast)
        #expect(set.locations.count == 1)
    }
}

@Suite("Checking the whole Mac")
struct WholeMacTests {
    private let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    @Test("the home folder reads as Your Mac, and agents' hidden worktree folders are still scanned")
    func wholeMac() {
        #expect(AgentWorktrees.displayName(for: home, home: home) == "Your Mac")
        #expect(AgentWorktrees.displayName(for: home.appendingPathComponent("Developer"), home: home) == "Developer")
        let hidden = AgentWorktrees.known.map(\.path).filter { $0.hasPrefix(".") }
        #expect(Set(hidden) == Set(ScanSkipList.agentWorktreeFolders), "a new agent folder must be added to both lists")
    }
}

@MainActor
@Suite("Scanning several locations", .serialized)
struct MultiLocationScanTests {
    @Test("additional folders persist and resolve, dropping ones that no longer exist")
    func persistence() throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let kept = try folder.child("kept")
        let gone = try folder.child("gone")
        let store = ProjectRootStore(defaults: defaults.defaults)
        store.saveAdditional([kept, gone])
        try FileManager.default.removeItem(at: gone)

        #expect(store.resolveAdditional().map(\.lastPathComponent) == ["kept"])
    }

    @Test("adding a folder rescans every location and merges their projects under the primary")
    func addAndMerge() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let rootA = try folder.child("A")
        let rootB = try folder.child("B")
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: rootA, projects: ["a1"])))
        script.enqueue(.finish(Fixtures.result(for: rootA, projects: ["a1"])))
        script.enqueue(.finish(Fixtures.result(for: rootB, projects: ["b1", "b2"])))
        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: script.work)
        let log = EventLog()
        controller.onEvent = { log.events.append($0) }

        controller.selectRoot(rootA)
        #expect(await eventually { !controller.isScanning && controller.projects.count == 1 })

        controller.addLocations([rootB])
        #expect(await eventually { !controller.isScanning && controller.projects.count == 3 })
        #expect(controller.locations.map(\.lastPathComponent) == ["A", "B"])
        #expect(controller.root == rootA)
        #expect(Set(controller.projects.map(\.repositoryName)) == ["a1", "b1", "b2"])
        #expect(ProjectRootStore(defaults: defaults.defaults).resolveAdditional().map(\.lastPathComponent) == ["B"])
    }

    @Test("adding a folder that's already scanned reports it and doesn't rescan")
    func alreadyIncluded() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("A")
        let inner = try folder.child("A/inner")
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: root, projects: ["a1"])))
        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: script.work)
        let log = EventLog()
        controller.onEvent = { log.events.append($0) }

        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning })
        controller.addLocations([inner])

        #expect(log.events.contains { if case .locationAlreadyIncluded = $0 { true } else { false } })
        #expect(!controller.isScanning)
        #expect(script.returned == 1)
    }

    @Test("progress carries on across locations instead of restarting")
    func progressCarriesOver() async throws {
        let first = URL(fileURLWithPath: "/tmp/one", isDirectory: true)
        let second = URL(fileURLWithPath: "/tmp/two", isDirectory: true)
        let reports = ProgressLog()
        let work: ScanController.ScanWork = { root, _, progress in
            progress(ScanProgress(phase: .measuring, discoveredRepositories: 2, totalRepositories: 2, measuredProjects: 2, totalProjects: 2))
            progress(ScanProgress(phase: .completed, discoveredRepositories: 2, totalRepositories: 2, measuredProjects: 2, totalProjects: 2))
            return ScanController.ScanOutput(result: Fixtures.result(for: root, projects: ["p-\(root.lastPathComponent)"]), recommendations: [])
        }

        let output = try await ScanController.scanAll([first, second], work: work, isCancelled: { false }) { reports.append($0) }

        #expect(reports.values.map(\.measuredProjects) == [2, 2, 3, 3])
        #expect(reports.values.map(\.totalProjects) == [2, 2, 3, 3])
        #expect(reports.values[1].phase == .measuring, "the first location finishing isn't the end of the scan")
        #expect(reports.values.last?.phase == .completed)
        #expect(output.result.root == first)
        #expect(output.result.projects.count == 2)
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var reports: [ScanProgress] = []
    var values: [ScanProgress] { lock.withLock { reports } }
    func append(_ report: ScanProgress) { lock.withLock { reports.append(report) } }
}
