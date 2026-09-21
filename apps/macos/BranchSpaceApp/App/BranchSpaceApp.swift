import SwiftUI

@main
struct BranchSpaceApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("BranchSpace", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 640)
                .preferredColorScheme(.light)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Scan Projects") { model.scan() }
                    .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
