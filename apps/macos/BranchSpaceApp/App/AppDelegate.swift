import AppKit

/// Applies the saved appearance before the first window appears, so BranchSpace never flashes the wrong
/// appearance on launch. It reads `UserDefaults` directly (the same key and default `AppSettings` uses)
/// rather than depending on an `AppSettings` instance, since this runs before the app's `@State` model is
/// guaranteed to be ready. `AppSettings.appearance`'s `didSet` applies later changes made while running.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        let raw = UserDefaults.standard.string(forKey: "BranchSpace.appearance")
        let appearance = raw.flatMap(AppSettings.Appearance.init(rawValue:)) ?? .system
        NSApp?.appearance = AppSettings.nsAppearanceName(for: appearance).flatMap(NSAppearance.init(named:))
    }

    /// Closing the window quits BranchSpace, unless it also lives in the menu bar or is watching the disk: a warning
    /// about a full disk has to come from something still running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let defaults = UserDefaults.standard
        let watchesDisk = defaults.object(forKey: AppSettings.watchesDiskKey) as? Bool ?? true
        let inMenuBar = defaults.object(forKey: AppSettings.showsMenuBarExtraKey) as? Bool ?? true
        return !inMenuBar && !watchesDisk
    }

    /// Opened by macOS at login: stay in the menu bar and leave the desktop alone. Opening BranchSpace shows the window.
    func applicationDidFinishLaunching(_ notification: Notification) {
        let inMenuBar = UserDefaults.standard.object(forKey: AppSettings.showsMenuBarExtraKey) as? Bool ?? true
        guard inMenuBar, Self.wasOpenedAtLogin else { return }
        DispatchQueue.main.async { Self.closeWindows() }
    }

    private static var wasOpenedAtLogin: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["BRANCHSPACE_AT_LOGIN"] == "1" { return true }
        #endif
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    @MainActor static func closeWindows() {
        for window in NSApp.windows where window.isVisible && window.canBecomeMain { window.close() }
    }
}
