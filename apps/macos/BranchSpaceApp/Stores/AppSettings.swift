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

    static let defaultTerminalBundleID = "com.apple.Terminal"
    private static let terminalBundleIDKey = "BranchSpace.terminalBundleID"
    private static let scanOnLaunchKey = "BranchSpace.scanOnLaunch"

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

    init(defaults: UserDefaults = .standard, workspace: NSWorkspace = .shared) {
        self.defaults = defaults
        self.workspace = workspace
        terminalBundleID = defaults.string(forKey: Self.terminalBundleIDKey) ?? Self.defaultTerminalBundleID
        scanOnLaunch = defaults.object(forKey: Self.scanOnLaunchKey) as? Bool ?? true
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
