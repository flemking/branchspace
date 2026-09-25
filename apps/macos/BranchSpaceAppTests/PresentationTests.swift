import Foundation
import Testing
import BranchSpaceModels
import SafetyEngine
import ScannerCore
@testable import BranchSpaceApp

private let root = URL(fileURLWithPath: "/tmp/branchspace-presentation", isDirectory: true)

private func project(
    _ name: String,
    branch: String = "main",
    path: String? = nil,
    state: ProjectState = .active,
    total: UInt64 = 1_000,
    reclaimable: UInt64 = 400,
    manager: PackageManager = .npm,
    git: GitWorkingState = .clean,
    isGitWorktree: Bool = true,
    activity: Date = Date(timeIntervalSince1970: 1_700_000_000)
) -> ProjectRecord {
    ProjectRecord(
        id: "\(name)/\(branch)",
        repositoryName: name,
        branchName: branch,
        path: root.appendingPathComponent(path ?? "\(name)-\(branch)", isDirectory: true),
        packageManager: manager,
        lastSourceActivity: activity,
        state: state,
        totalBytes: total,
        reclaimableBytes: reclaimable,
        isGitWorktree: isGitWorktree,
        gitState: git
    )
}

private func repository(_ name: String, worktrees: [ProjectRecord]) -> RepositoryRecord {
    RepositoryRecord(
        id: "repo-\(name)",
        repositoryName: name,
        root: root.appendingPathComponent(name),
        worktrees: worktrees.map { project in
            // Deliberately non-standardized ("x/./y"), as a scan can report them: matching must standardize.
            let messy = URL(fileURLWithPath: project.path.deletingLastPathComponent().path + "/./" + project.path.lastPathComponent)
            return WorktreeRecord(id: "wt-\(project.id)", path: messy, branchName: project.branchName, isMainWorktree: false, gitState: project.gitState)
        }
    )
}

@Suite("Workspace snapshot")
struct WorkspaceSnapshotTests {
    @Test("rows follow repository order, then local projects, each project once")
    func grouping() {
        let apiMain = project("api")
        let apiFeature = project("api", branch: "feature/x", state: .dormant)
        let web = project("web")
        let local = project("scratch", isGitWorktree: false)
        let snapshot = WorkspaceSnapshot.make(
            projects: [local, web, apiFeature, apiMain],
            repositories: [repository("api", worktrees: [apiMain, apiFeature, apiMain]), repository("web", worktrees: [web])],
            usage: [:],
            issues: []
        )

        #expect(snapshot.rows.map(\.id) == [apiMain.id, apiFeature.id, web.id, local.id])
        #expect(snapshot.groups.map(\.name) == ["api", "web", "Local projects"])
        #expect(snapshot.groups.last?.isLocal == true)
        #expect(snapshot.groups.first?.rowIDs == [apiMain.id, apiFeature.id])
        #expect(snapshot.rowsByID[local.id]?.groupID == WorkspaceSnapshot.localGroupID)
    }

    @Test("a repository with no measured worktrees yet gets no group")
    func emptyRepositoryDropped() {
        let web = project("web")
        let snapshot = WorkspaceSnapshot.make(
            projects: [web],
            repositories: [repository("api", worktrees: [project("api")]), repository("web", worktrees: [web])],
            usage: [:],
            issues: []
        )
        #expect(snapshot.groups.map(\.name) == ["web"])
        #expect(snapshot.totals.repositoryCount == 2)
    }

    @Test("totals, state breakdown and dormant callout add up")
    func totals() {
        let dormantA = project("a", state: .dormant, total: 3_000, reclaimable: 2_000)
        let dormantEmpty = project("b", state: .dormant, total: 500, reclaimable: 0)
        let active = project("c", state: .active, total: 1_000, reclaimable: 300)
        let snapshot = WorkspaceSnapshot.make(projects: [dormantA, dormantEmpty, active], repositories: [], usage: [:], issues: [])

        #expect(snapshot.totals.totalBytes == 4_500)
        #expect(snapshot.totals.reclaimableBytes == 2_300)
        #expect(snapshot.totals.keptBytes == 2_200)
        #expect(snapshot.totals.projectCount == 3)
        #expect(snapshot.totals.stateCounts[.dormant] == 2)
        #expect(snapshot.totals.reclaimableByState[.dormant] == 2_000)
        #expect(snapshot.totals.dormantReclaimableCount == 1)
        #expect(snapshot.totals.dormantReclaimableBytes == 2_000)
        #expect(snapshot.totals.otherReclaimableBytes == 300)
        #expect(snapshot.largestReclaimable.map(\.id) == [dormantA.id, active.id])
    }

