import AppKit
import Foundation
import BranchSpaceModels

/// Hands a project or command off to the rest of the Mac: Finder, Terminal and the pasteboard.
@MainActor
struct WorkspaceActions {
    /// Opens a web page in the default browser.
    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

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

    /// Selects, in Finder, the given Trash items that still exist. The existence checks run off the main actor.
    /// Returns false when none is left.
    func showInTrash(_ urls: [URL]) async -> Bool {
        let existing = await Task.detached(priority: .userInitiated) {
            urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        }.value
        guard !existing.isEmpty else { return false }
        NSWorkspace.shared.activateFileViewerSelecting(existing)
        return true
    }

    /// Copies the receipt's Wake command to the pasteboard. Returns false when the receipt has none.
    func copyWakeCommand(for receipt: CleanupReceipt) -> Bool {
        guard let command = receipt.wakeCommand else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        return true
    }
}
