import AppKit
import Foundation
import Observation
import BranchSpaceModels
import GitEngine
import ProServices
import ScannerCore

/// Owns the selected root and everything a scan produces, and runs scans off the main actor.
///
/// It never changes app-level state itself. It reports each step through `onEvent` at the moment it
/// happens, and `AppModel` turns those events into status text, alerts, navigation and history records.
@MainActor
@Observable
final class ScanController {
    enum Event {
        /// Access to the chosen folder could not be saved, so the root did not change.
        case rootAccessNotSaved
        /// A new root was selected; a scan of it starts right after this event.
        case rootSelected
        /// A scan of `root` started, and the scan state has been reset for it.
        case started(root: URL)
        /// The scanner reported progress, already applied to this controller's state.
        case progressed(ScanProgress)
        /// The scan of `root` finished and its results are already published here.
        case completed(ScanResult, root: URL)
        /// The scan threw before producing a result.
        case failed(any Error)
    }

    private(set) var root: URL?
    private(set) var repositories: [RepositoryRecord] = []
    private(set) var projects: [ProjectRecord] = []
    private(set) var scanIssues: [ScanIssue] = []
    private(set) var recommendations: [Recommendation] = []
    private(set) var isScanning = false
    private(set) var scanProgress: ScanProgress?

    /// Receives every event on the main actor. `AppModel` installs it.
    @ObservationIgnored var onEvent: (Event) -> Void = { _ in }

    private let rootStore = ProjectRootStore()
    private var scanTask: Task<Void, Never>?

    init() {
        root = rootStore.resolve()
    }

    /// Computed once and cached: evaluating this probes the filesystem, and re-evaluating it on every
    /// render would trip the macOS "access files in your Documents folder" prompt before the user has
    /// chosen anything, contradicting the onboarding promise that BranchSpace only reads what you pick.
    private var cachedSuggestedLocations: [SuggestedLocation]?

    var suggestedLocations: [SuggestedLocation] {
        if let cachedSuggestedLocations { return cachedSuggestedLocations }
        let computed = Self.computeSuggestedLocations()
        cachedSuggestedLocations = computed
        return computed
    }