    @Test("rows carry their badges and restore command, computed once")
    func rowDetails() {
        let dirty = project("a", git: .dirty)
        let busy = project("b", manager: .unknown)
        let snapshot = WorkspaceSnapshot.make(
            projects: [dirty, busy],
            repositories: [],
            usage: [busy.id: .inUse([ProcessUsage(pid: 7, name: "node", workingDirectory: "/tmp")])],
            issues: []
        )
        #expect(snapshot.rowsByID[dirty.id]?.gitBadge?.title == "Uncommitted changes")
        #expect(snapshot.rowsByID[dirty.id]?.wakeCommand == "npm ci --ignore-scripts")
        #expect(snapshot.rowsByID[busy.id]?.usageBadge?.title == "In use")
        #expect(snapshot.rowsByID[busy.id]?.wakeCommand == nil)
        #expect(snapshot.rowsByID[busy.id]?.badges.count == 1)
    }

    @Test("equality ignores the publish version")
    func equalityIgnoresVersion() {
        var first = WorkspaceSnapshot.make(projects: [project("a")], repositories: [], usage: [:], issues: [])
        let second = WorkspaceSnapshot.make(projects: [project("a")], repositories: [], usage: [:], issues: [])
        first.version = 9
        #expect(first == second)
    }
}

@Suite("Worktree list")
struct WorktreeListPresentationTests {
    private let snapshot: WorkspaceSnapshot = {
        let alpha = project("alpha", state: .dormant, reclaimable: 900, activity: Date(timeIntervalSince1970: 100))
        let alphaFeature = project("alpha", branch: "feature/search", state: .active, reclaimable: 100, activity: Date(timeIntervalSince1970: 300))
        let beta = project("beta", state: .recent, reclaimable: 500, activity: Date(timeIntervalSince1970: 200))
        return WorkspaceSnapshot.make(
            projects: [alpha, alphaFeature, beta],
            repositories: [repository("alpha", worktrees: [alpha, alphaFeature]), repository("beta", worktrees: [beta])],
            usage: [:],
            issues: []
        )
    }()

    @Test("search matches repository, branch and path, case-insensitively")
    func search() {
        let byBranch = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(text: "  SEARCH "), sortOrder: [])
        #expect(byBranch.map(\.branchName) == ["feature/search"])
        let byRepository = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(text: "beta"), sortOrder: [])
        #expect(byRepository.map(\.repositoryName) == ["beta"])
        let byPath = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(text: "presentation/alpha-main"), sortOrder: [])
        #expect(byPath.count == 1)
    }

    @Test("filters by state")
    func filter() {
        let dormant = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(filter: .dormant), sortOrder: [])
        #expect(dormant.map(\.state) == [.dormant])
    }

    @Test("sorts by any column")
    func sorting() {
        let byReclaimable = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(), sortOrder: [KeyPathComparator(\.reclaimableBytes, order: .reverse)])
        #expect(byReclaimable.map(\.reclaimableBytes) == [900, 500, 100])
        let byActivity = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(), sortOrder: [KeyPathComparator(\.lastActivity)])
        #expect(byActivity.map(\.repositoryName) == ["alpha", "beta", "alpha"])
        let byStatus = WorktreeListPresentation.rows(in: snapshot, query: WorktreeQuery(), sortOrder: [KeyPathComparator(\.stateRank)])
        #expect(byStatus.map(\.state) == [.dormant, .recent, .active])
    }

    @Test("grouped sections keep repository order and sort within each; ungrouped is one section")
    func sections() {
        let grouped = WorktreeListPresentation.sections(
            in: snapshot,
            query: WorktreeQuery(),
            sortOrder: [KeyPathComparator(\.reclaimableBytes)],
            grouping: .repository
        )
        #expect(grouped.map(\.title) == ["alpha", "beta"])
        #expect(grouped[0].rows.map(\.reclaimableBytes) == [100, 900])
        #expect(grouped[0].reclaimableBytes == 1_000)

        let flat = WorktreeListPresentation.sections(in: snapshot, query: WorktreeQuery(), sortOrder: [], grouping: .none)
        #expect(flat.count == 1 && flat[0].rows.count == 3)

        let none = WorktreeListPresentation.sections(in: snapshot, query: WorktreeQuery(text: "zzz"), sortOrder: [], grouping: .none)
        #expect(none.isEmpty)
    }
}

