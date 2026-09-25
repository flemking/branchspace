import AppKit
import Foundation
import Observation
import os
import BranchSpaceModels
import GitEngine
import ProServices
import SafetyEngine
import ScannerCore

/// Owns the selected root and everything a scan produces, and runs scans off the main actor.
///
/// It never changes app-level state itself. It reports each step through `onEvent` at the moment it
/// happens, and `AppModel` turns those events into status text, alerts, navigation and history records.
///
/// Every scan gets a new generation. Only the current generation may publish progress, results or the end of
/// scanning, so a scan that was replaced or cancelled can never overwrite what came after it. The engine work
/// (discovery, measurement and recommendations) runs detached and stops cooperatively through `isCancelled`.
@MainActor
@Observable
final class ScanController {
    enum Event {
        /// Access to the chosen folder could not be saved, so the root did not change.
        case rootAccessNotSaved
        /// A new root was selected; a scan of it starts right after this event.
        case rootSelected
        /// A scan (or a root change) was refused because a cleanup is running.
        case blockedByCleanup
        /// A scan of `root` started, and the scan state has been reset for it.
        case started(root: URL)
        /// The scan that just started covers `/` or the whole home folder, which can take a long time. It proceeds.
        case broadRoot
        /// The scanner reported progress, already applied to this controller's state.
        case progressed(ScanProgress)
        /// The scan of `root` finished and its results are already published here.
        case completed(ScanResult, root: URL)
        /// The scan of `root` was cancelled. When `restoredPrevious` is true the results showing before it started
        /// are already restored; when false there were none for this folder, so nothing is showing.
        case cancelled(root: URL, restoredPrevious: Bool)
        /// The scan threw before producing a result.
        case failed(any Error)
        /// A folder the user added is already scanned: it is `by`, or inside it.
        case locationAlreadyIncluded(URL, by: URL)
        /// A process sweep finished and `projectUsage` was updated.
        case usageRefreshed
    }

    /// What a scan's detached work produces: the scan itself and the recommendations computed from it.
    struct ScanOutput: Sendable {
        let result: ScanResult
        let recommendations: [Recommendation]
    }

    /// The detached scan work. It must check `isCancelled` regularly and throw `CancellationError` once it is true,
    /// and report progress synchronously, in order, through `progress`.
    typealias ScanWork = @Sendable (
        _ root: URL,
        _ isCancelled: @escaping @Sendable () -> Bool,
        _ progress: @escaping @Sendable (ScanProgress) -> Void
    ) async throws -> ScanOutput

    /// The primary folder: the first location, and the one the scan cache and history are keyed by.
    private(set) var root: URL?
    /// Folders scanned besides `root`. Never overlapping it or each other (see `LocationSet`).
    private(set) var additionalRoots: [URL] = []

    /// Every folder the user chose, primary first.
    var locations: [URL] { root.map { [$0] + additionalRoots } ?? [] }
    /// How many locations a scan covers; nil for all. Free scans the primary only, and keeps the rest listed.
    var locationLimit: Int?
    /// The folders a scan actually covers.
    var scannedLocations: [URL] { locationLimit.map { Array(locations.prefix(max(1, $0))) } ?? locations }
    private(set) var repositories: [RepositoryRecord] = []
    private(set) var projects: [ProjectRecord] = []
    private(set) var scanIssues: [ScanIssue] = []
    private(set) var recommendations: [Recommendation] = []
    private(set) var isScanning = false
    private(set) var scanProgress: ScanProgress?
    /// When the results showing were produced: the last completed scan, or the cache they were loaded from.
    private(set) var lastScannedAt: Date?
    /// The last process sweep for each displayed project, keyed by project id. Populated off the main actor
    /// after a scan completes or a cached result is shown, and merged in whenever `refreshProjectUsage(for:)`
    /// is asked to sweep a subset (a cleanup review, say) without disturbing the rest.
    private(set) var projectUsage: [String: ProjectUsage] = [:]

    /// Receives every event on the main actor. `AppModel` installs it.
    @ObservationIgnored var onEvent: (Event) -> Void = { _ in }
    /// Asked before every scan and root change; `AppModel` answers false while a cleanup runs.
    @ObservationIgnored var canStartScan: () -> Bool = { true }

