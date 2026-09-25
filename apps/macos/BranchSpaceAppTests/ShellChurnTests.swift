import Foundation
import Observation
import Testing
import BranchSpaceModels
import ScannerCore
@testable import BranchSpaceApp

/// Guards the UI update cadence that fixed the unclickable sidebar: while a scan streams rows every 100 ms, nothing
/// the shell or sidebar reads may change until the scan ends, and the table's snapshot changes only a few times.
@MainActor
@Suite("Shell churn", .serialized)
struct ShellChurnTests {
    private func dormant(_ index: Int, under root: URL) -> ProjectRecord {
        ProjectRecord(
            id: "\(root.lastPathComponent)/p\(index)",
            repositoryName: "repo\(index)",
            branchName: "main",
            path: root.appendingPathComponent("p\(index)", isDirectory: true),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSince1970: 1_600_000_000),
            state: .dormant,
            totalBytes: 2_000,
            reclaimableBytes: 1_000
        )
    }

    @Test("a streaming scan changes the sidebar badge once, the snapshot a few times and the status often")
    func cadence() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("workspace")
        let projects = (0..<40).map { dormant($0, under: root) }
        let events = projects.enumerated().map { index, project in
            ScanProgress(
                phase: .measuring,
                discoveredRepositories: 40,
                totalRepositories: 40,
                measuredProjects: index + 1,
                totalProjects: 40,
                latestProject: project
            )
        }
        let result = ScanResult(root: root, scannedAt: Date(), repositories: [], projects: projects, issues: [])
        let script = ScriptedScanWork()
        script.enqueue(.reportSlowly(events, every: .milliseconds(20), then: result))

        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: script.work)
        let presenter = WorkspacePresenter(scanner: controller)
        // The lower bounds below depend on how the main actor was scheduled: on a loaded CI runner the whole scan
        // can arrive in one or two drains. So they're measured against the progress the presenter actually received.
        let deliveries = DeliveryLog()
        controller.onEvent = { event in
            if case .progressed = event { deliveries.times.append(.now) }
            presenter.ingest(event, detail: "")
        }

        // Any change to what the sidebar reads before the scan ends is a failure, however few.
        let sidebarFiredMidScan = Flag()
        withObservationTracking {
            _ = presenter.sidebarBadge
        } onChange: {
            MainActor.assumeIsolated {
                if controller.isScanning { sidebarFiredMidScan.isSet = true }
            }
        }

        controller.selectRoot(root)
        #expect(await eventually(timeout: .seconds(5)) { !controller.isScanning })

        #expect(!sidebarFiredMidScan.isSet, "the sidebar badge must not change while a scan streams")
        #expect(presenter.badgeChanges == 1, "the badge changes once, when the scan ends")
        #expect(presenter.sidebarBadge == 40)
        #expect(presenter.snapshotChanges <= 5, "snapshot changed \(presenter.snapshotChanges) times for an ~800 ms scan")
        // Every progress delivery reaches the toolbar status (the fast path), up to a handful.
        #expect(presenter.statusChanges >= min(5, deliveries.times.count), "the toolbar status keeps its fast path")
        // When progress kept arriving for longer than one throttle window, rows streamed in before the scan ended.
        if let first = deliveries.times.first, let last = deliveries.times.last, last.timeIntervalSince(first) > 0.6 {
            #expect(presenter.snapshotChanges >= 2, "rows still stream in during the scan")
        }
        #expect(presenter.scanStatus == nil)
        #expect(presenter.snapshot.rows.count == 40)
    }

    @Test("an idle republish with nothing new changes nothing")
    func equalRepublishIsSilent() async throws {
        let folder = try TemporaryFolder()
        let defaults = TemporaryDefaults()
        defer { folder.remove(); defaults.remove() }
        let root = try folder.child("workspace")
        let script = ScriptedScanWork()
        script.enqueue(.finish(Fixtures.result(for: root, projects: ["a", "b"])))
        let controller = ScanController(rootStore: ProjectRootStore(defaults: defaults.defaults), work: script.work)
        let presenter = WorkspacePresenter(scanner: controller)
        controller.onEvent = { presenter.ingest($0, detail: "") }

        controller.selectRoot(root)
        #expect(await eventually { !controller.isScanning })
        let changes = presenter.snapshotChanges
        let version = presenter.snapshot.version

        presenter.publishBoundary()
        presenter.ingest(.usageRefreshed, detail: "")
        #expect(presenter.snapshotChanges == changes)
        #expect(presenter.snapshot.version == version)
    }
}

@MainActor
private final class Flag {
    var isSet = false
}

@MainActor
private final class DeliveryLog {
    var times: [Date] = []
}
