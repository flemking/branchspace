import AppKit
import Foundation
import Observation
import ServiceManagement

/// Registers BranchSpace to open when you log in. The system decides; this only asks.
@MainActor
protocol LoginItemControlling {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

@MainActor
struct SystemLoginItem: LoginItemControlling {
    var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

/// The user's terminal choice for "Open terminal", persisted across launches.
///
/// BranchSpace ships without the automation entitlement the hardened runtime would otherwise require
/// for AppleScript, so "Open terminal" launches the chosen app directly through `NSWorkspace` instead.
/// This type only owns the setting and how to resolve it to an installed app; the picker UI that lets
/// the user change it is a later task and should read/write `terminalBundleID` and `installedTerminals`
/// exactly as they are here.
@MainActor
@Observable
final class AppSettings {
    /// A terminal app BranchSpace knows how to launch.
    struct Terminal: Identifiable, Equatable {
        let bundleID: String
        let displayName: String

        var id: String { bundleID }
    }

    /// Every terminal BranchSpace can launch, regardless of whether it is installed on this Mac.
    static let supportedTerminals: [Terminal] = [
        Terminal(bundleID: "com.apple.Terminal", displayName: "Terminal"),
        Terminal(bundleID: "com.googlecode.iterm2", displayName: "iTerm"),
        Terminal(bundleID: "com.mitchellh.ghostty", displayName: "Ghostty"),
        Terminal(bundleID: "dev.warp.Warp-Stable", displayName: "Warp")
    ]

    /// The user's appearance choice for the app: follow the system, or force Light/Dark.
    enum Appearance: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .system: return "System"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }
    }

    static let defaultTerminalBundleID = "com.apple.Terminal"
    private static let terminalBundleIDKey = "BranchSpace.terminalBundleID"
    private static let scanOnLaunchKey = "BranchSpace.scanOnLaunch"
    private static let appearanceKey = "BranchSpace.appearance"
    static let showsMenuBarExtraKey = "BranchSpace.showsMenuBarExtra"
    static let watchesDiskKey = "BranchSpace.watchesDisk"
    private static let autoPrunesKey = "BranchSpace.autoPrunes"
    private static let lowThresholdKey = "BranchSpace.lowThresholdGB"
    private static let criticalThresholdKey = "BranchSpace.criticalThresholdGB"
    private static let pinsFreeSpaceKey = "BranchSpace.pinsFreeSpaceInMenuBar"
    private static let smartScanKey = "BranchSpace.smartScan"
    private static let cleanupRemindersKey = "BranchSpace.cleanupReminders"
    private static let dockBadgeKey = "BranchSpace.dockBadge"
    private static let weeklySafeCleanKey = "BranchSpace.weeklySafeClean"
    private static let monthlyReportKey = "BranchSpace.monthlyReport"

    static let defaultLowThresholdGB = 20.0
    static let defaultCriticalThresholdGB = 8.0

    private let defaults: UserDefaults
    private let workspace: NSWorkspace
    private let loginItem: any LoginItemControlling

    /// The user's chosen terminal bundle identifier. Persisted to `UserDefaults` on every change.
    var terminalBundleID: String {
        didSet {
            guard terminalBundleID != oldValue else { return }
            defaults.set(terminalBundleID, forKey: Self.terminalBundleIDKey)
        }
    }

    /// Whether a relaunch refreshes the cached results with a new scan of the saved folder. On by default.
    var scanOnLaunch: Bool {
        didSet {
            guard scanOnLaunch != oldValue else { return }
            defaults.set(scanOnLaunch, forKey: Self.scanOnLaunchKey)
        }
    }

    /// Whether BranchSpace also lives in the menu bar: free space, what's ready to clean, and Clean Up. On by default.
    var showsMenuBarExtra: Bool {
        didSet {
            guard showsMenuBarExtra != oldValue else { return }
            defaults.set(showsMenuBarExtra, forKey: Self.showsMenuBarExtraKey)
        }
    }

    /// Whether BranchSpace keeps an eye on free space in the background, warns before the disk fills, and stays
    /// running after its window closes. Free, and on by default.
    var watchesDisk: Bool {
        didSet {
            guard watchesDisk != oldValue else { return }
            defaults.set(watchesDisk, forKey: Self.watchesDiskKey)
            onProactiveChange?()
        }
    }

