import AppKit
import SwiftUI

@main
struct BranchSpaceMenuBar: App {
    var body: some Scene {
        MenuBarExtra("BranchSpace", systemImage: "externaldrive.badge.timemachine") {
            Text("Local storage companion")
            Divider()
            Button("Open BranchSpace") {
                if let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.webxify.branchspace") {
                    NSWorkspace.shared.open(applicationURL)
                } else {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/BranchSpace.app"))
                }
            }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}