    private let rootStore: ProjectRootStore
    private let work: ScanWork
    private let homeDirectory: URL
    /// The root every displayed row belongs to — published results, cached results, or a running scan's live rows —
    /// or nil when nothing is showing.
    @ObservationIgnored private var resultsRoot: URL?
    @ObservationIgnored private var activeScan: ActiveScan?
    /// Bumped every `publish(_:)`, so a `refreshProjectUsage` sweep started before a root switch (or any other
    /// republish) never merges its now-stale results back in afterwards.
    @ObservationIgnored private var usageSweepGeneration = 0

    init(
        rootStore: ProjectRootStore = ProjectRootStore(),
        work: @escaping ScanWork = ScanController.liveScan,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.rootStore = rootStore
        self.work = work
        self.homeDirectory = homeDirectory
        root = rootStore.resolve()
        additionalRoots = root == nil ? [] : LocationSet([root!] + rootStore.resolveAdditional()).additional
        refreshVolumeStorage()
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

    /// The root's volume capacity. Stored, not computed: reading it probes the file system, so it is refreshed only
    /// when the root changes and when a scan or cleanup settles, never on each render.
    private(set) var volumeStorage: VolumeStorage?

    /// Re-reads the root's volume capacity, for after something moved files (a cleanup, a Put Back).
    func refreshVolumeStorage() {
        let fresh = root.flatMap(VolumeStorage.read(from:))
        if fresh != volumeStorage { volumeStorage = fresh }
    }

    /// Choose where projects live, replacing the current locations. Several folders can be picked at once.
    func chooseRoot(startingAt suggestedURL: URL? = nil) {
        let panel = Self.folderPanel(title: "Choose your projects folders", startingAt: suggestedURL ?? root)
        panel.begin { [weak self] response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            self?.selectRoots(panel.urls)
        }
    }

    /// Adds more folders to scan, keeping the current ones.
    func chooseAdditionalLocations() {
        let panel = Self.folderPanel(title: "Add folders to scan", startingAt: root?.deletingLastPathComponent())
        panel.prompt = "Add"
        panel.begin { [weak self] response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            self?.addLocations(panel.urls)
        }
    }

    private static func folderPanel(title: String, startingAt directory: URL?) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = "BranchSpace only scans folders you explicitly choose."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = directory
        return panel
    }

    /// Replaces every location with `urls` (the first becomes the primary) and scans them.
    func selectRoots(_ urls: [URL]) {
        guard let first = urls.first else { return }
        guard canStartScan() else {
            onEvent(.blockedByCleanup)
            return
        }
        let set = LocationSet(urls)
        // Keep the folder as the user picked it when it is the primary (canonical paths only matter for comparing).
        let primary = set.primary.map { LocationSet.canonical(first) == $0 ? first : $0 } ?? first
        do {
            try rootStore.save(root: primary)
        } catch {
            onEvent(.rootAccessNotSaved)
            return
        }
        additionalRoots = set.additional
        rootStore.saveAdditional(additionalRoots)
        root = primary
        refreshVolumeStorage()
        onEvent(.rootSelected)
        scan()
    }

    /// Adds folders to scan. A folder already covered is reported, not added; one containing locations replaces them.
    /// Rescans when anything changed.
    func addLocations(_ urls: [URL]) {
        guard let root else {
            selectRoots(urls)
            return
        }
        guard canStartScan() else {
            onEvent(.blockedByCleanup)
            return
        }
        var set = LocationSet([root] + additionalRoots)
        var changed = false
        for url in urls {
            switch set.add(url) {
            case .added, .replaced: changed = true
            case .alreadyIncluded(let folder, let covering): onEvent(.locationAlreadyIncluded(folder, by: covering))
            }
        }
        guard changed, let newPrimary = set.primary else { return }
        if newPrimary != LocationSet.canonical(root) {
            do { try rootStore.save(root: newPrimary) } catch {
                onEvent(.rootAccessNotSaved)
                return
            }
            self.root = newPrimary
            refreshVolumeStorage()
        }
        additionalRoots = set.additional
        rootStore.saveAdditional(additionalRoots)
        scan()
    }