@Suite("Scan status")
struct ScanStatusTests {
    private func progress(_ phase: ScanProgress.Phase, found: Int = 0, total: Int = 0, measured: Int = 0, projects: Int = 0, issues: Int = 0) -> ScanProgress {
        ScanProgress(phase: phase, discoveredRepositories: found, totalRepositories: total, measuredProjects: measured, totalProjects: projects, issueCount: issues)
    }

    @Test("status sentences are unchanged, phase by phase")
    func goldenStrings() {
        #expect(ScanStatusText.message(for: progress(.discovering), rootName: "GitHub", isBroadRoot: false) == "Looking for Git repositories in GitHub…")
        #expect(ScanStatusText.message(for: progress(.discovering), rootName: "GitHub", isBroadRoot: true) == ScanStatusText.broadRoot)
        #expect(ScanStatusText.message(for: progress(.measuring), rootName: "GitHub", isBroadRoot: false) == "Checking for project folders…")
        #expect(ScanStatusText.message(for: progress(.measuring, found: 71, total: 71), rootName: "GitHub", isBroadRoot: false)
            == "Found 71 repositories. Measuring storage…")
        #expect(ScanStatusText.message(for: progress(.measuring, found: 71, total: 71, measured: 58, projects: 99, issues: 1), rootName: "GitHub", isBroadRoot: false)
            == "Found 71 repositories · Measuring 58 of 99 · 1 skipped…")
        #expect(ScanStatusText.message(for: progress(.measuring, found: 3, total: 3, measured: 1, projects: 4), rootName: "GitHub", isBroadRoot: false)
            == "Found 3 repositories · Measuring 1 of 4…")
        #expect(ScanStatusText.message(for: progress(.completed), rootName: "GitHub", isBroadRoot: false) == nil)
    }

    @Test("live status phases, fractions and short labels")
    func liveStatus() {
        let discovering = LiveScanStatus(progress: progress(.discovering, found: 12), detail: "")
        #expect(discovering.phase == .discovering(found: 12))
        #expect(discovering.fraction == nil)
        #expect(discovering.shortLabel == "Found 12 repositories")
        #expect(LiveScanStatus(progress: progress(.discovering), detail: "").shortLabel == "Finding repositories")

        let measuring = LiveScanStatus(progress: progress(.measuring, found: 5, total: 5, measured: 25, projects: 100), detail: "")
        #expect(measuring.phase == .measuring(done: 25, total: 100))
        #expect(measuring.fraction == 0.25)
        #expect(measuring.shortLabel == "Measuring 25 of 100")

        let finishing = LiveScanStatus(progress: progress(.measuring, found: 5, total: 5, measured: 100, projects: 100), detail: "")
        #expect(finishing.phase == .finishing)
        #expect(finishing.fraction == 1)
    }
}

@Suite("Refresh throttle")
struct UIRefreshThrottleTests {
    @Test("publishes at once when idle or first, then at most once per interval while scanning")
    func cadence() {
        var throttle = UIRefreshThrottle(interval: .milliseconds(500))
        let start = ContinuousClock.now
        #expect(throttle.decide(now: start, isScanning: true) == .publishNow)
        throttle.didPublish(at: start)

        #expect(throttle.decide(now: start.advanced(by: .milliseconds(100)), isScanning: true) == .scheduleTrailing(after: .milliseconds(400)))
        #expect(throttle.decide(now: start.advanced(by: .milliseconds(100)), isScanning: false) == .publishNow)
        #expect(throttle.decide(now: start.advanced(by: .milliseconds(600)), isScanning: true) == .publishNow)
    }
}

@Suite("Cleanup trust summary")
struct CleanupTrustSummaryTests {
    private func item(_ project: ProjectRecord, candidates: [String], protected: [String] = [], createdAt: Date = Date()) -> CleanupReviewItem {
        CleanupReviewItem(
            project: project,
            plan: CleanupPlan(
                projectID: project.id,
                mode: .trash,
                candidates: candidates.map { CleanupCandidate(path: project.path.appendingPathComponent($0), reason: "Rebuildable \($0)", estimatedBytes: 100) },
                protectedReasons: protected.map { ProtectedPathReason(path: project.path.appendingPathComponent($0), reason: "Tracked by Git") },
                fingerprint: UUID().uuidString,
                createdAt: createdAt
            )
        )
    }

