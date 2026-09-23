import AppKit
import Foundation
import Observation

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
    private static let showsMenuBarExtraKey = "BranchSpace.showsMenuBarExtra"

    private let defaults: UserDefaults
    private let workspace: NSWorkspace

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

    /// Whether BranchSpace also lives in the menu bar, with its recoverable total and Scan Now. Off by default.
    var showsMenuBarExtra: Bool {
        didSet {
            guard showsMenuBarExtra != oldValue else { return }
            defaults.set(showsMenuBarExtra, forKey: Self.showsMenuBarExtraKey)
        }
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

    init(defaults: UserDefaults = .standard, workspace: NSWorkspace = .shared) {
        self.defaults = defaults
        self.workspace = workspace
        terminalBundleID = defaults.string(forKey: Self.terminalBundleIDKey) ?? Self.defaultTerminalBundleID
        scanOnLaunch = defaults.object(forKey: Self.scanOnLaunchKey) as? Bool ?? true
        showsMenuBarExtra = defaults.bool(forKey: Self.showsMenuBarExtraKey)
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
