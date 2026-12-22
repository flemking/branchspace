import AppKit
import Foundation
import DeveloperData

/// My Mac and Apps: the whole-disk plan, and acting on its rows.
extension AppModel {
    /// One plan for the whole Mac, from everything measured so far. Cheap: no I/O.
    var macPlan: MacPlan {
        MacCleanupPlanner.plan(MacPlanInputs(
            map: mac.map,
            inventory: mac.inventory,
            measurements: developerData.measurements,
            docker: docker.inventory,
            projects: projects,
            locations: scannedLocations,
            runningApps: mac.runningApps,
            inUse: mac.inUse
        ))
    }

    // MARK: What's in use

    /// Works out which Developer Data targets something is using, so the plan says so before Clean Up rather than after.
    func refreshInUse() async {
        let targets = developerData.measurements.filter { $0.target.cleaning != .informational && $0.target.probe != .docker }
        let checks = targets.map { measurement in
            // A Trash target is picked item by item, and each item in use is already marked to stay.
            let isTrash = if case .trash = measurement.target.cleaning { true } else { false }
            return (id: measurement.id, names: measurement.target.inUseProcesses, paths: isTrash ? [] : measurement.locations)
        }
        let found = await Task.detached(priority: .utility) {
            let processes = LibprocRunningProcesses().processes() ?? []
            return Dictionary(uniqueKeysWithValues: checks.compactMap { check in
                InUseGuard.user(names: check.names, paths: check.paths, processes: processes).map { (check.id, $0) }
            })
        }.value
        let next = found.mapValues { TargetInUse(name: $0.appName ?? $0.name, canQuit: Self.app(named: $0.appName) != nil) }
        if next != mac.inUse { mac.inUse = next }
    }

