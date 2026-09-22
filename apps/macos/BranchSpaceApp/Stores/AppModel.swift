import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import ProServices
import SafetyEngine
import ScannerCore

/// The composition root that views read from the environment.
///
/// It owns the feature controllers and the app-level state: navigation, the selected project, the status
/// line and the alert. Views use the same members as always, most of which forward to a controller.
/// Controllers report through events, and this type turns them into app-level effects and cross-controller
/// work, such as recording scans in history or reloading receipts and rescanning after a cleanup.
@MainActor
@Observable
final class AppModel {
    var selection: NavigationItem = .overview
    var selectedProjectID: String?
    var errorMessage: String?
    var statusMessage = "Select a project folder to begin."

    let settings: AppSettings

    private let scanner: ScanController
    private let history: HistoryStore
    private let cleanup: CleanupController
    private let workspace = WorkspaceActions()

    init() {
        scanner = ScanController()
        history = HistoryStore()
        cleanup = CleanupController(history: history)
        settings = AppSettings()
        scanner.onEvent = { [weak self] event in self?.handle(event) }
        scanner.canStartScan = { [weak self] in !(self?.cleanup.isExecuting ?? false) }
        cleanup.onEvent = { [weak self] event in self?.handle(event) }
        if let root = scanner.root {
            statusMessage = "Ready to scan \(root.lastPathComponent)."
            Task { @MainActor [weak self] in
                await self?.showCachedResultsThenRefresh(root: root)
            }
        }
    }

    /// Relaunch: publish the saved results for `root` at once, then refresh them with a scan when the user wants that.
    private func showCachedResultsThenRefresh(root: URL) async {
        // The controller refuses the cache if a scan started or finished while it loaded, so it never replaces newer rows.
        if let cached = await history.cachedScan(root: root), scanner.root == root,
           scanner.showCachedResults(cached.result, savedAt: cached.savedAt) {
            selectedProjectID = Self.preservedSelection(selectedProjectID, in: scanner.projects)
            if let status = cachedResultsStatus() { statusMessage = status }
        }
        if settings.scanOnLaunch, !scanner.isScanning {
            scan()
        }
    }

    // MARK: - View-facing state

    var root: URL? { scanner.root }
    var repositories: [RepositoryRecord] { scanner.repositories }
    var projects: [ProjectRecord] { scanner.projects }
    var scanIssues: [ScanIssue] { scanner.scanIssues }
    var recommendations: [Recommendation] { scanner.recommendations }
    var isScanning: Bool { scanner.isScanning }
    var scanProgress: ScanProgress? { scanner.scanProgress }
    var lastScannedAt: Date? { scanner.lastScannedAt }
    var suggestedLocations: [SuggestedLocation] { scanner.suggestedLocations }
    var volumeStorage: VolumeStorage? { scanner.volumeStorage }
    var receipts: [CleanupReceipt] { history.receipts }
    var isBuildingCleanupReview: Bool { cleanup.isBuildingCleanupReview }

    var currentReview: CleanupReview? {
        get { cleanup.currentReview }
        set { cleanup.currentReview = newValue }
    }

    var selectedProject: ProjectRecord? {
        if let selectedProjectID { return projects.first { $0.id == selectedProjectID } }
        return projects.first
    }

    var totalBytes: UInt64 { projects.reduce(0) { $0 + $1.totalBytes } }
    var reclaimableBytes: UInt64 { projects.reduce(0) { $0 + $1.reclaimableBytes } }
    var dormantCount: Int { projects.filter { $0.state == .dormant }.count }
    var visibleProjectCount: Int { max(projects.count, scanProgress?.measuredProjects ?? 0) }
    var visibleRepositoryCount: Int { max(repositories.count, scanProgress?.discoveredRepositories ?? 0) }

    // MARK: - View-facing actions

    func chooseRoot(startingAt suggestedURL: URL? = nil) {
        scanner.chooseRoot(startingAt: suggestedURL)
    }

    func selectRoot(_ url: URL) {
        scanner.selectRoot(url)
    }

    func scan() {
        scanner.scan()
    }

    func cancelScan() {
        scanner.cancelScan()
    }

    func buildPlan(for project: ProjectRecord, mode: CleanupMode = .trash) {
        cleanup.buildPlan(for: project, mode: mode)
    }

    func buildPlans(for projects: [ProjectRecord], mode: CleanupMode = .trash) {
        cleanup.buildPlans(for: projects, mode: mode)
    }

    func executeCurrentReview() async {
        guard let outcome = await cleanup.executeCurrentReview() else { return }

        await history.reloadReceipts()

        // Rescan when files changed so sizes and candidates are current. Scanning clears the alert, so the
        // failure reasons are set after it starts.
        if outcome.receipts.contains(where: { !$0.paths.isEmpty }) {
            scan()
        }

        if outcome.failures.isEmpty {
            statusMessage = outcome.receipts.isEmpty
                ? "Nothing needed cleaning."
                : "Cleanup recorded in History."
        } else {
            let reasons = outcome.failures.map(\.message)
            errorMessage = "Some cleanups need attention:\n" + reasons.joined(separator: "\n")
            statusMessage = "Cleanup finished with items needing attention."
        }
    }

    func copyWakeCommand(for receipt: CleanupReceipt) {
        guard workspace.copyWakeCommand(for: receipt) else { return }
        statusMessage = "Wake command copied."
    }

    func openProject(_ project: ProjectRecord) {
        workspace.openProject(project)
    }

