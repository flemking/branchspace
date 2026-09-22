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
        WindowGroup("BranchSpace", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 640)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Scan Projects") { model.scan() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("Cancel Scan") { model.cancelScan() }
                    .keyboardShortcut(".", modifiers: [.command])
                    .disabled(!model.isScanning)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
