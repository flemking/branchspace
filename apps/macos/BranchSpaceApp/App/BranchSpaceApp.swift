import SwiftUI
import BranchSpaceModels

@main
struct BranchSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var updater = Updater()

    init() {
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
        }

        MenuBarExtra("BranchSpace", systemImage: "externaldrive.badge.timemachine", isInserted: Binding(
            get: { model.settings.showsMenuBarExtra && model.isPro },
            set: { model.settings.showsMenuBarExtra = $0 }
        )) {
            MenuBarContent()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}