    /// Whether BranchSpace measures the whole Mac by itself — shortly after launch, then every few hours — so My Mac is
    /// ready when you open it. On by default; it only reads sizes.
    var smartScan: Bool {
        didSet {
            guard smartScan != oldValue else { return }
            defaults.set(smartScan, forKey: Self.smartScanKey)
            onProactiveChange?()
        }
    }

    /// Whether a notification says when there's a lot that's safe to clean (at most every few days). On by default.
    var cleanupReminders: Bool {
        didSet {
            guard cleanupReminders != oldValue else { return }
            defaults.set(cleanupReminders, forKey: Self.cleanupRemindersKey)
        }
    }

    /// Whether BranchSpace's Dock icon shows how much is safe to clean. On by default.
    var showsCleanupBadge: Bool {
        didSet {
            guard showsCleanupBadge != oldValue else { return }
            defaults.set(showsCleanupBadge, forKey: Self.dockBadgeKey)
            onProactiveChange?()
        }
    }

    /// Whether BranchSpace (Pro) runs the safe cache prunes itself when the disk gets critically low. On by default.
    var autoPrunes: Bool {
        didSet {
            guard autoPrunes != oldValue else { return }
            defaults.set(autoPrunes, forKey: Self.autoPrunesKey)
            onProactiveChange?()
        }
    }

    /// Whether BranchSpace (Pro) runs the same safe cache prunes Sundays at 03:00 when the Mac is idle, whatever the free
    /// space. Off by default. Never project folders, apps or Docker volumes. Switching it on starts the schedule from now.
    var weeklySafeClean: Bool {
        didSet {
            guard weeklySafeClean != oldValue else { return }
            defaults.set(weeklySafeClean, forKey: Self.weeklySafeCleanKey)
            if weeklySafeClean { WeeklySafeClean.arm(defaults) }
        }
    }

    /// A notification on the first Monday of each month about the month before. Off by default.
    var monthlyReport: Bool {
        didSet {
            guard monthlyReport != oldValue else { return }
            defaults.set(monthlyReport, forKey: Self.monthlyReportKey)
            // Starts with next month's report, not one for a month it wasn't asked about.
            if monthlyReport { defaults.set(MonthlyReport.monthKey(Date()), forKey: MonthlyReport.lastMonthKey) }
        }
    }

    /// Free space, in GB, below which BranchSpace warns (low) and below which it acts (critical).
    var lowThresholdGB: Double {
        didSet {
            guard lowThresholdGB != oldValue else { return }
            defaults.set(lowThresholdGB, forKey: Self.lowThresholdKey)
            if criticalThresholdGB > lowThresholdGB { criticalThresholdGB = lowThresholdGB }
            onProactiveChange?()
        }
    }

    var criticalThresholdGB: Double {
        didSet {
            guard criticalThresholdGB != oldValue else { return }
            defaults.set(criticalThresholdGB, forKey: Self.criticalThresholdKey)
            if lowThresholdGB < criticalThresholdGB { lowThresholdGB = criticalThresholdGB }
            onProactiveChange?()
        }
    }

    /// Keep the free-space readout in the menu bar all the time, not only while the disk is low.
    var pinsFreeSpaceInMenuBar: Bool {
        didSet {
            guard pinsFreeSpaceInMenuBar != oldValue else { return }
            defaults.set(pinsFreeSpaceInMenuBar, forKey: Self.pinsFreeSpaceKey)
        }
    }

    /// Called when a proactive-mode setting changes, so the disk watch can apply it.
    @ObservationIgnored var onProactiveChange: (() -> Void)?

    /// Whether BranchSpace opens when you log in. Reflects the system's answer: if it refuses, this switches back
    /// and `loginItemProblem` says why.
    private(set) var opensAtLogin: Bool
    private(set) var loginItemProblem: String?

    func setOpensAtLogin(_ enabled: Bool) {
        guard enabled != opensAtLogin else { return }
        do {
            try loginItem.setEnabled(enabled)
            loginItemProblem = nil
        } catch {
            loginItemProblem = error.localizedDescription
        }
        opensAtLogin = loginItem.isEnabled
    }