    /// The running app with windows whose bundle has this name ("Google Chrome").
    private static func app(named name: String?) -> NSRunningApplication? {
        guard let name else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && $0.bundleURL?.deletingPathExtension().lastPathComponent == name
        }
    }

    /// Asks the app using a target to quit, as ⌘Q would (it can still ask you to save), and waits for it. Returns
    /// whether it's gone.
    @discardableResult
    func quitApp(using targetID: String) async -> Bool {
        guard let user = mac.inUse[targetID], user.canQuit, let app = Self.app(named: user.name) else { return false }
        app.terminate()
        for _ in 0..<60 where !app.isTerminated { try? await Task.sleep(for: .milliseconds(250)) }
        // Its helpers end a moment after it does.
        if app.isTerminated { try? await Task.sleep(for: .seconds(1)) }
        await refreshInUse()
        return mac.inUse[targetID] == nil
    }

    /// From Done: quits the app that kept a target from being cleaned, then cleans it.
    func quitAndClean(targetID: String) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let name = self.mac.inUse[targetID]?.name ?? "The app"
            guard await self.quitApp(using: targetID) else {
                self.toast = CleanupToast.message("\(name) is still open, so nothing was changed.")
                return
            }
            let id = "devdata-\(targetID)"
            if self.relief.rows.contains(where: { $0.id == id }) {
                self.rerunCleanUpStep(id)
            } else if let measurement = self.developerData.measurements.first(where: { $0.id == targetID }),
                      let plan = DevDataCleaningPlan.target(measurement, level: measurement.oneClickLevel) {
                await self.relief.add(self.cleaningStep(plan, id: id))
                await self.history.reloadReceipts()
                await self.refreshDiskState()
            }
        }
    }

    /// The locations that are actually scanned (Free scans the first only).
    var scannedLocations: [URL] {
        let locked = Set(lockedLocations.map(\.standardizedFileURL.path))
        return locations.filter { !locked.contains($0.standardizedFileURL.path) }
    }

    /// Opens System Settings at Full Disk Access, so BranchSpace can measure privacy-protected folders too.
    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Where the used space goes, once the disk has been walked.
    var diskBreakdown: DiskBreakdown? {
        guard let map = mac.map, let storage = volumeStorage else { return nil }
        return DiskBreakdown.make(map: map, measurements: developerData.measurements, usedBytes: storage.usedBytes)
    }

    /// Measures everything My Mac shows that's stale: the disk walk, apps, Developer Data and Docker.
    func refreshMac(force: Bool = false) {
        // Only folders actually scanned count as allowed: a locked (Free) location was never read.
        mac.allowedLocations = scannedLocations
        if force {
            mac.refresh()
            developerData.refresh()
            docker.refresh()
        } else {
            mac.refreshIfStale()
            developerData.refreshIfStale()
            docker.refreshIfStale()
        }
        Task {
            await refreshDiskState()
            await refreshInUse()
        }
    }

    /// Runs a plan row's action. Each one opens the screen that shows exactly what will change before anything does.
    func perform(_ action: MacPlanAction) {
        switch action {
        case .worktrees:
            worktreeFilter = .all
            selection = .worktrees
        case .addLocations(let urls):
            if root == nil, let first = urls.first {
                selectRoot(first)
                if urls.count > 1 { addLocations(Array(urls.dropFirst())) }
            } else {
                addLocations(urls)
            }
            selection = .worktrees
        case .cleanDeveloperData(let id):
            openDeveloperData(target: id)
            if let measurement = developerData.measurements.first(where: { $0.id == id }) {
                cleanDeveloperData(measurement, level: measurement.oneClickLevel)
            }
        case .showDeveloperData(let id):
            openDeveloperData(target: id)
        case .docker:
            selection = .docker
        case .openTrash:
            openTrash()
        case .apps(let filter):
            // The Apps page opens that part (or focuses that app) without ticking anything.
            mac.appsFilter = filter
            selection = .apps
        case .reveal(let url):
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: Clean Up

    /// What Clean Up runs right now: your own choice once you've changed it, otherwise the safe rows.
    var macSelection: Set<String> {
        let plan = macPlan
        let available = Set(plan.items.filter(\.runsInOneClick).map(\.id))
        return (mac.planSelection ?? plan.defaultSelection).intersection(available)
    }

    func toggleMacSelection(_ id: String) {
        var next = macSelection
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        mac.planSelection = next
    }

    /// Selects every row of a tier that Clean Up can run, or clears them when they're all selected already.
    func toggleMacTier(_ tier: MacPlanTier) {
        let ids = Set(macPlan.items(in: tier).filter(\.runsInOneClick).map(\.id))
        var next = macSelection
        if ids.isSubset(of: next) { next.subtract(ids) } else { next.formUnion(ids) }
        mac.planSelection = next
    }

    /// Runs everything selected, one after another, in the Free Space sheet: cache prunes and Docker with the tools' own
    /// commands, apps, leftovers and installers to the Trash. Idle projects' folders open their review when it closes,
    /// because source folders only ever move after their Git check is shown.
    func cleanUpMac() {
        let items = macPlan.selectedItems(macSelection)
        guard !items.isEmpty else { return }
        var steps: [ReliefStep] = []
        var needsPro = false
        var reviewsProjects = false
        var opensLast: String?
        for item in items {
            switch item.action {
            case .cleanDeveloperData(let id):
                needsPro = true
                guard let measurement = developerData.measurements.first(where: { $0.id == id }),
                      let plan = DevDataCleaningPlan.target(measurement, level: measurement.oneClickLevel) else { continue }
                steps.append(cleaningStep(plan, id: item.id))
            case .docker:
                needsPro = true
                guard let inventory = docker.inventory else { continue }
                if inventory.buildCache.reclaimableBytes > 0 {
                    steps.append(cleaningStep(.dockerBuildCache(everything: false, estimatedBytes: inventory.buildCache.reclaimableBytes), id: "docker-build-cache"))
                }
                if let plan = DevDataCleaningPlan.dockerImages(inventory.allNames(of: inventory.unusedImages)) {
                    steps.append(cleaningStep(plan, id: "docker-images"))
                }
            case .worktrees:
                reviewsProjects = true
                opensLast = item.title
            case .apps(let filter):
                steps.append(appsStep(filter, title: item.title, id: item.id))
            case .addLocations, .showDeveloperData, .openTrash, .reveal:
                continue
            }
        }
        guard !needsPro || isPro else {
            paywall = .freeSpace
            return
        }
        mac.pendingProjectReview = reviewsProjects
        guard !steps.isEmpty else {
            if reviewsProjects { reviewIdleProjects() }
            return
        }
        relief.present()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.relief.run(steps, availableBefore: self.volumeStorage?.availableBytes, opensLast: opensLast, history: self.history)
            await self.history.reloadReceipts()
            self.mac.planSelection = nil
            await self.refreshDiskState()
            await self.refreshInUse()
            self.mac.refreshApps()
            self.updateDockBadge()
        }
    }

    /// Runs one skipped or failed Clean Up step again, from Done.
    func rerunCleanUpStep(_ id: String) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.relief.rerun(id)
            await self.history.reloadReceipts()
            await self.refreshDiskState()
        }
    }

    /// Runs every Developer Data target that can be cleaned, keeping what's in use, one after another (Pro).
    func cleanAllDeveloperData() {
        cleanDeveloperData(ids: DevDataSelection.defaultSelection(developerData.measurements))
    }

    /// Runs the chosen Developer Data targets, keeping what's in use, one after another in the Free Space sheet (Pro).
    /// "Your data" is never run, whatever the ids say.
    func cleanDeveloperData(ids: Set<String>) {
        let measurements = developerData.measurements.filter { ids.contains($0.id) && DevDataSelection.isCleanable($0) }
        let steps = measurements.compactMap { measurement -> ReliefStep? in
            guard let plan = DevDataCleaningPlan.target(measurement, level: measurement.oneClickLevel) else { return nil }
            return cleaningStep(plan, id: "devdata-\(measurement.id)")
        }
        guard !steps.isEmpty else { return }
        guard isPro else {
            paywall = .freeSpace
            return
        }
        relief.present()
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.relief.run(steps, availableBefore: self.volumeStorage?.availableBytes, history: self.history)
            await self.history.reloadReceipts()
            self.developerData.cleanChoice = nil
            await self.refreshDiskState()
            self.updateDockBadge()
        }
    }

    /// From Done: opens the review that empties a cache its own prune kept.
    func reviewEmptying(targetID: String) {
        guard let measurement = developerData.measurements.first(where: { $0.id == targetID }) else { return }
        relief.dismiss()
        Task { @MainActor [weak self] in
            // Two sheets can't be up at once.
            try? await Task.sleep(for: .milliseconds(350))
            self?.cleanDeveloperData(measurement, level: .everything)
        }
    }

    // MARK: Running in the background

    /// BranchSpace opens at login and stays in the menu bar, so it's always there to watch.
    var runsInBackground: Bool { settings.opensAtLogin && settings.showsMenuBarExtra && settings.watchesDisk }

    /// One switch for everything that makes BranchSpace work by itself: open at login, stay in the menu bar, watch free
    /// space, measure every few hours, and prune caches weekly while the Mac is idle.
    func keepRunning() {
        settings.showsMenuBarExtra = true
        settings.watchesDisk = true
        settings.smartScan = true
        settings.cleanupReminders = true
        settings.weeklySafeClean = true
        settings.setOpensAtLogin(true)
        Task { await diskAlerts?.askPermission() }
    }

    // MARK: Smart Scan

    /// What Clean Up would give back with nothing changed: the safe rows.
    var readyToCleanBytes: UInt64 {
        let plan = macPlan
        return plan.selectedBytes(plan.defaultSelection)
    }

    /// Starts or stops measuring in the background, and keeps the Dock badge in step with the setting.
    func configureSmartScan() {
        mac.onFinished = { [weak self] in self?.smartScanFinished() }
        if settings.smartScan {
            mac.startSmartScan(every: 6 * 3600, firstAfter: 15) { [weak self] in
                self?.refreshMac()
                self?.weeklySafeCleanIfDue()
            }
        } else {
            mac.stopSmartScan()
        }
        updateDockBadge()
    }

    /// After a walk: once Developer Data has its figures too, update the badge and maybe say what's ready.
    private func smartScanFinished() {
        Task { @MainActor [weak self] in
            for _ in 0..<60 {
                guard let self, self.developerData.isScanning || self.docker.isLoading else { break }
                try? await Task.sleep(for: .seconds(2))
            }
            guard let self else { return }
            await self.refreshInUse()
            self.updateDockBadge()
            await self.remindToCleanIfWorthIt()
        }
    }

    func updateDockBadge() {
        let bytes = readyToCleanBytes
        NSApp.dockTile.badgeLabel = settings.showsCleanupBadge && bytes >= 1_000_000_000
            ? "\(Int((Double(bytes) / 1_000_000_000).rounded())) GB"
            : nil
    }

    /// A notification when a lot is safe to clean: at most every three days, never while BranchSpace is in front.
    private func remindToCleanIfWorthIt(now: Date = Date()) async {
        guard settings.smartScan, settings.cleanupReminders, !isAutopilotPaused(now), let alerts = diskAlerts, !NSApp.isActive else { return }
        let bytes = readyToCleanBytes
        guard bytes >= 5_000_000_000 else { return }
        let key = "BranchSpace.lastCleanupReminder"
        let last = UserDefaults.standard.double(forKey: key)
        guard now.timeIntervalSince1970 - last > 3 * 86_400 else { return }
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: key)
        await alerts.remindToClean(DiskAlert(
            title: "\(branchSpaceFormatBytes(bytes)) is ready to clean",
            body: "Caches, old builds and Docker leftovers that rebuild by themselves. Nothing of yours is touched.",
            offersActions: true,
            isCleanupReminder: true))
    }

    /// Brings the window forward on My Mac (from a notification or the menu bar).
    func openMyMac() {
        relief.dismiss()
        selection = .myMac
        NSApp.activate()
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }

    /// Opens the review of idle projects' rebuildable folders (the review shows each Git check before anything moves).
    func reviewIdleProjects() {
        mac.pendingProjectReview = false
        let idle = projects.filter { ($0.state == .dormant || $0.state == .recent) && $0.reclaimableBytes > 0 }
        guard !idle.isEmpty else { return }
        buildPlans(for: idle)
    }

    /// One Apps row as a Clean Up step: what it lists moves to the Trash.
    private func appsStep(_ filter: AppsFilter, title: String, id: String) -> ReliefStep {
        ReliefStep(id: id, title: title, how: "In the Trash · Put Back works", doing: "Moving to the Trash…") { [weak self] in
            guard let self, let inventory = self.mac.inventory else { return .skipped("Apps weren't read yet.") }
            let apps: [InstalledApp]
            var leftovers: [AppLeftover] = []
            var installers: [DownloadedInstaller] = []
            switch filter {
            case .app(let appID): apps = inventory.apps.filter { $0.id == appID }
            case .leftovers: apps = []; leftovers = inventory.leftovers
            case .installers: apps = []; installers = inventory.installers
            case .all, .unused: apps = []
            }
            let outcome = await self.trash(apps: apps, leftovers: leftovers, installers: installers)
            if outcome.movedBytes == 0, let first = outcome.failed.first { return .failed(first.1) }
            return .moved(outcome.movedBytes)
        }
    }

    // MARK: Apps

    /// Moves apps (with the data they keep in your Library), leftover folders or installers to the Trash, then says what
    /// happened. Finder's Put Back restores each one.
    func moveToTrash(apps: [InstalledApp] = [], leftovers: [AppLeftover] = [], installers: [DownloadedInstaller] = []) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await self.trash(apps: apps, leftovers: leftovers, installers: installers)
            if outcome.failed.isEmpty {
                toast = CleanupToast.message("Moved \(branchSpaceFormatBytes(outcome.movedBytes)) to the Trash. Put Back from the Trash in Finder; the space comes back when you empty it.")
            } else {
                let names = outcome.failed.prefix(3).map { "\($0.0.deletingPathExtension().lastPathComponent): \($0.1)" }.joined(separator: "\n")
                toast = CleanupToast.message(outcome.movedBytes == 0 ? "Nothing moved.\n\(names)" : "Moved \(branchSpaceFormatBytes(outcome.movedBytes)); \(outcome.failed.count) stayed.\n\(names)")
            }
            mac.refreshApps()
            await refreshDiskState()
        }
    }

    /// Moves them to the Trash: each app first, and its data only if the app itself moved (an open app stays whole).
    func trash(apps: [InstalledApp], leftovers: [AppLeftover], installers: [DownloadedInstaller]) async -> (movedBytes: UInt64, failed: [(URL, String)]) {
        var moved: [URL] = []
        var bytes: UInt64 = 0
        var failed: [(URL, String)] = []
        for app in apps {
            let result = await mac.moveToTrash([app.url])
            guard !result.moved.isEmpty else {
                failed += result.failed
                continue
            }
            moved += result.moved
            bytes += app.bundleBytes
            let data = await mac.moveToTrash(app.dataLocations.map(\.url))
            moved += data.moved
            failed += data.failed
            let movedData = Set(data.moved.map(\.path))
            bytes += app.dataLocations.filter { movedData.contains($0.url.path) }.reduce(0) { $0 + $1.bytes }
        }
        let sizes = Dictionary(leftovers.map { ($0.url.path, $0.bytes) } + installers.map { ($0.url.path, $0.bytes) }, uniquingKeysWith: { first, _ in first })
        let others = await mac.moveToTrash(leftovers.map(\.url) + installers.map(\.url))
        moved += others.moved
        failed += others.failed
        bytes += others.moved.reduce(0) { $0 + (sizes[$1.path] ?? 0) }
        mac.forget(moved)
        return (bytes, failed)
    }
}