    /// Candidate folders outside Documents, Desktop, and Downloads: `fileExists` on these never
    /// triggers a macOS permission prompt, so they can be probed before the user opts into anything.
    private static func computeSuggestedLocations() -> [SuggestedLocation] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let nonProtectedCandidates = [
            SuggestedLocation(url: home.appendingPathComponent("Developer", isDirectory: true), title: "Developer", detail: "Common place for local development.", systemImage: "hammer.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Projects", isDirectory: true), title: "Projects", detail: "A focused home for repositories.", systemImage: "folder.fill"),
            SuggestedLocation(url: home.appendingPathComponent("Code", isDirectory: true), title: "Code", detail: "Scan your coding workspace.", systemImage: "chevron.left.forwardslash.chevron.right"),
            SuggestedLocation(url: home.appendingPathComponent("Workspace", isDirectory: true), title: "Workspace", detail: "A shared space for projects.", systemImage: "rectangle.3.group.fill"),
            SuggestedLocation(url: home.appendingPathComponent("src", isDirectory: true), title: "src", detail: "Common short name for source code.", systemImage: "chevron.left.forwardslash.chevron.right"),
            SuggestedLocation(url: home.appendingPathComponent("repos", isDirectory: true), title: "repos", detail: "Common short name for repositories.", systemImage: "arrow.triangle.branch"),
            SuggestedLocation(url: home.appendingPathComponent("GitHub", isDirectory: true), title: "GitHub", detail: "Your Git repositories live here.", systemImage: "arrow.triangle.branch")
        ]

        var seen = Set<String>()
        let existing = nonProtectedCandidates.filter { location in
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: location.url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            guard exists else { return false }
            return seen.insert(location.url.standardizedFileURL.path).inserted
        }

        // Offered without ever being probed: choosing one still goes through NSOpenPanel, which macOS
        // treats as user consent, so this does not touch Documents ahead of that choice.
        let permissionRequired = [
            SuggestedLocation(
                url: home.appendingPathComponent("Documents/GitHub", isDirectory: true),
                title: "GitHub (Documents)",
                detail: "Your Git repositories live here.",
                systemImage: "arrow.triangle.branch",
                requiresPermission: true
            ),
            SuggestedLocation(
                url: home.appendingPathComponent("Documents", isDirectory: true),
                title: "Documents",
                detail: "Useful if projects live here.",
                systemImage: "doc.text.fill",
                requiresPermission: true
            )
        ]

        return existing + permissionRequired
    }

    var volumeStorage: VolumeStorage? { root.flatMap(VolumeStorage.read(from:)) }

    func chooseRoot(startingAt suggestedURL: URL? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Choose your projects folder"
        panel.message = "BranchSpace only scans folders you explicitly choose."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = suggestedURL ?? root
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.selectRoot(url)
        }
    }

    func selectRoot(_ url: URL) {
        do {
            try rootStore.save(root: url)
        } catch {
            onEvent(.rootAccessNotSaved)
            return
        }
        root = url
        onEvent(.rootSelected)
        scan()
    }

    func scan() {
        guard let root else { return }
        scanTask?.cancel()
        isScanning = true
        scanIssues = []
        scanProgress = ScanProgress(
            phase: .discovering,
            discoveredRepositories: 0,
            totalRepositories: 0,
            measuredProjects: 0,
            totalProjects: 0,
            currentLocation: root
        )
        onEvent(.started(root: root))
        let progressStore = ScanProgressStore()
        scanTask = Task { @MainActor [weak self] in
            let monitor = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    if let progress = await progressStore.latest() {
                        self?.scanProgress = progress
                        if !progress.repositories.isEmpty {
                            self?.repositories = progress.repositories
                        }
                        if let latestProject = progress.latestProject {
                            if let index = self?.projects.firstIndex(where: { $0.id == latestProject.id }) {
                                self?.projects[index] = latestProject
                            } else {
                                self?.projects.append(latestProject)
                            }
                        }
                        self?.onEvent(.progressed(progress))
                    }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            defer {
                monitor.cancel()
                self?.isScanning = false
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ProjectScanner().scan(root: root, progress: { progress in
                        Task { await progressStore.record(progress) }
                    })
                }.value
                self?.repositories = result.repositories
                self?.projects = result.projects
                self?.scanIssues = result.issues
                let context = self?.recommendationContext(for: result) ?? RecommendationContext()
                self?.recommendations = RecommendationEngine().recommend(for: result.projects, context: context)
                self?.onEvent(.completed(result, root: root))
            } catch {
                self?.onEvent(.failed(error))
            }
        }
    }

    private func recommendationContext(for result: ScanResult) -> RecommendationContext {
        var agentWorkspaceProjectIDs = Set<String>()
        var mergedBranchProjectIDs = Set<String>()

        for project in result.projects where !AgentDetector().detect(in: project.path).isEmpty {
            agentWorkspaceProjectIDs.insert(project.id)
        }

        for repository in result.repositories {
            guard let mergedBranches = try? GitRepositoryDiscoverer().mergedBranchNames(at: repository.root) else { continue }
            for project in result.projects where project.repositoryName == repository.repositoryName && mergedBranches.contains(project.branchName) {
                mergedBranchProjectIDs.insert(project.id)
            }
        }

        return RecommendationContext(
            agentWorkspaceProjectIDs: agentWorkspaceProjectIDs,
            mergedBranchProjectIDs: mergedBranchProjectIDs
        )
    }
}

private actor ScanProgressStore {
    private var progress: ScanProgress?

    func record(_ progress: ScanProgress) {
        self.progress = progress
    }

    func latest() -> ScanProgress? {
        progress
    }
}
