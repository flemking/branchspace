import AppKit
import Foundation
import BranchSpaceModels

/// Hands a project or command off to the rest of the Mac: Finder, Terminal and the pasteboard.
@MainActor
struct WorkspaceActions {
    func openProject(_ project: ProjectRecord) {
        NSWorkspace.shared.open(project.path)
    }

    /// Opens the project's folder in the given terminal app. The hardened runtime blocks Apple Events
    /// without the automation entitlement, so this launches the app directly rather than driving it
    /// with AppleScript. Returns a plain-language failure message, or `nil` on success.
    func openTerminal(_ project: ProjectRecord, terminalURL: URL, terminalName: String) async -> String? {
        do {
            _ = try await NSWorkspace.shared.open(
                [project.path],
                withApplicationAt: terminalURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
            return nil
        } catch {
            return "Couldn't open \(terminalName): \(error.localizedDescription)"
        }
    }

    /// Copies the receipt's Wake command to the pasteboard. Returns false when the receipt has none.
    func copyWakeCommand(for receipt: CleanupReceipt) -> Bool {
        guard let command = receipt.wakeCommand else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        return true
    }
}
