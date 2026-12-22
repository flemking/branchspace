import Accessibility
import AppKit
import SwiftUI
import Foundation
import Observation
import BranchSpaceModels
import BranchSpacePersistence
import DeveloperData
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
    /// The sidebar's selection, stored as the optional `List(selection:)` expects so the sidebar binds to it directly.
    /// Deselecting isn't a state the app understands, so reads fall back to Overview.
    var sidebarSelection: NavigationItem? = .myMac
    var selection: NavigationItem {
        get { sidebarSelection ?? .myMac }
        set {
            // Worktrees is now Projects' List mode: anything that still opens it lands there.
            if newValue == .worktrees { projectsViewMode = .list }
            sidebarSelection = newValue == .worktrees ? .overview : newValue
        }
    }
    /// Projects shows the bubble map or the Worktrees table.
    var projectsViewMode: BSViewMode = .map
    /// True when the Worktrees table is on screen: the only place with a worktree selection for menu commands.
    var isShowingWorktreeTable: Bool { selection == .overview && projectsViewMode == .list }
    /// The worktrees selected in the Worktrees table, by project id.
    var worktreeSelection = Set<String>()
    /// Whether the trailing inspector shows, in Worktrees and in Activity.
    var isInspectorPresented = true

    /// The inspector shows only when there's something to inspect: an empty panel just takes a third of the window.
    func inspectorBinding(hasSelection: Bool) -> Binding<Bool> {
        Binding(get: { self.isInspectorPresented && hasSelection }, set: { if hasSelection { self.isInspectorPresented = $0 } })
    }
    /// How the Worktrees table groups rows; remembered across launches.
    var worktreeGrouping: WorktreeGrouping = WorktreeGrouping(rawValue: UserDefaults.standard.string(forKey: AppModel.groupingKey) ?? "") ?? .none {
        didSet { UserDefaults.standard.set(worktreeGrouping.rawValue, forKey: Self.groupingKey) }
    }
    private static let groupingKey = "BranchSpace.worktrees.grouping"
    /// True while a toolbar search field has focus, so ⌘⌫ deletes text instead of starting a cleanup review.
    var isSearchFieldFocused = false
    /// Bumped by Find (⌘F); the visible screen focuses its search field when it changes.
    var searchFocusRequest = 0
    /// The Worktrees state filter, here rather than in the view so Overview can open Worktrees already filtered.
    var worktreeFilter: WorktreeFilter = .all
    /// The receipt selected in Activity.
    var activitySelection: CleanupReceipt.ID?
    var errorMessage: String?
    var statusMessage = "Ready to check your Mac."
    /// The toast at the bottom of the main window, after a cleanup or a Put Back.
    var toast: CleanupToast?
    /// The cleanup sheet: a prepared review and, after a run that needs attention, its results.
    private(set) var cleanupSheet: CleanupSheet?
    /// True while trashed folders are being put back.
    private(set) var isPuttingBack = false
    /// The Pro feature someone reached for without Pro; the paywall sheet shows while it's set.
    var paywall: ProGate?
    /// A Wake on screen: reinstalling one worktree's dependencies.
    var wakeSession: WakeSession?
    /// What cleanups moved to the Trash that's still there: disk space that returns only when the Trash is emptied.
    private(set) var trashedBytes: UInt64 = 0
    /// Agent worktree folders that exist on this Mac (`~/.codex/worktrees`…), re-read when the app becomes active.
    private(set) var detectedAgentLocations: [URL] = AgentWorktrees.existing()
    /// Agent folders the user stopped scanning; Pro never adds them back on its own.
    private var dismissedAgentLocations: Set<String> = Set(UserDefaults.standard.stringArray(forKey: AppModel.dismissedAgentKey) ?? [])
    private static let dismissedAgentKey = "BranchSpace.dismissedAgentLocations"
    /// Set while a one-click Clean Up's review is being prepared, so its review can be recognized.
    private var isPreparingOneClickReview = false
    /// The review a one-click Clean Up produced; running it uses up the free one-click.
    private var oneClickReviewID: String?

    /// A review on screen. `id` is the review's, so switching the sheet from the review to its results keeps it open.
    struct CleanupSheet: Identifiable {
        let id: String
        let review: CleanupReview
        var results: CleanupResults?

        init(review: CleanupReview) {
            id = review.id
            self.review = review
        }
    }

    let settings: AppSettings
    /// Free or Pro, the saved license, and the free one-click Clean Up.
    let license: LicenseStore
    /// Developer data outside projects: package caches, Xcode, containers, toolchains, AI models, memory on disk.
    let developerData = DeveloperDataController()
    /// Docker's images, build cache, containers and volumes.
    let docker = DockerController()
    /// The whole Mac: where the disk's space goes, rebuildable folders wherever they are, and installed apps.
    let mac = MacOverviewController()
    /// True while BranchSpace's own items are being deleted from the Trash.
    private(set) var isEmptyingTrash = false
    /// Free space on the disk your work lives on, watched in the background (free).
    let diskWatcher = DiskWatcher()
    /// The "Free space now" sheet.
    let relief = ReliefController()
    /// Daily histories for the charts: free space, Docker build cache, app launches (90 days, local).
    let trends: TrendsStore
    /// What the last automatic prune did, for the menu bar and Settings.
    private(set) var lastAutoPrune: (outcome: AutoPruner.Outcome, at: Date)?
    /// Autopilot and cleanup reminders hold off until then ("Pause 1 h" in the menu bar). Disk warnings don't.
    var autopilotPausedUntil: Date? = {
        let seconds = UserDefaults.standard.double(forKey: AppModel.pausedUntilKey)
        return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
    }() {
        didSet { UserDefaults.standard.set(autopilotPausedUntil?.timeIntervalSince1970 ?? 0, forKey: Self.pausedUntilKey) }
    }
    static let pausedUntilKey = "BranchSpace.autopilot.pausedUntil"
    /// Noticed items you dismissed, by id, with when (`CareDismissals`).
    var dismissedInsights: [String: Date] = (UserDefaults.standard.dictionary(forKey: CareDismissals.key) as? [String: Double] ?? [:])
        .mapValues { Date(timeIntervalSince1970: $0) } {
        didSet { UserDefaults.standard.set(dismissedInsights.mapValues(\.timeIntervalSince1970), forKey: CareDismissals.key) }
    }
    /// Checks every 10 minutes for the weekly safe clean and the monthly report.
    @ObservationIgnored var autopilotClock: Task<Void, Never>?
    /// Notifications need a real app bundle; a bare `swift run` binary has none.
    var diskAlerts: DiskAlerts?
    private let autoPruner = AutoPruner()
    /// A Developer Data cleanup on screen: reviewing, running or finished.
    var devDataCleaning: DevDataCleaningSession?
    /// What the window renders about the workspace, paced for the UI. Views read this, not the raw scan state.
    let presenter: WorkspacePresenter

    private let scanner: ScanController
    let history: HistoryStore
    private let cleanup: CleanupController
    private let workspace = WorkspaceActions()

    init() {
        #if DEBUG
        scanner = ScanController(
            rootStore: ScanDebugOptions.rootStore() ?? ProjectRootStore(),
            work: ScanDebugOptions.work(wrapping: ScanController.liveScan)
        )
        #else
        scanner = ScanController()
        #endif
        history = HistoryStore()
        trends = TrendsStore(history: history)
        cleanup = CleanupController(history: history)
        settings = AppSettings()
        license = LicenseStore()
        presenter = WorkspacePresenter(scanner: scanner)
        applyEdition()
        #if DEBUG
        paywall = ScanDebugOptions.paywall
        if ScanDebugOptions.showsCleanUpDemo {
            Task { @MainActor [weak self] in
                self?.relief.present()
                await self?.relief.run(ScanDebugOptions.cleanUpDemoSteps, availableBefore: 9_000_000_000)
            }
        }
        #endif
        scanner.onEvent = { [weak self] event in self?.handle(event) }
        scanner.canStartScan = { [weak self] in !(self?.cleanup.isExecuting ?? false) }
        cleanup.onEvent = { [weak self] event in self?.handle(event) }
        configureProactiveMode()
        configureTrends()
        startAutopilotClock()
        Task { @MainActor [weak self] in
            guard let self else { return }
            let wasPro = self.isPro
            await self.license.revalidateIfDue()
            if self.isPro != wasPro { self.editionChanged() }
        }
        if let root = scanner.root {
            statusMessage = "Ready to scan \(AgentWorktrees.displayName(for: root))."
            Task { @MainActor [weak self] in
                await self?.showCachedResultsThenRefresh(root: root)
            }
        }
    }

    /// Relaunch: publish the saved results for `root` at once, then refresh them with a scan when the user wants that.
    private func showCachedResultsThenRefresh(root: URL) async {
        #if DEBUG
        if ScanDebugOptions.skipsCache {
            scan()
            return
        }
        #endif
        // The controller refuses the cache if a scan started or finished while it loaded, so it never replaces newer rows.
        if let cached = await history.cachedScan(root: root), scanner.root == root,
           scanner.showCachedResults(cached.result, savedAt: cached.savedAt) {
            pruneWorktreeSelection(keeping: scanner.projects)
            if let status = cachedResultsStatus() { statusMessage = status }
            presenter.publishBoundary()
        }
        // Pro picks up agent worktree folders by itself; adding them starts the scan that covers everything.
        if addAgentLocationsIfNeeded() { return }
        if settings.scanOnLaunch, !scanner.isScanning {
            scan()
        }
    }

    // MARK: - Agent worktrees

    /// Detected agent folders that no location covers yet and the user hasn't dismissed.
    var uncoveredAgentLocations: [URL] {
        detectedAgentLocations.filter { agent in
            !dismissedAgentLocations.contains(LocationSet.canonical(agent).path)
                && !locations.contains { LocationSet.path($0, contains: agent) }
        }
    }

    /// What Free users see instead: the agent folders Pro would scan, as locked suggestions.
    var agentLocationSuggestions: [URL] { isPro || root == nil ? [] : uncoveredAgentLocations }

    /// With Pro, adds the agent worktree folders that exist and aren't scanned yet. Returns whether that started a scan.
    @discardableResult
    func addAgentLocationsIfNeeded() -> Bool {
        guard isPro, root != nil, !cleanup.isExecuting else { return false }
        let additions = uncoveredAgentLocations
        guard !additions.isEmpty else { return false }
        scanner.addLocations(additions)
        let names = additions.map { AgentWorktrees.displayName(for: $0) }.joined(separator: " and ")
        toast = CleanupToast.message("Now scanning \(names) worktrees too.")
        return true
    }

    /// Stops suggesting (and, with Pro, auto-adding) an agent folder.
    func dismissAgentLocation(_ url: URL) {
        dismissedAgentLocations.insert(LocationSet.canonical(url).path)
        UserDefaults.standard.set(Array(dismissedAgentLocations), forKey: Self.dismissedAgentKey)
    }

    /// Re-reads which agent folders exist (an agent may have created one since launch).
    func refreshAgentLocations() {
        let documents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents").standardizedFileURL.path
        let fresh = AgentWorktrees.existing(documentsAllowed: locations.contains {
            let path = $0.standardizedFileURL.path
            return path == documents || path.hasPrefix(documents + "/")
        })
        if fresh != detectedAgentLocations { detectedAgentLocations = fresh }
    }

    // MARK: - View-facing state

    var root: URL? { scanner.root }
    var projects: [ProjectRecord] { scanner.projects }
    var isScanning: Bool { scanner.isScanning }
    var lastScannedAt: Date? { scanner.lastScannedAt }
    var volumeStorage: VolumeStorage? { scanner.volumeStorage }
    /// The last process sweep for each displayed project, keyed by project id.
    var projectUsage: [String: ProjectUsage] { scanner.projectUsage }
    var receipts: [CleanupReceipt] { history.receipts }
    var isBuildingCleanupReview: Bool { cleanup.isBuildingCleanupReview }

    var currentReview: CleanupReview? { cleanup.currentReview }
    /// How far the running cleanup has got, or nil when none runs.
    var cleanupProgress: CleanupProgress? { cleanup.executionProgress }
    /// True while a cleanup runs; the review sheet can't be closed meanwhile.
    var isExecutingCleanup: Bool { cleanup.isExecuting }

    /// Something is being cleaned, moved or reinstalled right now, so restarting for an update has to wait.
    var isChangingFiles: Bool {
        isExecutingCleanup || isPuttingBack || isEmptyingTrash || relief.isBusy || autoPruner.isRunning
            || devDataCleaning?.isRunning == true || wakeSession?.isRunning == true
    }

    /// The project the Worktrees inspector shows: the one selected row, when exactly one is selected.
    var inspectedProject: ProjectRecord? {
        guard worktreeSelection.count == 1, let id = worktreeSelection.first else { return nil }
        return presenter.snapshot.projectsByID[id]
    }

    /// The selected worktrees' records, in table order.
    var selectedWorktrees: [ProjectRecord] {
        presenter.snapshot.rows.compactMap { worktreeSelection.contains($0.id) ? presenter.snapshot.projectsByID[$0.id] : nil }
    }

    // MARK: - Pro

    var isPro: Bool { license.isPro }

    /// Folders the user added that Free doesn't scan: everything after the first, until Pro.
    var lockedLocations: [URL] { isPro ? [] : Array(locations.dropFirst()) }

    /// Whether `gate` can be used now; without Pro it opens the paywall and returns false.
    @discardableResult
    func requirePro(_ gate: ProGate) -> Bool {
        if isPro { return true }
        paywall = gate
        return false
    }

    /// Activates a license key and unlocks Pro. Throws a message fit to show as is.
    func activateLicense(_ key: String) async throws(LicenseStore.ActivationError) {
        try await license.activate(key)
        editionChanged()
        paywall = nil
        AccessibilityNotification.Announcement("BranchSpace Pro is active.").post()
    }

    /// Frees this Mac's activation and returns to Free.
    func deactivateLicense() async throws(LicenseStore.ActivationError) {
        try await license.deactivate()
        editionChanged()
    }

    /// Applies what the edition allows: how many folders a scan covers, without rescanning.
    private func applyEdition() {
        scanner.locationLimit = isPro ? nil : 1
    }

    /// After a license change: apply the new limits and rescan when the set of scanned folders changed.
    private func editionChanged() {
        let before = scanner.scannedLocations
        applyEdition()
        if addAgentLocationsIfNeeded() { return }
        if scanner.scannedLocations != before, root != nil, !isScanning { scan() }
    }

    /// Opens the purchase page in the browser.
    func buyPro() {
        workspace.open(license.configuration.checkoutURL)
    }

    /// Opens a feedback email draft in the person's mail app; nothing is sent unless they send it.
    func sendFeedback() {
        workspace.open(Feedback.mailURL())
    }

    func openWebsite() {
        workspace.open(Feedback.website)
    }

    /// Starts a Wake for `project` (Pro); without a lockfile there is nothing to run.
    func wake(_ project: ProjectRecord) {
        guard requirePro(.wake) else { return }
        guard let session = WakeSession(project: project) else {
            errorMessage = "\(project.repositoryName) has no lockfile, so its dependencies can't be reinstalled automatically."
            return
        }
        wakeSession = session
    }

    // MARK: - View-facing actions

    func chooseRoot(startingAt suggestedURL: URL? = nil) {
        scanner.chooseRoot(startingAt: suggestedURL)
    }

    /// Looks for projects everywhere in the home folder, instead of in chosen folders.
    func checkWholeMac() { scanner.selectRoot(FileManager.default.homeDirectoryForCurrentUser) }

    /// Whether projects are looked for everywhere, not only in chosen folders.
    var checksWholeMac: Bool { locations.contains { LocationSet.path($0, contains: FileManager.default.homeDirectoryForCurrentUser) } }

    /// Every folder BranchSpace scans, primary first.
    var locations: [URL] { scanner.locations }

    /// Opens the folder picker to add more folders to scan. A second folder is Pro.
    func chooseAdditionalLocations() {
        guard root == nil || requirePro(.locations) else { return }
        scanner.chooseAdditionalLocations()
    }

    /// Adds folders to scan (from the picker, or dropped on the window) and rescans.
    func addLocations(_ urls: [URL]) {
        let folders = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        guard !folders.isEmpty else {
            toast = CleanupToast.message("Drop folders, not files, to scan them.")
            return
        }
        guard root == nil || requirePro(.locations) else { return }
        scanner.addLocations(folders)
    }

    /// Stops scanning `url` and rescans the rest. An agent folder removed here stays removed.
    func removeLocation(_ url: URL) {
        if AgentWorktrees.agent(for: url) != nil, detectedAgentLocations.contains(where: { LocationSet.canonical($0) == LocationSet.canonical(url) }) {
            dismissAgentLocation(url)
        }
        scanner.removeLocation(url)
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

    // Deliberately not calling `scanner.refreshProjectUsage(for:)` here: `cleanup.buildPlan(s)` already runs its
    // own `ProcessUsageDetector` sweep over these exact projects (`CleanupPlanBuildResult.make`, needed for its
    // own block-vs-allow decision), and that result isn't threaded back to `ScanController` — sweeping again
    // from here would just duplicate the same libproc/filesystem work for no benefit row badges rely on.
    func buildPlan(for project: ProjectRecord, mode: CleanupMode = .trash) {
        cleanup.buildPlan(for: project, mode: mode)
    }

    /// The worktrees a one-click clean covers: dormant ones holding rebuildable data, plus recent ones when asked.
    func cleanUpCandidates(includingRecent: Bool) -> [ProjectRecord] {
        let snapshot = presenter.snapshot
        return snapshot.rows
            .filter { $0.reclaimableBytes > 0 && ($0.state == .dormant || (includingRecent && $0.state == .recent)) }
            .compactMap { snapshot.projectsByID[$0.id] }
    }

    /// One-click clean: prepares a single review of every dormant worktree's rebuildable data (and recent ones when
    /// asked). The review sheet is the confirmation; nothing moves until the user confirms there. Pro, with the first
    /// one free.
    func cleanUp(includingRecent: Bool = false) {
        guard !isScanning, !cleanup.isExecuting, !cleanup.isBuildingCleanupReview else { return }
        guard license.canUseOneClickCleanUp else {
            paywall = .oneClickCleanUp
            return
        }
        let projects = cleanUpCandidates(includingRecent: includingRecent)
        guard !projects.isEmpty else { return }
        isPreparingOneClickReview = true
        cleanup.buildPlans(for: projects, mode: .trash)
    }

    /// Whether the next one-click Clean Up is the free one (shown on the button and in the review).
    var isFreeOneClickAvailable: Bool { !isPro && !license.hasUsedFreeOneClick }

    /// Whether the review on screen came from the free one-click Clean Up.
    var isReviewingFreeOneClick: Bool { !isPro && oneClickReviewID != nil && oneClickReviewID == cleanup.currentReview?.id }

    /// Reviews the chosen worktrees: always free.
    func buildPlans(for projects: [ProjectRecord], mode: CleanupMode = .trash) {
        isPreparingOneClickReview = false
        cleanup.buildPlans(for: projects, mode: mode)
    }

    /// Runs the reviewed cleanup. When every item completed the sheet closes and the completion toast appears;
    /// otherwise the sheet switches to the results, with each path that wasn't cleaned and why.
    func executeCurrentReview() async {
        let reviewID = cleanup.currentReview?.id
        guard let outcome = await cleanup.executeCurrentReview() else {
            // History couldn't be opened (the alert says why): close the review so the alert can be seen.
            if !cleanup.isExecuting {
                cleanupSheet = nil
                cleanup.currentReview = nil
            }
            return
        }

        await history.reloadReceipts()
        await refreshDiskState()

        // The free one-click Clean Up counts once it has actually moved something.
        if reviewID != nil, reviewID == oneClickReviewID, outcome.receipts.contains(where: { !$0.paths.isEmpty }) {
            license.consumeFreeOneClick()
            oneClickReviewID = nil
        }

        // Rescan when files changed so sizes and candidates are current.
        if outcome.receipts.contains(where: { !$0.paths.isEmpty }) {
            scan()
        }

        let results = CleanupResults(outcome: outcome)
        if results.needsAttention {
            cleanupSheet?.results = results
            statusMessage = "Cleanup finished with items needing attention."
        } else {
            cleanupSheet = nil
            toast = CleanupToast.moved(results.movedReceipts)
            statusMessage = outcome.receipts.isEmpty ? "Nothing needed cleaning." : "Cleanup recorded in History."
            if !results.movedReceipts.isEmpty {
                AccessibilityNotification.Announcement("Moved \(branchSpaceFormatBytes(results.movedBytes)) to the Trash.").post()
            }
        }
    }

    /// Closes the cleanup sheet `id`, unless a cleanup is running. A request for any other sheet — one already
    /// closed, or older than the one on screen — does nothing, so a newer review is never discarded. Closing the
    /// results of a run that moved something shows the completion toast for what did move.
    func closeCleanupSheet(id: CleanupSheet.ID) {
        let closing = CleanupSheetClosing(
            presented: cleanupSheet?.id,
            currentReview: cleanup.currentReview?.id,
            requested: id,
            isExecuting: cleanup.isExecuting
        )
        guard closing.closesSheet, let sheet = cleanupSheet else { return }
        cleanupSheet = nil
        if closing.clearsReview {
            cleanup.currentReview = nil
        }
        if let toast = CleanupToast.moved(sheet.results?.movedReceipts ?? []) {
            self.toast = toast
        }
    }

    /// Closes the results and builds fresh plans for every project that didn't fully clean, expired ones included.
    /// A stale plan is never reused: the new review appears when it is ready.
    func reviewAgain() {
        guard !cleanup.isExecuting, let results = cleanupSheet?.results else { return }
        let projects = results.retryProjects.map { stale in
            self.projects.first { $0.id == stale.id } ?? stale
        }
        cleanupSheet = nil
        cleanup.currentReview = nil
        guard !projects.isEmpty else { return }
        buildPlans(for: projects)
    }

    /// Hides `id`'s toast, leaving a newer one alone.
    func dismissToast(_ id: CleanupToast.ID) {
        if toast?.id == id { toast = nil }
    }

    /// Moves the receipts' trashed folders back where they were, off the main actor. A receipt whose every trashed
    /// folder came back is marked "Put back"; the lists are rescanned and a toast says what happened.
    func putBack(_ receipts: [CleanupReceipt]) {
        guard !isPuttingBack, !cleanup.isExecuting else { return }
        let targets = receipts.filter { $0.status != .reverted && $0.status != .emptied }
        guard !targets.isEmpty else { return }
        isPuttingBack = true
        toast = nil
        statusMessage = "Putting folders back…"

        Task { @MainActor [weak self] in
            guard let self else { return }
            let roots = Dictionary(self.projects.map { ($0.id, $0.path) }, uniquingKeysWith: { first, _ in first })
            var outcome = await PutBackOutcome.perform(on: targets, projectRoots: roots)
            for id in outcome.revertedReceiptIDs {
                do {
                    try await self.history.updateReceiptStatus(id: id, status: .reverted)
                } catch {
                    outcome = outcome.recordingFailed(receiptID: id, reason: error.localizedDescription)
                }
            }
            await self.history.reloadReceipts()
            await self.refreshDiskState()
            if outcome.restored > 0 {
                self.scan()
                if targets.contains(where: { $0.projectID.hasPrefix("devdata:") }) { self.developerData.refresh() }
            }
            self.toast = CleanupToast.putBack(outcome, receipts: targets)
            self.statusMessage = outcome.problems.isEmpty ? "Folders put back." : "Some folders couldn't be put back."
            self.isPuttingBack = false
        }
    }

    /// Selects the receipts' items that are still in the Trash in Finder.
    func showInTrash(_ receipts: [CleanupReceipt]) {
        let urls = PutBackOutcome.trashURLs(in: receipts)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if !(await self.workspace.showInTrash(urls)) {
                self.toast = CleanupToast.message("These folders are no longer in the Trash.")
            }
        }
    }

    /// Re-reads how much cleaned-up data still sits in the Trash, and the disk's free space. Called after cleanups and
    /// Put Backs, and whenever BranchSpace becomes active, since the Trash is usually emptied from Finder.
    func refreshDiskState() async {
        scanner.refreshVolumeStorage()
        diskWatcher.sample()
        if let storage = volumeStorage { trends.record(freeBytes: storage.availableBytes) }
        let receipts = history.receipts.filter { $0.status != .reverted && $0.status != .emptied }
        let bytes = await Task.detached(priority: .utility) { TrashedData.bytesStillInTrash(receipts) }.value
        if bytes != trashedBytes { trashedBytes = bytes }
    }

    /// Permanently deletes, from the Trash, the folders BranchSpace's cleanups put there — each only if it is still the
    /// very same item — and leaves the rest of the Trash alone. Their receipts become "Emptied from the Trash".
    func emptyBranchSpaceTrash() {
        guard !isEmptyingTrash, !cleanup.isExecuting, !isPuttingBack else { return }
        Task { @MainActor [weak self] in
            guard let self, let outcome = await self.deleteBranchSpaceTrash() else { return }
            self.toast = outcome.failures.isEmpty
                ? CleanupToast.message("Freed \(branchSpaceFormatBytes(outcome.freedBytes)) — BranchSpace's folders are gone from the Trash.")
                : CleanupToast.message("Freed \(branchSpaceFormatBytes(outcome.freedBytes)). \(outcome.failures.count) item\(outcome.failures.count == 1 ? "" : "s") couldn't be deleted.")
        }
    }

    /// The work behind `emptyBranchSpaceTrash`, for callers that report the result themselves. Nil when it can't run now.
    func deleteBranchSpaceTrash() async -> TrashedData.EmptyOutcome? {
        guard !isEmptyingTrash, !cleanup.isExecuting, !isPuttingBack else { return nil }
        let receipts = history.receipts.filter { $0.status != .reverted && $0.status != .emptied }
        isEmptyingTrash = true
        defer { isEmptyingTrash = false }
        let outcome = await Task.detached(priority: .userInitiated) { TrashedData.empty(receipts) }.value
        for id in outcome.emptiedReceiptIDs {
            try? await history.updateReceiptStatus(id: id, status: .emptied)
        }
        await history.reloadReceipts()
        await refreshDiskState()
        return outcome
    }

    /// Opens the review for cleaning a Developer Data target with its own commands (Pro).
    func cleanDeveloperData(_ measurement: DevDataMeasurement, level: DevDataCleanLevel) {
        guard let plan = DevDataCleaningPlan.target(measurement, level: level) else { return }
        reviewDeveloperDataCleanup(plan)
    }

    /// Opens the review for a Developer Data cleanup plan (Pro). Afterwards the map, Docker, receipts and the disk
    /// figure refresh.
    func reviewDeveloperDataCleanup(_ plan: DevDataCleaningPlan) {
        guard requirePro(.devData) else { return }
        guard devDataCleaning?.isRunning != true else { return }
        devDataCleaning = DevDataCleaningSession(plan: plan, history: history) { [weak self] session in
            self?.developerDataCleaningFinished(session)
            guard case .finished(let bytes, _) = session.state else { return }
            if session.plan.isTrash {
                AccessibilityNotification.Announcement("Moved \(branchSpaceFormatBytes(bytes)) of \(session.plan.name) to the Trash.").post()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.history.reloadReceipts()
                    self.toast = CleanupToast.moved(self.history.receipts.filter { $0.id == session.receiptID })
                }
            } else {
                AccessibilityNotification.Announcement("Freed \(branchSpaceFormatBytes(bytes)) from \(session.plan.name).").post()
            }
        }
    }

    /// After any Developer Data cleanup: the map, Docker, receipts and the disk figure refresh.
    private func developerDataCleaningFinished(_ session: DevDataCleaningSession) {
        if let target = session.plan.remeasureTargetID { developerData.remeasure(target) }
        if session.plan.isDocker {
            docker.refresh()
            developerData.remeasureDocker()
        }
        Task { @MainActor in
            await self.history.reloadReceipts()
            await self.refreshDiskState()
            self.diskWatcher.sample()
        }
    }

    /// Opens the Trash in Finder, where it can be emptied.
    func openTrash() {
        workspace.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true))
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

    private func pruneWorktreeSelection(keeping projects: [ProjectRecord]) {
        let pruned = Self.prunedSelection(worktreeSelection, keeping: projects)
        if pruned != worktreeSelection { worktreeSelection = pruned }
    }

    /// The worktree selection to keep after new results: the selected ids that still exist. Unchanged when nothing
    /// disappeared, so an unaffected selection isn't rewritten (and the table isn't invalidated).
    static func prunedSelection(_ current: Set<String>, keeping projects: [ProjectRecord]) -> Set<String> {
        guard !current.isEmpty else { return current }
        let remaining = current.intersection(projects.map(\.id))
        return remaining.count == current.count ? current : remaining
    }

    /// "Showing results from <relative time>." while idle with results, or nil when nothing has been scanned.
    private func cachedResultsStatus() -> String? {
        guard !scanner.isScanning, !projects.isEmpty, let lastScannedAt = scanner.lastScannedAt else { return nil }
        return "Showing results from \(lastScannedAt.formatted(.relative(presentation: .named)))."
    }

    private func handle(_ event: ScanController.Event) {
        defer { presenter.ingest(event, detail: statusMessage) }
        switch event {
        case .rootAccessNotSaved:
            errorMessage = "BranchSpace could not save access to this folder. Choose it again from the folder picker and try once more."
        case .rootSelected:
            selection = .overview
            worktreeSelection = []
            activitySelection = nil
        case .blockedByCleanup:
            statusMessage = "Finish the current cleanup before scanning again."
        case .started(let root):
            errorMessage = nil
            isScanningBroadRoot = false
            statusMessage = "Scanning \(AgentWorktrees.displayName(for: root))…"
            AccessibilityNotification.Announcement("Scanning \(AgentWorktrees.displayName(for: root)).").post()
        case .broadRoot:
            isScanningBroadRoot = true
            statusMessage = ScanStatusText.broadRoot
        case .progressed(let progress):
            statusMessage = statusMessage(for: progress)
        case .completed(let result, let root):
            let reclaimable = result.projects.reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
            AccessibilityNotification.Announcement(
                "Scan finished. \(result.projects.count) projects, \(branchSpaceFormatBytes(reclaimable)) reclaimable."
            ).post()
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
            pruneWorktreeSelection(keeping: result.projects)
            // Once a folder has been scanned (first run included), Pro adds agent folders; covered ones add nothing.
            Task { @MainActor [weak self] in self?.addAgentLocationsIfNeeded() }
            if result.projects.isEmpty {
                statusMessage = result.issues.isEmpty
                    ? "No projects found in \(AgentWorktrees.displayName(for: root)). Add the folder that holds them in Settings."
                    : "No readable projects found. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
            } else if result.issues.isEmpty {
                statusMessage = "Scanned \(result.projects.count) project\(result.projects.count == 1 ? "" : "s")."
            } else {
                statusMessage = "Scanned \(result.projects.count) projects. \(result.issues.count) path\(result.issues.count == 1 ? " needs" : "s need") attention."
            }
        case .cancelled(_, let restoredPrevious):
            isScanningBroadRoot = false
            pruneWorktreeSelection(keeping: scanner.projects)
            statusMessage = restoredPrevious ? "Scan canceled. Showing the previous results." : "Scan canceled."
        case .failed(let error):
            isScanningBroadRoot = false
            pruneWorktreeSelection(keeping: scanner.projects)
            errorMessage = error.localizedDescription
            statusMessage = "Scan needs attention."
        case .usageRefreshed:
            break
        case .locationAlreadyIncluded(let folder, let covering):
            toast = CleanupToast.message(folder == covering
                ? "\(AgentWorktrees.displayName(for: folder)) is already scanned."
                : "\(AgentWorktrees.displayName(for: folder)) is already scanned as part of \(AgentWorktrees.displayName(for: covering)).")
        }
    }

    private func statusMessage(for progress: ScanProgress) -> String {
        ScanStatusText.message(for: progress, rootName: root.map { AgentWorktrees.displayName(for: $0) } ?? "selected folder", isBroadRoot: isScanningBroadRoot)
            ?? statusMessage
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
            defer { isPreparingOneClickReview = false }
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

            if let review = cleanup.currentReview {
                cleanupSheet = CleanupSheet(review: review)
                oneClickReviewID = isPreparingOneClickReview ? review.id : nil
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

/// Cleaned-up data still in the Trash, from the receipts. The Trash's contents can't be listed without Full Disk Access,
/// but each receipt knows exactly where its folders went, and looking those up is allowed. Trash names repeat once the
/// Trash is emptied (a new `node_modules` lands where an old one was), so an item only counts when it is the very same
/// file: same device and inode, as Put Back requires.
enum TrashedData {
    struct Item: Equatable { let path: String; let device: Int64?; let inode: UInt64? }

    nonisolated static func bytesStillInTrash(_ receipts: [CleanupReceipt], isPresent: (Item) -> Bool = TrashedData.isPresent) -> UInt64 {
        receipts.reduce(0) { total, receipt in
            let items = receipt.results.compactMap { result -> Item? in
                if case .trashed(let path, let device, let inode) = result.outcome { return Item(path: path, device: device, inode: inode) }
                return nil
            }
            return items.contains(where: isPresent) ? total + receipt.estimatedBytes : total
        }
    }

    /// Whether the trashed item is still there and still the same file. Without a recorded identity it can't be
    /// confirmed, so it doesn't count.
    struct EmptyOutcome: Equatable {
        var emptiedReceiptIDs: [String] = []
        var freedBytes: UInt64 = 0
        var failures: [String] = []
    }

    /// Deletes the receipts' items still in the Trash, re-checking each one's identity just before. A receipt counts as
    /// emptied once none of its items is left; its bytes count as freed when something of it was deleted.
    nonisolated static func empty(
        _ receipts: [CleanupReceipt],
        isPresent: (Item) -> Bool = TrashedData.isPresent,
        remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) -> EmptyOutcome {
        var outcome = EmptyOutcome()
        for receipt in receipts {
            let items = receipt.results.compactMap { result -> Item? in
                if case .trashed(let path, let device, let inode) = result.outcome { return Item(path: path, device: device, inode: inode) }
                return nil
            }
            var deletedAny = false
            var failed = false
            // Each item is re-checked right before it's deleted, never from an earlier look.
            for item in items where isPresent(item) {
                do {
                    try remove(URL(fileURLWithPath: item.path))
                    deletedAny = true
                } catch {
                    failed = true
                    outcome.failures.append(item.path)
                }
            }
            guard deletedAny || failed else { continue }
            if !failed { outcome.emptiedReceiptIDs.append(receipt.id) }
            if deletedAny { outcome.freedBytes += receipt.estimatedBytes }
        }
        return outcome
    }

    nonisolated static func isPresent(_ item: Item) -> Bool {
        guard let device = item.device, let inode = item.inode else { return false }
        var info = stat()
        return lstat(item.path, &info) == 0 && Int64(info.st_dev) == device && UInt64(info.st_ino) == inode
    }
}

/// What a request to close cleanup sheet `requested` may do. Only the sheet on screen can be closed, never mid-run,
/// and only its own review is cleared: a stale request — a nil SwiftUI writes back after a programmatic dismissal,
/// say — never touches a newer sheet or review.
struct CleanupSheetClosing: Equatable {
    let closesSheet: Bool
    let clearsReview: Bool

    init(presented: String?, currentReview: String?, requested: String, isExecuting: Bool) {
        closesSheet = !isExecuting && presented == requested
        clearsReview = closesSheet && currentReview == requested
    }
}

// MARK: - Proactive mode: watching the disk, warning, and freeing space

extension AppModel {
    /// Starts the free-space watch and wires warnings, automatic prunes and "Free space now" to it.
    fileprivate func configureProactiveMode() {
        applyProactiveSettings()
        settings.onProactiveChange = { [weak self] in self?.applyProactiveSettings() }
        // Notifications need a real app bundle; a bare `swift run` binary has none and would crash asking.
        if Bundle.main.bundleURL.pathExtension == "app" {
            let notifier = SystemNotifier()
            let alerts = DiskAlerts(notifier: notifier)
            notifier.onAction = { [weak self] action in
                switch action {
                case .snooze: self?.diskAlerts?.snooze()
                case .cleanUp: self?.openMyMac()
                case .freeSpace, nil: self?.openRelief()
                }
            }
            diskAlerts = alerts
        }
        diskWatcher.onReading = { [weak self] reading in self?.diskReading(reading) }
        if settings.watchesDisk { diskWatcher.start() }
        developerData.onScanned = { [weak self] measurements in
            self?.recordDeveloperDataSizes(measurements)
            Task { await self?.refreshInUse() }
        }
        // An app that opens or quits changes what can be cleaned, and the plan says so right away.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refreshInUse() }
            }
        }
        diskAlerts?.growthSummary = { [weak self] in
            guard let self else { return nil }
            let names = Dictionary(self.developerData.measurements.map { ($0.id, $0.target.name) }, uniquingKeysWith: { first, _ in first })
            return DevDataGrowth.summary(self.developerData.growth, names: names)
        }
    }

    /// Records each target's size after a scan and works out what grew this week.
    private func recordDeveloperDataSizes(_ measurements: [DevDataMeasurement]) {
        let now = Date()
        let sizes = Dictionary(measurements.map { ($0.id, $0.onDiskBytes) }, uniquingKeysWith: { first, _ in first })
        Task { @MainActor [weak self] in
            guard let self else { return }
            let samples = await self.history.devDataSizes(since: now.addingTimeInterval(-8 * 86_400))
            self.developerData.growth = DevDataGrowth.deltas(samples: samples, current: sizes, now: now)
            try? await self.history.saveDevDataSizes(sizes, at: now)
        }
    }

    /// Applies the thresholds and the on/off switch from Settings.
    fileprivate func applyProactiveSettings() {
        diskWatcher.lowGB = settings.lowThresholdGB
        diskWatcher.criticalGB = settings.criticalThresholdGB
        if settings.watchesDisk { diskWatcher.start() } else { diskWatcher.stop() }
        configureSmartScan()
    }

    private func diskReading(_ reading: DiskWatcher.Reading) {
        trends.record(freeBytes: reading.storage.availableBytes)
        if let alerts = diskAlerts { Task { await alerts.handle(reading) } }
        // The first time the disk gets low, look at what could be freed, so the answer is ready when it's wanted.
        if reading.level > reading.previousLevel, reading.level >= .low { warmReliefData() }
        if reading.level >= .critical { autoPruneIfDue() }
    }

    /// Loads the daily histories and records Docker's build cache and app launches whenever they're read.
    private func configureTrends() {
        docker.onLoaded = { [weak self] inventory in self?.trends.record(dockerCacheBytes: inventory.buildCache.totalBytes) }
        mac.onAppsRead = { [weak self] inventory in
            let used = Dictionary(inventory.apps.compactMap { app in app.lastUsed.map { (app.url.path, $0) } }, uniquingKeysWith: { first, _ in first })
            self?.trends.record(appsLastUsed: used)
        }
        Task { await trends.reload() }
    }

    /// Measures Developer Data and Docker if they're stale, so "Free space now" has figures to show.
    func warmReliefData() {
        developerData.refreshIfStale()
        docker.refreshIfStale()
    }

    // MARK: Menu bar

    /// Whether the menu bar item shows: when it's switched on, and whenever the disk is low (or free space is pinned),
    /// because the warning needs somewhere to live.
    var showsMenuBarItem: Bool {
        settings.showsMenuBarExtra
            || (settings.watchesDisk && (diskWatcher.level != .ok || settings.pinsFreeSpaceInMenuBar))
    }

    // MARK: Free space now

    /// Everything worth freeing, ranked, from what BranchSpace has already measured.
    var reliefSuggestions: [ReliefSuggestion] {
        ReliefPlanner.plan(ReliefInputs(
            measurements: developerData.measurements,
            docker: docker.inventory,
            projects: projects,
            trashedBytes: trashedBytes,
            memory: developerData.memory,
            level: max(diskWatcher.level, .low)
        ))
    }

    /// Opens "Free space now", bringing the window forward (or back, if it was closed) first.
    func openRelief() {
        relief.present()
        warmReliefData()
        Task { await refreshDiskState() }
        NSApp.activate()
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }

    /// Runs the chosen suggestions one after another (Pro): prunes and Docker first, emptying the Trash last.
    func freeSpaceNow(selection: Set<String>) {
        guard isPro else {
            // Two sheets can't be up at once: close this one, then show what Pro adds.
            relief.dismiss()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                self?.paywall = .freeSpace
            }
            return
        }
        let chosen = reliefSuggestions
            .filter { selection.contains($0.id) && $0.runsInBatch }
            .sorted { ($0.kind == .emptyTrash ? 1 : 0) < ($1.kind == .emptyTrash ? 1 : 0) }
        let steps = chosen.compactMap(reliefStep(for:))
        guard !steps.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.relief.run(steps, availableBefore: self.diskWatcher.storage?.availableBytes, history: self.history)
            await self.history.reloadReceipts()
            await self.refreshDiskState()
        }
    }

    /// Opens the usual review for these worktrees' rebuildable folders (free): nothing moves until it's confirmed there.
    func reviewReliefFolders(projectIDs: [String]) {
        let selected = projectIDs.compactMap { presenter.snapshot.projectsByID[$0] }
        guard !selected.isEmpty else { return }
        relief.dismiss()
        Task { @MainActor [weak self] in
            // Let the sheet close first: two sheets can't be up at once.
            try? await Task.sleep(for: .milliseconds(350))
            self?.buildPlans(for: selected)
        }
    }

    /// Shows a Developer Data target in the Developer Data section.
    func openDeveloperData(target id: String) {
        relief.dismiss()
        selection = .developerData
        developerData.selection = id
    }

    private func reliefStep(for suggestion: ReliefSuggestion) -> ReliefStep? {
        switch suggestion.kind {
        case .prune(let id), .trash(let id):
            guard let measurement = developerData.measurements.first(where: { $0.id == id }),
                  let plan = DevDataCleaningPlan.target(measurement, level: .keepInUse) else { return nil }
            return cleaningStep(plan, id: suggestion.id)
        case .simulatorRuntimes:
            guard let measurement = developerData.measurements.first(where: { $0.target.probe == .simulatorRuntimes }),
                  let plan = DevDataCleaningPlan.target(measurement, level: .keepInUse) else { return nil }
            return cleaningStep(plan, id: suggestion.id)
        case .dockerBuildCache:
            return cleaningStep(.dockerBuildCache(everything: false, estimatedBytes: suggestion.bytes), id: suggestion.id)
        case .dockerImages:
            guard let inventory = docker.inventory,
                  let plan = DevDataCleaningPlan.dockerImages(inventory.allNames(of: inventory.unusedImages)) else { return nil }
            return cleaningStep(plan, id: suggestion.id)
        case .emptyTrash:
            return ReliefStep(id: suggestion.id, title: suggestion.title, how: "Deleted from the Trash", doing: "Deleting from the Trash…") { [weak self] in
                guard let outcome = await self?.deleteBranchSpaceTrash() else { return .skipped("A cleanup is running.") }
                if outcome.freedBytes == 0, !outcome.failures.isEmpty {
                    return .failed("\(outcome.failures.count) item\(outcome.failures.count == 1 ? "" : "s") couldn't be deleted.")
                }
                return .freed(outcome.freedBytes)
            }
        case .folders, .restart, .openTarget:
            return nil
        }
    }

    /// One Developer Data cleanup as a step: run without its sheet (the caller already showed what it does), through
    /// the same session as everywhere — receipt first, in-use check, measured afterwards.
    func cleaningStep(_ plan: DevDataCleaningPlan, id: String) -> ReliefStep {
        plan.reliefStep(id: id) { [weak self] in
            guard let self else { return .failed("BranchSpace was closed.") }
            let session = DevDataCleaningSession(plan: plan, history: self.history) { [weak self] finished in
                self?.developerDataCleaningFinished(finished)
            }
            if case .review(let reason?) = session.state { return .skipped(reason) }
            await session.runAndWait()
            switch session.state {
            case .finished(let bytes, let problem):
                // The Empty Trash step that may follow must see this run's receipt.
                if plan.isTrash { await self.history.reloadReceipts() }
                if let problem { return .partly(bytes: bytes, moved: plan.isTrash, reason: problem) }
                return plan.isTrash ? .moved(bytes) : .freed(bytes)
            case .failed(let message): return .failed(message)
            default: return .failed("It didn't finish.")
            }
        }
    }

    // MARK: Automatic prunes (Pro)

    /// When the disk is critical, runs the safe cache prunes by itself: only targets marked automatable, only the prune
    /// that keeps what's in use, at most once per target every six hours.
    private func autoPruneIfDue() {
        guard isPro, settings.autoPrunes, !isAutopilotPaused(), autoPruner.mayAttempt, devDataCleaning?.isRunning != true, relief.phase != .running else { return }
        Task { @MainActor [weak self] in await self?.runAutoPrune() }
    }

    /// Autopilot's weekly safe clean, checked every 10 minutes and on each Smart Scan: the very same prunes as above,
    /// whatever the free space, from Sunday 03:00 once the Mac is idle. Never project folders, apps or Docker volumes.
    func weeklySafeCleanIfDue(now: Date = Date()) {
        guard isPro, settings.weeklySafeClean, !isAutopilotPaused(now) else { return }
        guard WeeklySafeClean.lastRun() != nil else { return WeeklySafeClean.arm(now: now) }
        guard WeeklySafeClean.isDue(lastRun: WeeklySafeClean.lastRun(), now: now, idleSeconds: Self.idleSeconds()),
              autoPruner.mayAttempt, devDataCleaning?.isRunning != true, relief.phase != .running else { return }
        WeeklySafeClean.arm(now: now)
        Task { @MainActor [weak self] in await self?.runAutoPrune() }
    }

    private func runAutoPrune() async {
        #if DEBUG
        // A QA run against a fixture never cleans this Mac's real caches by itself.
        if ScanDebugOptions.rootOverride != nil { return }
        #endif
        // The map is only measured when someone looks at it; measure it now so the prunes are worth their while.
        await developerData.refreshAndWait()
        let candidates = developerData.measurements.map(ReliefCandidate.init)
        let outcome = await autoPruner.run(candidates) { [weak self] candidate in
            guard let self,
                  let measurement = self.developerData.measurements.first(where: { $0.id == candidate.id }),
                  var plan = DevDataCleaningPlan.target(measurement, level: .keepInUse) else { return nil }
            plan.receiptID = CareRecovery.autopilotPrefix + plan.receiptID
            return self.cleaningStep(plan, id: "auto-\(candidate.id)")
        }
        guard outcome.didAnything else { return }
        lastAutoPrune = (outcome, Date())
        await refreshDiskState()
        if let alerts = diskAlerts {
            await alerts.reportAutoPrune(
                freedBytes: outcome.freedBytes, names: outcome.pruned,
                remainingLevel: diskWatcher.level, availableBytes: diskWatcher.storage?.availableBytes ?? 0
            )
        }
    }
}
