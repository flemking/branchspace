import AppKit
import Foundation
import Observation
import DeveloperData

/// What the Apps section lists.
enum AppsFilter: Hashable {
    case all
    /// Big apps not used in a while.
    case unused
    case leftovers
    case installers
    /// One app, selected.
    case app(String)

    var title: String {
        switch self {
        case .all, .app: "All Apps"
        case .unused: "Not Used Lately"
        case .leftovers: "Leftovers"
        case .installers: "Installers"
        }
    }
}

/// The whole-Mac picture behind My Mac and Apps: one walk of the disk (where the space goes, and rebuildable project
/// folders wherever they are) and the installed apps with their data. Both run in the background and never change
/// anything.
@MainActor
@Observable
final class MacOverviewController {
    private(set) var map: DiskMap?
    private(set) var inventory: AppInventory?
    private(set) var progress: DiskMapProgress?
    private(set) var isScanning = false
    private(set) var isReadingApps = false
    private(set) var lastScannedAt: Date?
    /// Apps running now, by bundle path, so they're never suggested.
    private(set) var runningApps: Set<String> = []
    /// The Apps section's filter and selection.
    var appsFilter: AppsFilter = .all
    var appSelection = Set<String>()
    /// What My Mac's Clean Up runs; nil until you change it, so the default follows the plan as it fills in.
    var planSelection: Set<String>?
    /// Set when Clean Up included idle projects: their review opens once the run's sheet closes.
    var pendingProjectReview = false

    /// Called when a walk of the disk finishes, so the badge and reminders can be updated.
    var onFinished: (() -> Void)?
    /// Called after the apps are read (the app-usage history records their last-used days).
    var onAppsRead: ((AppInventory) -> Void)?
    private var loopTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var appsTask: Task<Void, Never>?
    /// Folders you chose to scan: macOS already allowed reading them, so the folders holding them are walked too.
    var allowedLocations: [URL] = []
    /// Whether BranchSpace has Full Disk Access. Without it, privacy-protected folders aren't walked.
    private(set) var hasFullDiskAccess = DiskMapScanner.hasFullDiskAccess()

    private let mapScanner: @Sendable ([URL], @escaping @Sendable (DiskMapProgress) -> Void) async throws -> DiskMap
    private let appScanner: @Sendable ([URL]) -> AppInventory
    /// A fresh map is reused for this long unless the user asks again: the walk reads every file.
    static let freshness: TimeInterval = 30 * 60

    init(
        mapScanner: @escaping @Sendable ([URL], @escaping @Sendable (DiskMapProgress) -> Void) async throws -> DiskMap = { allowed, progress in
            try await DiskMapScanner(skipping: DiskMapScanner.privacyProtectedPaths(allowed: allowed)).scan(progress: progress)
        },
        appScanner: @escaping @Sendable ([URL]) -> AppInventory = { allowed in
            AppInventoryScanner(protected: DiskMapScanner.privacyProtectedPaths(allowed: allowed)).scan()
        }
    ) {
        self.mapScanner = mapScanner
        self.appScanner = appScanner
    }

    var hasResults: Bool { map != nil || inventory != nil }

    func refreshIfStale(now: Date = Date()) {
        refreshRunningApps()
        if let last = lastScannedAt, now.timeIntervalSince(last) < Self.freshness, map != nil { return }
        guard !isScanning else { return }
        refresh()
    }

    /// Walks the disk and reads the apps again.
    func refresh() {
        scanTask?.cancel()
        isScanning = true
        progress = nil
        hasFullDiskAccess = DiskMapScanner.hasFullDiskAccess()
        refreshApps()
        let scan = mapScanner
        let allowed = allowedLocations
        let owner = self
        scanTask = Task {
            let result = try? await Task.detached(priority: .utility) {
                try await scan(allowed) { progress in Task { @MainActor in owner.progress = progress } }
            }.value
            guard !Task.isCancelled else { return }
            if let result { owner.map = result }
            owner.lastScannedAt = Date()
            owner.isScanning = false
            owner.progress = nil
            owner.onFinished?()
        }
    }

    /// Measures by itself: once shortly after launch, then every `interval`.
    func startSmartScan(every interval: TimeInterval, firstAfter delay: TimeInterval, run: @escaping @MainActor () -> Void) {
        loopTask?.cancel()
        loopTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            while !Task.isCancelled {
                run()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func stopSmartScan() {
        loopTask?.cancel()
        loopTask = nil
    }

    /// Reads the installed apps again (quick), e.g. after an uninstall.
    func refreshApps() {
        appsTask?.cancel()
        isReadingApps = true
        refreshRunningApps()
        let scan = appScanner
        let allowed = allowedLocations
        let owner = self
        appsTask = Task {
            let inventory = await Task.detached(priority: .utility) { scan(allowed) }.value
            guard !Task.isCancelled else { return }
            owner.inventory = inventory
            owner.isReadingApps = false
            owner.onAppsRead?(inventory)
        }
    }

    func cancel() {
        scanTask?.cancel()
        isScanning = false
        progress = nil
    }

    func refreshRunningApps() {
        runningApps = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.standardizedFileURL.path })
    }

    // MARK: - Apps

    func apps(for filter: AppsFilter, now: Date = Date()) -> [InstalledApp] {
        guard let apps = inventory?.apps else { return [] }
        switch filter {
        case .all, .app: return apps
        case .unused:
            return apps.filter { app in
                guard app.totalBytes >= MacCleanupPlanner.appMinimumBytes, !runningApps.contains(app.url.path) else { return false }
                return (app.idleDays(now: now) ?? .max) >= MacCleanupPlanner.idleDays
            }
        case .leftovers, .installers: return []
        }
    }

    func isRunning(_ app: InstalledApp) -> Bool { runningApps.contains(app.url.standardizedFileURL.path) }

    /// Moves the chosen apps and their Library data, or leftover folders and installers, to the Trash with Finder's
    /// own Put Back. Running apps are refused. Returns what moved and what didn't.
    func moveToTrash(_ urls: [URL]) async -> (moved: [URL], failed: [(URL, String)]) {
        refreshRunningApps()
        var moved: [URL] = []
        var failed: [(URL, String)] = []
        for url in urls {
            if runningApps.contains(url.standardizedFileURL.path) {
                failed.append((url, "It's open. Quit it first."))
                continue
            }
            do {
                let result = try await NSWorkspace.shared.recycle([url])
                if result[url] != nil { moved.append(url) } else { failed.append((url, "Finder didn't move it.")) }
            } catch {
                failed.append((url, error.localizedDescription))
            }
        }
        return (moved, failed)
    }

    /// Forgets uninstalled apps right away, so the list updates before the next read finishes.
    func forget(_ urls: [URL]) {
        guard let inventory else { return }
        let gone = Set(urls.map(\.standardizedFileURL.path))
        self.inventory = AppInventory(
            apps: inventory.apps.filter { !gone.contains($0.url.standardizedFileURL.path) },
            leftovers: inventory.leftovers.filter { !gone.contains($0.url.standardizedFileURL.path) },
            installers: inventory.installers.filter { !gone.contains($0.url.standardizedFileURL.path) },
            scannedAt: inventory.scannedAt)
        appSelection.subtract(gone)
    }
}