    /// The user's appearance choice, persisted to `UserDefaults` and applied to `NSApp.appearance` on every
    /// change. The same value is applied before the first window appears by `AppDelegate`, which reads
    /// `UserDefaults` directly so it does not depend on `AppSettings` having been constructed yet.
    var appearance: Appearance {
        didSet {
            guard appearance != oldValue else { return }
            defaults.set(appearance.rawValue, forKey: Self.appearanceKey)
            applyAppearance()
        }
    }

    init(defaults: UserDefaults = .standard, workspace: NSWorkspace = .shared, loginItem: any LoginItemControlling = SystemLoginItem()) {
        self.defaults = defaults
        self.workspace = workspace
        self.loginItem = loginItem
        opensAtLogin = loginItem.isEnabled
        watchesDisk = defaults.object(forKey: Self.watchesDiskKey) as? Bool ?? true
        autoPrunes = defaults.object(forKey: Self.autoPrunesKey) as? Bool ?? true
        smartScan = defaults.object(forKey: Self.smartScanKey) as? Bool ?? true
        cleanupReminders = defaults.object(forKey: Self.cleanupRemindersKey) as? Bool ?? true
        showsCleanupBadge = defaults.object(forKey: Self.dockBadgeKey) as? Bool ?? true
        weeklySafeClean = defaults.bool(forKey: Self.weeklySafeCleanKey)
        monthlyReport = defaults.bool(forKey: Self.monthlyReportKey)
        let low = defaults.object(forKey: Self.lowThresholdKey) as? Double ?? Self.defaultLowThresholdGB
        let critical = defaults.object(forKey: Self.criticalThresholdKey) as? Double ?? Self.defaultCriticalThresholdGB
        lowThresholdGB = max(low, critical)
        criticalThresholdGB = min(low, critical)
        pinsFreeSpaceInMenuBar = defaults.bool(forKey: Self.pinsFreeSpaceKey)
        terminalBundleID = defaults.string(forKey: Self.terminalBundleIDKey) ?? Self.defaultTerminalBundleID
        scanOnLaunch = defaults.object(forKey: Self.scanOnLaunchKey) as? Bool ?? true
        showsMenuBarExtra = defaults.object(forKey: Self.showsMenuBarExtraKey) as? Bool ?? true
        let savedAppearance = defaults.string(forKey: Self.appearanceKey).flatMap(Appearance.init(rawValue:))
        appearance = savedAppearance ?? .system
    }

    /// The `NSAppearance.Name` to apply for a given choice, or `nil` to follow the system appearance. A pure
    /// mapping so it can be unit-tested without touching `NSApp`.
    static func nsAppearanceName(for appearance: Appearance) -> NSAppearance.Name? {
        switch appearance {
        case .system: return nil
        case .light: return .aqua
        case .dark: return .darkAqua
        }
    }

    private func applyAppearance() {
        // `NSApp` is nil in a headless test process (no `NSApplication` run loop), so this uses optional
        // chaining rather than the implicitly-unwrapped force access `NSApp.appearance` would perform.
        NSApp?.appearance = Self.nsAppearanceName(for: appearance).flatMap(NSAppearance.init(named:))
    }

    /// The supported terminals that are actually installed on this Mac, for a picker to list.
    var installedTerminals: [Terminal] {
        Self.supportedTerminals.filter { workspace.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    /// The app to launch for "Open terminal": the chosen terminal if it is installed, else Terminal.
    /// Returns `nil` only if neither the chosen terminal nor Terminal.app itself can be resolved.
    func resolvedTerminal() -> (url: URL, displayName: String)? {
        if let url = workspace.urlForApplication(withBundleIdentifier: terminalBundleID) {
            let displayName = Self.supportedTerminals.first { $0.bundleID == terminalBundleID }?.displayName ?? terminalBundleID
            return (url, displayName)
        }
        guard let fallbackURL = workspace.urlForApplication(withBundleIdentifier: Self.defaultTerminalBundleID) else {
            return nil
        }
        return (fallbackURL, "Terminal")
    }
}
