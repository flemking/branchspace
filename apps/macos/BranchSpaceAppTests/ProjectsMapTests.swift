import Foundation
import Testing
@testable import BranchSpaceApp
import BranchSpaceModels
import DeveloperData

@Suite("Projects map")
struct ProjectsMapTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func project(_ name: String, _ state: ProjectState, reclaimable: UInt64, items: [GeneratedItem] = []) -> ProjectRecord {
        ProjectRecord(
            id: name, repositoryName: name, branchName: "main",
            path: URL(fileURLWithPath: "/tmp/fixture/\(name)", isDirectory: true),
            packageManager: .npm, lastSourceActivity: now, state: state,
            totalBytes: reclaimable * 2, reclaimableBytes: reclaimable, generatedItems: items
        )
    }

    private func snapshot(_ projects: [ProjectRecord]) -> WorkspaceSnapshot {
        WorkspaceSnapshot.make(projects: projects, repositories: [], usage: [:], issues: [])
    }

    @Test("idle and working-on totals follow the scanner's states; other states count in neither")
    func summary() {
        let summary = ProjectsMapPresentation.summary(snapshot([
            project("idle-a", .dormant, reclaimable: 3_000),
            project("idle-b", .dormant, reclaimable: 0),
            project("active", .active, reclaimable: 500),
            project("recent", .recent, reclaimable: 200),
            project("in-use", .locked, reclaimable: 9_000)
        ]).totals)
        #expect(summary == .init(idleCount: 2, idleBytes: 3_000, workingCount: 2, workingBytes: 700))
    }

    @Test("only idle projects with something to clean start selected, and picks never reach hidden rows")
    func selection() {
        let rows = snapshot([
            project("idle", .dormant, reclaimable: 3_000),
            project("idle-empty", .dormant, reclaimable: 0),
            project("in-use", .locked, reclaimable: 9_000),
            project("active", .active, reclaimable: 500)
        ]).largestReclaimable
        #expect(ProjectsMapPresentation.effectiveSelection(picked: nil, shown: rows) == ["idle"])
        #expect(ProjectsMapPresentation.effectiveSelection(picked: ["active", "gone"], shown: rows) == ["active"])
        #expect(ProjectsMapPresentation.effectiveSelection(picked: [], shown: rows).isEmpty)
    }

    @Test("days are clamped, undated projects sit at the far right")
    func days() {
        #expect(ProjectsMapPresentation.daysSince(now.addingTimeInterval(-3 * 86_400), now: now) == 3)
        #expect(ProjectsMapPresentation.daysSince(now.addingTimeInterval(60), now: now) == 0)
        #expect(ProjectsMapPresentation.daysSince(.distantPast, now: now) == ProjectsMapPresentation.maxDays)
    }

    @Test("what goes lists eligible folders largest first, and the note warns about recent work")
    func words() {
        let items = [
            GeneratedItem(relativePath: ".next", kind: .buildOutput, bytes: 100, isDirectory: true, exclusion: nil),
            GeneratedItem(relativePath: "node_modules", kind: .dependencies, bytes: 900, isDirectory: true, exclusion: nil),
            GeneratedItem(relativePath: "dist", kind: .buildOutput, bytes: 5_000, isDirectory: true,
                          exclusion: GeneratedItemExclusion(code: .trackedByGit, message: "tracked"))
        ]
        #expect(ProjectsMapPresentation.whatGoes(project("a", .dormant, reclaimable: 1_000, items: items)) == "node_modules, .next")
        #expect(ProjectsMapPresentation.whatGoes(nil) == "Build output and dependencies")

        let rows = snapshot([project("idle", .dormant, reclaimable: 10), project("active", .active, reclaimable: 10)]).rows
        #expect(ProjectsMapPresentation.note(for: rows.filter { $0.state == .dormant }).hasPrefix("Build output"))
        #expect(ProjectsMapPresentation.note(for: rows).hasPrefix("1 changed in the last 30 days"))
    }

    @Test("Worktrees is no longer a sidebar item (it is Projects' List mode)")
    func sidebar() {
        #expect(!NavigationItem.groups.flatMap(\.items).contains(.worktrees))
    }

    @Test("unscanned folders are sized from the disk walk, nested ones once, unreached ones counted apart")
    func unscannedSize() throws {
        let gb: UInt64 = 1_000_000_000
        let map = DiskMap(roots: [DiskMapNode(path: "/u", name: "u", bytes: 100 * gb, children: [
            DiskMapNode(path: "/u/a", name: "a", bytes: 30 * gb, children: [DiskMapNode(path: "/u/a/b", name: "b", bytes: 10 * gb)]),
            DiskMapNode(path: "/u/c", name: "c", bytes: 5 * gb)
        ])], generated: [], unreadableCount: 0, fileCount: 0, scannedAt: Date(), duration: 0)
        let folders = ["/u/a", "/u/a/b", "/u/c", "/elsewhere"].map { URL(fileURLWithPath: $0) }
        let size = try #require(ProjectsMapPresentation.unscannedSize(folders, map: map))
        #expect(size.bytes == 35 * gb)
        #expect(size.measured == 2)
        #expect(size.unmeasured == 1)
        #expect(ProjectsMapPresentation.unscannedSize(folders, map: nil) == nil)
    }
}
