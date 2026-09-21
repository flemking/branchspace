import AppKit
import Foundation
import BranchSpaceModels

/// Hands a project or command off to the rest of the Mac: Finder, Terminal and the pasteboard.
@MainActor
struct WorkspaceActions {
    func openProject(_ project: ProjectRecord) {
        NSWorkspace.shared.open(project.path)
    }

    func openTerminal(_ project: ProjectRecord) {
        let escapedPath = project.path.path.replacingOccurrences(of: "'", with: "'\\''")
        let script = "tell application \"Terminal\" to do script \"cd '\(escapedPath)'\""
        NSAppleScript(source: script)?.executeAndReturnError(nil)
    }

    /// Copies the receipt's Wake command to the pasteboard. Returns false when the receipt has none.
    func copyWakeCommand(for receipt: CleanupReceipt) -> Bool {
        guard let command = receipt.wakeCommand else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        return true
    }
}
