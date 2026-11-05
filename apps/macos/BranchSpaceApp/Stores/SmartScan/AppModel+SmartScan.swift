import AppKit
import Foundation
import ProServices

/// Smart Scan: one button that looks at projects, caches, Docker and the Trash together, and one that cleans what's
/// checked. It runs the same steps as "Free space now" and the same project review as Clean Up — nothing new is
/// trusted with your files, it's just all in one place.
extension AppModel {
    // MARK: What it found

    /// The tiles, from everything measured so far.
    var smartScanGroups: [SmartScanGroup] { SmartScanPlan.groups(from: reliefSuggestions) }

    /// A quick running total while the scan streams in, read from the paced figures, not the raw scan.
    var smartScanLiveBytes: UInt64 {
        let caches = developerData.measurements
            .filter { ($0.target.automatable && $0.target.probe == nil) || DevDataTrashing.isSafe($0.target) }
            .reduce(UInt64(0)) { $0 + $1.freeableBytes }
        let projects = presenter.snapshot.rows
            .filter { $0.state == .dormant || $0.state == .recent }
            .reduce(UInt64(0)) { $0 + $1.reclaimableBytes }
        let docker = (docker.inventory?.buildCache.reclaimableBytes ?? 0) + (docker.inventory?.unusedImageBytes ?? 0)
        return caches + projects + docker
    }

    /// Whether this edition can clean a tile. Trash is always free; the rest follow the existing Pro gates.
    func isUnlocked(_ kind: SmartScanGroup.Kind) -> Bool {
        switch kind {
        case .projects: license.canUseOneClickCleanUp
        case .caches, .docker: isPro
        case .trash: true
        }
    }

    func proGate(for kind: SmartScanGroup.Kind) -> ProGate {
        kind == .projects ? .oneClickCleanUp : .freeSpace
    }

    func isSmartChecked(_ kind: SmartScanGroup.Kind) -> Bool {
        isUnlocked(kind) && smartScan.isChecked(kind)
    }

    /// Checks or unchecks a tile; a locked one shows what Pro adds instead.
    func toggleSmartGroup(_ kind: SmartScanGroup.Kind) {
        guard isUnlocked(kind) else {
            paywall = proGate(for: kind)
            return
        }
        smartScan.setChecked(kind, !smartScan.isChecked(kind))
    }

    /// What Clean would give back with the tiles checked now.
    var smartSelectedBytes: UInt64 {
        smartScanGroups.filter { isSmartChecked($0.kind) }.reduce(0) { $0 + $1.bytes }
    }

    /// True while any part of a scan is still measuring.
    var isSmartScanBusy: Bool { isScanning || developerData.isScanning || docker.isLoading }

    // MARK: Scanning