    /// Stops scanning a folder and rescans the rest. The last location can't be removed.
    func removeLocation(_ url: URL) {
        guard let root, canStartScan() else { return }
        var set = LocationSet([root] + additionalRoots)
        guard set.remove(url), let newPrimary = set.primary else { return }
        if newPrimary != LocationSet.canonical(root) {
            do { try rootStore.save(root: newPrimary) } catch {
                onEvent(.rootAccessNotSaved)
                return
            }
            self.root = newPrimary
            refreshVolumeStorage()
        }
        additionalRoots = set.additional
        rootStore.saveAdditional(additionalRoots)
        scan()
    }

    /// Makes `url` the only location and scans it.
    func selectRoot(_ url: URL) {
        guard canStartScan() else {
            onEvent(.blockedByCleanup)
            return
        }
        do {
            try rootStore.save(root: url)
        } catch {
            onEvent(.rootAccessNotSaved)
            return
        }
        root = url
        additionalRoots = []
        rootStore.saveAdditional([])
        refreshVolumeStorage()
        onEvent(.rootSelected)
        scan()
    }

    /// Publishes a cached result for the current root. Returns false, changing nothing, when the cache is for another
    /// root, a scan is running, or results newer than any cache (a completed scan, or a cache already shown) are
    /// showing.
    @discardableResult
    func showCachedResults(_ result: ScanResult, savedAt: Date) -> Bool {
        guard !isScanning, lastScannedAt == nil, let root, Self.samePath(result.root, root) else { return false }
        publish(DisplayedResults(
            root: root,
            repositories: result.repositories,
            projects: result.projects,
            issues: result.issues,
            recommendations: [],
            lastScannedAt: savedAt
        ))
        refreshProjectUsage(for: result.projects)
        return true
    }

