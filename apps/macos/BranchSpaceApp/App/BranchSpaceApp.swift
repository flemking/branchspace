import SwiftUI
import BranchSpaceModels

@main
struct BranchSpaceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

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
                .frame(minWidth: 860, minHeight: 640)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Choose Folder…") { model.chooseRoot() }
                    .keyboardShortcut("o", modifiers: [.command])
                Divider()
                Button("Scan Projects") { model.scan() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Cancel Scan") { model.cancelScan() }
                    .keyboardShortcut(".", modifiers: [.command])
                    .disabled(!model.isScanning)
            }
            CommandGroup(after: .toolbar) {
                Button("Overview") { model.selection = .overview }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Worktrees") { model.selection = .worktrees }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("Activity") { model.selection = .activity }
                    .keyboardShortcut("3", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
