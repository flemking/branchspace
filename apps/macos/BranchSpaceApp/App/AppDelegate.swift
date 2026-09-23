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

    /// Closing the window quits BranchSpace, unless it also lives in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: "BranchSpace.showsMenuBarExtra")
    }
}