    func openTerminal(_ project: ProjectRecord) {
        guard let terminal = settings.resolvedTerminal() else {
            errorMessage = "BranchSpace couldn't find a terminal app installed on this Mac."
            return
        }
        Task { [weak self] in
            guard let self else { return }
            if let failure = await self.workspace.openTerminal(project, terminalURL: terminal.url, terminalName: terminal.displayName) {
                self.errorMessage = failure
            }
        }
    }

    // MARK: - Controller events

    /// Whether the running scan covers `/` or the home folder; its discovery status then keeps the broad-root advice.
    private var isScanningBroadRoot = false

    /// The project to keep selected after a scan: the current one while it still exists, otherwise the first.
    static func preservedSelection(_ current: String?, in projects: [ProjectRecord]) -> String? {
        if let current, projects.contains(where: { $0.id == current }) { return current }
        return projects.first?.id
    }

    /// "Showing results from <relative time>." while idle with results, or nil when nothing has been scanned.
    private func cachedResultsStatus() -> String? {
        guard !scanner.isScanning, !projects.isEmpty, let lastScannedAt = scanner.lastScannedAt else { return nil }
        return "Showing results from \(lastScannedAt.formatted(.relative(presentation: .named)))."
    }

    private func handle(_ event: ScanController.Event) {
        switch event {
        case .rootAccessNotSaved:
            errorMessage = "BranchSpace could not save access to this folder. Choose it again from the folder picker and try once more."
        case .rootSelected:
            selection = .overview
        case .blockedByCleanup:
            statusMessage = "Finish the current cleanup before scanning again."
        case .started(let root):
            errorMessage = nil
            isScanningBroadRoot = false
            statusMessage = "Scanning \(root.lastPathComponent)…"
        case .broadRoot:
            isScanningBroadRoot = true
            statusMessage = Self.broadRootStatus
        case .progressed(let progress):
            statusMessage = statusMessage(for: progress)
        case .completed(let result, let root):
            let snapshot = ScanSnapshot(
                root: result.root,
                scannedAt: result.scannedAt,
                projectCount: result.projects.count,
                repositoryCount: result.repositories.count
            )
            Task { [weak self] in
                try? await self?.history.save(scan: snapshot)
                try? await self?.history.saveScanCache(result, savedAt: result.scannedAt)
            }
            isScanningBroadRoot = false
            selectedProjectID = Self.preservedSelection(selectedProjectID, in: result.projects)
            if result.projects.isEmpty {
                statusMessage = result.issues.isEmpty
                    ? "No projects found in \(root.lastPathComponent). Choose a focused repository folder to scan."
                    : "No readable projects found. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
            } else if result.issues.isEmpty {
                statusMessage = "Scanned \(result.projects.count) project\(result.projects.count == 1 ? "" : "s")."
            } else {
                statusMessage = "Scanned \(result.projects.count) projects. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
            }
        case .cancelled(_, let restoredPrevious):
            isScanningBroadRoot = false
            statusMessage = restoredPrevious ? "Scan canceled. Showing the previous results." : "Scan canceled."
        case .failed(let error):
            isScanningBroadRoot = false
            errorMessage = error.localizedDescription
            statusMessage = "Scan needs attention."
        }
    }

    private static let broadRootStatus = "Scanning a very broad folder can take a long time — choose your projects folder for faster, focused results."

    private func statusMessage(for progress: ScanProgress) -> String {
        switch progress.phase {
        case .discovering:
            if isScanningBroadRoot { return Self.broadRootStatus }
            return "Looking for Git repositories in \(root?.lastPathComponent ?? "selected folder")…"
        case .measuring:
            if progress.totalRepositories == 0 {
                return "Checking for project folders…"
            }
            if progress.measuredProjects == 0 {
                return "Found \(progress.discoveredRepositories) repositories. Measuring storage…"
            }
            let issueSuffix = progress.issueCount == 0 ? "" : " · \(progress.issueCount) skipped"
            return "Found \(progress.discoveredRepositories) repositories · Measuring \(progress.measuredProjects) of \(progress.totalProjects)\(issueSuffix)…"
        case .completed:
            return statusMessage
        }
    }

    private func handle(_ event: CleanupController.Event) {
        switch event {
        case .historyUnavailable(let reason):
            errorMessage = "BranchSpace can't open its history database (\(reason)), so it won't change files without keeping a receipt."
            statusMessage = "Cleanup is blocked until BranchSpace can record history."
        case .preparing(let projectCount):
            errorMessage = nil
            statusMessage = projectCount == 1
                ? "Preparing a safe cleanup review…"
                : "Preparing a safe review for \(projectCount) worktrees…"
        case .prepared(let result):
            if !result.failures.isEmpty {
                errorMessage = result.failures.joined(separator: " ")
            }

            guard !result.reviewItems.isEmpty else {
                if !result.blockedProjects.isEmpty {
                    errorMessage = result.blockedProjects.map(\.message).joined(separator: " ")
                }
                statusMessage = "No cleanup review could be prepared."
                return
            }

            if !result.blockedProjects.isEmpty {
                errorMessage = "Skipped some projects. " + result.blockedProjects.map(\.message).joined(separator: " ") + " The remaining projects are ready for review."
            }
            statusMessage = result.reviewItems.count == 1 && result.reviewItems[0].plan.candidates.isEmpty
                ? "No safe generated data found."
                : "Review the proposed cleanup before continuing."
        }
    }
}
