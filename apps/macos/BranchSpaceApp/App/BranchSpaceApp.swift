import SwiftUI
import BranchSpaceModels

@main
struct BranchSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var updater = Updater()

    init() {
        BSFont.register()
        #if DEBUG
        // The engines must never run on the main thread in the app. The CLI runs them on its main thread, so the
        // check stays off there; only the app turns it on.
        ThreadDiagnostics.isOffMainCheckEnabled = true
        MainThreadWatchdog.shared.start()
        #endif
    }

    var body: some Scene {
        // A single window, not a duplicable group: ⌘N can never open a second one that mirrors the same
        // selection, and the Window menu never lists a blank duplicate.
        Window("BranchSpace", id: "main") {
            ContentView()
                .environment(model)
                .environment(updater)
                .frame(minWidth: 920, minHeight: 600)
                .tint(BSColor.accent)
                #if DEBUG
                .background(DebugWindowSizer())
                #endif
        }
        .defaultSize(width: 1240, height: 800)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            BranchSpaceCommands(model: model, updater: updater)
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(updater)
        }

        MenuBarExtra(isInserted: Binding(
            get: { model.showsMenuBarItem },
            // Taking it out of the menu bar switches the Pro companion off; the low-disk readout comes back by itself.
            set: { if !$0 { model.settings.showsMenuBarExtra = false } }
        )) {
            MenuBarContent()
                .environment(model)
                .environment(updater)
        } label: {
            MenuBarLabel()
                .environment(model)
                .environment(updater)
        }
        .menuBarExtraStyle(.window)
    }
}
