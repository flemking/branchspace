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
        return !defaults.bool(forKey: "BranchSpace.showsMenuBarExtra") && !watchesDisk
    }
}