    @Test("answers what changes, grouped by project with relative names")
    func whatChanges() {
        let api = project("api", manager: .pnpm)
        let summary = CleanupTrustSummary(review: CleanupReview(items: [item(api, candidates: ["node_modules", "apps/web/.next"])]), usage: [:])
        #expect(summary.bytes == 200)
        #expect(summary.candidateCount == 2)
        #expect(summary.whatChanges.map(\.title) == ["api · main"])
        #expect(summary.whatChanges[0].items.map(\.name) == ["node_modules", "apps/web/.next"])
        #expect(!summary.isEmpty)
    }

    @Test("why it's safe reflects Git state and running processes")
    func whySafe() {
        let clean = project("clean")
        let dirty = project("dirty", git: .dirty)
        let summary = CleanupTrustSummary(
            review: CleanupReview(items: [item(clean, candidates: ["dist"]), item(dirty, candidates: ["dist"])]),
            usage: [dirty.id: .inUse([ProcessUsage(pid: 3, name: "vite", workingDirectory: "/tmp")])]
        )
        let texts = summary.whySafe.map(\.text)
        #expect(texts.contains("Uncommitted changes in dirty · main stay untouched"))
        #expect(texts.contains { $0.hasPrefix("In use by vite (pid 3)") })
        #expect(summary.whySafe.first?.kind == .good)
    }

    @Test("lists protected paths, restore steps with one command per package manager, and the expiry")
    func untouchedAndRestore() {
        let created = Date(timeIntervalSince1970: 1_000)
        let a = project("a", manager: .npm)
        let b = project("b", manager: .npm)
        let c = project("c", manager: .unknown)
        let summary = CleanupTrustSummary(
            review: CleanupReview(items: [
                item(a, candidates: ["node_modules"], protected: ["src"], createdAt: created),
                item(b, candidates: ["node_modules"], createdAt: created.addingTimeInterval(60)),
                item(c, candidates: ["dist"])
            ]),
            usage: [:]
        )
        #expect(summary.untouched == CleanupTrustSummary.alwaysUntouched)
        #expect(summary.protectedPaths.map(\.name) == ["src"])
        #expect(summary.restore.compactMap(\.command) == ["npm ci --ignore-scripts"])
        #expect(summary.restore.first?.title == "Put Back")
        #expect(summary.expiresAt == created.addingTimeInterval(CleanupPlan.maximumAge))
    }
}

@Suite("Activity presentation")
struct ReceiptPresentationTests {
    private func receipt(_ id: String, at date: Date, status: CleanupStatus, bytes: UInt64 = 100) -> CleanupReceipt {
        CleanupReceipt(id: id, projectID: "p-\(id)", mode: .trash, createdAt: date, paths: ["/tmp/\(id)/node_modules"], estimatedBytes: bytes,
                       status: status, wakeCommand: nil, repositoryName: "repo-\(id)", branchName: "main")
    }

    @Test("groups by day newest first, filters and searches")
    func sections() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let receipts = [
            receipt("a", at: now.addingTimeInterval(-60), status: .completed),
            receipt("b", at: now.addingTimeInterval(-120), status: .partial),
            receipt("c", at: now.addingTimeInterval(-86_400), status: .reverted, bytes: 900)
        ]
        let all = ReceiptPresentation.sections(receipts, filter: .all, query: "", projects: [:], calendar: calendar, now: now)
        #expect(all.map(\.title) == ["Today", "Yesterday"])
        #expect(all[0].receipts.map(\.id) == ["a", "b"])

        let attention = ReceiptPresentation.sections(receipts, filter: .attention, query: "", projects: [:], calendar: calendar, now: now)
        #expect(attention.flatMap(\.receipts).map(\.id) == ["b"])

        let search = ReceiptPresentation.sections(receipts, filter: .all, query: "REPO-C", projects: [:], calendar: calendar, now: now)
        #expect(search.flatMap(\.receipts).map(\.id) == ["c"])

        #expect(ReceiptPresentation.recoveredBytes(receipts) == 200)
        #expect(ReceiptPresentation.attentionCount(receipts) == 1)
        #expect(receipts[0].title(project: nil) == "repo-a · main")
    }
}