    /// Looks at everything at once. A quiet scan (at launch, the daily check) doesn't take over the screen; it shows its
    /// results only if the start screen is up, and may send a reminder.
    func runSmartScan(quiet: Bool = false) {
        guard smartScan.phase != .cleaning else { return }
        if quiet, smartScan.phase == .scanning || smartScan.isQuietScanning { return }
        smartScan.scanTask?.cancel()
        if quiet {
            smartScan.isQuietScanning = true
        } else {
            smartScan.isQuietScanning = false
            smartScan.phase = .scanning
        }

        let projectsAreStale = lastScannedAt.map { Date().timeIntervalSince($0) > 20 * 60 } ?? true
        if root != nil, !isScanning, !isExecutingCleanup, !quiet || projectsAreStale { scan() }
        if quiet {
            developerData.refreshIfStale()
            docker.refreshIfStale()
        } else {
            developerData.refresh()
            docker.refresh()
        }
        Task { await refreshDiskState() }

        let started = Date()
        smartScan.scanTask = Task { @MainActor [weak self] in
            // Give each part a moment to start before checking whether they've finished.
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled {
                guard let self else { return }
                let elapsed = Date().timeIntervalSince(started)
                let measuring = self.isScanning || self.developerData.isScanning
                // Docker can be slow to answer when it's waking up; its tile appears later rather than holding the rest.
                let waitingOnDocker = self.docker.isLoading && elapsed < 15
                if !measuring && !waitingOnDocker { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            // A scan you watch never flashes past.
            let elapsed = Date().timeIntervalSince(started)
            if !quiet, elapsed < 1.8 { try? await Task.sleep(for: .seconds(1.8 - elapsed)) }
            guard let self, !Task.isCancelled else { return }
            await self.refreshDiskState()
            self.smartScan.scanFinished()
            self.smartScan.foundBytes = self.smartScanGroups.filter { $0.kind != .trash }.reduce(0) { $0 + $1.bytes }
            self.smartScan.isQuietScanning = false
            if !quiet || self.smartScan.phase == .idle {
                self.smartScan.phase = .results
            }
            if quiet { await self.remindAboutJunkIfDue() }
        }
    }

    func cancelSmartScan() {
        smartScan.scanTask?.cancel()
        smartScan.scanTask = nil
        if isScanning { cancelScan() }
        smartScan.isQuietScanning = false
        smartScan.phase = .idle
    }

    // MARK: Cleaning

    /// Cleans every checked tile: caches, Docker and the Trash run one after another (the results screen was the
    /// confirmation, as in "Free space now"); project folders come last, through the usual review.
    func smartClean() {
        guard smartScan.phase == .results, !isExecutingCleanup, !isBuildingCleanupReview else { return }
        let groups = smartScanGroups.filter { isSmartChecked($0.kind) }
        guard !groups.isEmpty else { return }

        let batchIDs = Set(groups.filter { $0.kind != .projects }.flatMap(\.suggestionIDs))
        let steps = reliefSuggestions
            .filter { batchIDs.contains($0.id) && $0.runsInBatch }
            // Emptying the Trash goes last, so it also frees what this run just moved there.
            .sorted { ($0.kind == .emptyTrash ? 1 : 0) < ($1.kind == .emptyTrash ? 1 : 0) }
            .compactMap { reliefStep(for: $0) }
        let projectGroup = groups.first { $0.kind == .projects }
        let projects = projectGroup?.projectIDs.compactMap { presenter.snapshot.projectsByID[$0] } ?? []

        var titles = steps.map { (id: $0.id, title: $0.title) }
        if !projects.isEmpty {
            titles.append((id: "projects", title: "Build folders in \(projects.count) project\(projects.count == 1 ? "" : "s")"))
        }
        guard !titles.isEmpty else { return }
        smartScan.beginCleaning(titles)

        Task { @MainActor [weak self] in
            for step in steps {
                guard let self else { return }
                self.smartScan.update(step.id, .running)
                switch await step.run() {
                case .freed(let bytes): self.smartScan.update(step.id, .done(bytes))
                case .skipped(let reason): self.smartScan.update(step.id, .skipped(reason))
                case .failed(let reason): self.smartScan.update(step.id, .failed(reason))
                }
            }
            guard let self else { return }
            if projects.isEmpty {
                self.finishSmartClean()
            } else {
                self.smartScan.update("projects", .running)
                self.smartScan.isAwaitingProjectReview = true
                self.smartCleanProjects(projects)
            }
        }
    }

    /// Ends a Smart Clean run and shows what came back.
    func finishSmartClean() {
        guard smartScan.phase == .cleaning else { return }
        smartScan.isAwaitingProjectReview = false
        smartScan.foundBytes = 0
        smartScan.phase = .done
        let isFirstClean = !UserDefaults.standard.bool(forKey: Self.hasSmartCleanedKey)
        UserDefaults.standard.set(true, forKey: Self.hasSmartCleanedKey)
        Task { @MainActor [weak self] in
            await self?.refreshDiskState()
            // Now a reminder makes sense to the user: ask once whether BranchSpace may send them.
            if isFirstClean, self?.settings.remindsAboutJunk == true { await self?.requestReminderPermission() }
        }
    }

    static let hasSmartCleanedKey = "BranchSpace.hasSmartCleaned"

    /// Opens the main window on Smart Scan (a reminder was clicked).
    func openSmartScan() {
        selection = .smartScan
        if smartScan.phase == .idle, smartScan.hasFreshResults() { smartScan.phase = .results }
        NSApp.activate()
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
    }

    // MARK: Proactive

    /// A quiet Smart Scan shortly after launch, then one a day while BranchSpace keeps running.
    func startSmartScanSchedule() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if let self, self.hasOnboarded, self.settings.scanOnLaunch { self.runSmartScan(quiet: true) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3 * 3600))
                guard let self else { return }
                let isDue = self.smartScan.lastFinishedAt.map { Date().timeIntervalSince($0) > 20 * 3600 } ?? true
                if self.hasOnboarded, self.settings.remindsAboutJunk, isDue { self.runSmartScan(quiet: true) }
            }
        }
    }

    /// After a quiet scan: a reminder when a lot has piled up, at most every few days.
    func remindAboutJunkIfDue(now: Date = Date()) async {
        guard settings.remindsAboutJunk else { return }
        let bytes = smartScanGroups.filter { $0.kind != .trash }.reduce(UInt64(0)) { $0 + $1.bytes }
        let last = UserDefaults.standard.object(forKey: Self.lastReminderKey) as? Date
        guard JunkReminder.isDue(bytes: bytes, lastShown: last, now: now) else { return }
        if await postJunkReminder(bytes: bytes) {
            UserDefaults.standard.set(now, forKey: Self.lastReminderKey)
        }
    }

    static let lastReminderKey = "BranchSpace.lastJunkReminder"
}

/// When a "junk piled up" reminder is worth sending. Pure, so its rule is tested.
enum JunkReminder {
    static let minimumBytes: UInt64 = 5_000_000_000
    static let interval: TimeInterval = 3 * 24 * 3600

    static func isDue(bytes: UInt64, lastShown: Date?, now: Date) -> Bool {
        guard bytes >= minimumBytes else { return false }
        guard let lastShown else { return true }
        return now.timeIntervalSince(lastShown) >= interval
    }
}
