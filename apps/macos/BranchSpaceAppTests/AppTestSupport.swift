import Foundation
import BranchSpaceModels
import ScannerCore

/// A throwaway folder under the temporary directory, removed by `remove()`.
struct TemporaryFolder {
    let url: URL

    init(_ name: String = "branchspace-app") throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func child(_ name: String) throws -> URL {
        let child = url.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        return child
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// A private `UserDefaults` suite, removed by `remove()`, so tests never touch the app's real preferences.
struct TemporaryDefaults {
    let suiteName = "branchspace-tests-\(UUID().uuidString)"
    var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    func remove() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }
}

enum Fixtures {
    static func project(_ name: String, under root: URL) -> ProjectRecord {
        ProjectRecord(
            id: "\(root.lastPathComponent)/\(name)",
            repositoryName: name,
            branchName: "main",
            path: root.appendingPathComponent(name, isDirectory: true),
            packageManager: .npm,
            lastSourceActivity: Date(timeIntervalSince1970: 1_700_000_000),
            state: .active,
            totalBytes: 1_024,
            reclaimableBytes: 512
        )
    }

    static func result(for root: URL, projects names: [String], scannedAt: Date = Date(timeIntervalSince1970: 1_750_000_000)) -> ScanResult {
        let projects = names.map { project($0, under: root) }
        let repositories = names.map { name in
            RepositoryRecord(id: "repo-\(name)", repositoryName: name, root: root.appendingPathComponent(name), worktrees: [])
        }
        return ScanResult(
            root: root,
            scannedAt: scannedAt,
            repositories: repositories,
            projects: projects,
            issues: [ScanIssue(path: root, kind: .unreadable, message: "fixture issue for \(root.lastPathComponent)")]
        )
    }

    static func progress(latest project: ProjectRecord?, measured: Int, total: Int = 10) -> ScanProgress {
        ScanProgress(
            phase: .measuring,
            discoveredRepositories: total,
            totalRepositories: total,
            measuredProjects: measured,
            totalProjects: total,
            latestProject: project
        )
    }
}

/// Waits (polling the main actor) until `condition` holds or `timeout` passes; returns whether it held.
@MainActor
func eventually(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