    /// Sweeps for processes working inside `projects` and merges the result into `projectUsage`, keyed by
    /// project id. Entries for projects not included in this sweep are left untouched, so asking for a subset
    /// (a cleanup review, say) never hides badges for the rest of the list.
    ///
    /// The sweep itself — `ProcessUsageDetector`'s synchronous libproc and filesystem work — always runs off
    /// the main actor, on a detached task; only the merge back into `projectUsage` touches this actor. A sweep
    /// that finishes after `publish(_:)` ran again (a root switch, say) is discarded rather than merged: its
    /// stale results could otherwise repopulate ids `publish` had already pruned.
    func refreshProjectUsage(for projects: [ProjectRecord]) {
        guard !projects.isEmpty else { return }
        let idsByRoot = Dictionary(projects.map { ($0.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        let roots = Array(idsByRoot.keys)
        let generation = usageSweepGeneration
        Task { @MainActor [weak self] in
            let usage = await Task.detached(priority: .utility) {
                ProcessUsageDetector().usage(for: roots)
            }.value
            guard let self, self.usageSweepGeneration == generation else { return }
            for (root, value) in usage {
                guard let id = idsByRoot[root] else { continue }
                self.projectUsage[id] = value
            }
            self.onEvent(.usageRefreshed)
        }
    }

    func scan() {
        guard let root else { return }
        guard canStartScan() else {
            onEvent(.blockedByCleanup)
            return
        }

        // Cancel restores what showed before the first of any back-to-back scans, and never another folder's rows.
        var previous = activeScan?.previous ?? displayedResults
        stopActiveScan()
        if !previous.belongs(to: root) { previous = .empty }
        // Rows that aren't known to belong to this root — another folder's results or its scan's live rows — go now.
        if resultsRoot.map({ !Self.samePath($0, root) }) ?? true { publish(.empty) }
        // From here on every row shown, including live progress, belongs to this root.
        resultsRoot = root

        let generation = UUID()
        let cancellation = ScanCancellationFlag()
        let accumulator = ScanProgressAccumulator()
        let work = self.work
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
        let locations = self.scannedLocations
        if locations.contains(where: { Self.isBroadRoot($0, home: homeDirectory) }) { onEvent(.broadRoot) }

        let engine = Task.detached(priority: .userInitiated) {
            try await Self.scanAll(locations, work: work, isCancelled: { cancellation.isCancelled || Task.isCancelled }) {
                accumulator.record($0)
            }
        }
        let publisher = Task { @MainActor [weak self] in
            let drainer = Task { @MainActor [weak self] in
                var appliedSequence = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled, let self else { return }
                    appliedSequence = self.apply(accumulator.drain(after: appliedSequence), generation: generation) ?? appliedSequence
                }
            }
            let outcome = await engine.result
            drainer.cancel()
            guard let self, self.activeScan?.generation == generation else { return }
            self.finish(outcome, root: root, previous: previous)
        }
        activeScan = ActiveScan(
            generation: generation,
            cancellation: cancellation,
            engine: engine,
            publisher: publisher,
            previous: previous
        )
    }

    /// Stops the running scan and restores the results that were showing before it started.
    func cancelScan() {
        guard let scan = activeScan, let root else { return }
        stopActiveScan()
        restore(scan.previous)
        onEvent(.cancelled(root: root, restoredPrevious: scan.previous.hasResults))
    }

    /// `/` and the home folder itself: scanning either walks a great deal that isn't projects.
    nonisolated static func isBroadRoot(_ url: URL, home: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return path == "/" || path == home.standardizedFileURL.path
    }

    // MARK: - Session

    private struct DisplayedResults {
        var root: URL?
        var repositories: [RepositoryRecord] = []
        var projects: [ProjectRecord] = []
        var issues: [ScanIssue] = []
        var recommendations: [Recommendation] = []
        var lastScannedAt: Date?

        static let empty = DisplayedResults(root: nil)

        /// Whether these are real results (a completed or cached scan), not just an empty placeholder.
        var hasResults: Bool { lastScannedAt != nil || !projects.isEmpty }

        func belongs(to root: URL) -> Bool {
            self.root.map { ScanController.samePath($0, root) } ?? false
        }
    }

    private struct ActiveScan {
        let generation: UUID
        let cancellation: ScanCancellationFlag
        let engine: Task<ScanOutput, any Error>
        let publisher: Task<Void, Never>
        let previous: DisplayedResults
    }

    private var displayedResults: DisplayedResults {
        DisplayedResults(
            root: resultsRoot,
            repositories: repositories,
            projects: projects,
            issues: scanIssues,
            recommendations: recommendations,
            lastScannedAt: lastScannedAt
        )
    }

    /// Ends scanning and shows `previous` again — the results for this root from before the scan, or nothing.
    private func restore(_ previous: DisplayedResults) {
        publish(previous)
        isScanning = false
        scanProgress = nil
    }

    private func publish(_ results: DisplayedResults) {
        resultsRoot = results.root
        repositories = results.repositories
        projects = results.projects
        scanIssues = results.issues
        recommendations = results.recommendations
        lastScannedAt = results.lastScannedAt
        // Retire any in-flight `refreshProjectUsage` sweep started before this republish: its results would
        // otherwise be merged in after the prune below and could repopulate ids that no longer belong here.
        usageSweepGeneration &+= 1
        // Drop usage for anything no longer shown (another folder's rows, a folder that was cleared) without
        // discarding what is still current — `refreshProjectUsage` merges the rest back in shortly after.
        let shownIDs = Set(results.projects.map(\.id))
        projectUsage = projectUsage.filter { shownIDs.contains($0.key) }
    }

    /// Flips the engine's cancellation flag and retires the generation, so nothing it produces is published.
    private func stopActiveScan() {
        guard let scan = activeScan else { return }
        scan.cancellation.cancel()
        scan.engine.cancel()
        scan.publisher.cancel()
        activeScan = nil
    }

    /// Applies one drain of progress when `generation` is still current; returns the sequence it applied, or nil.
    private func apply(_ drain: ScanProgressAccumulator.Drain, generation: UUID) -> Int? {
        guard activeScan?.generation == generation else { return nil }
        if !drain.projects.isEmpty {
            var indexByID = Dictionary(projects.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            for project in drain.projects {
                if let index = indexByID[project.id] {
                    projects[index] = project
                } else {
                    indexByID[project.id] = projects.count
                    projects.append(project)
                }
            }
        }
        if let progress = drain.progress {
            scanProgress = progress
            if !progress.repositories.isEmpty {
                repositories = progress.repositories
            }
            onEvent(.progressed(progress))
        }
        return drain.sequence
    }

    private func finish(_ outcome: Result<ScanOutput, any Error>, root: URL, previous: DisplayedResults) {
        activeScan = nil
        switch outcome {
        case .success(let output):
            publish(DisplayedResults(
                root: root,
                repositories: output.result.repositories,
                projects: output.result.projects,
                issues: output.result.issues,
                recommendations: output.recommendations,
                lastScannedAt: output.result.scannedAt
            ))
            isScanning = false
            refreshVolumeStorage()
            refreshProjectUsage(for: output.result.projects)
            onEvent(.completed(output.result, root: root))
        case .failure(is CancellationError):
            // Only `cancelScan()` and a newer scan cancel, and both retire the generation first; treat a stray
            // cancellation the same way as a user cancel.
            restore(previous)
            onEvent(.cancelled(root: root, restoredPrevious: previous.hasResults))
        case .failure(let error):
            // A failed scan leaves no partial rows: this root's previous results come back, or nothing.
            restore(previous)
            onEvent(.failed(error))
        }
    }

    nonisolated private static func samePath(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.resolvingSymlinksInPath().path == rhs.standardizedFileURL.resolvingSymlinksInPath().path
    }

    // MARK: - Several locations

    /// Scans each location in turn with `work` and merges the results into one, keyed by the primary. Progress continues
    /// across locations (counts and repositories carry over), and a project reached from two locations appears once.
    nonisolated static func scanAll(
        _ locations: [URL],
        work: ScanWork,
        isCancelled: @escaping @Sendable () -> Bool,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async throws -> ScanOutput {
        guard let primary = locations.first else { throw CancellationError() }
        guard locations.count > 1 else { return try await work(primary, isCancelled, progress) }

        var repositories: [RepositoryRecord] = []
        var projects: [ProjectRecord] = []
        var issues: [ScanIssue] = []
        var recommendations: [Recommendation] = []
        var seenProjects = Set<String>()
        var seenRepositories = Set<String>()

        for (index, location) in locations.enumerated() {
            if isCancelled() { throw CancellationError() }
            let baseRepositories = repositories
            let baseProjectCount = projects.count
            let baseIssueCount = issues.count
            let isLast = index == locations.count - 1
            let output = try await work(location, isCancelled) { report in
                progress(ScanProgress(
                    phase: report.phase == .completed && !isLast ? .measuring : report.phase,
                    discoveredRepositories: baseRepositories.count + report.discoveredRepositories,
                    totalRepositories: baseRepositories.count + report.totalRepositories,
                    measuredProjects: baseProjectCount + report.measuredProjects,
                    totalProjects: baseProjectCount + report.totalProjects,
                    currentLocation: report.currentLocation,
                    repositories: report.repositories.isEmpty ? [] : baseRepositories + report.repositories,
                    latestProject: report.latestProject,
                    issueCount: baseIssueCount + report.issueCount
                ))
            }
            for repository in output.result.repositories where seenRepositories.insert(repository.id).inserted {
                repositories.append(repository)
            }
            for project in output.result.projects where seenProjects.insert(project.id).inserted {
                projects.append(project)
            }
            issues += output.result.issues
            recommendations += output.recommendations
        }

        return ScanOutput(
            result: ScanResult(root: primary, scannedAt: Date(), repositories: repositories, projects: projects, issues: issues),
            recommendations: recommendations
        )
    }

    // MARK: - Live scan work

    /// The production scan: the engines, then recommendations — all on the detached task, never the main actor.
    nonisolated static func liveScan(
        root: URL,
        isCancelled: @escaping @Sendable () -> Bool,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) throws -> ScanOutput {
        let result = try ProjectScanner().scan(root: root, isCancelled: isCancelled, progress: progress)
        let context = try recommendationContext(for: result, isCancelled: isCancelled)
        let recommendations = RecommendationEngine().recommend(for: result.projects, context: context)
        return ScanOutput(result: result, recommendations: recommendations)
    }

    nonisolated private static func recommendationContext(
        for result: ScanResult,
        isCancelled: () -> Bool
    ) throws -> RecommendationContext {
        var agentWorkspaceProjectIDs = Set<String>()
        var mergedBranchProjectIDs = Set<String>()

        for project in result.projects {
            if isCancelled() { throw CancellationError() }
            if !AgentDetector().detect(in: project.path).isEmpty {
                agentWorkspaceProjectIDs.insert(project.id)
            }
        }

        for repository in result.repositories {
            if isCancelled() { throw CancellationError() }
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

/// The flag a scan's `isCancelled` reads from the engine's thread; `cancelScan()` flips it on the main actor.
private final class ScanCancellationFlag: Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)

    var isCancelled: Bool { flag.withLock { $0 } }

    func cancel() {
        flag.withLock { $0 = true }
    }
}
